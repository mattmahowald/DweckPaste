using System.Diagnostics;
using System.Security.Cryptography;
using System.Text;
using DweckPaste.Core;
using Microsoft.Data.Sqlite;
using Xunit;

namespace DweckPaste.Core.Tests;

/// Ported from the Mac version's PasteCheck. Left out because they are about the Mac only: file permissions,
/// the Jumpcut import, the 0.1.0 property-list history, and bringing an unencrypted history into the encrypted one
/// (the Windows version has never written an unencrypted one).
public class HistoryTests(ITestOutputHelper output)
{
    private static void Sql(string file, string sql)
    {
        using var c = new SqliteConnection(new SqliteConnectionStringBuilder { DataSource = file, Pooling = false }.ToString());
        c.Open();
        using var cmd = c.CreateCommand();
        cmd.CommandText = sql;
        cmd.ExecuteNonQuery();
    }

    /// Read while the history has it open.
    private static byte[] Bytes(string file)
    {
        using var s = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
        var d = new byte[s.Length];
        s.ReadExactly(d);
        return d;
    }

    [Fact]
    public void Remembering_copies() => Checks.Run(t =>
    {
        using var dir = new TempFolder();
        var hf = dir.File("history.db");
        var cb = new FakeClipboard();
        var h = new History(hf);
        foreach (var s in new[] { "a", "b", "c" }) { cb.Put((Flavors.Text, s)); h.Record(cb); }
        t.Check("newest first", h.Texts(), "c,b,a");
        cb.Put((Flavors.Text, "c"), (Flavors.Html, "<b>c</b>")); h.Record(cb);
        t.Yes("repeat is merged", h.Texts() == "c,b,a" && h.Clips()[0].Html != null);
        t.Check("formatting kept without the clipboard's header", Encoding.UTF8.GetString(h.Clips()[0].Html!), "<html><body>\r\n<!--StartFragment--><b>c</b><!--EndFragment-->\r\n</body></html>");
        // The Windows marks for a password, and this app's own mark, in place of the Mac's concealed, transient and auto-generated types.
        foreach (var (n, f) in new[] { ("password", Flavors.ExcludeFromMonitors), ("password marked for Windows' own history", Flavors.CanIncludeInHistory), ("password, older mark", Flavors.ViewerIgnore), ("own output", Flavors.Marker) })
        {
            cb.Put((Flavors.Text, "x"), (f, "")); t.Yes($"{n} not kept", !h.Record(cb));
        }
        // Deliberately different: asking only to stay off the cloud clipboard is common and says nothing about passwords.
        cb.Put((Flavors.Text, "local only"), (Flavors.CanUploadToCloud, "")); t.Yes("no cloud is not a password", h.Record(cb)); h.Delete(h.Latest!.Value);
        cb.PutBytes((Flavors.Text, Flavors.EncodeText("history is fine")), (Flavors.CanIncludeInHistory, new byte[] { 1, 0, 0, 0 })); t.Yes("allowed in history is not a password", h.Record(cb)); h.Delete(h.Latest!.Value);
        cb.Put((Flavors.Text, " \n ")); t.Yes("blank not kept", !h.Record(cb));
        cb.Put((Flavors.Text, new string('x', 50_001))); t.Yes("large not kept", !h.Record(cb));
        h.Options = h.Options with { Passwords = Passwords.Always, AllowBlank = true };
        cb.Put((Flavors.Text, "pw"), (Flavors.ExcludeFromMonitors, "")); t.Yes("option keeps password", h.Record(cb));
        cb.Put((Flavors.Text, " ")); t.Yes("option keeps blank", h.Record(cb));
        h.Delete(h.Clips()[0].Id); h.Delete(h.Clips()[0].Id); t.Check("delete", h.Texts(), "c,b,a");
        h.Step(-1); t.Check("stops at top", $"{h.Position}", "0");
        h.Step(10); t.Check("stops at end", $"{h.Position}", "2");
        h.Options = h.Options with { Wraps = true }; h.Step(1); t.Check("wraps down", $"{h.Position}", "0"); h.Step(-1); t.Check("wraps up", $"{h.Position}", "2");
        h.Used(h.Clips()[2].Id); t.Check("no move by default", h.Texts(), "c,b,a");
        h.Options = h.Options with { MoveUsedToTop = true }; h.Used(h.Clips()[2].Id); t.Yes("used moves to top", h.Texts() == "a,c,b" && h.Position == 0);
        h.Options = h.Options with { NewestFirst = false }; h.GoTo(1); h.Add(new Clip("n")); t.Check("stays on last used", h.Current!.Text, "c");
        h.GoTo(3); h.Delete(h.Clips()[3].Id); t.Check("delete last", h.Current!.Text, "c");
        using (var again = new History(hf)) t.Check("saved", again.Texts(), "n,a,c");
        // Where the Mac checks import two copies from Jumpcut, two older copies are added the same way: below everything else.
        t.Yes("older copies go underneath", h.Seed([new Clip("j1"), new Clip("j2")]) && h.Texts() == "n,a,c,j1,j2");
        for (int i = 0; i < 120; i++) h.Add(new Clip($"{i}"));
        t.Check("no limit", $"{h.Clips().Count}", "125"); h.Options = h.Options with { Limit = 12 }; t.Check("lower limit", $"{h.Clips().Count}", "12");
        t.Check("newest kept", h.Clips()[0].Text, "119");
        h.Options = h.Options with { Save = false }; t.Check("history survives turning saving off", $"{h.Clips().Count}", "12"); t.Yes("turning saving off erases the file", !File.Exists(hf));
        h.Options = h.Options with { Save = true };
        using (var again = new History(hf)) t.Check("and on again", $"{again.Count}", "12");
        h.Clear(); t.Yes("clear", h.Clips().Count == 0 && h.Current == null); h.Step(1); h.Delete(999);
        t.Check("title", new Clip("\n  " + new string('y', 50) + "\nz").Title, new string('y', 40) + "…");
        t.Check("title of a Windows line", new Clip("one\r\ntwo").Title, "one");

        // Formatting, search, damage
        h.Add(new Clip("50% off_now \\ Zoë\nline", "<b>x</b>".Utf8(), "{\\rtf1}".Utf8()));
        h.Add(new Clip("other line")); h.Add(new Clip("it's \"quoted\"; DROP TABLE clips"));
        t.Yes("formatting round trip", h.ClipAt(2)!.Html!.SequenceEqual("<b>x</b>".Utf8()) && h.ClipAt(2)!.Rtf != null);
        int Found(string q) => h.Search(q).Count;
        t.Check("search", string.Join(",", new[] { "LINE", "line off", "50%", "%", "_", "\\", "Zoë", "quoted\";", "zzz", "" }.Select(Found)), "2,1,1,1,1,1,1,1,0,3");
        h.Dispose();
        var f2 = dir.File("up/history.db");
        Directory.CreateDirectory(Path.GetDirectoryName(f2)!);
        File.WriteAllText(f2, "not a database, just some text that is long enough to be read");
        using (var up = new History(f2)) up.Add(new Clip("ok"));
        using (var up = new History(f2)) t.Yes("damaged file set aside", up.Count == 1 && File.Exists(f2 + ".damaged"));
    });

    [Fact]
    public void Pictures_files_colors_links_and_pins() => Checks.Run(t =>
    {
        using var dir = new TempFolder();
        var cb = new FakeClipboard();
        var m = new History(dir.File("media.db"), pictures: new FakePictures());
        byte[] red = TestPng.Make(900, 600, 200), blue = TestPng.Make(901, 600, 90);
        cb.PutBytes((Flavors.Png, red)); t.Yes("picture kept", m.Record(cb, "mspaint"));
        Clip c = m.ClipAt(0)!, whole = m.ClipWithId(c.Id)!;
        t.Check("picture card", $"{c.Kind} {c.Text} {c.App ?? "-"}", "Image Picture 900 × 600 mspaint");
        t.Yes("picture intact, small version made", whole.Image!.SequenceEqual(red) && Png.Size(m.Thumb(c.Id)!) == (480, 320));
        // Most Windows apps copy a picture as a bitmap, where Mac apps use TIFF.
        cb.PutBytes((Flavors.Dib, FakePictures.Dib(blue))); t.Yes("bitmap kept", m.Record(cb) && m.ClipAt(0)!.Text == "Picture 901 × 600");
        cb.PutBytes((Flavors.Png, red)); m.Record(cb); t.Check("same picture moves up", m.Texts(), "Picture 900 × 600,Picture 901 × 600");
        cb.PutBytes((Flavors.Png, blue), (Flavors.Text, Flavors.EncodeText("https://a.b/c.png"))); m.Record(cb); t.Yes("browser picture is a picture", m.ClipAt(0)!.Kind == ClipKind.Image);
        cb.PutBytes((Flavors.Png, blue), (Flavors.Text, Flavors.EncodeText("cell text"))); m.Record(cb); t.Yes("text with a picture stays text", m.ClipAt(0)!.Kind == ClipKind.Text);
        cb.PutBytes((Flavors.Png, red), (Flavors.ExcludeFromMonitors, new byte[] { 0 })); t.Yes("secret picture not kept", !m.Record(cb));
        cb.PutBytes((Flavors.Png, "junk"u8.ToArray())); t.Yes("broken picture not kept", !m.Record(cb));

        string doc = dir.File("a b.txt"), folder = dir.File("My Folder");
        File.WriteAllText(doc, "x"); Directory.CreateDirectory(folder);
        cb.PutBytes((Flavors.Files, HDrop.Encode([doc, folder]))); m.Record(cb);
        var fc = m.ClipAt(0)!;
        t.Check("files", $"{fc.Kind} {fc.Title}", "Files a b.txt and 1 more");
        t.Yes("file places survive, folders marked", fc.Files.SequenceEqual([doc, folder + Path.DirectorySeparatorChar]));
        var wm = new Watcher(cb, "word", _ => Format.Word, new FakePictures());
        wm.Place(fc); t.Yes("files go back as files", cb.Files().SequenceEqual([doc, folder]) && cb.Has(Flavors.DropEffect));
        wm.Place(whole); t.Yes("picture goes back unchanged", cb.Data(Flavors.Png)!.SequenceEqual(red) && cb.Has(Flavors.Dib));
        wm.Place(new Clip("- a\n- b", "<ul><li>a</ul>".Utf8()), plain: true);
        t.Yes("plain has no formatting, even for word", cb.Text() == "- a\n- b" && !cb.Has(Flavors.Html) && !cb.Has(Flavors.Rtf));
        wm.Activated("mail"); wm.Activated("word"); t.Yes("plain stays plain", !cb.Has(Flavors.Rtf));

        t.Check("colors", string.Concat(new[] { "#fff", "#1A2B3C", "1a2b3c", "#11223344", "235442", "facade", "#12345", "red", "#fff x" }.Select(s => new Clip(s).Color == null ? "0" : "1")), "111100000");
        t.Check("color value", string.Join(", ", new Clip("#FF000080").Color!.Select(v => (int)(v * 255))), "255, 0, 0, 128");
        t.Check("links", string.Concat(new[] { "https://a.b/c?d=1", " http://x.y ", "a.b", "see https://a.b", "file:///x", "https://", "mailto:a@b.c" }.Select(s => new Clip(s).Link == null ? "0" : "1")), "1100000");

        m.Options = m.Options with { Media = false }; cb.PutBytes((Flavors.Png, TestPng.Make(50, 50, 9))); t.Yes("pictures can be turned off", !m.Record(cb)); m.Options = m.Options with { Media = true };
        m.Clear(); foreach (var s in new[] { "one", "two", "three", "four" }) m.Add(new Clip(s));
        long one = m.Clips()[3].Id, three = m.Clips()[1].Id;
        m.Pin(three, true); m.Pin(one, true);
        string Order() => string.Join(",", m.Search("").Select(x => x.Text));
        t.Check("pins first, in pin order", Order(), "three,one,four,two"); t.Check("search keeps pins first", string.Join(",", m.Search("o").Select(x => x.Text)), "one,four,two");
        m.Options = m.Options with { Limit = 1 }; t.Check("limit spares pins", Order(), "three,one,four"); m.Options = m.Options with { Limit = 0 };
        m.Clear(); t.Check("clear spares pins", Order(), "three,one"); m.Pin(three, false); t.Check("unpin", Order(), "one,three");
        m.Add(new Clip("x")); m.Add(new Clip("three")); t.Check("old copy moves up", m.Texts(), "three,x,one");
        m.Clear(pinnedToo: true); t.Check("clear everything", $"{m.Count}", "0");
        m.Add(new Clip(new string('é', 5000))); t.Yes("lists are shortened, items aren't", m.Search("")[0].Text.Length == 1500 && m.Search("")[0].Length == 5000 && m.ClipAt(0)!.Text.Length == 5000);
        m.Dispose();
    });

    [Fact]
    public void Passwords_stay_in_memory() => Checks.Run(t =>
    {
        using var dir = new TempFolder();
        var f = dir.File("pw.db");
        var cb = new FakeClipboard();
        using var p = new History(f, new HistoryOptions { Passwords = Passwords.Once });
        string Names() => string.Join(",", p.Search("").Select(c => c.Title));
        p.Add(new Clip("before")); cb.Put((Flavors.Text, "hunter2-UNIQUE"), (Flavors.ExcludeFromMonitors, ""), (Flavors.CanIncludeInHistory, ""), (Flavors.CanUploadToCloud, ""));
        t.Yes("password kept for now", p.Record(cb, "keepass")); var id = p.Latest!.Value;
        Thread.Sleep(20); p.Add(new Clip("after"));
        t.Check("listed by time, by name only", Names(), "after,Password,before");
        t.Yes("text not in lists", p.Search("").All(c => !c.Text.Contains("hunter2")) && p.Search("hunter2").Count == 0 && p.Search("passw").Count == 1);
        t.Yes("but there when chosen", p.ClipWithId(id)?.Text == "hunter2-UNIQUE" && p.IsSecret(id) && p.Count == 2);
        t.Yes("never on disk", !Directory.GetFiles(dir.Path).Any(file => Bytes(file).AsSpan().IndexOf("hunter2"u8) >= 0));
        var wp = new Watcher(cb, "word", _ => Format.Word);
        wp.Place(p.ClipWithId(id)!);
        t.Yes("goes back marked as a password", cb.Text() == "hunter2-UNIQUE" && cb.Has(Flavors.ExcludeFromMonitors) && cb.Has(Flavors.CanIncludeInHistory) && cb.Has(Flavors.CanUploadToCloud) && !cb.Has(Flavors.Rtf));
        var n = wp.ChangeCount; wp.ForgetIfUnchangedSince(n - 1); t.Yes("newer copy is left alone", cb.Text() != null);
        wp.ForgetIfUnchangedSince(n); p.Delete(id); t.Yes("gone after use", cb.Text() == null && Names() == "after,before" && !p.IsSecret(id));
        cb.Put((Flavors.Text, "plainpw")); p.Record(cb, secret: true); t.Yes("password app without a mark", p.IsSecret(p.Latest));
        t.Yes("not old enough", p.ExpireSecrets(60).Count == 0); t.Check("expires", $"{p.ExpireSecrets(-1).Count} {Names()}", "1 after,before");
        cb.Put((Flavors.Text, "x1"), (Flavors.ExcludeFromMonitors, "")); p.Record(cb); p.Clear(); t.Yes("clear drops passwords", p.Search("").Count == 0);
        p.Options = p.Options with { Passwords = Passwords.Never }; t.Yes("never keep", !p.Record(cb));
    });

    [Fact]
    public void Words_in_pictures() => Checks.Run(t =>
    {
        // Reading the words is Windows' work and is tested there. This is what the history does with them.
        t.Check("languages the recogniser can read, in the user's order", string.Join(",", PictureText.Usable(["fr-CA", "en-GB", "xx-XX", "en-AU", "de-DE"], ["en-US", "fr-FR", "de-DE"])), "fr-FR,en-US,de-DE");
        t.Yes("which pictures are worth reading", PictureText.WorthReading(TestPng.Make(900, 60, 255)) && !PictureText.WorthReading(TestPng.Make(4, 4, 0)) && !PictureText.WorthReading("junk"u8.ToArray()));
        using var dir = new TempFolder();
        var f = dir.File("words.db");
        byte[] shot = TestPng.Make(900, 300, 255), empty = TestPng.Make(900, 60, 255);
        const string read = "Quarterly invoice 4471\nDue on Thursday";
        var o = new History(f, pictures: new FakePictures());
        o.Add(new Clip("an invoice in words")); o.Add(Clip.FromImage(shot)!); o.Add(Clip.FromImage(empty)!);
        long blank = o.ClipAt(0)!.Id, id = o.ClipAt(1)!.Id;
        t.Yes("not found before it is read", o.Search("quarterly").Count == 0 && o.ClipWithId(id)!.Words == null);
        t.Check("unread pictures, newest first", string.Join(",", o.Unread(9)), $"{blank},{id}");
        o.SetWords(id, read); o.SetWords(blank, "");
        var hit = o.Search("thursday QUARTERLY");
        t.Yes("found by its words", hit.Count == 1 && hit[0].Id == id && hit[0].Kind == ClipKind.Image && o.Search("invoice").Count == 2 && o.Search("4471 zzz").Count == 0);
        t.Check("named by its first line", $"{hit[0].Title} | {o.ClipWithId(blank)!.Title}", "Picture: Quarterly invoice 4471 | Picture 900 × 60");
        t.Yes("nothing is read twice", o.Unread(9).Count == 0 && o.ClipWithId(blank)!.Words == "");
        o.Dispose(); o = new History(f, pictures: new FakePictures());
        t.Yes("words are saved with the history", o.Search("quarterly").FirstOrDefault()?.Id == id && o.ClipWithId(id)!.Words == read && o.ClipWithId(id)!.Image!.SequenceEqual(shot) && o.Unread(9).Count == 0);
        o.Add(Clip.FromImage(shot)!); t.Yes("copying it again keeps its words", o.Count == 3 && o.ClipAt(0)!.Words == read);
        var cb = new FakeClipboard();
        var wt = new Watcher(cb, "word", _ => Format.Word);
        wt.Place(new Clip(o.ClipWithId(id)!.Words!), plain: true); t.Check("its text goes out as plain text", cb.Text() ?? "", read);
        o.Dispose();
    });

    /// The Mac and Windows versions keep the same table, so a history from an early Mac version is the test of what older files look like.
    [Fact]
    public void Older_histories_open() => Checks.Run(t =>
    {
        using var dir = new TempFolder();
        var f = dir.File("v13.db");
        Sql(f, "CREATE TABLE clips(id INTEGER PRIMARY KEY AUTOINCREMENT, ord INTEGER NOT NULL, at REAL, text TEXT NOT NULL, html BLOB, rtf BLOB); CREATE UNIQUE INDEX clips_ord ON clips(ord); INSERT INTO clips(ord, at, text) VALUES (1, 5, 'old'), (2, 6, 'newer')");
        using (var o = new History(f))
        {
            o.Add(new Clip("z"));
            t.Yes("0.1.2 history carried over", o.Search("").Select(c => c.Text).SequenceEqual(["z", "newer", "old"]) && o.ClipAt(2)!.Kind == ClipKind.Text && o.ClipAt(2)!.Date == DateTime.UnixEpoch.AddSeconds(5));
            t.Yes("and gains what later versions add", o.ClipAt(2)!.Words == null && o.Search("old").Count == 1 && o.Unread(9).Count == 0);
        }
        Sql(f, "INSERT INTO clips(ord, at, text, html, rtf) VALUES (9, 1, 'q', NULL, NULL)");

        var g = dir.File("v15.db");
        Sql(g, "CREATE TABLE clips(id INTEGER PRIMARY KEY AUTOINCREMENT, ord INTEGER NOT NULL, at REAL, text TEXT NOT NULL, html BLOB, rtf BLOB, kind INTEGER NOT NULL DEFAULT 0, app TEXT, pin INTEGER, thumb BLOB, data BLOB, page TEXT); CREATE UNIQUE INDEX clips_ord ON clips(ord); CREATE INDEX clips_pin ON clips(pin) WHERE pin IS NOT NULL; INSERT INTO clips(ord, at, text, pin) VALUES (1, 5, 'kept', 1), (2, 6, 'plain', NULL), (3, 7, 'also kept', 2)");
        using (var o = new History(g))
        {
            t.Check("0.1.5 pins carried over, unnamed", string.Join(" ", o.Search("").Select(c => $"{c.Text}:{c.Pinned}:{c.Name ?? "-"}")), "kept:True:- also kept:True:- plain:False:-");
            o.Rename(o.Search("")[0].Id, "Old pin"); t.Check("and can be named", string.Concat(o.Search("old pin").Select(c => c.Text)), "kept");
        }
        Sql(g, "INSERT INTO clips(ord, at, text, pin) VALUES (9, 1, 'q', 3)");
    });

    [Fact]
    public void Snippets() => Checks.Run(t =>
    {
        using var dir = new TempFolder();
        var f = dir.File("snip.db");
        var s = new History(f);
        string Names(string q = "") => string.Join(",", s.Search(q).Select(c => c.Name ?? "-"));
        foreach (var x in new[] { "one", "two", "three" }) s.Add(new Clip(x, $"<b>{x}</b>".Utf8()));
        var sig = s.AddSnippet(" Sign-off ", "Best,\n\n- **Sam**\n- Acme")!.Value;
        t.Check("a new snippet is pinned, named and in front", $"{Names()} {s.Search("")[0].Pinned} {s.PinnedCount}", "Sign-off,-,-,- True 1");
        t.Check("found by name, by words, and by both", $"{s.Search("sign-OFF").Count}{s.Search("acme").Count}{s.Search("sign acme").Count}{s.Search("zzz").Count}", "1110");
        t.Yes("the plain list finds it by name too", s.Search("sign", pinsFirst: false).Select(c => c.Name).SequenceEqual(["Sign-off"]));
        t.Yes("nothing to add without text", s.AddSnippet("empty", "") == null);
        var two = s.Search("two")[0].Id;
        s.Rename(two, "Second"); t.Yes("naming a copy pins it and keeps its formatting", s.ClipWithId(two)!.Pinned && s.ClipWithId(two)!.Html != null && Names() == "Sign-off,Second,-,-");
        s.SetText(two, "two, reworded"); var c2 = s.ClipWithId(two)!;
        t.Check("rewording keeps the name and drops the old formatting", $"{c2.Text} {c2.Name ?? "-"} {c2.Html == null}", "two, reworded Second True");
        t.Check("title is the name", $"{c2.Title}|{c2.FirstLine(40)}", "Second|two, reworded");
        s.Options = s.Options with { Limit = 1 }; t.Check("the limit spares snippets", Names(), "Sign-off,Second,-"); s.Options = s.Options with { Limit = 0 };
        for (int i = 0; i < 5; i++) s.Add(new Clip($"later {i}"));
        s.Clear(); t.Check("clearing spares snippets", $"{Names()} {s.Count}", "Sign-off,Second 2");
        s.Dispose(); s = new History(f);
        t.Check("still there after reopening", $"{Names()} {s.ClipWithId(sig)!.Text.StartsWith("Best,")} {s.Search("")[0].Pinned}", "Sign-off,Second True True");
        s.Rename(two, ""); t.Yes("an empty name takes the name off, not the pin", s.ClipWithId(two)!.Name == null && s.ClipWithId(two)!.Pinned);
        s.Pin(sig, false); t.Yes("unpinned, it keeps its name but the limit applies again", s.ClipWithId(sig)!.Name == "Sign-off" && !s.ClipWithId(sig)!.Pinned);
        s.Rename(sig, "Sign-off");
        // Pasting one goes through the same rules as any copy.
        var cb = new FakeClipboard();
        var ws = new Watcher(cb, "word", app => app switch { "word" => Format.Word, "mail" => Format.Rich, _ => Format.Original });
        ws.Place(s.ClipWithId(sig)!); t.Yes("pastes into word as a real list", ws.Converted && cb.Rtf!.Contains("\\ls1"));
        ws.Activated("mail"); t.Yes("and into mail as rich text", ws.Session.Current == Format.Rich && cb.Fragment!.Contains("<li><strong>Sam</strong></li>"));
        ws.Activated("terminal"); t.Check("and untouched where there is no rule", cb.Text()!, "Best,\n\n- **Sam**\n- Acme");
        s.Delete(sig); t.Check("deleting is the way to remove one", Names(), "-");
        s.Dispose();
    });

    private sealed class RefusingKeys(bool onLoad) : IKeyStore
    {
        public byte[]? Load() => onLoad ? throw new CryptographicException("no") : null;
        public void Save(byte[] key) => throw new CryptographicException("no");
    }

    [Fact]
    public void Encrypted_on_disk() => Checks.Run(t =>
    {
        using var dir = new TempFolder();
        string e = dir.File("enc"), f = Path.Combine(e, "history.encrypted");
        List<string> Files(string? d = null) => Directory.Exists(d ?? e) ? Directory.GetFiles(d ?? e).Select(Path.GetFileName).OfType<string>().Order(StringComparer.Ordinal).ToList() : [];
        // Whether any file in the folder holds these bytes as they are.
        bool OnDisk(string s) => Files().Any(n => Bytes(Path.Combine(e, n)).AsSpan().IndexOf(Encoding.UTF8.GetBytes(s)) >= 0);
        string Texts(History h) => string.Join(",", h.Search("").Select(c => (c.Pinned ? "*" : "") + (c.Text.Length > 12 ? c.Text[..12] : c.Text)));

        var keys = new MemoryKeys();
        var pic = TestPng.Make(700, 700, 1, noise: true);
        var h = new History(f, keys: keys, pictures: new FakePictures());
        h.Add(new Clip("ENCMARK first", "<b>ENCMARK html</b>".Utf8(), "{\\rtf1 ENCMARK}".Utf8()));
        h.Add(Clip.FromImage(pic)!); var picId = h.Latest!.Value;
        h.Add(Clip.FromFiles(["C:\\Users\\x\\ENCMARK.txt"]));
        h.Add(new Clip("https://encmark.example/a")); h.SetPage(h.Latest!.Value, "ENCMARK title", pic);
        h.Add(new Clip("ENCMARK last")); h.Pin(h.Latest!.Value, true); h.Pin(picId, true);
        var before = Texts(h);
        t.Yes("a key was made and kept", keys.Load() is { Length: 32 } && h.Trouble == null);
        t.Yes("nothing readable on disk", !OnDisk("ENCMARK") && !OnDisk("encmark") && !OnDisk("SQLite format 3") && !OnDisk("clips") && !OnDisk("CREATE TABLE"));
        h.Dispose(); h = new History(f, keys: keys, pictures: new FakePictures());
        t.Check("same again next time", Texts(h), before);
        var p = h.Search("").First(c => c.Kind == ClipKind.Image);
        t.Yes("picture, its small version and formatting intact", h.ClipWithId(p.Id)!.Image!.SequenceEqual(pic) && h.Thumb(p.Id) != null
            && h.ClipWithId(h.Search("first")[0].Id)!.Html!.SequenceEqual("<b>ENCMARK html</b>".Utf8()));
        t.Yes("link's title intact", h.Search("encmark title").Count == 1);
        t.Check("one file", string.Join(",", Files()), "history.encrypted");

        // Everyday use, through the encryption.
        for (int i = 0; i < 300; i++) h.Add(new Clip($"ENCMARK copy {i} " + new string('x', i * 7)));
        foreach (var c in h.Search("copy 1", 50)) h.Delete(c.Id);
        h.Options = h.Options with { Limit = 100 }; h.Options = h.Options with { Limit = 0 };
        t.Check("adding, deleting and trimming", $"{h.Count} {h.Search("ENCMARK copy 299").Count} {h.PinnedCount}", "102 1 2");
        h.Clear(); t.Yes("clearing, pins kept", h.Count == 2 && Texts(h).StartsWith("*ENCMARK last,*Picture"));
        h.Add(new Clip("ENCMARK kept"));
        t.Yes("none of it readable on disk", !OnDisk("ENCMARK") && Files().SequenceEqual(["history.encrypted"]));

        // A small change must not rewrite a big picture.
        h.Add(Clip.FromImage(TestPng.Make(1000, 1000, 2, noise: true))!);
        var was = Bytes(f);
        h.Add(new Clip("one more")); h.Pin(h.Latest!.Value, true);
        var now = Bytes(f);
        const int page = 4096;
        int changed = Enumerable.Range(0, Math.Max(was.Length, now.Length) / page + 1).Count(i =>
            !was.AsSpan(Math.Min(i * page, was.Length), Math.Clamp(was.Length - i * page, 0, page)).SequenceEqual(now.AsSpan(Math.Min(i * page, now.Length), Math.Clamp(now.Length - i * page, 0, page))));
        output.WriteLine($"a small change rewrote {changed} of {now.Length / page} pages");
        t.Yes("small change, small write", was.Length > 3_000_000 && changed < 12);
        var full = Texts(h); h.Dispose();
        var good = File.ReadAllBytes(f);

        // The key can't be had: nothing on disk is touched, and nothing is saved.
        foreach (var (name, k) in new (string, IKeyStore)[] { ("refused", new RefusingKeys(true)), ("can't keep a new key", new RefusingKeys(false)) })
        {
            h = new History(f, keys: k); h.Add(new Clip("ENCMARK unsaved"));
            t.Yes($"key {name}: history left alone", h.Trouble == Trouble.IsLocked && h.Count == 1 && h.Bytes == null && Files().SequenceEqual(["history.encrypted"]) && File.ReadAllBytes(f).SequenceEqual(good));
            h.Dispose();
        }

        // The wrong key, no key, or a file someone changed: set aside whole, never deleted, and a new history started.
        string? Aside() => Files().FirstOrDefault(n => n.StartsWith("history.encrypted.unreadable-")) is { } n ? Path.Combine(e, n) : null;
        void Restore() { foreach (var n in Files()) File.Delete(Path.Combine(e, n)); File.WriteAllBytes(f, good); }
        foreach (var (name, k, damage) in new (string, IKeyStore, bool)[] { ("wrong key", new MemoryKeys(RandomNumberGenerator.GetBytes(32)), false), ("missing key", new MemoryKeys(), false), ("changed file", keys, true) })
        {
            if (damage) { var d = (byte[])good.Clone(); d[100] ^= 1; File.WriteAllBytes(f, d); }
            h = new History(f, keys: k);
            var a = Aside();
            t.Yes($"{name}: set aside and reported", a != null && h.Trouble == Trouble.Unreadable(a) && h.Count == 0 && Files().Count == 2);
            t.Yes($"{name}: the file is kept whole", a != null && (damage ? new FileInfo(a).Length == good.Length : File.ReadAllBytes(a).SequenceEqual(good)));
            h.Add(new Clip("fresh start")); h.Dispose(); h = new History(f, keys: k);
            t.Yes($"{name}: new history works and lasts", h.Count == 1 && h.Trouble == null && k.Load() != null);
            h.Dispose();
            if (!damage && a != null)
            {
                // and when the right key is back, so is the history
                var back = Path.Combine(e, "back"); Directory.CreateDirectory(back);
                File.Copy(a, Path.Combine(back, "history.encrypted"), true);
                using var returned = new History(Path.Combine(back, "history.encrypted"), keys: keys);
                t.Check($"{name}: the kept file opens with the right key", Texts(returned), full);
            }
            Restore();
        }
        // Pages can't be moved about either.
        var moved = (byte[])good.Clone(); Array.Copy(good, page, moved, 0, page); File.WriteAllBytes(f, moved);
        h = new History(f, keys: keys); t.Yes("a page in the wrong place is refused", Aside() != null && h.Count == 0); h.Dispose(); Restore();

        // An unencrypted history is never opened with a key: new copies would be written in the clear.
        var plainDir = Path.Combine(e, "plain"); var pf = Path.Combine(plainDir, "history.encrypted");
        using (var plain = new History(pf)) plain.Add(new Clip("PLAINMARK"));
        using (var guarded = new History(pf, keys: keys))
        {
            guarded.Add(new Clip("ENCMARK after plain"));
            t.Yes("a plain file is set aside, not written to", guarded.Trouble is { Locked: false, Aside: not null } && guarded.Count == 1 && !Bytes(pf).AsSpan(0, 15).SequenceEqual("SQLite format 3"u8));
        }
        Directory.Delete(plainDir, true);

        h = new History(f, keys: keys); t.Check("the real one still opens", Texts(h), full);
        File.WriteAllText(Path.Combine(e, "history.encrypted.unreadable-1"), "x");
        h.Options = h.Options with { Save = false }; t.Check("turning saving off removes it all", string.Join(",", Files()), ""); t.Check("and keeps the copies", Texts(h), full);
        h.Options = h.Options with { Save = true }; h.Dispose();
        using (var again = new History(f, keys: keys)) t.Check("and on again", Texts(again), full);
    });

    /// Speed with 100,000 copies, plain and then encrypted. The limits are five times the Mac version's:
    /// a shared build machine is slower than the Mac they were set on, and the point is to catch a query that reads everything.
    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public void Quick_with_100_000_copies(bool encrypted) => Checks.Run(t =>
    {
        using var dir = new TempFolder();
        const int n = 100_000;
        var f = dir.File(encrypted ? "big/history.encrypted" : "big.db");
        IKeyStore? keys = encrypted ? new MemoryKeys() : null;
        using var big = new History(f, keys: keys);
        var filler = string.Concat(Enumerable.Repeat("lorem ipsum dolor ", 15));
        void Ms(string name, double limit, Action work)
        {
            var w = Stopwatch.StartNew(); work(); var d = w.Elapsed.TotalMilliseconds;
            output.WriteLine($"{(encrypted ? "encrypted" : "plain")} {name}: {d:F1} ms");
            t.Yes($"{name} is quick ({d:F0} ms, limit {limit * 5:F0})", d < limit * 5);
        }
        big.Seed(Enumerable.Range(0, n).Select(i => new Clip($"Copy number {i} " + filler)));
        t.Check("holds 100,000", $"{big.Count}", $"{n}");
        var html = string.Concat(Enumerable.Repeat("<p>hello <b>world</b></p>", 400)).Utf8();
        big.Recent(1);      // the first query pays for starting up, which isn't what is being measured
        Ms("new copy", 60, () => big.Add(new Clip("newest", html)));
        Ms("menu", 30, () => big.Recent(10));
        Ms("middle item", 60, () => big.ClipAt(n / 2));
        Ms("oldest item", 30, () => big.ClipAt(n));
        Ms("search, one match", 400, () => t.Check("one match", $"{big.Search("number 99999").Count}", "1"));
        Ms("search, none", 400, () => big.Search("nowhere"));
        Ms("open", 200, () => { using var again = new History(f, keys: keys); _ = again.Count; });
        output.WriteLine($"size: {big.Bytes / 1_000_000} MB");
    });
}
