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

/// The plain list for the paste shortcut. A quick press pastes as usual; holding the keys shows the history,
/// and F then turns it into a small search that stays open. Until then the program you are working in keeps the keyboard.
internal sealed class SimpleList : Window
{
    public const double RowHeight = 32, FieldHeight = 44, CaptionHeight = 26, ListWidth = 420;
    /// Long enough that ordinary pasting never flashes the list.
    private static readonly TimeSpan Delay = TimeSpan.FromSeconds(0.2);

    public ListModel Model { get; }
    public Action<long>? Choose { get; set; }
    /// Nothing else was picked, so paste what is on the clipboard, after this many seconds.
    public Action<double>? Usual { get; set; }
    /// Esc was pressed, which also stops pasting in order.
    public Action? Escaped { get; set; }
    public bool Holding { get; private set; }

    private readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromMilliseconds(15) };
    private readonly TextBox search = new() { FontSize = 14, BorderThickness = new Thickness(0), Background = Brushes.Transparent, VerticalContentAlignment = VerticalAlignment.Center };
    private readonly ListFrame frame;
    private Shortcut? shortcut;
    private HeldKeysHook? hook;
    private DateTime since;
    private bool moved;

    public SimpleList(History history)
    {
        Model = new ListModel(history, pinsFirst: false);
        Title = "Clipboard history";
        WindowStyle = WindowStyle.None; AllowsTransparency = true; Background = Brushes.Transparent; ResizeMode = ResizeMode.NoResize;
        ShowInTaskbar = false; Topmost = true; ShowActivated = false; Width = ListWidth;
        AutomationProperties.SetName(search, "Search your copies");
        frame = new ListFrame(search);
        Content = frame;
        search.TextChanged += (_, _) => Model.Query = search.Text;
        timer.Tick += (_, _) => Watch();
        Model.Changed += () => { if (IsVisible) Draw(); };
        SourceInitialized += (_, _) => Apps.MakePanel(new WindowInteropHelper(this).Handle, takesKeyboard: false);
        Deactivated += (_, _) => { if (IsVisible && Model.Searching) Cancel(); };      // clicked elsewhere
        PreviewKeyDown += (_, e) => e.Handled = KeyWhileSearching(e);
    }

    /// `queue` is the copies waiting to be pasted in order; the list then shows only those.
    public void Pressed(Shortcut keys, long? current, IReadOnlyList<long>? queue = null)
    {
        if (Holding) { Step(1); return; }
        shortcut = keys; Holding = true; moved = false; since = DateTime.UtcNow;
        Model.OpenAt(current, queue);
        // While the keys are held, the shortcut's own key, F, Esc and the arrows are for the list and not for the program in front.
        hook = new HeldKeysHook(keys, wholeList: true, Heard);
        timer.Start();
    }

    private void Heard(Held meaning)
    {
        if (!Holding) return;
        switch (meaning)
        {
            case Held.Next: case Held.Down: Step(1); break;
            case Held.Previous: case Held.Up: Step(-1); break;
            case Held.PageDown: Step(10); break;
            case Held.PageUp: Step(-10); break;
            case Held.First: Step(-Model.Clips.Count); break;
            case Held.Last: Step(Model.Clips.Count); break;
            case Held.Search: Search(); break;
            case Held.Choose: Finish(); break;
            case Held.Delete: if (Model.Clip is { } c) Model.Delete(c.Id); break;
            case Held.Escape: Escape(); break;
            case Held.Released: Released(); break;
        }
    }

    private void Watch()
    {
        if (shortcut == null || !Holding) return;
        // Asked of the keyboard itself as well, in case a key was let go before the listening began.
        if ((Keyboard.Down & shortcut.Modifiers & ~Modifiers.Shift) == 0) Released();
        else if (!IsVisible && DateTime.UtcNow - since > Delay) Reveal();
    }

    /// Letting go to type mustn't paste.
    private void Released() { if (Model.Searching) Stop(); else Finish(); }

    private void Reveal()
    {
        if (IsVisible) return;
        Draw();
        Show();
    }

    private void Draw()
    {
        var area = SystemParameters.WorkArea;
        double rows = Math.Min(Math.Max(Model.Clips.Count, 1), 10) * RowHeight + 16;
        Height = rows + (Model.Only == null ? 0 : CaptionHeight) + (Model.Searching ? FieldHeight : 0);
        Left = area.Left + (area.Width - Width) / 2; Top = area.Top + (area.Height - Height) / 2;
        frame.Show(Model, i => { Model.Select(i); moved = true; Finish(); });
    }

    public void Search()
    {
        if (!(Holding || IsVisible) || Model.Searching || Model.Only != null) return;
        moved = true;
        Model.SetSearching(true);
        if (hook != null) hook.Typing = true;
        search.Text = "";
        Reveal(); Draw();
        // Typing needs the keyboard, so now the list takes it from the program in front.
        Apps.MakePanel(new WindowInteropHelper(this).Handle, takesKeyboard: true);
        Activate();
        search.Focus();
    }

    public void Step(int n)
    {
        Reveal(); Model.Move(n); moved = true;
        if (Model.Clip is { } c) Ui.Announce(this, $"{Model.Selected + 1}: {c.Title}");
    }

    private void Stop()
    {
        timer.Stop();
        hook?.Dispose(); hook = null;
        Holding = false;
    }

    public void Cancel()
    {
        Stop();
        if (Model.Searching) Model.SetSearching(false);
        if (!IsVisible) return;
        Hide();
        Apps.MakePanel(new WindowInteropHelper(this).Handle, takesKeyboard: false);
    }

    private void Escape() { Cancel(); Escaped?.Invoke(); }

    private void Finish()
    {
        if (!Holding && !Model.Searching) return;
        if (Model.Searching && Model.Clip == null) { System.Media.SystemSounds.Beep.Play(); return; }
        bool shown = IsVisible;
        long? id = moved ? Model.Clip?.Id : null;
        Cancel();
        // The program needs a moment to get its cursor back.
        if (id is long chosen) Choose?.Invoke(chosen); else Usual?.Invoke(shown ? 0.1 : 0);
    }

    /// True when the key was for the list rather than the search field.
    private bool KeyWhileSearching(KeyEventArgs e)
    {
        if (!Model.Searching || e.Key == Key.ImeProcessed) return false;
        switch (e.Key)
        {
            case Key.Down: Step(1); break;
            case Key.Up: Step(-1); break;
            case Key.PageDown: Step(10); break;
            case Key.PageUp: Step(-10); break;
            case Key.Enter: Finish(); break;
            case Key.Escape: Escape(); break;
            default: return false;
        }
        return true;
    }
}

/// The list's contents. The search box stays where it is while the rows under it are replaced, so typing never loses the keyboard.
internal sealed class ListFrame : Border
{
    private readonly Border field;
    private readonly TextBlock caption = Ui.Text("Pasting in order. Press Esc to stop.", 11.5, color: Ui.P.Secondary, wrap: false);
    private readonly ContentControl body = new() { Focusable = false };

    public ListFrame(TextBox search)
    {
        var p = Ui.P;
        field = Ui.Rounded(Ui.Split(search, Ui.Glyph("\uE721", 14, p.Secondary)), p.Faint, 8, new Thickness(10, 0, 12, 0));
        field.Height = 32; field.Margin = new Thickness(8, 8, 8, 4);
        caption.Margin = new Thickness(18, 8, 18, 0); caption.Height = SimpleList.CaptionHeight - 8;
        DockPanel.SetDock(field, Dock.Top); DockPanel.SetDock(caption, Dock.Top);
        var all = new DockPanel();
        all.Children.Add(field); all.Children.Add(caption); all.Children.Add(body);
        Child = all; Background = p.Pane; BorderBrush = p.Stroke; BorderThickness = new Thickness(1); CornerRadius = new CornerRadius(8);
    }

    public void Show(ListModel model, Action<int> pick)
    {
        field.Visibility = model.Searching ? Visibility.Visible : Visibility.Collapsed;
        caption.Visibility = model.Only != null ? Visibility.Visible : Visibility.Collapsed;
        if (model.Clips.Count == 0)
        {
            var none = Ui.Text(model.Searching ? "No matches" : "Copy something and it will show up here.", 13, color: Ui.P.Secondary);
            none.HorizontalAlignment = HorizontalAlignment.Center; none.VerticalAlignment = VerticalAlignment.Center;
            body.Content = none;
            return;
        }
        // Ten rows show at once, so the selected one is kept among those on screen.
        int first = Math.Max(0, Math.Min(model.Selected - 4, model.Clips.Count - 10));
        var rows = new StackPanel { Margin = new Thickness(8) };
        for (int i = first; i < Math.Min(model.Clips.Count, first + 10); i++) rows.Children.Add(Row(model.Clips[i], i, i == model.Selected, pick));
        body.Content = rows;
    }

    internal static string Symbol(Clip c) => c.Secret ? "\uE8D7" : c.Kind switch
    {
        ClipKind.Image => "\uEB9F",
        ClipKind.Files => "\uE8A5",
        _ => c.Color != null ? "\uE790" : c.Link != null ? "\uE71B" : "\uE8E4",
    };

    private static UIElement Row(Clip c, int index, bool on, Action<int> pick)
    {
        var p = Ui.P;
        var ink = on ? p.OnAccent : p.Text;
        var words = new StackPanel { Orientation = Orientation.Horizontal };
        var symbol = Ui.Glyph(Symbol(c), 13, on ? p.OnAccent : p.Secondary);
        symbol.Width = 22;
        words.Children.Add(symbol);
        if (c.Name != null)
        {
            var name = Ui.Text(c.Name, 13, bold: true, color: ink, wrap: false);
            name.Margin = new Thickness(0, 0, 8, 0);
            words.Children.Add(name);
        }
        var line = Ui.Text(c.FirstLine(90), 13, color: ink, wrap: false);
        line.Opacity = c.Name == null ? 1 : 0.75;
        words.Children.Add(line);
        UIElement content = c.Pinned ? Ui.Split(words, Ui.Glyph("\uE718", 11, ink)) : words;
        var row = new Border { Child = content, Height = SimpleList.RowHeight, Padding = new Thickness(8, 0, 10, 0), CornerRadius = new CornerRadius(4), Background = on ? p.Accent : Brushes.Transparent, ClipToBounds = true };
        ((FrameworkElement)content).VerticalAlignment = VerticalAlignment.Center;
        AutomationProperties.SetName(row, $"{index + 1}: {c.KindName()}, {c.Title}{(c.Pinned ? ", pinned" : "")}{(on ? ", selected" : "")}");
        row.MouseLeftButtonUp += (_, _) => pick(index);
        return row;
    }
}
