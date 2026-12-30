using System.IO;
using System.Text;
using DweckPaste.Core;
using DweckPaste.Core.Tests;
using Microsoft.Win32;
using Xunit;
using static DweckPaste.Platform.Tests.Desk;

namespace DweckPaste.Platform.Tests;

/// The other things only Windows can do: protecting the history's key, reading pictures, starting at sign-in, shortcuts and the keyboard.
[Collection(Desk.OneAtATime)]
public class SystemTests
{
    private const string Phrase = "tangerine marmalade 4471";

    [Fact]
    public void TheSavedHistoryIsUnreadableWithoutThisUser() => Desk.Run(t =>
    {
        using var folder = new TempFolder();
        string file = folder.File("history.encrypted"), keyFile = folder.File("history.key");
        using var cb = new Win32Clipboard();
        using (var history = new History(file, new HistoryOptions(), new ProtectedKeys(keyFile), new WpfPictures()))
        {
            t.Yes("a new history opens", history.Trouble == null);
            t.Yes("a copy is added", history.Add(new Clip(Phrase)));
            cb.Write([Item(Flavors.Text, Flavors.EncodeText("copied " + Phrase)), Item(Flavors.Html, CfHtml.Wrap("<b>copied " + Phrase + "</b>"))]);
            t.Yes("and one from the clipboard", history.Record(cb, "notepad"));
        }
        cb.Clear();

        var key = new ProtectedKeys(keyFile).Load() ?? [];
        t.Check("the key is 32 bytes", $"{key.Length}", "32");
        t.Yes("the key file doesn't hold the key itself", !Contains(File.ReadAllBytes(keyFile), key));
        foreach (var path in Directory.GetFiles(folder.Path))
        {
            var bytes = File.ReadAllBytes(path);
            var name = Path.GetFileName(path);
            t.Yes($"{name} has none of the words", !Contains(bytes, Encoding.UTF8.GetBytes("tangerine")) && !Contains(bytes, Encoding.Unicode.GetBytes("tangerine")) && !Contains(bytes, Encoding.UTF8.GetBytes("marmalade")));
            t.Yes($"{name} doesn't look like a database", !Contains(bytes, "SQLite format 3"u8.ToArray()) && !Contains(bytes, "CREATE TABLE"u8.ToArray()));
        }

        using (var again = new History(file, new HistoryOptions(), new ProtectedKeys(keyFile), new WpfPictures()))
        {
            t.Yes("it opens again", again.Trouble == null);
            t.Check("with everything in it", string.Join("|", again.Recent(5).Select(c => c.Text)), $"copied {Phrase}|{Phrase}");
        }

        // A key file Windows won't unprotect: damaged, or brought from another account or PC.
        var damaged = File.ReadAllBytes(keyFile);
        for (int i = damaged.Length / 2; i < damaged.Length / 2 + 8; i++) damaged[i] ^= 0xFF;
        File.WriteAllBytes(keyFile, damaged);
        long size = new FileInfo(file).Length;
        using (var locked = new History(file, new HistoryOptions(), new ProtectedKeys(keyFile), new WpfPictures()))
        {
            t.Yes("without the key it says it is locked", locked.Trouble?.Locked == true);
            t.Check("and shows nothing", $"{locked.Count}", "0");
            t.Yes("but still works until the app closes", locked.Add(new Clip("kept for now")) && locked.Count == 1);
        }
        t.Yes("the saved history is left exactly as it was", File.Exists(file) && new FileInfo(file).Length == size);
    });

    [Fact]
    public void WindowsReadsTheWordsInAPicture() => Desk.Run(t =>
    {
        var languages = WindowsOcr.Languages;
        if (languages.Count == 0) Assert.Skip("Windows has no text recognition language installed on this machine, so reading pictures can't be tried here.");
        var words = WindowsOcr.Read(Words("Clipboard 2468"));
        t.Yes($"read with one of: {string.Join(", ", languages)}", words != null);
        t.Yes($"the words are found in \"{words}\"", (words ?? "").Contains("2468") && (words ?? "").Contains("clipboard", StringComparison.OrdinalIgnoreCase));
        t.Check("a blank picture has none", WindowsOcr.Read(WpfPictures.Encode(Corners(200, 100))) ?? "(unavailable)", "");
        t.Check("something that isn't a picture", WindowsOcr.Read([1, 2, 3]) ?? "(unavailable)", "");
    });

    [Fact]
    public void StartingAtSignInIsOneRegistryValue() => Desk.Run(t =>
    {
        var name = "DweckPaste.Test." + Guid.NewGuid().ToString("N");
        const string run = @"Software\Microsoft\Windows\CurrentVersion\Run";
        string? Value() { using var key = Registry.CurrentUser.OpenSubKey(run); return key?.GetValue(name) as string; }
        var start = new StartAtSignIn(name, @"C:\Program Files\DweckPaste\DweckPaste.exe");
        try
        {
            t.Yes("off to begin with", !start.Enabled && Value() == null);
            start.Enabled = true;
            t.Check("on", Value() ?? "(none)", "\"C:\\Program Files\\DweckPaste\\DweckPaste.exe\" --signed-in");
            t.Yes("and it says so", start.Enabled);
            t.Yes("a copy of the app somewhere else isn't on", !new StartAtSignIn(name, @"D:\Elsewhere\DweckPaste.exe").Enabled);
            start.Enabled = false;
            t.Yes("off again, with nothing left behind", !start.Enabled && Value() == null);
        }
        finally { start.Enabled = false; }
    });

    [Fact]
    public void ProgramsAreKnownByTheirFile() => Desk.Run(t =>
    {
        t.Check("Word", Apps.IdOfPath(@"C:\Program Files\Microsoft Office\root\Office16\WINWORD.EXE"), "winword");
        t.Check("new Teams", Apps.IdOfPath(@"C:\Program Files\WindowsApps\MSTeams_8wekyb3d8bbwe\ms-teams.exe"), "ms-teams");
        var notepad = Path.Combine(Environment.SystemDirectory, "notepad.exe");
        t.Yes("a program's own name for itself", !File.Exists(notepad) || Apps.NameOfPath(notepad).Length > 0);
        t.Check("a file that isn't there", Apps.NameOfPath(@"C:\nowhere\Some Tool.exe"), "Some Tool");
        t.Yes("no window, no program", Apps.IdOf(IntPtr.Zero) == null);

        using var form = new System.Windows.Forms.Form { Text = "DweckPaste test" };
        form.Show();
        Pump();
        var own = Path.GetFileNameWithoutExtension(Environment.ProcessPath ?? "").ToLowerInvariant();
        t.Check("a window's program", Apps.IdOf(form.Handle) ?? "(none)", own);
        t.Yes("and it is among those with windows open", Apps.Running().ContainsKey(own));
        t.Yes("which pasting can reach", !Apps.IsOutOfReach(form.Handle) && !Apps.IsOutOfReach(IntPtr.Zero));
    });

    [Fact]
    public void AShortcutIsRegisteredOnce() => Desk.Run(t =>
    {
        var unusual = new Shortcut(0x78, Modifiers.Control | Modifiers.Alt | Modifiers.Shift, "F9");
        using var first = new HotKeys();
        using var second = new HotKeys();
        t.Yes("free keys are taken", first.Register(unusual, () => { }));
        t.Yes("keys already taken are refused", !second.Register(unusual, () => { }));
        first.Clear();
        t.Yes("and free again once given up", second.Register(unusual, () => { }));
        t.Check("how it reads", unusual.Label, "Ctrl+Alt+Shift+F9");
        t.Yes("the Windows key is never offered", new Shortcut(Shortcut.V, Modifiers.Win, "V").Problem != null);
        t.Yes("the defaults are fine", Shortcut.Cards.Problem == null && Shortcut.Paste.Problem == null);
    });

    /// A window of this test's own with a text box in it, in front. Null when the machine won't put a window in front.
    private static (System.Windows.Forms.Form Form, System.Windows.Forms.TextBox Box)? InFront()
    {
        var box = new System.Windows.Forms.TextBox { Multiline = true, Dock = System.Windows.Forms.DockStyle.Fill };
        var form = new System.Windows.Forms.Form { Text = "DweckPaste test", TopMost = true, Width = 500, Height = 300 };
        form.Controls.Add(box);
        form.Show();
        form.Activate();
        Native.SetForegroundWindow(form.Handle);
        box.Focus();
        if (PumpUntil(() => Native.GetForegroundWindow() == form.Handle && box.Focused, 2000)) return (form, box);
        form.Dispose();
        return null;
    }

    private const string NotInFront = "This machine didn't let a test window come to the front, so pressing keys into it can't be tried here.";

    [Fact]
    public void PastePressesCtrlVInTheWindowInFront() => Desk.Run(t =>
    {
        using var cb = new Win32Clipboard();
        if (InFront() is not var (form, box)) { Assert.Skip(NotInFront); return; }
        using (form)
        {
            cb.Write([Item(Flavors.Text, Flavors.EncodeText("pasted by DweckPaste"))]);
            t.Yes("Windows took the keys", Keyboard.Paste());
            PumpUntil(() => box.Text.Length > 0);
            t.Check("the text box got the clipboard", box.Text, "pasted by DweckPaste");
            t.Yes("and no key is left held down", PumpUntil(() => Keyboard.Down == Modifiers.None, 1000));
        }
        cb.Clear();
    });

    [Fact]
    public void HeldKeysAreHeardAndKeptFromTheWindowInFront() => Desk.Run(t =>
    {
        const int control = 0x11, shift = 0x10, escape = 0x1B, v = Shortcut.V, f = 0x46;
        using var cb = new Win32Clipboard();
        if (InFront() is not var (form, box)) { Assert.Skip(NotInFront); return; }
        using (form)
        {
            cb.Write([Item(Flavors.Text, Flavors.EncodeText("should not arrive"))]);
            var heard = new List<Held>();
            // Nobody is at this keyboard, so the keys are pressed by the test and counted as if a person had pressed them.
            Keyboard.Send((control, true), (v, true));
            Pump(200);
            box.Clear();
            using (var hook = new HeldKeysHook(Shortcut.Paste, wholeList: true, heard.Add) { CountInjected = true })
            {
                t.Yes("Windows let the keyboard be watched", hook.Installed);
                void Press(params (int, bool)[] keys) { Keyboard.Send(keys); Pump(150); }
                Press((v, true));                                   // the key repeating while it is held
                Press((v, false), (v, true), (v, false));           // pressed again
                Press((shift, true), (v, true), (v, false), (shift, false));
                Press((f, true), (f, false));
                Press((escape, true), (escape, false));
                Press((control, false));
                PumpUntil(() => heard.Contains(Held.Released));
            }
            t.Check("what the keys meant", string.Join(" ", heard), "Next Previous Search Escape Released");
            t.Check("none of them reached the text box", box.Text, "");
            Keyboard.Send((control, false), (shift, false), (v, false));

            // With the watching over, typing reaches the window again.
            Keyboard.Send((f, true), (f, false));
            t.Yes("and afterwards keys go through as usual", PumpUntil(() => box.Text.Equals("f", StringComparison.OrdinalIgnoreCase)));
        }
        cb.Clear();
    });
}
