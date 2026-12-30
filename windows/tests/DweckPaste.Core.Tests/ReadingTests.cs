using DweckPaste.Core;
using Xunit;

namespace DweckPaste.Core.Tests;

/// Ported from the Mac version's PasteCheck: the same inputs must give the same outputs.
public class ReadingTests
{
    /// Every other test leans on this: a case that fails has to fail the test.
    [Fact]
    public void AFailedCheckFailsItsTest()
    {
        Assert.ThrowsAny<Exception>(() => Checks.Run(t => t.Check("differs", "a", "b")));
        Assert.ThrowsAny<Exception>(() => Checks.Run(t => t.Yes("false", false)));
        Assert.ThrowsAny<Exception>(() => Checks.Run(_ => { }));
    }

    private static string Body(string s) => s.Replace("<meta charset=\"utf-8\">", "");
    private static string Md(string s) => Body(HtmlOut.Render(Markdown.Parse(s)));
    private static string Ht(string s) => Body(HtmlOut.Render(Html.Parse(s)));

    [Fact]
    public void Markdown_becomes_structure() => Checks.Run(t =>
    {
        t.Check("bullets", Md("- one\n- two"), "<ul><li>one</li><li>two</li></ul>");
        t.Check("nested 2 spaces", Md("- a\n  - b\n    - c\n- d"), "<ul><li>a<ul><li>b<ul><li>c</li></ul></li></ul></li><li>d</li></ul>");
        t.Check("nested under number", Md("1. a\n   - b\n2. c"), "<ol><li>a<ul><li>b</li></ul></li><li>c</li></ol>");
        t.Check("nested tab", Md("- a\n\t- b"), "<ul><li>a<ul><li>b</li></ul></li></ul>");
        t.Check("loose list", Md("1. a\n\n2. b"), "<ol><li>a</li><li>b</li></ol>");
        t.Check("list start", Md("3. a\n4. b"), "<ol start=\"3\"><li>a</li><li>b</li></ol>");
        t.Check("item paragraph", Md("1. a\n\n   more\n2. b"), "<ol><li>a<p>more</p></li><li>b</li></ol>");
        t.Check("list then text", Md("- a\n\nEnd"), "<ul><li>a</li></ul><p>End</p>");
        t.Check("text then list", Md("Intro:\n- a\n- b"), "<p>Intro:</p><ul><li>a</li><li>b</li></ul>");
        t.Check("indented whole list", Md("  - a\n  - b"), "<ul><li>a</li><li>b</li></ul>");
        t.Check("bold italic", Md("**b** and *i* and ***bi***"), "<p><strong>b</strong> and <em>i</em> and <strong><em>bi</em></strong></p>");
        t.Check("italic holding bold", Md("*a **b** c*"), "<p><em>a </em><strong><em>b</em></strong><em> c</em></p>");
        t.Check("snake_case", Md("use my_var_name"), "<p>use my_var_name</p>");
        t.Check("maths stars", Md("2 * 3 * 4"), "<p>2 * 3 * 4</p>");
        t.Check("escape", Md("\\*not\\*"), "<p>*not*</p>");
        t.Check("code literal", Md("`a **b** <c>`"), "<p><code>a **b** &lt;c&gt;</code></p>");
        t.Check("link parens", Md("[w](https://x.org/a_(b))"), "<p><a href=\"https://x.org/a_(b)\">w</a></p>");
        t.Check("heading", Md("## Hi **x**"), "<h2>Hi <strong>x</strong></h2>");
        t.Check("rule", Md("a\n\n---\n\nb"), "<p>a</p><hr><p>b</p>");
        t.Check("fence", Md("```py\n- x\n  y\n```"), "<pre><code>- x\n  y</code></pre>");
        t.Check("fence in list", Md("- a\n  ```\n  z\n  ```\n- b"), "<ul><li>a<pre><code>z</code></pre></li><li>b</li></ul>");
        t.Check("table", Md("| A | B |\n|---|---|\n| 1 | `x|y` |"), "<table><tr><th>A</th><th>B</th></tr><tr><td>1</td><td><code>x|y</code></td></tr></table>");
        t.Check("quote", Md("> a\n> - b"), "<blockquote><p>a</p><ul><li>b</li></ul></blockquote>");
        t.Check("tasks", Md("- [x] a\n- [ ] b"), "<ul><li>☑ a</li><li>☐ b</li></ul>");
        t.Check("typed bullets", Md("• a\n• b"), "<ul><li>a</li><li>b</li></ul>");
        t.Check("unclosed", Md("**a and `b"), "<p>**a and `b</p>");
        // Windows only: text copied on Windows ends its lines with CR LF, and must read the same.
        t.Check("windows line endings", Md("- one\r\n- two\r\n\r\nEnd"), "<ul><li>one</li><li>two</li></ul><p>End</p>");
    });

    [Fact]
    public void Only_real_markdown_is_detected() => Checks.Run(t =>
    {
        t.Yes("prose is not markdown", !Markdown.LooksLikeMarkdown("Hello there.\nA - b, 5 * 3 and foo_bar_baz."));
        t.Yes("shell comment is not markdown", !Markdown.LooksLikeMarkdown("# install\nbrew install x"));
        t.Yes("one bullet", Markdown.LooksLikeMarkdown("- one"));
        t.Yes("bold", Markdown.LooksLikeMarkdown("This is **key** stuff"));
        t.Yes("prose untouched", Converter.Read(null, "Just text") == null);
        t.Yes("office untouched", Converter.Read("<html xmlns:o=\"urn:schemas-microsoft-com:office:office\"><p>x</p>", "x") == null);
    });

    [Fact]
    public void Html_becomes_structure() => Checks.Run(t =>
    {
        const string claude = """
            <meta charset='utf-8'><p class="font-claude" style="color: rgb(20,20,19); font-family: serif;">Here&#39;s the <strong>plan</strong>:</p>
            <ul class="list-disc" style="background-color: rgb(250,249,245);">
            <li class="whitespace-normal"><strong>First</strong> item
            <ul><li>Nested <em>one</em></li></ul>
            </li>
            <li><p>Second</p></li>
            </ul><button>Copy</button>
            """;
        t.Check("claude selection", Ht(claude), "<p>Here's the <strong>plan</strong>:</p><ul><li><strong>First</strong> item<ul><li>Nested <em>one</em></li></ul></li><li>Second</li></ul>");
        t.Check("google docs", Ht("<b style=\"font-weight:normal;\"><ul><li><p><span style=\"font-weight:700\">A</span></p></li><ul><li><p><span style=\"font-weight:400\">B</span></p></li></ul></ul></b>"), "<ul><li><strong>A</strong><ul><li>B</li></ul></li></ul>");
        t.Check("bare li", Ht("<li>a</li>"), "<ul><li>a</li></ul>");
        t.Check("unclosed li", Ht("<ul><li>a<li>b</ul>"), "<ul><li>a</li><li>b</li></ul>");
        t.Check("unclosed p", Ht("<p>a<p>b"), "<p>a</p><p>b</p>");
        t.Check("fake bullets", Ht("<p>• a</p><p>•&nbsp;b</p>"), "<ul><li>a</li><li>b</li></ul>");
        t.Check("pre", Ht("<pre><code><span>if x:</span>\n  y</code></pre>"), "<pre><code>if x:\n  y</code></pre>");
        t.Check("script dropped", Ht("<p>a</p><script>if (a<b) {}</script><p>b</p>"), "<p>a</p><p>b</p>");
        t.Check("js link dropped", Ht("<a href=\"javascript:x()\">a</a>"), "<p>a</p>");
        t.Check("table", Ht("<table><thead><tr><th>A</th></tr></thead><tbody><tr><td><p>1</p></td></tr></tbody></table>"), "<table><tr><th>A</th></tr><tr><td>1</td></tr></table>");
        t.Check("editor copy uses its text", Body(HtmlOut.Render(Converter.Read("<div style=\"white-space:pre\"><div><span>- a</span></div><div><span>- b</span></div></div>", "- a\n- b")!)), "<ul><li>a</li><li>b</li></ul>");
        // Windows only: browsers here wrap the copied part in a page, which must read the same as the part alone.
        t.Check("windows clipboard page", Ht("<html>\r\n<body>\r\n<!--StartFragment--><ul><li>a</li><li><b>b</b></li></ul><!--EndFragment-->\r\n</body>\r\n</html>"), "<ul><li>a</li><li><strong>b</strong></li></ul>");
    });

    [Fact]
    public void Text_and_markdown_are_written() => Checks.Run(t =>
    {
        const string doc = "# T\n\nHi **b** [l](https://x.y)\n\n- a\n  - b\n- c\n\n1. x\n2. y\n\n| A | B |\n| --- | --- |\n| 1 | 2 |";
        t.Check("markdown round trip", TextOut.Markdown(Markdown.Parse(doc)), doc);
        t.Check("plain", TextOut.Plain(Markdown.Parse("**A**\n- x\n  - y")), "A\n\n• x\n    • y");
    });

    /// The Mac version reads its rich text back with the system's own parser. Here that happens in the Windows tests, with a real rich text box;
    /// this test only looks at the control words.
    [Fact]
    public void Rich_text_has_real_lists() => Checks.Run(t =>
    {
        var rtf = RtfOut.Render(Markdown.Parse("Intro\n\n- a\n  - b\n    - c\n- d\n\n1. x\n2. y\n\nEnd {curly} \\\\ é 😀"), new Look("Segoe UI"));
        t.Yes("starts as rich text and closes", rtf.StartsWith("{\\rtf1\\ansi") && rtf.EndsWith("}"));
        t.Yes("two lists, three levels", rtf.Contains("\\ls1\\ilvl0") && rtf.Contains("\\ls1\\ilvl1") && rtf.Contains("\\ls1\\ilvl2") && rtf.Contains("\\ls2\\ilvl0") && !rtf.Contains("\\ls3"));
        t.Yes("braces and backslash escaped", rtf.Contains("End \\{curly\\} \\\\ "));
        // An emoji is two UTF-16 units, each written as a signed number.
        t.Yes("unicode as numbers", rtf.Contains("\\u233?") && rtf.Contains("\\u-10179?\\u-8704?"));
        t.Yes("ascii only", rtf.All(c => c < 128));
        t.Yes("monospace font is one Windows has", rtf.Contains("Consolas") && !rtf.Contains("Menlo"));
        var word = RtfOut.Render(Markdown.Parse("# T\n\n- a"), new Look(), native: true);
        t.Yes("word version uses the document's own styles", word.Contains("{\\stylesheet") && word.Contains("\\s1\\outlinelevel0") && word.Contains("\\s7"));
    });

    [Fact]
    public void Broken_input_never_hangs_or_crashes()
    {
        foreach (var s in new[] { "<", "<a", "<p", "&", "&#99999999;", "</p>", "<ul>", "<li><li>", "<!--", "<script>", "**", "[", "[a](", "```", "|", "|\n|-|", "- ", ">", "\\", "*a **b*", "<b>x</i>" })
        {
            Html.Parse(s); Markdown.Parse(s); new Cleanups(true, true, true, Quotes.Curly).ApplyHtml(s);
        }
        var big = string.Concat(Enumerable.Repeat("- item **bold** with [link](https://a.b) and `code`\n  - nested *x*\n", 3000));
        var blocks = Markdown.Parse(big);
        Converter.Write(blocks, Format.Rich, new Look());
        Assert.Equal(3000, ((ListBlock)Html.Parse(HtmlOut.Render(blocks))[0]).Items.Count);
    }

    [Fact]
    public void Link_pages() => Checks.Run(t =>
    {
        var b = new Uri("https://site.com/a/");
        var r = Page.Read("<head><title>Plain &amp; old</title><meta content='Big &quot;News&quot;\n today' property=\"og:title\"><META name=twitter:image content=/pic.png>", b);
        t.Check("page title and picture", $"{r.Title} {r.Image?.AbsoluteUri ?? "-"}", "Big \"News\" today https://site.com/pic.png");
        t.Check("title alone", Page.Read("<title>Plain &amp; old</title>", b).Title, "Plain & old");
        t.Yes("private picture refused", Page.Read("<meta property='og:image' content='https://192.168.1.1/x.png'>", b).Image == null && Page.Read("<meta property='og:image' content='http://a.com/x.png'>", b).Image == null);
        string[] good = ["https://maccy.app/", "https://github.com/p0deje/Maccy", "https://www.nytimes.com/2026/12/29/world/long-story-name-here.html", "https://youtube.com/watch?v=dQw4w9WgXcQ", "https://a.com/keyboards?page=2"];
        string[] bad = ["http://a.com", "https://localhost/x", "https://10.0.0.1/", "https://nas.local/", "https://wiki.corp/", "https://a.com/reset-password/abc", "https://a.com/x?token=1", "https://a.com/x?access_token=1", "https://a.com/x?apikey=1",
            "https://a.com/login", "https://a.com/i/Zx81Kq0aPw92mZQ7rT55b", "https://u:p@a.com/", "https://a.com:8443/", "https://a.com/x#id=A1b2C3d4E5f6G7h8I9j0K", "https://[::1]/"];
        t.Check("safe links", string.Join(" ", good.Where(u => !Page.IsSafeToVisit(new Uri(u)))), "");
        t.Check("risky links", string.Join(" ", bad.Where(u => Page.IsSafeToVisit(new Uri(u)))), "");
        using var l = new History(null);
        l.Add(new Clip("https://a.com")); l.SetPage(l.Latest!.Value, "Lovely Title", null);
        t.Yes("found by page title", l.Search("lovely").Count == 1 && l.Search("lovely")[0].Page == "Lovely Title" && l.Search("a.com lovely").Count == 1);
    });

    [Fact]
    public void Clipboard_formats_are_exact() => Checks.Run(t =>
    {
        // Windows only. The header's numbers are byte offsets into the UTF-8 data, which is where other writers go wrong.
        var d = CfHtml.Wrap("<p>é😀</p>");
        var s = System.Text.Encoding.UTF8.GetString(d);
        int At(string name) => int.Parse(System.Text.RegularExpressions.Regex.Match(s, name + @":(\d{10})\r\n").Groups[1].Value);
        string Bytes(int from, int to) => System.Text.Encoding.UTF8.GetString(d, from, to - from);
        t.Yes("version first", s.StartsWith("Version:0.9\r\nStartHTML:"));
        t.Check("fragment offsets", Bytes(At("StartFragment"), At("EndFragment")), "<p>é😀</p>");
        t.Check("page offsets", Bytes(At("StartHTML"), At("EndHTML")), "<html><body>\r\n<!--StartFragment--><p>é😀</p><!--EndFragment-->\r\n</body></html>");
        t.Yes("ends with a zero, after the page", d[^1] == 0 && At("EndHTML") == d.Length - 1);
        t.Check("reads back", CfHtml.Read(d), "<html><body>\r\n<!--StartFragment--><p>é😀</p><!--EndFragment-->\r\n</body></html>");
        var page = "<html><head><title>x</title></head><body><!--StartFragment--><b>ü</b><!--EndFragment--></body></html>";
        var whole = CfHtml.Wrap(page);
        var ws = System.Text.Encoding.UTF8.GetString(whole);
        t.Yes("a whole page is kept as it is", CfHtml.Read(whole) == page && ws.Contains("StartHTML:") && !ws.Contains("<html><body>\r\n"));
        // As Chrome writes it: no page offsets worth having, a source address, and no closing zero.
        var chrome = System.Text.Encoding.UTF8.GetBytes("Version:0.9\r\nStartHTML:-1\r\nEndHTML:-1\r\nStartFragment:0000000115\r\nEndFragment:0000000124\r\nSourceURL:https://x.org/\r\n<b>ab</b>!");
        t.Check("fragment alone when there is no page", CfHtml.Read(chrome), "<b>ab</b>");
        t.Check("no header at all", CfHtml.Read("<i>raw</i>"u8.ToArray()), "<i>raw</i>");
        t.Check("nonsense offsets", CfHtml.Read("Version:0.9\r\nStartHTML:0000009999\r\nEndHTML:0000000002\r\n"u8.ToArray()), "");

        string[] paths = [@"C:\Users\x\a b.txt", @"\\server\share\Zoë", @"D:\"];
        var drop = HDrop.Encode(paths);
        t.Yes("file list round trip", HDrop.Decode(drop).SequenceEqual(paths));
        t.Yes("file list header", drop[0] == 20 && drop[16] == 1 && drop[^1] == 0 && drop[^2] == 0 && drop[^3] == 0 && drop[^4] == 0);
        t.Yes("file list junk", HDrop.Decode([1, 2, 3]).Count == 0 && HDrop.Decode(new byte[20]).Count == 0);
        t.Check("text round trip", Flavors.DecodeText(Flavors.EncodeText("a\nb é😀")), "a\nb é😀");
        t.Check("text stops at the zero", Flavors.DecodeText([.. Flavors.EncodeText("ab"), 0x41, 0]), "ab");
        t.Check("lines for windows", Flavors.WindowsLines("a\nb\r\nc"), "a\r\nb\r\nc");
        t.Yes("picture size", Png.Size(TestPng.Make(31, 7, 0)) == (31, 7) && Png.Size("junk"u8.ToArray()) == null);
    });
}
