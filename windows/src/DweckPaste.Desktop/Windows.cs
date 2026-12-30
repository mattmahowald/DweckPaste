using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using DweckPaste.Core;

namespace DweckPaste.Desktop;

/// What the app's ordinary windows share.
internal abstract class Dialog : Window
{
    protected Dialog(string title, double width)
    {
        Title = title; Width = width; SizeToContent = SizeToContent.Height; ResizeMode = ResizeMode.NoResize;
        WindowStartupLocation = WindowStartupLocation.CenterScreen; Background = Ui.P.Window;
    }

    protected static TextBox Box(string name, bool lines = false) 
    {
        var box = new TextBox { FontSize = 14, Padding = new Thickness(8, 6, 8, 6), AcceptsReturn = lines, AcceptsTab = lines };
        if (lines) { box.TextWrapping = TextWrapping.Wrap; box.VerticalScrollBarVisibility = ScrollBarVisibility.Auto; box.VerticalContentAlignment = VerticalAlignment.Top; }
        AutomationProperties.SetName(box, name);
        return box;
    }

    /// Buttons along the bottom, the main one last as Windows has it.
    protected static UIElement Buttons(UIElement? left, params Button[] buttons)
    {
        var row = Ui.Row(8, buttons);
        row.HorizontalAlignment = HorizontalAlignment.Right;
        return Ui.Split(left ?? new Border(), row);
    }

    protected static ModifierKeys Held => Keyboard.Modifiers & (ModifierKeys.Control | ModifierKeys.Shift | ModifierKeys.Alt);
}

/// Changes an item's words before it is pasted.
internal sealed class Editor : Dialog
{
    private readonly History history;
    private readonly long id;
    private readonly Action<long, bool> saved;
    private readonly TextBox text = Box("Text to paste", lines: true);

    /// `saved` is told the item and whether to paste it as well.
    public Editor(History history, bool pastes, long id, Action<long, bool> saved) : base("Edit Before Pasting", 580)
    {
        this.history = history; this.id = id; this.saved = saved;
        var clip = history.ClipWithId(id);
        var from = Source.Of(clip?.App);
        text.Text = clip?.Text ?? "";
        text.Height = 260;
        var heading = clip == null ? "" : string.Join(", ", new[] { from.Name.Length == 0 ? clip.KindName() : $"{clip.KindName()} from {from.Name}", clip.Ago().ToLowerInvariant() }.Where(s => s.Length > 0));
        var note = clip?.Html != null || clip?.Rtf != null ? "Saves the words without the copied formatting. Markdown still becomes lists and bold." : "Saving changes this item in your history.";
        var paste = Ui.Button(pastes ? "Save and Paste" : "Save and Copy", () => Save(true), main: true);
        paste.ToolTip = "Ctrl+Enter";
        // Enter belongs to the text here, so the main button answers to Ctrl+Enter instead.
        paste.IsDefault = false;
        var all = Ui.Column(12,
            Ui.Text(heading, 14, bold: true),
            text,
            Ui.Text(note, 12.5, color: Ui.P.Secondary),
            Buttons(Ui.Text("Ctrl+S saves  ·  Esc cancels", 12, color: Ui.P.Secondary, wrap: false), Ui.Button("Cancel", Close), Ui.Button("Save", () => Save(false)), paste));
        all.Margin = new Thickness(20);
        Content = all;
        PreviewKeyDown += (_, e) => e.Handled = Handle(e.Key);
    }

    public void Open()
    {
        if (history.ClipWithId(id) is not { } clip || !clip.Editable()) { System.Media.SystemSounds.Beep.Play(); return; }
        Show();
        Activate();
        text.Focus();
        text.CaretIndex = text.Text.Length;
    }

    private bool Handle(Key key)
    {
        if (key == Key.Escape) { Close(); return true; }
        if (Held != ModifierKeys.Control) return false;
        if (key == Key.S) Save(false);
        else if (key == Key.Enter) Save(true);
        else if (key == Key.W) Close();
        else return false;
        return true;
    }

    private void Save(bool paste)
    {
        if (!history.SetText(id, text.Text)) { System.Media.SystemSounds.Beep.Play(); return; }
        Close();
        saved(id, paste);
    }
}

/// A small window that names a copy, rewords it, or makes a snippet from nothing.
internal sealed class SnippetWindow : Dialog
{
    private static SnippetWindow? open;
    private readonly History history;
    private readonly Clip? clip;
    private readonly TextBox name = Box("Name"), text = Box("Text", lines: true);
    private readonly Button save;
    /// Pictures and files can be named, but only text can be reworded.
    private bool HasText => clip == null || clip.Kind == ClipKind.Text;

    /// False when the item can't be made a snippet.
    public static bool Open(History history, long? id)
    {
        var clip = id is long i ? history.ClipWithId(i) : null;
        if (id != null && clip is null or { Secret: true }) { System.Media.SystemSounds.Beep.Play(); return false; }
        open?.Close();
        open = new SnippetWindow(history, clip);
        open.Closed += (_, _) => open = null;
        open.Show();
        open.Activate();
        open.name.Focus();
        return true;
    }

    public SnippetWindow(History history, Clip? clip) : base(clip == null ? "New Snippet" : clip.Name == null ? "Save as Snippet" : "Edit Snippet", 500)
    {
        this.history = history; this.clip = clip;
        name.Text = clip?.Name ?? ""; text.Text = clip?.Text ?? ""; text.Height = 190;
        save = Ui.Button("Save", Save, main: true);
        var all = Ui.Column(10, Ui.Text("Name, such as “Email signature”", 12.5, color: Ui.P.Secondary), name);
        if (HasText)
        {
            all.Children.Add(Spaced(text, 6));
            all.Children.Add(Spaced(Ui.Text("Type or paste the text. Lines that start with “- ” or “1. ” and words in **stars** paste as real lists and bold in Word, Outlook and your other apps with a rule.", 12.5, color: Ui.P.Secondary), 8));
        }
        all.Children.Add(Spaced(Buttons(Ui.Text("Snippets stay pinned until you delete them.", 12.5, color: Ui.P.Secondary), Ui.Button("Cancel", Close), save), 14));
        all.Margin = new Thickness(20);
        Content = all;
        name.TextChanged += (_, _) => Check();
        text.TextChanged += (_, _) => Check();
        Check();
        PreviewKeyDown += (_, e) =>
        {
            if (e.Key == Key.Escape || (e.Key == Key.W && Held == ModifierKeys.Control)) { Close(); e.Handled = true; }
            else if (e.Key == Key.Enter && Held == ModifierKeys.Control) { Save(); e.Handled = true; }
        };
    }

    private static T Spaced<T>(T element, double above) where T : FrameworkElement { element.Margin = new Thickness(0, above, 0, 0); return element; }

    private bool CanSave => clip == null ? !string.IsNullOrWhiteSpace(name.Text) && !string.IsNullOrWhiteSpace(text.Text) : !HasText || text.Text.Length > 0;
    private void Check() => save.IsEnabled = CanSave;

    private void Save()
    {
        if (!CanSave) { System.Media.SystemSounds.Beep.Play(); return; }
        if (clip != null)
        {
            if (HasText && text.Text != clip.Text) history.SetText(clip.Id, text.Text);
            history.Rename(clip.Id, name.Text);
        }
        else if (history.AddSnippet(name.Text, text.Text) == null) { System.Media.SystemSounds.Beep.Play(); return; }
        Close();
    }
}

/// Shown the first time the app runs, since it otherwise has no window to say that it started.
internal sealed class WelcomeWindow : Dialog
{
    public WelcomeWindow(Shortcut? cards, Func<bool> startsAtSignIn, Action<bool> startAtSignIn) : base("Welcome to DweckPaste", 520)
    {
        var p = Ui.P;
        var all = Ui.Column(18,
            Ui.Column(4, Ui.Text("DweckPaste is running", 22, bold: true),
                Ui.Text("Look for its icon in the notification area, at the right-hand end of the taskbar. If it isn't showing, click the small arrow there.", 14, color: p.Secondary)),
            Item("\uE77F", "Copy and paste as usual", "Bullets and formatting from Claude or the web turn into real lists in Word and other apps."),
            Item("\uE81C", "Paste something you copied earlier", $"Click the icon to see your recent copies{(cards == null ? "" : $", or press {cards.Label}")}."),
            Item("\uE72E", "Your copies stay on this PC", "They’re saved here, encrypted, so you can find them later. You can turn that off in Settings."),
            Ui.Split(Ui.Text("Open DweckPaste when I sign in", 14), new Switch("Open DweckPaste when I sign in", startsAtSignIn(), startAtSignIn)),
            Buttons(null, Ui.Button("Done", Close, main: true)));
        all.Margin = new Thickness(24);
        Content = all;
    }

    private static UIElement Item(string symbol, string title, string detail)
    {
        var icon = Ui.Glyph(symbol, 22, Ui.P.Accent);
        icon.Width = 36; icon.VerticalAlignment = VerticalAlignment.Top; icon.Margin = new Thickness(0, 2, 0, 0);
        var row = new DockPanel();
        DockPanel.SetDock(icon, Dock.Left);
        row.Children.Add(icon);
        row.Children.Add(Ui.Column(2, Ui.Text(title, 14, bold: true), Ui.Text(detail, 14, color: Ui.P.Secondary)));
        return row;
    }
}
