using DweckPaste.Core;
using Xunit;

namespace DweckPaste.Core.Tests;

/// Ported from the Mac version's PasteCheck.
public class CleanupTests
{
    private static readonly Cleanups Links = new(Trackers: true);
    private static readonly Cleanups Every = new(true, true, true, Quotes.Curly);

    [Fact]
    public void Tracking_parameters() => Checks.Run(t =>
    {
        Func<string, string> strip = Cleanups.WithoutTrackers;
        t.Check("trackers go", strip("https://x.org/a?utm_source=news&id=7&fbclid=AbC#top"), "https://x.org/a?id=7#top");
        t.Check("only trackers", strip("https://x.org/a?utm_source=news&utm_medium=email&gclid=1"), "https://x.org/a");
        t.Check("only trackers, fragment kept", strip("https://x.org/?UTM_Campaign=a#part"), "https://x.org/#part");
        t.Check("order and encoding kept", strip("https://x.org/s?q=a%20b+c&utm_term=x&page=2&&e="), "https://x.org/s?q=a%20b+c&page=2&&e=");
        foreach (var same in new[] { "https://x.org/a?utm=1&utmost=2&my_utm_source=3&utm_=4", "https://x.org/a?ref=home&source=mail&si=abc&id=fbclid&next=utm_source",
            "https://x.org/a?gclid_backup=1&fbclidx=2&xgclid=3", "https://x.org/utm_source=a/fbclid?id=1", "https://x.org/a#section?utm_source=a",
            "https://x.org/a?redirect=https%3A%2F%2Fy.org%2F%3Futm_source%3Da", "ftp://x.org/a?utm_source=a", "mailto:a@b.c?utm_source=a", "utm_source=a&b=2", "https://x.org/a" })
            t.Check($"left alone: {same}", strip(same), same);
        t.Check("links in a sentence", Links.Apply("See https://x.org/a?utm_source=a&b=1, or (https://y.org/?fbclid=2). Then <https://z.org/p?gclid=3>!"),
            "See https://x.org/a?b=1, or (https://y.org/). Then <https://z.org/p>!");
        t.Check("markdown link", Links.Apply("[a](https://x.org/w_(b)?utm_source=a) and https://x.org/?b=(1)&utm_id=2"), "[a](https://x.org/w_(b)) and https://x.org/?b=(1)");
        const string fenced = "Run:\n```\ncurl \"https://x.org/a?utm_source=a\" “x”\u00A0\n\n\n\n```\nand `https://x.org/?utm_source=b` or https://x.org/?utm_source=c";
        t.Check("code keeps its links", Links.Apply(fenced), fenced.Replace("?utm_source=c", ""));
        t.Check("unclosed code block is all code", Links.Apply("```\nhttps://x.org/?utm_source=a"), "```\nhttps://x.org/?utm_source=a");
        t.Check("tildes and longer fences", Links.Apply("~~~~\nhttps://x.org/?gclid=1\n~~~\nhttps://x.org/?gclid=2\n~~~~\nhttps://x.org/?gclid=3"), "~~~~\nhttps://x.org/?gclid=1\n~~~\nhttps://x.org/?gclid=2\n~~~~\nhttps://x.org/");
    });

    [Fact]
    public void Invisible_characters() => Checks.Run(t =>
    {
        var unseen = new Cleanups(Invisibles: true);
        t.Check("zero-width and non-breaking", unseen.Apply("a\u200Bb\uFEFF c\u00A0d\u202Fe\u2060f\u00ADg\u200Dh"), "ab c d efgh");
        foreach (var same in new[] { "👩\u200D💻 and 👨\u200D👩\u200D👧", "می\u200Cخواهم", "क्\u200Dष", "tab\there  two  spaces\n\nline", "em\u2003space and ideographic\u3000space" })
            t.Check($"left alone: {same}", unseen.Apply(same), same);
        t.Check("code keeps them", unseen.Apply("x\u00A0y `a\u00A0b` ``c\u200B`d``\n```\ne\u00A0f\n```"), "x y `a\u00A0b` ``c\u200B`d``\n```\ne\u00A0f\n```");
    });

    [Fact]
    public void Quotes_either_way() => Checks.Run(t =>
    {
        t.Check("straighten", new Cleanups(Quotes: Quotes.Straight).Apply("“It’s” ‘so’ „low“ «kept» 5′ 2″"), "\"It's\" 'so' \"low\" «kept» 5′ 2″");
        t.Check("curl", new Cleanups(Quotes: Quotes.Curly).Apply("\"It's\" a 'test' (\"x\") \"'nested'\" rock 'n' roll—\"dash\""), "“It’s” a ‘test’ (“x”) “‘nested’” rock ‘n’ roll—“dash”");
        const string codeQuotes = "Say \"hi\" with `print(\"hi\")`:\n```py\nprint(\"it's\")\n```\n“done”";
        t.Check("curl leaves code", new Cleanups(Quotes: Quotes.Curly).Apply(codeQuotes), "Say “hi” with `print(\"hi\")`:\n```py\nprint(\"it's\")\n```\n“done”");
        t.Check("straighten leaves code", new Cleanups(Quotes: Quotes.Straight).Apply("“a” `“b”`\n```\n‘c’\n```"), "\"a\" `“b”`\n```\n‘c’\n```");
        t.Check("already curly stays", new Cleanups(Quotes: Quotes.Curly).Apply("“It’s”"), "“It’s”");
    });

    [Fact]
    public void Blank_space() => Checks.Run(t =>
    {
        var tidy = new Cleanups(Spacing: true);
        t.Check("trim and collapse", tidy.Apply("\n\n  Hello  there \n\n\n \t\nNext\n\nLast  \n\n"), "Hello  there \n\nNext\n\nLast");
        t.Check("code block spacing kept", tidy.Apply("a\n\n\n```\nx\n\n\n  y  \n```\n\n\n"), "a\n\n```\nx\n\n\n  y  \n```");
        t.Check("indented block keeps its shape", tidy.Apply("\n    one\n    two\n"), "    one\n    two");
        t.Check("single line", tidy.Apply("  one  "), "one");
        t.Check("only blank", tidy.Apply(" \n\t\n"), "");
        t.Check("inner spaces and single blank lines stay", tidy.Apply("a  b\n\n  c\nd"), "a  b\n\n  c\nd");
        t.Check("nothing asked, nothing done", Cleanups.None.Apply(" “a”\u00A0https://x.org/?utm_source=a\n\n\n"), " “a”\u00A0https://x.org/?utm_source=a\n\n\n");
        t.Yes("standard is the two safe ones", Cleanups.Standard == new Cleanups(Trackers: true, Invisibles: true));
        // Windows only: text copied here ends its lines with CR LF, which must come out the other side.
        t.Check("windows line endings kept", tidy.Apply("\r\n  Hello \r\n\r\n\r\n\r\nNext  \r\n"), "Hello \r\n\r\nNext");
        t.Check("windows line endings in code", Links.Apply("```\r\nhttps://x.org/?gclid=1\r\n```\r\nhttps://x.org/?gclid=2"), "```\r\nhttps://x.org/?gclid=1\r\n```\r\nhttps://x.org/");
    });

    [Fact]
    public void Understood_copies_and_html() => Checks.Run(t =>
    {
        // The readers already turn non-breaking spaces into ordinary ones, so code is checked with a zero-width space.
        var rich = Markdown.Parse("# \"Plan\"\u200B\n\nSee [the\u00A0site](https://x.org/?utm_source=a&p=1) and `\"code\"\u200Bx` then **\"bold\"** https://y.org/?fbclid=1\n\n- it's\n\n```\n\"q\" https://x.org/?utm_source=a\u200B\n```");
        t.Check("blocks", TextOut.Markdown(Every.Apply(rich)), "# “Plan”\n\nSee [the site](https://x.org/?p=1) and `\"code\"\u200Bx` then **“bold”** https://y.org/\n\n- it’s\n\n```\n\"q\" https://x.org/?utm_source=a\u200B\n```");
        t.Check("blocks untouched without clean-ups", TextOut.Markdown(Cleanups.None.Apply(rich)), TextOut.Markdown(rich));
        t.Check("table and quote", TextOut.Markdown(Every.Apply(Markdown.Parse("> \"a\"\n\n| \"h\" |\n|---|\n| x\u00A0y |"))), "> “a”\n\n| “h” |\n| --- |\n| x y |");
        const string page = "<meta charset='utf-8'><p style=\"color:red\" title='a > b'>Tom&nbsp;&amp; \"Jerry\" &eacute;&#8203; <a class=x href=\"https://x.org/?utm_source=a&amp;p=1\">go&nbsp;now</a></p><!-- \"c\"&nbsp; --><pre>\"p\"&nbsp;https://x.org/?utm_source=a</pre><p><code>&nbsp;\"c\"</code> it's</p><style>p::before { content: \"x\" }</style>";
        t.Check("html", Every.ApplyHtml(page), "<meta charset='utf-8'><p style=\"color:red\" title='a > b'>Tom &amp; &#8220;Jerry&#8221; &eacute; <a class=x href=\"https://x.org/?p=1\">go now</a></p><!-- \"c\"&nbsp; --><pre>\"p\"&nbsp;https://x.org/?utm_source=a</pre><p><code>&nbsp;\"c\"</code> it&#8217;s</p><style>p::before { content: \"x\" }</style>");
        t.Check("html left alone when clean", Every.ApplyHtml("<p>Caf&eacute; &copy; 2026 &amp; <b>on</b></p>"), "<p>Caf&eacute; &copy; 2026 &amp; <b>on</b></p>");
        t.Check("html links only", Links.ApplyHtml("<a href='https://x.org/?gclid=1'>“x”&nbsp;https://x.org/?a=1&amp;gclid=2</a>"), "<a href='https://x.org/'>&#8220;x&#8221;&#160;https://x.org/?a=1</a>");
    });

    [Fact]
    public void On_the_clipboard() => Checks.Run(t =>
    {
        var cb = new FakeClipboard();
        string Text() => cb.Text() ?? "nil";
        var tidyWith = Cleanups.Standard;
        var cw = new Watcher(cb, "chat", app => app switch { "word" => Format.Word, "notes" => Format.Markdown, _ => Format.Original });
        cw.CleanupsFor = (_, origin) => origin == "passwords" ? Cleanups.None : tidyWith;
        const string dirty = "See\u00A0https://x.org/?utm_source=a\u200B";
        cb.Put((Flavors.Text, dirty)); cw.Activated("terminal");
        t.Check("tidied for an app without a rule", Text(), "See https://x.org/"); t.Yes("counts as changed", cw.Converted && cw.Session.Current == Format.Original);
        t.Yes("marked as this app's own, and kept out of other clipboard histories", cb.Has(Flavors.Marker) && cb.Has(Flavors.ExcludeFromMonitors) && cb.Has(Flavors.CanIncludeInHistory));
        cw.Activated("chat"); t.Check("exact again where it was copied", Text(), dirty); t.Yes("and not marked as changed", !cw.Converted && !cb.Has(Flavors.Marker));
        cw.Activated("terminal"); cw.RestoreNow(); t.Check("restore gives the copy back", Text(), dirty);
        cb.Put((Flavors.Text, "Nothing to do")); var before = cb.ChangeCount; cw.Activated("terminal"); cw.Activated("mail"); t.Yes("clean copy is not rewritten", cb.ChangeCount == before && !cw.Converted);
        cb.Put((Flavors.Text, "- one\u00A0“a”\n- https://x.org/?fbclid=1")); cw.Activated("notes");
        // Converted text is written with Windows line endings, where the Mac version writes a bare line break.
        t.Check("tidied before converting", Text(), "- one “a”\r\n- https://x.org/");
        tidyWith = new Cleanups(Quotes: Quotes.Straight); cw.Activated("terminal"); t.Check("each app gets its own clean-ups", Text(), "- one\u00A0\"a\"\n- https://x.org/?fbclid=1");
        tidyWith = Cleanups.None; cw.Activated("mail"); t.Check("none asked, exact copy", Text(), "- one\u00A0“a”\n- https://x.org/?fbclid=1"); tidyWith = Cleanups.Standard;
        cb.Put((Flavors.Text, "a\u00A0b"), (Flavors.Html, "<p>a&nbsp;<b>b</b></p>"), (Flavors.Rtf, "{\\rtf1 a b}")); cw.Activated("terminal");
        t.Check("rich copy keeps its formatting", $"{Text()}|{cb.Fragment}|{cb.Rtf}", "a b|<p>a <b>b</b></p>|{\\rtf1 a b}");
        cb.Put((Flavors.Text, "pw\u00A01\u200B"), (Flavors.ExcludeFromMonitors, "")); cw.Activated("mail"); t.Yes("password untouched", Text() == "pw\u00A01\u200B" && !cw.Converted);
        cw.Activated("passwords"); cb.Put((Flavors.Text, "pw\u00A02")); cw.NoticeCopy(); cw.Activated("terminal"); t.Check("password app's copy untouched", Text(), "pw\u00A02");
        cw.Activated("chat"); cb.Put((Flavors.Text, "x\u00A0y"), (Flavors.Html, "<html xmlns:o=\"urn:schemas-microsoft-com:office:office\"><p>x&nbsp;y</p>")); cw.Activated("terminal"); t.Check("office copy untouched", Text(), "x\u00A0y");
        cb.Put((Flavors.Text, "C:\\tmp\\a\u00A0b"), (Flavors.Files, "C:\\tmp\\a\u00A0b")); cw.Activated("mail"); t.Check("file untouched", Text(), "C:\\tmp\\a\u00A0b");
        cb.Put((Flavors.Text, "https://x.org/?utm_source=a"), (Flavors.Png, "not really a picture")); cw.Activated("terminal"); t.Check("picture untouched", Text(), "https://x.org/?utm_source=a");
        // Windows only: browsers add the address in a format of its own when a link is copied.
        cb.Put((Flavors.Text, "https://x.org/?utm_source=a&b=1"), (Flavors.Url, "https://x.org/?utm_source=a&b=1"), (Flavors.AnsiUrl, "https://x.org/?utm_source=a&b=1")); cw.Activated("mail");
        t.Yes("a copied link is tidied in every form", Text() == "https://x.org/?b=1" && Flavors.DecodeText(cb.Data(Flavors.Url)!) == "https://x.org/?b=1" && !cb.Has(Flavors.AnsiUrl));
        var kept = new Clip("old\u00A0copy https://x.org/?gclid=1") { App = "chat" };
        cw.Place(kept); t.Check("remembered copy tidied as it is pasted", Text(), "old copy https://x.org/"); t.Check("the remembered copy itself is as copied", kept.Text, "old\u00A0copy https://x.org/?gclid=1");
        cw.Place(kept, plain: true); t.Check("plain paste is exact", Text(), kept.Text);
        cw.Place(new Clip("pw\u00A03") { Secret = true }); t.Check("remembered password untouched", Text(), "pw\u00A03");
        kept = kept with { App = "passwords" }; cw.Place(kept); t.Check("so is anything from a password app", Text(), kept.Text);
        using var ch = new History(null);
        cw.Activated("chat"); cb.Put((Flavors.Text, dirty)); cw.NoticeCopy(); ch.Record(cb); cw.Activated("terminal");
        t.Yes("history keeps what was copied, and skips the tidied version", Text() != dirty && !ch.Record(cb) && ch.Recent(9).Select(c => c.Text).SequenceEqual([dirty]));

        // Editing an item
        ch.Add(new Clip("- a\n- b", "<ul><li>a</li><li>b</li></ul>".Utf8(), "{\\rtf1}".Utf8())); var edited = ch.Latest!.Value;
        t.Yes("unchanged text keeps its formatting", ch.SetText(edited, "- a\n- b") && ch.ClipWithId(edited)?.Html != null);
        t.Yes("edited text replaces it, without the old formatting", ch.SetText(edited, "- a\n- c") && ch.ClipWithId(edited) is { Text: "- a\n- c", Html: null, Rtf: null });
        t.Yes("stays where it was", ch.Recent(9).Select(c => c.Text).SequenceEqual(["- a\n- c", dirty]) && ch.Search("c").FirstOrDefault()?.Id == edited);
        t.Yes("blank edit refused", !ch.SetText(edited, "") && ch.ClipWithId(edited)?.Text == "- a\n- c");
        ch.Add(Clip.FromFiles(["C:\\tmp\\a.txt"])); t.Yes("files can't be edited", !ch.SetText(ch.Latest!.Value, "x") && ch.ClipWithId(ch.Latest!.Value)?.Text == "C:\\tmp\\a.txt");
        ch.Options = ch.Options with { Passwords = Passwords.Once }; cb.Put((Flavors.Text, "pw"), (Flavors.ExcludeFromMonitors, "")); ch.Record(cb);
        t.Yes("passwords can't be edited", ch.IsSecret(ch.Latest) && !ch.SetText(ch.Latest!.Value, "x") && ch.ClipWithId(ch.Latest!.Value)?.Text == "pw");
    });
}
