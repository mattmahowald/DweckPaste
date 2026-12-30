using System.Windows;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Threading;
using DweckPaste.Core;
using DweckPaste.Platform;
using Microsoft.Win32;
using Keyboard = DweckPaste.Platform.Keyboard;

namespace DweckPaste.Desktop;

/// The app itself: it watches the clipboard and the program in front, answers the shortcuts, and owns every window.
internal sealed class AppController : IDisposable
{
    public SettingsStore Store { get; }
    public History History { get; }
    public Watcher Watcher { get; }
    public PasteStack Stack { get; } = new();
    private Settings Now => Store.Now;

    private readonly Win32Clipboard clipboard = new();
    private readonly WpfPictures pictures = new();
    private readonly ForegroundWatcher foreground = new();
    private readonly HotKeys hotKeys = new();
    private readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromSeconds(0.3) };
    private readonly Tray tray;
    private readonly CardBar bar;
    private readonly SimpleList simple;
    private readonly PictureReader reader;
    private SettingsWindow? settings;
    private Window? welcome;

    /// The last window in front that wasn't one of this app's own, and whether pasting can reach it.
    public IntPtr FrontWindow { get; private set; }
    public bool OutOfReach { get; private set; }
    /// Shortcuts Windows wouldn't give, because it or another program already has them.
    public List<Shortcut> Refused { get; } = [];
    public bool SkipNext { get; private set; }

    private List<(bool Cards, Shortcut Keys)> active = [];
    private long? current;              // the item on the clipboard, when it is in the history
    private bool pasting;
    private bool recorded;              // the current copy is in the history
    private const double SecretLife = 300;

    public AppController(bool quiet)
    {
        Store = new SettingsStore(Places.Settings);
        Source.PathOf = id => Now.Programs.GetValueOrDefault(id);
        History = new History(Places.History, Now.History, new ProtectedKeys(Places.Key), pictures);
        FrontWindow = Apps.ForegroundWindow;
        Watcher = new Watcher(clipboard, Apps.IdOf(FrontWindow), id => Now.RuleFor(id), pictures)
        {
            OnCopy = Copied,
            // Passwords are pasted exactly as they were copied.
            CleanupsFor = (front, origin) => Settings.PasswordApps.Contains(origin ?? "") ? Cleanups.None : Now.CleanupsFor(front),
            Paused = Now.ConvertingPaused,
        };
        var previews = new LinkPreviews(History, () => Now.LinkPreviews);
        bar = new CardBar(History, Store, previews)
        {
            Choose = (id, use) => Use(id, use != CardBar.Uses.Copy && Now.PanelPastes, use == CardBar.Uses.Plain),
            ChooseMany = (ids, use) => UseTogether(ids, use != CardBar.Uses.Copy && Now.PanelPastes, use == CardBar.Uses.Plain),
            Queue = PasteInOrder,
            OpenSettings = OpenSettings,
            Edit = id => new Editor(History, Now.PanelPastes, id, Edited).Open(),
            Snippet = OpenSnippet,
        };
        simple = new SimpleList(History)
        {
            Choose = id => Use(id, Now.PanelPastes),
            Usual = PasteUsual,
            Escaped = StopStack,
        };
        // A picture's text can arrive while a search for it is on screen.
        reader = new PictureReader(History, () => Now.PictureText) { Done = () => { if (bar.IsVisible) bar.Model.Arrived(); if (simple.IsVisible) simple.Model.Arrived(); } };
        tray = new Tray(this);
        recorded = clipboard.Formats.Contains(Flavors.Text);

        clipboard.Changed += Tick;
        foreground.Changed += Activated;
        Store.Changed += ApplyPrefs;
        SystemEvents.UserPreferenceChanged += ThemeChanged;
        timer.Tick += (_, _) => Tick();
        timer.Start();
        ApplyPrefs();

        var main = Dispatcher.CurrentDispatcher;
        if (History.Trouble is { } trouble) main.BeginInvoke(new Action(() => Report(trouble)));
        if (!Now.Welcomed && !quiet) main.BeginInvoke(new Action(Welcome));
    }

    public void Dispose()
    {
        timer.Stop();
        SystemEvents.UserPreferenceChanged -= ThemeChanged;
        // Whatever was copied goes back on the clipboard the way it was copied.
        Watcher.Session.Restore();
        tray.Dispose(); hotKeys.Dispose(); foreground.Dispose(); clipboard.Dispose(); History.Dispose();
    }

    private static void After(double seconds, Action action)
    {
        if (seconds <= 0) { action(); return; }
        var once = new DispatcherTimer { Interval = TimeSpan.FromSeconds(seconds) };
        once.Tick += (_, _) => { once.Stop(); action(); };
        once.Start();
    }

    private void ThemeChanged(object sender, UserPreferenceChangedEventArgs e)
    {
        if (e.Category == UserPreferenceCategory.General && Ui.WindowsIsDark() != Ui.Dark) Ui.UseTheme(Ui.WindowsIsDark());
    }

    // Settings

    /// A shortcut that is Ctrl+V steps aside for a program pasting can't reach, so Ctrl+V still works there by itself.
    private List<(bool Cards, Shortcut Keys)> Wanted => new[] { (true, Now.Cards), (false, Now.Simple) }
        .Where(w => w.Item2 is { Problem: null } keys && !(keys.IsPlainPaste && OutOfReach))
        .Select(w => (w.Item1, w.Item2!)).ToList();

    private void ApplyPrefs()
    {
        History.Options = Now.History;
        if (!pasting && !Wanted.SequenceEqual(active)) Register(Wanted);
        UpdateIcon();
        reader.Wake();
    }

    private void Register(List<(bool Cards, Shortcut Keys)> wanted)
    {
        hotKeys.Clear(); Refused.Clear();
        active = wanted;
        foreach (var (cards, keys) in wanted)
            if (!hotKeys.Register(keys, () => { if (cards) Pressed(keys); else PressedSimple(keys); })) Refused.Add(keys);
    }

    /// While a shortcut is being recorded in Settings, the keys have to reach the Settings window.
    public void Recording(bool on)
    {
        pasting = on;
        if (on) { hotKeys.Clear(); active = []; } else ApplyPrefs();
    }

    private static bool OwnWindowActive => Application.Current.Windows.OfType<Window>().Any(w => w.IsActive);

    /// With Ctrl+V taken as a shortcut, this app's own text boxes need it handed to them.
    private static void PasteIntoOwn() { if (System.Windows.Input.Keyboard.FocusedElement is TextBoxBase box) box.Paste(); }

    private void Pressed(Shortcut keys)
    {
        // Adding Shift while the simple list is up goes back the other way.
        if (simple.Holding && !simple.Model.Searching) { simple.Step(-1); return; }
        if (keys.IsPlainPaste && OwnWindowActive && !bar.IsVisible) { PasteIntoOwn(); return; }
        Watcher.NoticeCopy();
        // Ctrl+V still pastes what isn't in the history.
        if (keys.IsPlainPaste && !bar.IsVisible && (!recorded || History.Count == 0)) { PressPaste(0); return; }
        bar.Pressed(keys);
    }

    private void PressedSimple(Shortcut keys)
    {
        if (simple.Holding) { simple.Step(1); return; }
        if (OwnWindowActive) { PasteIntoOwn(); return; }
        Watcher.NoticeCopy();
        var queue = Waiting();
        if (!recorded && queue.Count == 0) { PressPaste(0); return; }
        simple.Pressed(keys, queue.Count > 0 ? queue[0] : current ?? History.Current?.Id, queue.Count == 0 ? null : queue);
    }

    // Pasting in order

    /// The copies still waiting, without any that have left the history since.
    private IReadOnlyList<long> Waiting()
    {
        var gone = Stack.Ids.Where(id => History.ClipWithId(id) == null).ToList();
        foreach (var id in gone) Stack.Remove(id);
        if (gone.Count > 0) UpdateIcon();
        return Stack.Ids.ToList();
    }

    /// What a quick press pastes: the next copy waiting its turn, or else whatever is on the clipboard.
    private void PasteUsual(double delay)
    {
        if (Waiting() is { Count: > 0 } queue) Use(queue[0], paste: true, delay: delay); else PressPaste(delay);
    }

    /// From here each new copy waits its turn, and each press of the paste shortcut pastes the oldest one waiting.
    public void ToggleStack()
    {
        if (Stack.Active) StopStack(); else { Stack.Start(); UpdateIcon(); }
    }
    private void PasteInOrder(IReadOnlyList<long> ids) { Stack.Start(); foreach (var id in ids) Stack.Add(id); UpdateIcon(); }
    public void StopStack()
    {
        if (!Stack.Active) return;
        Stack.Stop(); simple.Cancel(); UpdateIcon();
    }

    /// Several copies as one block. The block is a copy of its own, so it is in the history afterwards.
    private void UseTogether(IReadOnlyList<long> ids, bool paste, bool plain)
    {
        if (ids.Count == 1) { Use(ids[0], paste, plain); return; }
        if (Clip.Merged(ids.Select(History.ClipWithId).OfType<Clip>()) is { } merged && History.Add(merged) && History.Latest is long id) Use(id, paste, plain);
        else System.Media.SystemSounds.Beep.Play();
    }

    /// The shortcut may itself be Ctrl+V, so it steps aside while the real one goes through.
    private void PressPaste(double delay)
    {
        if (OutOfReach) { tray.Say("Press Ctrl+V yourself", "Windows doesn't let DweckPaste press keys in a program that runs as administrator. What you chose is on the clipboard."); return; }
        pasting = true;
        hotKeys.Clear(); active = [];
        // One of this app's windows may have taken the keyboard. The program being pasted into needs a moment to have it back.
        bool away = Apps.ForegroundWindow != FrontWindow;
        After(delay, () => { if (away) Apps.BringToFront(FrontWindow); });
        After(delay + (away ? 0.08 : 0), () => Keyboard.Paste());
        After(delay + 0.3, () => { pasting = false; ApplyPrefs(); });
        Pasted(delay);
    }

    /// A password lasts for one paste. The program gets a moment to read it before it leaves the clipboard.
    private void Pasted(double delay)
    {
        if (current is not long c || !History.IsSecret(c)) return;
        long count = Watcher.ChangeCount;
        History.Delete(c); current = null;
        After(delay + 0.8, () => { Watcher.ForgetIfUnchangedSince(count); UpdateIcon(); });
    }

    private void DropOldPasswords()
    {
        var gone = History.ExpireSecrets(SecretLife);
        if (current is long c && gone.Contains(c)) { current = null; Watcher.ForgetAll(); UpdateIcon(); }
        if (gone.Count > 0) Waiting();
    }

    // Clipboard

    private void Tick()
    {
        bool was = Watcher.Converted;
        Watcher.NoticeCopy();
        if (was != Watcher.Converted) UpdateIcon();
        DropOldPasswords();
    }

    private void Copied()
    {
        var app = Watcher.Front;
        // A password manager emptying the clipboard means the password should go too.
        if (current is long c && History.IsSecret(c) && string.IsNullOrEmpty(clipboard.Text())) History.Delete(c);
        bool secret = Settings.PasswordApps.Contains(app ?? "");
        recorded = !Now.HistoryPaused && !SkipNext && !Now.Ignored.Contains(app ?? "") && History.Record(clipboard, app, secret);
        current = recorded ? History.Latest : null;
        SkipNext = false;
        if (Stack.Active && recorded && History.Latest is long id) Stack.Add(id);
        if (bar.IsVisible) bar.Model.Arrived();
        UpdateIcon();
        reader.Wake();
    }

    private void Activated(IntPtr window)
    {
        if (window == IntPtr.Zero) return;
        FrontWindow = window;
        OutOfReach = Apps.IsOutOfReach(window);
        var id = Apps.IdOf(window);
        // Remembered so the program's name and icon can be shown beside its copies and its rule.
        if (id != null && Apps.PathOf(window) is { } path && Now.Programs.GetValueOrDefault(id) != path) Store.Change(s => s.Programs[id] = path);
        Watcher.Activated(id);
        ApplyPrefs();
    }

    public void Use(long id, bool paste, bool plain = false, double delay = 0.15)
    {
        if (History.ClipWithId(id) is not { } clip) return;
        // As plain text, a picture is the words in it. One without any stays a picture.
        if (plain && clip.Kind == ClipKind.Image && !string.IsNullOrEmpty(clip.Words)) clip = new Clip(clip.Words);
        Watcher.NoticeCopy();
        Watcher.Place(clip, plain);
        recorded = true; current = id;
        History.GoToId(id);
        History.Used(id);
        if (!paste) { UpdateIcon(); return; }
        if (Stack.Ids.Contains(id)) Stack.Remove(id);      // pasted, in turn or not
        UpdateIcon();
        PressPaste(delay);
    }

    /// An edited item that is on the clipboard is put there again, so the old words can't be pasted.
    private void Edited(long id, bool paste)
    {
        if (paste) Use(id, Now.PanelPastes); else if (current == id) Use(id, paste: false);
    }

    private void UpdateIcon()
    {
        int waiting = Stack.Ids.Count;
        string label = (Now.Simple ?? Shortcut.Paste).Label;
        tray.Show(Stack.Active ? $"DweckPaste: pasting in order, {waiting} waiting. {label} pastes the next one."
            : Watcher.Paused || SkipNext || Now.HistoryPaused ? "DweckPaste (paused)" : "DweckPaste");
    }

    // What the menu does

    public void OpenBar() => bar.Open();
    public void OpenSnippet(long? id)
    {
        // Typing a snippet is not pasting into the last program, so a paste there gets the copy as it was made.
        if (SnippetWindow.Open(History, id)) Watcher.Activated("dweckpaste");
    }
    public void PauseHistory() => Store.Change(s => s.HistoryPaused = !s.HistoryPaused);
    public void SkipOne() { SkipNext = !SkipNext; UpdateIcon(); }
    public void Delete(long id) { History.Delete(id); Waiting(); }
    public void SetRule(string app, Format format) { Store.Change(s => s.Rules[app] = format); Watcher.RuleChanged(); UpdateIcon(); }
    public void ConvertNow(Format format) { if (!Watcher.ConvertNow(format)) System.Media.SystemSounds.Beep.Play(); UpdateIcon(); }
    public void RestoreOriginal() { Watcher.RestoreNow(); UpdateIcon(); }
    public void TogglePause() { Watcher.Paused = !Watcher.Paused; Store.Change(s => s.ConvertingPaused = Watcher.Paused); }
    public void Quit() => Application.Current.Shutdown();

    public void ClearHistory()
    {
        int pins = History.PinnedCount, n = History.Unpinned;
        bool all = false;
        if (Now.AskBeforeClearing)
        {
            var page = new System.Windows.Forms.TaskDialogPage
            {
                Caption = "DweckPaste", Heading = "Clear the clipboard history?", Icon = System.Windows.Forms.TaskDialogIcon.Warning,
                Text = $"This deletes {(n == 1 ? "1 item" : $"{n:N0} items")} and can't be undone." + (pins > 0 ? " Pinned items are kept." : ""),
                Verification = pins > 0 ? new System.Windows.Forms.TaskDialogVerificationCheckBox($"Delete pinned items too ({pins:N0})") : null,
            };
            var clear = new System.Windows.Forms.TaskDialogButton("Clear History");
            page.Buttons.Add(clear); page.Buttons.Add(System.Windows.Forms.TaskDialogButton.Cancel);
            page.DefaultButton = System.Windows.Forms.TaskDialogButton.Cancel;
            if (System.Windows.Forms.TaskDialog.ShowDialog(page) != clear) return;
            all = page.Verification?.Checked == true;
        }
        if (History.IsSecret(current)) Watcher.ForgetAll();
        else if (History.ClipAt(0) is { } top && (all || !top.Pinned)) { if (top.Kind == ClipKind.Text) Watcher.Forget(top.Text); else if (recorded) Watcher.ForgetAll(); }
        History.Clear(all); current = null;
        Waiting(); UpdateIcon();
    }

    public void OpenSettings()
    {
        bar.Hide();
        if (settings == null)
        {
            settings = new SettingsWindow(new SettingsContext(Store, History, Recording, () => Refused, () => { Watcher.RuleChanged(); UpdateIcon(); }, () => Places.StartAtSignIn.Enabled, on => Places.StartAtSignIn.Enabled = on));
            settings.Closed += (_, _) => settings = null;
        }
        settings.Show();
        if (settings.WindowState == WindowState.Minimized) settings.WindowState = WindowState.Normal;
        settings.Activate();
    }

    public void About() => MessageBox.Show(
        $"DweckPaste {typeof(AppController).Assembly.GetName().Version?.ToString(3)}\n\nKeeps what you copy, and pastes it into each app in the format that app handles best.\n\nYour copies are kept on this PC, encrypted, and are never sent anywhere.",
        "About DweckPaste", MessageBoxButton.OK, MessageBoxImage.Information);

    /// The saved history couldn't be used as it was. Nothing is ever deleted over this, so say where things stand.
    private static void Report(Trouble trouble)
    {
        if (trouble.Locked)
        {
            MessageBox.Show("Windows didn't give DweckPaste the key to your saved history. That happens when the history was brought from another PC or another account, or its key file was damaged.\n\n" +
                "Your saved history hasn't been touched, but it can't be shown, and new copies are kept only until you quit.\n\n" +
                $"To start a new history, quit DweckPaste and move the files out of {Path.GetDirectoryName(Places.History)}.", "DweckPaste can't save your history right now", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }
        var kept = trouble.Aside ?? "";
        var answer = MessageBox.Show($"Its key is missing, or the file was damaged. A new history has been started.\n\nThe old file is still on this PC, named “{Path.GetFileName(kept)}”, in case its key comes back.\n\nShow the file?",
            "DweckPaste couldn't open your saved history", MessageBoxButton.YesNo, MessageBoxImage.Warning);
        if (answer == MessageBoxResult.Yes && File.Exists(kept)) System.Diagnostics.Process.Start("explorer.exe", $"/select,\"{kept}\"");
    }

    private void Welcome()
    {
        welcome = new WelcomeWindow(Now.Cards, () => Places.StartAtSignIn.Enabled, on => Places.StartAtSignIn.Enabled = on);
        Store.Change(s => s.Welcomed = true);
        welcome.Show();
        welcome.Activate();
    }
}
