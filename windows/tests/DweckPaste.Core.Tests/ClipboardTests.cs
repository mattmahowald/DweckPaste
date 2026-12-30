using System.Text;
using DweckPaste.Core;
using Xunit;

namespace DweckPaste.Core.Tests;

/// Ported from the Mac version's PasteCheck, on a clipboard that lives in the test.
/// Where the Mac checks name a pasteboard type, these name the Windows format that does the same job:
/// the concealed type becomes ExcludeClipboardContentFromMonitorProcessing, a file address becomes CF_HDROP.
public class ClipboardTests
{
    private static Func<string?, Format> Rules => app => app switch { "word" => Format.Word, "slack" => Format.Rich, _ => Format.Original };

    [Fact]
    public void One_copy_in_several_versions() => Checks.Run(t =>
    {
        var cb = new FakeClipboard();
        var clip = new ClipSession(cb);
        cb.Put((Flavors.Text, "- **a**\n- b"));
        t.Yes("applies for word", clip.Apply(Format.Word) && cb.Rtf!.Contains("\\ls1"));
        // Deliberately different from the Mac: lines written for Windows end with CR LF.
        t.Check("plain fallback", cb.Text()!, "• a\r\n• b");
        t.Yes("rich text ends with a zero, as Windows expects", cb.Data(Flavors.Rtf)![^1] == 0 && cb.Data(Flavors.Text)![^1] == 0);
        t.Yes("switches format", clip.Apply(Format.Rich) && cb.Fragment!.Contains("<li>"));
        t.Yes("goes back", !clip.Apply(Format.Original));
        t.Check("original restored", cb.Text()!, "- **a**\n- b");
        t.Yes("no leftovers", cb.Rtf == null && cb.Html() == null && !cb.Has(Flavors.Marker) && !cb.Has(Flavors.ExcludeFromMonitors));
        t.Yes("applies again after restore", clip.Apply(Format.Markdown));
        cb.Put((Flavors.Text, "plain words"));
        t.Yes("new copy replaces old", !clip.Apply(Format.Word) && cb.Text() == "plain words" && cb.Rtf == null);
        cb.Put((Flavors.Text, "- hunter2"), (Flavors.ExcludeFromMonitors, ""));
        t.Yes("password untouched", !clip.Apply(Format.Word));
        cb.Put((Flavors.Text, "- hunter2"), (Flavors.CanIncludeInHistory, ""));
        t.Yes("password marked the other way untouched", !clip.Apply(Format.Word));
        cb.Put((Flavors.Text, "• a\n• b"), (Flavors.Rtf, "{\\rtf1 x}"));
        t.Yes("word processor copy untouched", !clip.Apply(Format.Word));
        cb.Put((Flavors.Text, "- a"), (Flavors.Files, "C:\\tmp\\a"));
        t.Yes("file untouched", !clip.Apply(Format.Word));
        // Windows only: every format an app offered comes back, in order, and the ones Windows makes itself are left for it to make again.
        cb.Put((Flavors.Text, "- a\n- b"), (Flavors.AnsiText, "- a\n- b"), ("CF_LOCALE", "x"), ("Some App's Own Format", "payload"), ("Ole Private Data", "x"));
        clip.Apply(Format.Word); clip.Restore();
        t.Check("everything else restored", string.Join(",", cb.Formats), "CF_UNICODETEXT,CF_LOCALE,Some App's Own Format");
        t.Check("byte for byte", Encoding.UTF8.GetString(cb.Data("Some App's Own Format")!), "payload");
    });

    [Fact]
    public void Switching_apps() => Checks.Run(t =>
    {
        var cb = new FakeClipboard();
        cb.Put((Flavors.Text, "old"));
        var w = new Watcher(cb, "claude", Rules);
        string Now() => !w.Converted ? "original" : w.Session.Current.ToString().ToLowerInvariant();
        cb.Put((Flavors.Text, "- a\n- b")); w.Activated("word"); t.Check("copy then quick switch", Now(), "word");
        w.Activated("slack"); t.Check("other app", Now(), "rich");
        w.Activated("terminal"); t.Check("app without rule", Now(), "original");
        t.Check("…gets the exact copy", cb.Text()!, "- a\n- b");
        w.Activated("word"); t.Check("word again", Now(), "word");
        w.Activated("claude"); t.Check("back at source", Now(), "original");
        w.Activated("word"); cb.Put((Flavors.Text, "- c")); w.NoticeCopy(); t.Check("copy inside word", Now(), "original");
        w.Activated("claude"); w.Activated("word"); t.Check("word's own copy pasted in word", Now(), "original");
        w.ConvertNow(Format.Markdown); w.Activated("slack"); t.Check("menu choice sticks", Now(), "markdown");
        cb.Put((Flavors.Text, "- d")); w.Activated("word"); t.Check("until the next copy", Now(), "word");
        w.RestoreNow(); w.Activated("claude"); w.Activated("word"); t.Check("restore sticks", Now(), "original");
        w.Activated("slack"); cb.Put((Flavors.Text, "- e")); w.Activated("word"); w.Paused = true; t.Check("pause restores", Now(), "original");
        w.Activated("claude"); w.Activated("word"); t.Check("paused stays off", Now(), "original");
        w.Paused = false; t.Check("resume", Now(), "word");

        // History and conversion together
        int copies = 0;
        w.OnCopy = () => copies++;
        w.Activated("word"); copies = 0; w.Place(new Clip("- a\n- b")); t.Check("old copy converted for word", Now(), "word");
        w.Activated("terminal"); t.Check("old copy raw elsewhere", cb.Text()!, "- a\n- b");
        t.Check("placing is not a new copy", $"{copies}", "0");
        cb.Put((Flavors.Text, "- z")); w.Activated("word"); t.Check("real copy counted once", $"{copies}", "1");
        w.Forget("- z"); t.Yes("forget empties clipboard", cb.Text() == null && !w.Converted);
        w.Activated("slack"); w.Activated("word"); t.Yes("stays empty", cb.Text() == null);

        // Several copies as one
        Clip list = new("- a\n- b\n"), steps = new("1. c\n2. d");
        var rich = new Clip("Title\nx", "<p><b>Title</b></p><ul><li>x</li></ul>".Utf8());
        w.Activated("word"); w.Place(Clip.Merged([list, steps])!);
        t.Yes("a block of Markdown copies becomes Word lists", Now() == "word" && cb.Rtf!.Contains("\\ls1") && cb.Rtf!.Contains("\\ls2"));
        w.Place(Clip.Merged([rich, steps])!); t.Yes("so does a block with rich parts", Now() == "word" && cb.Rtf!.Contains("\\ls2"));
        w.Activated("terminal"); w.Place(Clip.Merged([list, steps])!); t.Check("the block is left alone where there is no rule", cb.Text()!, "- a\n- b\n1. c\n2. d");
    });

    /// Windows only. When an app promises data and hands it over only when asked, the clipboard's count goes up at the moment it is read.
    /// That must not look like a new copy.
    [Fact]
    public void Reading_a_copy_is_not_a_new_copy() => Checks.Run(t =>
    {
        var cb = new CountsReads();
        cb.Put((Flavors.Text, "- a\n- b"));
        var promised = new Watcher(cb, "claude", Rules);
        int copies = 0;
        using var h = new History(null);
        promised.OnCopy = () => { copies++; h.Record(cb); };
        cb.Put((Flavors.Text, "- a\n- b")); promised.Activated("word");
        t.Yes("converted all the same", promised.Converted && promised.Session.Current == Format.Word);
        promised.Activated("slack"); promised.Activated("word"); promised.NoticeCopy();
        t.Check("one copy, noticed once", $"{copies} {h.Count}", "1 1");
        promised.Activated("claude");
        t.Check("and given back as it was", cb.Text()!, "- a\n- b");
    });

    /// A clipboard whose count also goes up the first time each format of a copy is read, as Windows' does for promised data.
    private sealed class CountsReads : IClipboard
    {
        public FakeClipboard Inner { get; } = new();
        private long extra;
        private readonly HashSet<string> rendered = new();
        public long ChangeCount => Inner.ChangeCount + extra;
        public IReadOnlyList<string> Formats => Inner.Formats;
        public byte[]? Data(string format)
        {
            if (rendered.Add(format) && Inner.Has(format)) extra++;
            return Inner.Data(format);
        }
        public void Write(IReadOnlyList<KeyValuePair<string, byte[]>> contents) { rendered.Clear(); foreach (var c in contents) rendered.Add(c.Key); Inner.Write(contents); }
        public void Clear() { rendered.Clear(); Inner.Clear(); }
        /// As another app would copy: nothing is handed over yet.
        public void Put(params (string Format, string Value)[] items) { rendered.Clear(); Inner.Put(items); }
    }

    [Fact]
    public void Pasting_in_order_and_several_as_one() => Checks.Run(t =>
    {
        static string Body(string s) => s.Replace("<meta charset=\"utf-8\">", "");
        var s = new PasteStack();
        s.Add(1); t.Yes("nothing waits before it is started", s.Ids.Count == 0 && !s.Active);
        s.Start(); foreach (var i in new long[] { 3, 1, 2, 1 }) s.Add(i);
        t.Check("oldest first, each once", string.Join(", ", s.Ids), "3, 1, 2");
        s.Remove(3); t.Check("then the next", $"{s.Next} {s.Active}", "1 True");
        s.Remove(2); s.Remove(9); t.Check("one taken out of turn leaves the rest in order", string.Join(", ", s.Ids), "1");
        s.Add(7); s.Remove(1); t.Check("a copy made meanwhile joins the end", $"{s.Next}", "7");
        s.Remove(7); t.Yes("the last one ends it", !s.Active && s.Next == null);
        s.Add(8); t.Yes("and nothing more is collected", s.Ids.Count == 0);
        s.Start(); s.Add(4); s.Stop(); t.Yes("stopping empties it", s.Ids.Count == 0 && !s.Active);

        Clip list = new("- a\n- b\n"), steps = new("1. c\n2. d"), words = new("2 * 3");
        var pw = new Clip("hunter2") { Secret = true };
        var file = Clip.FromFiles(["C:\\tmp\\a.txt"]);
        t.Check("joined by a line break, in the order given", Clip.Merged([steps, list, words])!.Text, "1. c\n2. d\n- a\n- b\n2 * 3");
        t.Yes("plain copies stay plain", Clip.Merged([list, steps])!.Html == null);
        t.Check("passwords and files are left out", Clip.Merged([list, pw, file, words])!.Text, "- a\n- b\n2 * 3");
        t.Yes("nothing left, nothing made", Clip.Merged([pw, file]) == null && Clip.Merged([]) == null);
        var rich = new Clip("Title\nx", "<p><b>Title</b></p><ul><li>x</li></ul>".Utf8());
        var office = new Clip("- kept as typed", "<html xmlns:o=\"urn:schemas-microsoft-com:office:office\"><p>- kept as typed</p></html>".Utf8());
        t.Check("each part keeps its own formatting", Body(Encoding.UTF8.GetString(Clip.Merged([rich, steps, words, office])!.Html!)),
            "<p><strong>Title</strong></p><ul><li>x</li></ul><ol><li>c</li><li>d</li></ol><p>2 * 3</p><p>- kept as typed</p>");
        t.Check("and its plain text", Clip.Merged([rich, steps])!.Text, "Title\nx\n1. c\n2. d");
        // Windows only: copies made here end their lines with CR LF.
        t.Check("windows line endings at the joins", Clip.Merged([new Clip("a\r\n"), new Clip("b\r\n\r\n")])!.Text, "a\nb");

        var cb = new FakeClipboard();
        using var h = new History(null, new HistoryOptions { Passwords = Passwords.Once });
        h.Add(new Clip("first")); var first = h.Latest!.Value;
        cb.Put((Flavors.Text, "hunter2"), (Flavors.ExcludeFromMonitors, "")); h.Record(cb); var secret = h.Latest!.Value;
        h.Add(new Clip("second", "<b>second</b>".Utf8())); var second = h.Latest!.Value;
        var shown = h.Listed([second, 999, secret, first]);
        t.Check("listed in the order asked, without the missing", string.Join(",", shown.Select(c => c.Title)), "second,Password,first");
        t.Yes("with nothing of the password", shown[1].Text.Length == 0 && shown[0].Html == null);
    });
}
