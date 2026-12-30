using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;
using DweckPaste.Core;
using DweckPaste.Platform;
using Keyboard = DweckPaste.Platform.Keyboard;

namespace DweckPaste.Desktop;

/// The history as a row of cards along the bottom of the screen.
/// It takes the keyboard while it is open, and hands it back to the program you were in before anything is pasted.
internal sealed class CardBar : Window
{
    public enum Uses { Normal, Plain, Copy }
    public const double BarHeight = 304;

    public ListModel Model { get; }
    public Action<long, Uses>? Choose { get; set; }
    /// Several cards at once, as one block.
    public Action<IReadOnlyList<long>, Uses>? ChooseMany { get; set; }
    /// Several cards to paste one after another.
    public Action<IReadOnlyList<long>>? Queue { get; set; }
    public Action? OpenSettings { get; set; }
    public Action<long>? Edit { get; set; }
    /// Opens the snippet window for one item, or for a new snippet when there is none.
    public Action<long?>? Snippet { get; set; }

    private readonly SettingsStore store;
    private readonly LinkPreviews? previews;
    private readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromMilliseconds(20) };
    private readonly TextBox search = CardsView.SearchBox();
    private readonly CardsFrame frame;
    private readonly Window preview = new() { WindowStyle = WindowStyle.None, AllowsTransparency = true, Background = Brushes.Transparent, ShowInTaskbar = false, Topmost = true, ShowActivated = false, Focusable = false, Title = "Preview" };
    private Shortcut? shortcut;
    private HeldKeysHook? hook;
    private bool holding;       // the shortcut's keys are still down
    private bool moved;

    public CardBar(History history, SettingsStore store, LinkPreviews? previews)
    {
        this.store = store; this.previews = previews;
        Model = new ListModel(history);
        Title = "Clipboard history";
        WindowStyle = WindowStyle.None; AllowsTransparency = true; Background = Brushes.Transparent; ResizeMode = ResizeMode.NoResize;
        ShowInTaskbar = false; Topmost = true; Height = BarHeight;
        frame = new CardsFrame(search, () => Act(null, Actions.NewSnippet));
        Content = frame;
        search.TextChanged += (_, _) => Model.Query = search.Text;
        timer.Tick += (_, _) => { if (holding && shortcut != null && (Keyboard.Down & shortcut.Modifiers & ~Modifiers.Shift) == 0) Released(); };
        Model.Changed += () => { if (IsVisible) Draw(); };
        SourceInitialized += (_, _) => Apps.MakePanel(new WindowInteropHelper(this).Handle, takesKeyboard: true);
        preview.SourceInitialized += (_, _) => Apps.MakePanel(new WindowInteropHelper(preview).Handle, takesKeyboard: false);
        Deactivated += (_, _) => Hide();        // clicked elsewhere
        PreviewKeyDown += (_, e) => e.Handled = Handle(e);
        // An ordinary mouse wheel only turns up and down; the cards go sideways.
        PreviewMouseWheel += (_, e) => { Model.Move(e.Delta < 0 ? 1 : -1); e.Handled = true; };
    }

    /// First press opens; pressing again while the keys are held moves along.
    public void Pressed(Shortcut keys)
    {
        if (IsVisible)
        {
            if (holding) Step(1); else Hide();
            return;
        }
        shortcut = keys;
        Open();
        holding = true; moved = false;
        // The shortcut's own key would otherwise type into the search box.
        hook = new HeldKeysHook(keys, wholeList: false, Heard);
        timer.Start();
    }

    private void Heard(Held meaning)
    {
        if (!holding) return;
        if (meaning == Held.Next) Step(1);
        else if (meaning == Held.Previous) Step(-1);
        else if (meaning == Held.Escape) Hide();
        else if (meaning == Held.Released) Released();
    }

    public void Open()
    {
        Model.Open();
        var area = SystemParameters.WorkArea;
        Left = area.Left + 12; Top = area.Bottom - BarHeight - 12; Width = area.Width - 24;
        search.Text = "";
        Draw();
        Show();
        Activate();
        search.Focus();
        Say();
    }

    public new void Hide()
    {
        StopHolding();
        preview.Hide();
        if (Model.Previewing) Model.SetPreviewing(false);
        if (IsVisible) base.Hide();
    }

    private void StopHolding()
    {
        timer.Stop();
        hook?.Dispose(); hook = null;
        holding = false;
    }

    private void Released()
    {
        StopHolding();
        var release = store.Now.EffectiveRelease;
        if (release == Release.Always || (release == Release.Moved && moved)) Pick(Uses.Normal);
    }

    private void Draw()
    {
        frame.Show(Model, store.Now.PanelPastes, Act);
        foreach (var c in Model.Clips.Skip(Math.Max(0, Model.Selected - 4)).Take(12)) previews?.Load(c, Model.Arrived);
        ShowPreview();
    }

    private void ShowPreview()
    {
        if (!Model.Previewing || Model.Clip is not { } listed || Model.History.ClipWithId(listed.Id) is not { } clip) { preview.Hide(); return; }
        var area = SystemParameters.WorkArea;
        var picture = Ui.Picture(clip.Image ?? (clip.Link != null ? Model.History.Thumb(clip.Id) : null));
        preview.Width = Math.Min(680, area.Width - 40);
        double room = Top - area.Top - 24;
        preview.Height = Math.Max(120, Math.Min(room, picture != null ? 420 : Math.Min(460, 110 + clip.Text.Split('\n').Length * 20 + clip.Text.Length / 4.0)));
        preview.Left = Left + (Width - preview.Width) / 2; preview.Top = Top - preview.Height - 12;
        preview.Content = CardsView.Preview(clip, picture);
        preview.Show();
    }

    private void Step(int n)
    {
        Model.Move(n);
        if (holding) moved = true;
        Say();
    }

    private void Say() { if (Model.Clip is { } c) Ui.Announce(this, $"{Model.Selected + 1}: {c.Title}"); }

    private static void Beep() => System.Media.SystemSounds.Beep.Play();

    private void Pick(Uses use)
    {
        if (Model.Clip is not { } c) { Beep(); return; }
        Hide();
        Choose?.Invoke(c.Id, use);
    }

    /// Enter with cards marked: all of them as one block, or with Ctrl one paste at a time.
    private void PickMarked(Uses use, bool inTurn)
    {
        var ids = Model.Marked.ToList();
        Hide();
        if (inTurn) Queue?.Invoke(ids); else ChooseMany?.Invoke(ids, use);
    }

    private void Mark(Clip c) { if (!Model.Mark(c)) Beep(); }

    /// Text can be changed before it is pasted. Pictures, files and passwords can't.
    private void EditCard(Clip c)
    {
        if (!c.Editable()) { Beep(); return; }
        Hide();
        Edit?.Invoke(c.Id);
    }

    public enum Actions { Use, UsePlain, Copy, Pin, Preview, Delete, Edit, Mark, Snippet, NewSnippet }

    private void Act(Clip? c, Actions action)
    {
        if (action == Actions.NewSnippet) { Hide(); Snippet?.Invoke(null); return; }
        if (c == null) return;
        int at = Model.Clips.ToList().FindIndex(x => x.Id == c.Id);
        if (at < 0) return;
        Model.Select(at);
        switch (action)
        {
            case Actions.Use: Pick(Uses.Normal); break;
            case Actions.UsePlain: Pick(Uses.Plain); break;
            case Actions.Copy: Pick(Uses.Copy); break;
            case Actions.Pin: Model.Pin(c); break;
            case Actions.Preview: Model.SetPreviewing(true); break;
            case Actions.Delete: Model.Delete(c.Id); break;
            case Actions.Edit: EditCard(c); break;
            case Actions.Mark: Mark(c); break;
            case Actions.Snippet: Hide(); Snippet?.Invoke(c.Id); break;
        }
    }

    private static ModifierKeys ModifiersOf(Shortcut? keys) =>
        (keys?.Modifiers.HasFlag(Modifiers.Control) == true ? ModifierKeys.Control : 0) | (keys?.Modifiers.HasFlag(Modifiers.Shift) == true ? ModifierKeys.Shift : 0) |
        (keys?.Modifiers.HasFlag(Modifiers.Alt) == true ? ModifierKeys.Alt : 0);

    /// True when the key was for the bar rather than the search field.
    private bool Handle(KeyEventArgs e)
    {
        // While an input method is composing, keys belong to it.
        if (e.Key == Key.ImeProcessed) return false;
        // With Alt held, Windows reports the key another way.
        var key = e.Key == Key.System ? e.SystemKey : e.Key;
        var all = System.Windows.Input.Keyboard.Modifiers & (ModifierKeys.Control | ModifierKeys.Shift | ModifierKeys.Alt);
        // While the shortcut is held its keys are just "still down", so they don't change what a key means.
        var mods = holding ? all & ~ModifiersOf(shortcut) : all;
        int count = Model.Clips.Count;
        switch (key)
        {
            case Key.Right: case Key.Down: Step(mods == ModifierKeys.Control ? count : 1); return true;
            case Key.Left: case Key.Up: Step(mods == ModifierKeys.Control ? -count : -1); return true;
            case Key.PageDown: Step(5); return true;
            case Key.PageUp: Step(-5); return true;
            case Key.Home when mods == ModifierKeys.Control || search.Text.Length == 0: Step(-count); return true;
            case Key.End when mods == ModifierKeys.Control || search.Text.Length == 0: Step(count); return true;
            case Key.Enter:
                var use = mods == ModifierKeys.Shift ? Uses.Plain : mods == ModifierKeys.Alt ? Uses.Copy : Uses.Normal;
                if (Model.Marked.Count == 0) Pick(use); else PickMarked(use, inTurn: mods == ModifierKeys.Control);
                return true;
            case Key.Escape:
                if (Model.Previewing) Model.SetPreviewing(false);
                else if (Model.Marked.Count > 0) Model.Unmark();
                else if (search.Text.Length > 0) search.Text = "";
                else Hide();
                return true;
            case Key.Space when mods == ModifierKeys.None && (search.Text.Length == 0 || Model.Previewing):
                Model.SetPreviewing(!Model.Previewing);
                return true;
            case Key.Delete when (mods == ModifierKeys.Control || mods == ModifierKeys.Alt) && Model.Clip is { } gone:
                Model.Delete(gone.Id);
                return true;
        }
        if (key is >= Key.D1 and <= Key.D9 && (holding ? mods == ModifierKeys.None : mods == ModifierKeys.Control || mods == (ModifierKeys.Control | ModifierKeys.Shift)))
        {
            int n = key - Key.D1;
            if (n >= count) { Beep(); return true; }
            Model.Select(n);
            Pick(mods.HasFlag(ModifierKeys.Shift) ? Uses.Plain : Uses.Normal);
            return true;
        }
        var clip = Model.Clip;
        if (key == Key.P && (mods == ModifierKeys.Alt || mods == ModifierKeys.Control) && clip != null) { Model.Pin(clip); return true; }
        if (key == Key.S && mods == ModifierKeys.Alt && clip != null) { Mark(clip); return true; }
        if (key == Key.C && mods == ModifierKeys.Control && search.SelectionLength == 0) { Pick(Uses.Copy); return true; }
        if (key == Key.E && mods == ModifierKeys.Control && clip != null) { EditCard(clip); return true; }
        if (key == Key.OemComma && mods == ModifierKeys.Control) { Hide(); OpenSettings?.Invoke(); return true; }
        if (key == Key.S && mods == ModifierKeys.Control) { if (clip is { Secret: false }) { Hide(); Snippet?.Invoke(clip.Id); } else Beep(); return true; }
        if (key == Key.N && mods == ModifierKeys.Control) { Hide(); Snippet?.Invoke(null); return true; }
        // A letter with the shortcut held isn't typing.
        return holding && key is >= Key.A and <= Key.Z;
    }
}

/// The bar's contents. The search box stays where it is while the cards under it are replaced, so typing never loses the keyboard.
internal sealed class CardsFrame : Border
{
    private readonly FittingRow hints = new() { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(16, 0, 0, 0), ClipToBounds = true };
    private readonly ContentControl body = new() { Focusable = false };

    public CardsFrame(TextBox search, Action newSnippet)
    {
        var p = Ui.P;
        var field = Ui.Rounded(Ui.Split(search, Ui.Glyph("\uE721", 14, p.Secondary)), p.Faint, 16, new Thickness(12, 0, 12, 0));
        field.Width = 300; field.Height = 32;
        var left = Ui.Row(12, field, Ui.IconButton("\uE710", "New snippet (Ctrl+N)", newSnippet));
        var top = new DockPanel { Margin = new Thickness(20, 16, 20, 14) };
        DockPanel.SetDock(left, Dock.Left);
        top.Children.Add(left); top.Children.Add(hints);
        DockPanel.SetDock(top, Dock.Top);
        var all = new DockPanel();
        all.Children.Add(top); all.Children.Add(body);
        Child = all; Background = p.Pane; BorderBrush = p.Stroke; BorderThickness = new Thickness(1); CornerRadius = new CornerRadius(8);
    }

    public void Show(ListModel model, bool pastes, Action<Clip?, CardBar.Actions> act)
    {
        var p = Ui.P;
        string paste = pastes ? "Paste" : "Copy";
        // The most useful first: on a narrow screen the later ones are left out.
        UIElement[] keys = model.Marked.Count == 0
            ? [Ui.Hint("Enter", paste), Ui.Hint("Shift+Enter", "Plain text"), Ui.Hint("Space", "Preview"), Ui.Hint("Alt+S", "Select several"), Ui.Hint("Alt+P", "Pin"), Ui.Hint("Ctrl+E", "Edit"), Ui.Hint("Ctrl+S", "Snippet")]
            : [Ui.Hint("Enter", $"{paste} {model.Marked.Count} together"), Ui.Hint("Ctrl+Enter", "Paste one at a time"), Ui.Hint("Esc", "Clear"), Ui.Hint("Alt+S", "Select")];
        hints.Children.Clear();
        foreach (var key in keys) hints.Children.Add(key);
        if (model.Clips.Count == 0)
        {
            bool searching = model.Query.Length > 0;
            var none = Ui.Column(6, Ui.Glyph(searching ? "\uE721" : "\uE77F", 28, p.Secondary), Ui.Text(searching ? $"Nothing matches “{model.Query}”." : "Copy something and it will show up here.", 14, color: p.Secondary));
            foreach (FrameworkElement f in none.Children) f.HorizontalAlignment = HorizontalAlignment.Center;
            none.VerticalAlignment = VerticalAlignment.Center;
            body.Content = none;
            return;
        }
        // Only the cards near the selected one are made: enough to fill the widest screen either side of it.
        int first = Math.Max(0, model.Selected - 12), last = Math.Min(model.Clips.Count, model.Selected + 24);
        var marked = model.Marked.ToList();
        var row = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(20, 4, 20, 16) };
        FrameworkElement? selected = null;
        for (int i = first; i < last; i++)
        {
            var clip = model.Clips[i];
            int mark = marked.IndexOf(clip.Id);
            var card = CardsView.Card(clip, i < 9 ? i + 1 : null, i == model.Selected, model.History, mark < 0 ? null : mark + 1, marked.Count > 0, act);
            card.Margin = new Thickness(0, 0, 14, 0);
            if (i == model.Selected) selected = card;
            row.Children.Add(card);
        }
        var scroll = new ScrollViewer { Content = row, HorizontalScrollBarVisibility = ScrollBarVisibility.Hidden, VerticalScrollBarVisibility = ScrollBarVisibility.Disabled, Focusable = false };
        scroll.Loaded += (_, _) => selected?.BringIntoView();
        body.Content = scroll;
    }
}

/// How one card and the preview look.
internal static class CardsView
{
    private const double CardWidth = 214, CardHeight = 212;

    public static TextBox SearchBox()
    {
        var box = new TextBox { FontSize = 14, BorderThickness = new Thickness(0), Background = Brushes.Transparent, VerticalContentAlignment = VerticalAlignment.Center };
        AutomationProperties.SetName(box, "Search your copies");
        return box;
    }

    private static MenuItem MenuItem(string title, Action chosen)
    {
        var item = new MenuItem { Header = title };
        item.Click += (_, _) => chosen();
        return item;
    }

    private static ContextMenu MenuFor(Clip c, bool marked, Action<Clip?, CardBar.Actions> act)
    {
        var menu = new ContextMenu();
        void Add(string title, CardBar.Actions action) => menu.Items.Add(MenuItem(title, () => act(c, action)));
        Add("Paste", CardBar.Actions.Use);
        if (c.Kind != ClipKind.Image) Add("Paste as Plain Text", CardBar.Actions.UsePlain); else if (c.HasWords()) Add("Paste Its Text", CardBar.Actions.UsePlain);
        Add("Copy", CardBar.Actions.Copy);
        if (c.Editable()) Add("Edit…", CardBar.Actions.Edit);
        if (c.Kind == ClipKind.Text && !c.Secret) Add(marked ? "Deselect" : "Select to Paste Together", CardBar.Actions.Mark);
        if (!c.Secret)
        {
            menu.Items.Add(new Separator());
            Add("Preview", CardBar.Actions.Preview);
            Add(c.Pinned ? "Unpin" : "Pin", CardBar.Actions.Pin);
            Add(c.Name == null ? "Save as Snippet…" : "Edit Snippet…", CardBar.Actions.Snippet);
        }
        menu.Items.Add(new Separator());
        Add("Delete", CardBar.Actions.Delete);
        return menu;
    }

    public static FrameworkElement Card(Clip clip, int? number, bool selected, History history, int? mark, bool picking, Action<Clip?, CardBar.Actions> act)
    {
        var p = Ui.P;
        var from = Source.Of(clip.App);
        var tint = new SolidColorBrush(from.Tint);

        var title = Ui.Row(5, Ui.Text(clip.Name ?? clip.KindName(), 13, bold: true, color: Brushes.White, wrap: false));
        if (clip.Pinned) title.Children.Add(new Border { Child = Ui.Glyph("\uE718", 10, Brushes.White), Margin = new Thickness(6, 3, 0, 0) });
        var names = Ui.Column(1, title);
        if (clip.Date != null) names.Children.Add(Ui.Text(clip.Ago(), 11, color: Brushes.White, wrap: false));
        names.VerticalAlignment = VerticalAlignment.Center;
        var left = new StackPanel { Orientation = Orientation.Horizontal };
        if (mark != null)
        {
            var badge = Ui.Rounded(Ui.Text($"{mark}", 13, bold: true, color: tint, wrap: false), Brushes.White, 12);
            badge.Width = 24; badge.Height = 24; badge.Margin = new Thickness(0, 0, 8, 0);
            ((FrameworkElement)badge.Child).HorizontalAlignment = HorizontalAlignment.Center;
            ((FrameworkElement)badge.Child).VerticalAlignment = VerticalAlignment.Center;
            left.Children.Add(badge);
        }
        left.Children.Add(names);
        UIElement emblem = from.Icon != null ? new Image { Source = from.Icon, Width = 28, Height = 28 } : Ui.Glyph(ListFrame.Symbol(clip), 15, Brushes.White);
        var head = new Border { Child = Ui.Split(left, emblem), Background = tint, Height = 46, Padding = new Thickness(12, 0, 12, 0) };
        DockPanel.SetDock(head, Dock.Top);

        var foot = new DockPanel { Height = 26, Margin = new Thickness(12, 0, 12, 0) };
        if (number != null)
        {
            var key = Ui.Text($"Ctrl+{number}", 11, color: p.Secondary, wrap: false);
            key.VerticalAlignment = VerticalAlignment.Center;
            DockPanel.SetDock(key, Dock.Right);
            foot.Children.Add(key);
        }
        if (clip.HasWords())
        {
            var words = Ui.Glyph("\uE8E9", 12, p.Secondary);
            words.ToolTip = "Has text you can search for. Shift+Enter pastes the text.";
            words.Margin = new Thickness(0, 0, 8, 0);
            DockPanel.SetDock(words, Dock.Right);
            foot.Children.Add(words);
        }
        var detail = Ui.Text(clip.Detail(), 11, color: p.Secondary, wrap: false);
        detail.VerticalAlignment = VerticalAlignment.Center;
        foot.Children.Add(detail);
        DockPanel.SetDock(foot, Dock.Bottom);

        var body = new DockPanel();
        body.Children.Add(head); body.Children.Add(foot); body.Children.Add(Body(clip, history));
        // The outline is drawn over the card, so a thicker one for the selected card doesn't move what is inside.
        var outline = new Border
        {
            CornerRadius = new CornerRadius(8), BorderBrush = selected || mark != null ? p.Accent : p.Stroke,
            BorderThickness = new Thickness(selected ? 3 : mark != null ? 2 : 1),
        };
        var layers = new Grid { Width = CardWidth, Height = CardHeight };
        layers.Children.Add(new Border { Child = body, Background = p.Card, CornerRadius = new CornerRadius(8), ClipToBounds = true });
        layers.Children.Add(outline);
        layers.Clip = new RectangleGeometry(new Rect(0, 0, CardWidth, CardHeight), 8, 8);
        layers.Cursor = Cursors.Hand;
        layers.ToolTip = from.Name.Length == 0 ? null : $"Copied from {from.Name}";
        layers.ContextMenu = MenuFor(clip, mark != null, act);
        AutomationProperties.SetName(layers, $"{clip.Name ?? clip.KindName()}, {clip.Title}{(clip.Date == null ? "" : ", " + clip.Ago())}{(from.Name.Length == 0 ? "" : ", from " + from.Name)}{(clip.Pinned ? ", pinned" : "")}{(mark != null ? $", selected, number {mark}" : "")}{(selected ? ", current" : "")}");
        // Once cards are being picked, a click picks another instead of pasting.
        layers.MouseLeftButtonUp += (_, _) => act(clip, !picking && !Ui.IsDown(ModifierKeys.Control) ? CardBar.Actions.Use : CardBar.Actions.Mark);
        return layers;
    }

    private static string Host(Uri link) => link.Host.StartsWith("www.") ? link.Host[4..] : link.Host;

    private static UIElement Body(Clip clip, History history)
    {
        var p = Ui.P;
        if (clip.Secret)
        {
            var hidden = Ui.Column(8, Ui.Glyph("\uE8D7", 30, p.Secondary), Ui.Text("Disappears after one paste", 12.5, color: p.Secondary));
            foreach (FrameworkElement f in hidden.Children) f.HorizontalAlignment = HorizontalAlignment.Center;
            hidden.VerticalAlignment = VerticalAlignment.Center;
            return hidden;
        }
        if (clip.Kind == ClipKind.Image)
            return new Image { Source = Ui.Picture(history.Thumb(clip.Id)), Stretch = Stretch.Uniform, Margin = new Thickness(8) };
        if (clip.Kind == ClipKind.Files)
        {
            var name = Ui.Text(clip.FirstLine(40), 12.5);
            name.TextAlignment = TextAlignment.Center; name.MaxHeight = 36;
            var files = Ui.Column(8, Ui.Glyph(clip.KindName() == "Folder" ? "\uE8B7" : "\uE8A5", 44, p.Secondary), name);
            ((FrameworkElement)files.Children[0]).HorizontalAlignment = HorizontalAlignment.Center;
            files.VerticalAlignment = VerticalAlignment.Center; files.Margin = new Thickness(12, 0, 12, 0);
            return files;
        }
        if (clip.Color is { } c)
        {
            var code = Ui.Rounded(new TextBlock { Text = clip.Text.Trim(), FontFamily = Ui.Mono, FontSize = 17, FontWeight = FontWeights.SemiBold, Foreground = p.Text }, p.Card, 6, new Thickness(10, 5, 10, 5));
            code.HorizontalAlignment = HorizontalAlignment.Center; code.VerticalAlignment = VerticalAlignment.Center;
            return new Border { Child = code, Background = new SolidColorBrush(Color.FromArgb((byte)(c[3] * 255), (byte)(c[0] * 255), (byte)(c[1] * 255), (byte)(c[2] * 255))) };
        }
        if (clip.Link is { } link && !string.IsNullOrEmpty(clip.Page))
        {
            var picture = Ui.Picture(history.Thumb(clip.Id));
            var title = Ui.Text(clip.Page, 13, bold: true);
            title.MaxHeight = picture == null ? 72 : 36;
            var words = Ui.Column(4, title, Ui.Text(Host(link), 12, color: p.Secondary, wrap: false));
            words.Margin = new Thickness(12, 9, 12, 0);
            var page = new DockPanel { LastChildFill = true };
            if (picture != null)
            {
                var shot = new Border { Height = 78, ClipToBounds = true, Child = new Image { Source = picture, Stretch = Stretch.UniformToFill } };
                DockPanel.SetDock(shot, Dock.Top);
                page.Children.Add(shot);
            }
            page.Children.Add(words);
            return page;
        }
        if (clip.Link is { } bare)
        {
            var address = Ui.Text(clip.Text, 12, color: p.Secondary);
            address.MaxHeight = 50;
            var plain = Ui.Column(5, Ui.Glyph("\uE71B", 18, p.Accent), Ui.Text(Host(bare), 14, bold: true, wrap: false), address);
            ((FrameworkElement)plain.Children[0]).HorizontalAlignment = HorizontalAlignment.Left;
            plain.Margin = new Thickness(12);
            return plain;
        }
        var text = Ui.Text(clip.Text.Trim('\n', '\r'), 12.5);
        text.LineHeight = 17; text.Margin = new Thickness(12, 10, 12, 0);
        return text;
    }

    /// The whole of one item, above the bar.
    public static UIElement Preview(Clip clip, ImageSource? picture)
    {
        var p = Ui.P;
        var about = string.Join(", ", new[] { Source.Of(clip.App).Name, clip.Ago(), clip.Detail() }.Where(s => s.Length > 0));
        var head = Ui.Split(Ui.Text(clip.Name ?? clip.KindName(), 15, bold: true, wrap: false), Ui.Text(about, 13, color: p.Secondary, wrap: false));
        head.Margin = new Thickness(0, 0, 0, 10);
        DockPanel.SetDock(head, Dock.Top);
        var all = new DockPanel { Margin = new Thickness(16) };
        all.Children.Add(head);
        if (clip.Secret) all.Children.Add(Ui.Text("Hidden. It disappears after one paste.", 13, color: p.Secondary));
        else if (clip.Link != null)
        {
            var words = Ui.Column(4);
            if (!string.IsNullOrEmpty(clip.Page)) words.Children.Add(Ui.Text(clip.Page, 18, bold: true));
            words.Children.Add(Ui.Text(clip.Text, 13, color: p.Secondary));
            DockPanel.SetDock(words, Dock.Bottom);
            all.Children.Add(words);
            all.Children.Add(picture != null ? new Image { Source = picture, Stretch = Stretch.Uniform } : new Border());
        }
        else if (picture != null) all.Children.Add(new Image { Source = picture, Stretch = Stretch.Uniform });
        else
        {
            var text = Ui.Text(clip.Text.Length > 20_000 ? clip.Text[..20_000] : clip.Text, 13);
            text.LineHeight = 19;
            var body = Ui.Column(8, text);
            if (clip.Length > 20_000) body.Children.Add(Ui.Text("Showing the first 20,000 characters.", 13, color: p.Secondary));
            all.Children.Add(new ScrollViewer { Content = body, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Focusable = false });
        }
        return new Border { Child = all, Background = p.Pane, BorderBrush = p.Stroke, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(8) };
    }
}
