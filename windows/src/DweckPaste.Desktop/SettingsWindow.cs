using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using DweckPaste.Core;
using DweckPaste.Platform;

namespace DweckPaste.Desktop;

/// What the settings need from the running app. Kept this small so the window can be shown without one.
internal sealed record SettingsContext(SettingsStore Store, History History, Action<bool> Recording, Func<IReadOnlyList<Shortcut>> Refused,
    Action RulesChanged, Func<bool> StartsAtSignIn, Action<bool> StartAtSignIn);

/// Settings, laid out as Windows' own: the groups down the left, and each setting a row with its control at the right.
internal sealed class SettingsWindow : Window
{
    public static readonly (string Name, string Symbol)[] Panes =
        [("General", "\uE713"), ("Formatting", "\uE8D2"), ("Shortcuts", "\uE765"), ("History", "\uE81C"), ("Privacy", "\uE72E")];

    private readonly SettingsContext context;
    private readonly ListBox groups = new() { BorderThickness = new Thickness(0), Background = Brushes.Transparent, Margin = new Thickness(8, 16, 8, 8) };
    private readonly ScrollViewer page = new() { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Focusable = false };

    public SettingsWindow(SettingsContext context, int? pane = null)
    {
        this.context = context;
        Title = "DweckPaste Settings"; Width = 900; Height = 680; MinWidth = 720; MinHeight = 480;
        WindowStartupLocation = WindowStartupLocation.CenterScreen; Background = Ui.P.Window;
        AutomationProperties.SetName(groups, "Settings groups");
        foreach (var (name, symbol) in Panes)
        {
            var label = Ui.Row(12, Ui.Glyph(symbol, 16), Ui.Text(name, 14, wrap: false));
            var item = new ListBoxItem { Content = label, Padding = new Thickness(12, 9, 12, 9) };
            AutomationProperties.SetName(item, name);
            groups.Items.Add(item);
        }
        var all = new Grid();
        all.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(220) });
        all.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        Grid.SetColumn(page, 1);
        all.Children.Add(groups); all.Children.Add(page);
        Content = all;
        groups.SelectedIndex = Math.Clamp(pane ?? context.Store.Now.Pane, 0, Panes.Length - 1);
        groups.SelectionChanged += (_, _) => { context.Store.Change(s => s.Pane = groups.SelectedIndex); Refresh(); };
        Refresh();
    }

    /// Lays the open pane out again, after a change that adds or removes rows.
    public void Refresh()
    {
        double at = page.VerticalOffset;
        int pane = Math.Max(0, groups.SelectedIndex);
        var rows = new SettingsPanes(context, this).Build(pane);
        rows.Children.Insert(0, Ui.Text(Panes[pane].Name, 28, bold: true));
        rows.Margin = new Thickness(28, 20, 36, 28);
        rows.MaxWidth = 1000;
        page.Content = rows;
        page.ScrollToVerticalOffset(at);
    }
}

/// The rows of each settings pane. A new setting goes in the pane it belongs to, as one more row in a section.
internal sealed class SettingsPanes(SettingsContext context, SettingsWindow window)
{
    private Settings Now => context.Store.Now;
    private void Change(Action<Settings> change) => context.Store.Change(change);

    public StackPanel Build(int pane) => pane switch
    {
        0 => General(),
        1 => Formatting(),
        2 => Shortcuts(),
        3 => HistoryPane(),
        _ => Privacy(),
    };

    // The pieces every pane is made of

    private static StackPanel Pane(params UIElement[] sections) => Ui.Column(0, sections);

    /// Rows under a heading, with an optional line of explanation after them.
    private static UIElement Section(string? heading, string? footer, params UIElement[] rows)
    {
        var all = new StackPanel { Margin = new Thickness(0, 20, 0, 0) };
        if (heading != null)
        {
            var h = Ui.Text(heading, 14, bold: true);
            h.Margin = new Thickness(0, 0, 0, 8);
            all.Children.Add(h);
        }
        foreach (var row in rows)
        {
            if (row is FrameworkElement f) f.Margin = new Thickness(0, 0, 0, 3);
            all.Children.Add(row);
        }
        if (footer != null)
        {
            var note = Ui.Text(footer, 12, color: Ui.P.Secondary);
            note.Margin = new Thickness(2, 5, 0, 0);
            all.Children.Add(note);
        }
        return all;
    }

    private static Border Card(UIElement content) => new()
    {
        Child = content, Background = Ui.P.Card, BorderBrush = Ui.P.Stroke, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(4),
        Padding = new Thickness(16, 12, 16, 12), MinHeight = 56,
    };

    private static Border Row(string title, string? detail, UIElement? control, UIElement? icon = null)
    {
        var words = Ui.Column(2, Ui.Text(title, 14));
        if (detail != null) words.Children.Add(Ui.Text(detail, 12, color: Ui.P.Secondary));
        words.VerticalAlignment = VerticalAlignment.Center; words.Margin = new Thickness(0, 0, 16, 0);
        UIElement left = words;
        if (icon != null)
        {
            var with = new DockPanel();
            DockPanel.SetDock(icon, Dock.Left);
            if (icon is FrameworkElement f) { f.Margin = new Thickness(0, 0, 14, 0); f.VerticalAlignment = VerticalAlignment.Center; }
            with.Children.Add(icon); with.Children.Add(words);
            left = with;
        }
        if (control is FrameworkElement c) c.VerticalAlignment = VerticalAlignment.Center;
        return Card(control == null ? left : Ui.Split(left, control));
    }

    private Border Toggle(string title, string? detail, bool on, Action<Settings, bool> set) =>
        Row(title, detail, new Switch(title, on, value => Change(s => set(s, value))));

    private static ComboBox Choice<T>(string name, IEnumerable<(string Title, T Value)> options, T current, Action<T> chosen)
    {
        var box = new ComboBox { MinWidth = 200 };
        AutomationProperties.SetName(box, name);
        foreach (var (title, value) in options)
        {
            box.Items.Add(new ComboBoxItem { Content = title, Tag = value });
            if (EqualityComparer<T>.Default.Equals(value, current)) box.SelectedIndex = box.Items.Count - 1;
        }
        box.SelectionChanged += (_, _) => { if (box.SelectedItem is ComboBoxItem { Tag: T value }) chosen(value); };
        return box;
    }

    private static bool Sure(string heading, string detail, string action)
    {
        var page = new System.Windows.Forms.TaskDialogPage { Caption = "DweckPaste", Heading = heading, Text = detail, Icon = System.Windows.Forms.TaskDialogIcon.Warning };
        var yes = new System.Windows.Forms.TaskDialogButton(action);
        page.Buttons.Add(yes); page.Buttons.Add(System.Windows.Forms.TaskDialogButton.Cancel);
        page.DefaultButton = System.Windows.Forms.TaskDialogButton.Cancel;
        return System.Windows.Forms.TaskDialog.ShowDialog(page) == yes;
    }

    private static UIElement AppIcon(string id)
    {
        var from = Source.Of(id);
        return from.Icon != null ? new Image { Source = from.Icon, Width = 24, Height = 24 } : Ui.Glyph("\uECAA", 20, Ui.P.Secondary);
    }

    // General

    private static readonly (string, TrayClicks)[] ClickTitles =
    [
        ("Nothing special", TrayClicks.None), ("Right-click: options", TrayClicks.RightOptions), ("Shift-click: options", TrayClicks.ShiftOptions),
        ("Right-click: options, Shift-click: swap", TrayClicks.RightOptionsShiftSwaps), ("Shift-click: options, right-click: swap", TrayClicks.ShiftOptionsRightSwaps),
    ];

    private StackPanel General() => Pane(
        Section(null, null,
            Row("Open when I sign in to Windows", null, new Switch("Open when I sign in to Windows", context.StartsAtSignIn(), context.StartAtSignIn)),
            Row("Pasting for you", "DweckPaste presses Ctrl+V for you after you choose an item. Windows doesn't allow that in a program running as administrator, so there you press Ctrl+V yourself.", null)),
        Section("Notification area", "Options are Paste, Copy, Pin and Delete for each item. Swap copies an item instead of pasting it, or pastes instead of copying.",
            Row("Recent copies in the menu", null, Choice("Recent copies in the menu", new[] { 5, 10, 15, 20, 30 }.Select(n => ($"{n}", n)), Now.Display, n => Change(s => s.Display = n))),
            Toggle("Paste the item I choose from the menu", null, Now.MenuPastes, (s, on) => s.MenuPastes = on),
            Row("Other clicks", null, Choice("Other clicks", ClickTitles, Now.Clicks, c => Change(s => s.Clicks = c)))),
        Section(null, null,
            Row("Reset settings", "Your history and formatting rules are kept.", Ui.Button("Reset…", () =>
            {
                if (!Sure("Reset settings?", "Your history and formatting rules are kept.", "Reset")) return;
                context.Store.Reset();
                window.Refresh();
            }, name: "Reset settings"))));

    // Formatting

    private static readonly (string, Quotes)[] QuoteTitles = [("Leave as they are", Quotes.Keep), ("Make straight  \" '", Quotes.Straight), ("Make curly  “ ” ‘ ’", Quotes.Curly)];

    /// The rows that choose how text is tidied, for the usual way or for one app's own.
    internal static UIElement[] CleanupRows(Cleanups now, Action<Cleanups> set) =>
    [
        Row("Remove tracking from links", "Such as utm_source and fbclid. The rest of the link stays.", new Switch("Remove tracking from links", now.Trackers, on => set(now = now with { Trackers = on }))),
        Row("Remove invisible characters", "Zero-width characters and non-breaking spaces left by chats and web pages.", new Switch("Remove invisible characters", now.Invisibles, on => set(now = now with { Invisibles = on }))),
        Row("Trim blank space", "At the start and end, and where blank lines pile up.", new Switch("Trim blank space", now.Spacing, on => set(now = now with { Spacing = on }))),
        Row("Quotes", null, Choice("Quotes", QuoteTitles, now.Quotes, q => set(now = now with { Quotes = q }))),
    ];

    private StackPanel Formatting()
    {
        var rules = new StackPanel();
        var search = new TextBox { Width = 220, FontSize = 14, Padding = new Thickness(8, 5, 8, 5) };
        AutomationProperties.SetName(search, "Search apps");
        void List()
        {
            rules.Children.Clear();
            var shown = Now.Rules.Keys.Select(id => (Id: id, Source.Of(id).Name)).Where(a => a.Name.Contains(search.Text.Trim(), StringComparison.CurrentCultureIgnoreCase))
                .OrderBy(a => a.Name, StringComparer.CurrentCultureIgnoreCase);
            foreach (var (id, name) in shown) { var row = Rule(id, name); row.Margin = new Thickness(0, 0, 0, 3); rules.Children.Add(row); }
            if (rules.Children.Count == 0) rules.Children.Add(Row(Now.Rules.Count == 0 ? "No apps yet" : "No apps match", null, null));
        }
        search.TextChanged += (_, _) => List();
        List();
        var heading = Ui.Split(Ui.Text("When pasting into", 14, bold: true), Ui.Row(8, Ui.Glyph("\uE721", 14, Ui.P.Secondary), search));
        ((FrameworkElement)heading.Children[0]).VerticalAlignment = VerticalAlignment.Bottom;
        heading.Margin = new Thickness(0, 20, 0, 8);
        var buttons = Ui.Row(8,
            Ui.Button("Add app…", () => AddApp(id => { if (!Now.Rules.ContainsKey(id)) Change(s => s.Rules[id] = Format.Rich); context.RulesChanged(); }), name: "Add a rule for an app"),
            Ui.Button("Reset to defaults…", () =>
            {
                if (!Sure("Reset formatting rules?", "The rules and tidying choices you changed will be replaced by the ones DweckPaste started with.", "Reset")) return;
                Change(s => s.ResetRules());
                context.RulesChanged();
                window.Refresh();
            }, name: "Reset formatting rules to defaults"));
        buttons.Margin = new Thickness(0, 10, 0, 0);
        var note = Ui.Text("Apps not listed here get your copy unchanged.", 12, color: Ui.P.Secondary);
        note.Margin = new Thickness(2, 5, 0, 0);
        return Pane(
            Section("Tidy text as you paste", "Your history keeps what you copied. Code, passwords, files, pictures and copies from Office apps are never changed.",
                CleanupRows(Now.Usual, c => { Change(s => s.Usual = c); context.RulesChanged(); })),
            heading, rules, note, buttons);
    }

    private Border Rule(string id, string name)
    {
        var format = Choice($"Format for {name}", Formats.All.Select(f => (f.Title(), f)), Now.RuleFor(id), f => { Change(s => s.Rules[id] = f); context.RulesChanged(); });
        var tidy = Ui.IconButton("\uE9E9", $"How text is tidied for {name}", () => { new TidyWindow(context, id, name) { Owner = window }.ShowDialog(); window.Refresh(); });
        var remove = Ui.IconButton("\uE74D", $"Remove the rule for {name}", () => { Change(s => s.RemoveRule(id)); context.RulesChanged(); window.Refresh(); });
        return Row(name, Now.Own.ContainsKey(id) ? "Tidied its own way" : null, Ui.Row(6, format, tidy, remove), AppIcon(id));
    }

    /// Asks for an app: one that is running, or any program on this PC.
    private void AddApp(Action<string> chosen)
    {
        var picker = new AppPicker { Owner = window };
        if (picker.ShowDialog() != true || picker.Chosen is not var (id, path)) return;
        Change(s => s.Programs[id] = path);
        Source.Forget();
        chosen(id);
        window.Refresh();
    }

    // Shortcuts

    private static readonly (string, Release)[] ReleaseTitles =
        [("Choose the item, if I moved to it", Release.Moved), ("Choose the selected item", Release.Always), ("Keep the cards open", Release.Never)];

    private Border ShortcutRow(string title, string detail, bool cards)
    {
        var keys = cards ? Now.Cards : Now.Simple;
        var refused = keys != null && context.Refused().Contains(keys) ? $" {keys.Label} is in use by Windows or another app, so it won't work until you choose different keys." : "";
        var field = new ShortcutField(title, keys, context.Recording, chosen =>
        {
            Change(s => s.SetShortcut(cards, chosen));
            // After the app has had its turn to register the keys, so a refusal shows.
            window.Dispatcher.BeginInvoke(new Action(window.Refresh));
        });
        return Row(title, detail + refused, field);
    }

    private StackPanel Shortcuts() => Pane(
        Section(null, "Click a shortcut, then press the new keys. Backspace clears it and Esc leaves it as it was.",
            ShortcutRow("Simple list", Now.Simple?.IsPlainPaste == true
                ? "A quick Ctrl+V pastes as usual. Hold Ctrl to see your history, and let go to paste. Tap F to search."
                : "A quick press pastes the latest copy. Hold the keys to see your history, and tap F to search.", cards: false),
            ShortcutRow("Cards", "Shows everything you copied as a row of cards.", cards: true)),
        Section("Choosing an item", null,
            Row("When I let go of the Cards keys", null, Choice("When I let go of the Cards keys", ReleaseTitles, Now.Release, r => Change(s => s.Release = r))),
            Toggle("Paste the item I choose", "When this is off, the item is copied and you press Ctrl+V yourself.", Now.PanelPastes, (s, on) => s.PanelPastes = on),
            Toggle("Wrap around at the ends of the list", null, Now.Wraps, (s, on) => s.Wraps = on),
            Row("After a new copy, start at", null, Choice("After a new copy, start at", new[] { ("The newest item", true), ("The item I last used", false) }, Now.NewestFirst, v => Change(s => s.NewestFirst = v)))));

    // History

    private void Keep(int n)
    {
        int going = n == 0 ? 0 : context.History.Unpinned - n;
        if (going > 0 && !Sure($"Delete {going:N0} items?", $"Only the newest {n:N0} and your pinned items will be kept. This can’t be undone.", $"Delete {going:N0} Items")) { window.Refresh(); return; }
        Change(s => s.Keep = n);
    }

    private StackPanel HistoryPane() => Pane(
        Section("What to keep", null,
            Row("Keep", null, Choice("Keep", new[] { ("Everything", 0) }.Concat(new[] { 100, 1_000, 10_000 }.Select(n => ($"The newest {n:N0}", n))), Now.Keep, Keep)),
            Toggle("Pictures and files", null, Now.Media, (s, on) => s.Media = on),
            Toggle("Find pictures by the words in them", "Reads the text in copied pictures so search can find it. This happens on your PC and nothing is sent anywhere."
                + (WindowsOcr.Available ? "" : " Windows has no language for reading text installed on this PC, so nothing is read for now."), Now.PictureText, (s, on) => s.PictureText = on),
            Toggle("Ignore very large copies", "Text over 50,000 characters, or pictures over 20 MB.", Now.IgnoreLarge, (s, on) => s.IgnoreLarge = on),
            Toggle("Keep copies that are only spaces or blank lines", null, Now.AllowBlank, (s, on) => s.AllowBlank = on)),
        Section(null, null,
            Toggle("Move an item to the top after I use it", null, Now.MoveUsedToTop, (s, on) => s.MoveUsedToTop = on),
            Toggle("Ask before clearing the history", null, Now.AskBeforeClearing, (s, on) => s.AskBeforeClearing = on)));

    // Privacy

    private static readonly (string, Passwords)[] PasswordTitles = [("For one paste", Passwords.Once), ("Never", Passwords.Never), ("Like other copies", Passwords.Always)];

    private StackPanel Privacy()
    {
        var ignored = Now.Ignored.Select(id => (UIElement)Row(Source.Of(id).Name, null,
            Ui.IconButton("\uE74D", $"Stop ignoring {Source.Of(id).Name}", () => { Change(s => s.Ignored.Remove(id)); window.Refresh(); }), AppIcon(id))).ToList();
        if (ignored.Count == 0) ignored.Add(Row("No apps are ignored", null, null));
        var add = Ui.Button("Add app…", () => AddApp(id => { if (!Now.Ignored.Contains(id)) Change(s => s.Ignored.Add(id)); }), name: "Add an app to ignore");
        add.HorizontalAlignment = HorizontalAlignment.Left; add.Margin = new Thickness(0, 10, 0, 0);
        return Pane(
            Section(null, null,
                Row("Keep passwords", "Copies that a password manager marks as private.", Choice("Keep passwords", PasswordTitles, Now.Passwords, v => Change(s => s.Passwords = v))),
                Toggle("Save history to disk", "Stored on this PC, encrypted. Turning this off deletes the saved file.", Now.Save, (s, on) => s.Save = on),
                Toggle("Show link previews", "Visits a copied link’s website to get its title and picture. Private links are skipped.", Now.LinkPreviews, (s, on) => s.LinkPreviews = on)),
            Section("Ignored apps", "Copies made in these apps are never kept in your history.", [.. ignored]),
            add);
    }
}

/// Shows a shortcut and records a new one when clicked.
internal sealed class ShortcutField : Button
{
    private readonly Shortcut? keys;
    private readonly Action<bool> recording;
    private readonly Action<Shortcut?> chosen;
    private bool listening;

    public ShortcutField(string name, Shortcut? keys, Action<bool> recording, Action<Shortcut?> chosen)
    {
        this.keys = keys; this.recording = recording; this.chosen = chosen;
        MinWidth = 150; Padding = new Thickness(12, 5, 12, 6);
        // A control of our own doesn't pick up the look Windows gives its buttons unless it asks for it.
        SetResourceReference(StyleProperty, typeof(Button));
        AutomationProperties.SetName(this, $"{name} shortcut, {keys?.Label ?? "none"}");
        Show(null);
        Click += (_, _) => Listen(!listening);
        LostKeyboardFocus += (_, _) => Listen(false);
    }

    private void Show(string? problem) => Content = problem ?? (listening ? "Press the keys…" : keys?.Label ?? "None");

    /// The app's own shortcuts are set aside while listening, or the keys would never arrive here.
    private void Listen(bool on)
    {
        if (listening == on) return;
        listening = on;
        recording(on);
        Show(null);
    }

    private static Modifiers Held()
    {
        var k = System.Windows.Input.Keyboard.Modifiers;
        return (k.HasFlag(ModifierKeys.Control) ? Modifiers.Control : 0) | (k.HasFlag(ModifierKeys.Alt) ? Modifiers.Alt : 0) |
               (k.HasFlag(ModifierKeys.Shift) ? Modifiers.Shift : 0) | (k.HasFlag(ModifierKeys.Windows) ? Modifiers.Win : 0);
    }

    internal static string NameOf(Key key) => key switch
    {
        >= Key.A and <= Key.Z => key.ToString(),
        >= Key.D0 and <= Key.D9 => key.ToString()[1..],
        >= Key.NumPad0 and <= Key.NumPad9 => "Num " + key.ToString()[6..],
        Key.OemComma => ",", Key.OemPeriod => ".", Key.OemMinus => "-", Key.OemPlus => "=", Key.OemQuestion => "/", Key.OemSemicolon => ";",
        Key.OemQuotes => "'", Key.OemOpenBrackets => "[", Key.OemCloseBrackets => "]", Key.OemPipe => "\\", Key.OemTilde => "`",
        Key.Return => "Enter", Key.Back => "Backspace", Key.Next => "Page Down", Key.Prior => "Page Up", Key.Escape => "Esc", Key.Capital => "Caps Lock",
        _ => key.ToString(),
    };

    protected override void OnPreviewKeyDown(KeyEventArgs e)
    {
        if (!listening) { base.OnPreviewKeyDown(e); return; }
        e.Handled = true;
        var key = e.Key == Key.System ? e.SystemKey : e.Key;
        // A modifier by itself is only the start of a shortcut.
        if (key is Key.LeftCtrl or Key.RightCtrl or Key.LeftAlt or Key.RightAlt or Key.LeftShift or Key.RightShift or Key.LWin or Key.RWin or Key.ImeProcessed) return;
        var held = Held();
        if (held == Modifiers.None && key == Key.Escape) { Listen(false); return; }
        if (held == Modifiers.None && key is Key.Back or Key.Delete) { Listen(false); chosen(null); return; }
        var made = new Shortcut(KeyInterop.VirtualKeyFromKey(key), held, NameOf(key));
        if (made.Problem is { } problem) { Show(problem); return; }
        Listen(false);
        chosen(made);
    }
}

/// How text is tidied for one app: the usual way, or a way of its own.
internal sealed class TidyWindow : Dialog
{
    private readonly SettingsContext context;
    private readonly string id;

    public TidyWindow(SettingsContext context, string id, string name) : base($"Tidy Text for {name}", 520)
    {
        this.context = context; this.id = id;
        WindowStartupLocation = WindowStartupLocation.CenterOwner; ShowInTaskbar = false;
        Lay();
        PreviewKeyDown += (_, e) => { if (e.Key == Key.Escape) { Close(); e.Handled = true; } };
    }

    private void Set(Cleanups? own)
    {
        context.Store.Change(s => { if (own == null) s.Own.Remove(id); else s.Own[id] = own; });
        context.RulesChanged();
    }

    private void Lay()
    {
        var now = context.Store.Now;
        bool own = now.Own.ContainsKey(id);
        var way = new ComboBox { MinWidth = 200, HorizontalAlignment = HorizontalAlignment.Left };
        AutomationProperties.SetName(way, "How text is tidied");
        way.Items.Add("The usual way"); way.Items.Add("Its own way");
        way.SelectedIndex = own ? 1 : 0;
        way.SelectionChanged += (_, _) => { Set(way.SelectedIndex == 1 ? now.Usual : null); Lay(); };
        var all = Ui.Column(12, way);
        if (own) foreach (var row in SettingsPanes.CleanupRows(now.CleanupsFor(id), Set)) { ((FrameworkElement)row).Margin = new Thickness(0, 3, 0, 0); all.Children.Add(row); }
        var done = Ui.Button("Done", Close, main: true);
        done.HorizontalAlignment = HorizontalAlignment.Right; done.Margin = new Thickness(0, 14, 0, 0);
        all.Children.Add(done);
        all.Margin = new Thickness(20);
        Content = all;
    }
}

/// Chooses an app from those that are running, or any program on this PC.
internal sealed class AppPicker : Dialog
{
    public (string Id, string Path)? Chosen { get; private set; }

    public AppPicker() : base("Choose an App", 440)
    {
        WindowStartupLocation = WindowStartupLocation.CenterOwner; ShowInTaskbar = false;
        var list = new ListBox { Height = 300 };
        AutomationProperties.SetName(list, "Apps that are running");
        foreach (var (id, path) in Apps.Running().OrderBy(a => Apps.NameOfPath(a.Value), StringComparer.CurrentCultureIgnoreCase))
            list.Items.Add(new ListBoxItem { Content = Apps.NameOfPath(path), Tag = (id, path), Padding = new Thickness(10, 7, 10, 7) });
        var add = Ui.Button("Add", () => Choose(list.SelectedItem is ListBoxItem { Tag: (string id, string path) } ? (id, path) : null), main: true);
        add.IsEnabled = false;
        list.SelectionChanged += (_, _) => add.IsEnabled = list.SelectedItem != null;
        list.MouseDoubleClick += (_, _) => { if (list.SelectedItem is ListBoxItem { Tag: (string id, string path) }) Choose((id, path)); };
        var all = Ui.Column(12, Ui.Text("Apps that are open now", 14, bold: true), list, Buttons(Ui.Button("Browse…", Browse, name: "Choose a program file"), Ui.Button("Cancel", Close), add));
        all.Margin = new Thickness(20);
        Content = all;
        PreviewKeyDown += (_, e) => { if (e.Key == Key.Escape) { Close(); e.Handled = true; } };
    }

    private void Browse()
    {
        var dialog = new Microsoft.Win32.OpenFileDialog { Title = "Choose an App", Filter = "Programs (*.exe)|*.exe", CheckFileExists = true };
        if (dialog.ShowDialog(this) == true) Choose((Apps.IdOfPath(dialog.FileName), dialog.FileName));
    }

    private void Choose((string, string)? app)
    {
        if (app == null) return;
        Chosen = app;
        DialogResult = true;
    }
}
