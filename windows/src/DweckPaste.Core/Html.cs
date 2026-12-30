using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

namespace DweckPaste.Core;

/// Reads the HTML that browsers and chat apps put on the clipboard. Nothing is ever fetched or executed.
public static class Html
{
    internal sealed class Node(string tag, Dictionary<string, string>? attrs = null, string text = "")
    {
        public string Tag { get; } = tag;            // "" for text
        public Dictionary<string, string> Attrs { get; } = attrs ?? new();
        public string Text { get; } = text;
        public List<Node> Kids { get; set; } = new();
        public string? Attr(string name) => Attrs.GetValueOrDefault(name);
    }

    private static readonly HashSet<string> Void = ["br", "hr", "img", "input", "meta", "link", "col", "wbr", "source", "area", "base", "embed", "track", "param"];
    private static readonly HashSet<string> Skip = ["script", "style", "head", "title", "button", "svg", "noscript", "template", "iframe", "select", "textarea"];
    internal static readonly HashSet<string> BlockTags = ["p", "div", "section", "article", "header", "footer", "main", "nav", "aside", "ul", "ol", "li",
        "h1", "h2", "h3", "h4", "h5", "h6", "pre", "blockquote", "table", "hr", "figure", "figcaption", "dl", "dt", "dd",
        "details", "summary", "address", "form", "body", "html", "fieldset"];

    // Tree

    internal static Node Tree(string s)
    {
        var root = new Node("root");
        var stack = new List<Node> { root };
        int i = 0;
        int Find(string needle, int from) => from > s.Length ? -1 : s.IndexOf(needle, from, StringComparison.OrdinalIgnoreCase);
        void CloseTo(string[] tags, string[] stop)
        {
            for (int k = stack.Count - 1; k > 0; k--)
            {
                if (tags.Contains(stack[k].Tag)) { stack.RemoveRange(k, stack.Count - k); return; }
                if (stop.Contains(stack[k].Tag)) return;
            }
        }
        while (i < s.Length)
        {
            if (s[i] != '<')
            {
                int end = s.IndexOf('<', i);
                if (end < 0) end = s.Length;
                stack[^1].Kids.Add(new Node("", text: Unescape(s[i..end])));
                i = end; continue;
            }
            if (i + 3 < s.Length && string.CompareOrdinal(s, i, "<!--", 0, 4) == 0)
            {
                int f = Find("-->", i + 4);
                i = f < 0 ? s.Length : f + 3; continue;
            }
            if (i + 1 >= s.Length || !(s[i + 1] is '/' or '!' or '?' || char.IsLetter(s[i + 1])))
            {
                stack[^1].Kids.Add(new Node("", text: "<")); i++; continue;
            }
            int e = i + 1;
            char? quote = null;
            while (e < s.Length)
            {
                if (quote is char q) { if (s[e] == q) quote = null; }
                else if ((s[e] == '"' || s[e] == '\'') && s[e - 1] == '=') quote = s[e];
                else if (s[e] == '>') break;
                e++;
            }
            var raw = s[(i + 1)..e];
            i = Math.Min(e + 1, s.Length);
            if (raw.StartsWith('!') || raw.StartsWith('?')) continue;
            if (raw.StartsWith('/'))
            {
                var closing = raw[1..].Trim().ToLowerInvariant();
                int k = stack.FindLastIndex(n => n.Tag == closing);
                if (k > 0) stack.RemoveRange(k, stack.Count - k);
                continue;
            }
            int nameEnd = 0;
            while (nameEnd < raw.Length && !char.IsWhiteSpace(raw[nameEnd]) && raw[nameEnd] != '/') nameEnd++;
            var name = raw[..nameEnd].ToLowerInvariant();
            var node = new Node(name, Attributes(raw[nameEnd..]));
            switch (name)
            {
                case "li": CloseTo(["li"], ["ul", "ol"]); break;
                case "td" or "th": CloseTo(["td", "th"], ["tr", "table"]); break;
                case "tr": CloseTo(["tr"], ["table"]); break;
                default: if (BlockTags.Contains(name)) CloseTo(["p"], ["li", "td", "th", "div", "blockquote"]); break;
            }
            stack[^1].Kids.Add(node);
            if (Void.Contains(name) || (raw.EndsWith('/') && name != "a")) continue;
            if (name is "script" or "style")
            {
                int f = Find("</" + name, i);
                i = f < 0 ? s.Length : f; continue;
            }
            stack.Add(node);
        }
        return root;
    }

    private static readonly Regex AttrRE = new(@"([\w:-]+)(?:\s*=\s*(?:""([^""]*)""|'([^']*)'|([^\s""'>]+)))?", RegexOptions.Compiled);

    internal static Dictionary<string, string> Attributes(string s)
    {
        var o = new Dictionary<string, string>();
        foreach (Match m in AttrRE.Matches(s))
        {
            var v = "";
            for (int g = 2; g <= 4; g++) if (m.Groups[g].Success) v = m.Groups[g].Value;
            o[m.Groups[1].Value.ToLowerInvariant()] = Unescape(v);
        }
        return o;
    }

    private static readonly Dictionary<string, string> Named = new()
    {
        ["amp"] = "&", ["lt"] = "<", ["gt"] = ">", ["quot"] = "\"", ["apos"] = "'", ["nbsp"] = "\u00A0",
        ["bull"] = "•", ["middot"] = "·", ["ndash"] = "–", ["mdash"] = "—", ["hellip"] = "…", ["lsquo"] = "‘", ["rsquo"] = "’", ["ldquo"] = "“", ["rdquo"] = "”",
        ["copy"] = "©", ["reg"] = "®", ["trade"] = "™", ["times"] = "×", ["rarr"] = "→", ["larr"] = "←", ["deg"] = "°", ["euro"] = "€", ["pound"] = "£",
    };

    public static string Unescape(string s)
    {
        if (!s.Contains('&')) return s;
        var o = new StringBuilder();
        int pos = 0;
        while (true)
        {
            int a = s.IndexOf('&', pos);
            if (a < 0) break;
            o.Append(s, pos, a - pos);
            int tail = a + 1;
            int semi = s.IndexOf(';', tail, Math.Min(12, s.Length - tail));
            if (semi >= 0)
            {
                var name = s[tail..semi];
                var v = Named.GetValueOrDefault(name);
                if (name.StartsWith('#'))
                {
                    bool hex = name.Length > 1 && (name[1] == 'x' || name[1] == 'X');
                    if (uint.TryParse(name[(hex ? 2 : 1)..], hex ? NumberStyles.AllowHexSpecifier : NumberStyles.None, CultureInfo.InvariantCulture, out var n)
                        && n <= 0x10FFFF && (n < 0xD800 || n > 0xDFFF)) v = char.ConvertFromUtf32((int)n);
                }
                if (v != null) { o.Append(v); pos = semi + 1; continue; }
            }
            o.Append('&'); pos = tail;
        }
        return o.Append(s, pos, s.Length - pos).ToString();
    }

    // Blocks

    public static List<Block> Parse(string html)
    {
        var b = new Builder();
        b.Walk(Tree(html), new Run(""), false);
        b.Flush();
        return Bullets.Promote(b.Out);
    }

    private static readonly Regex OfficeMeta = new(@"name=""?(Generator|ProgId)""?\s+content=""?(Microsoft|Word|Excel|PowerPoint)", RegexOptions.IgnoreCase | RegexOptions.Compiled);

    /// Copies made in Office already carry Office's own formatting.
    public static bool IsFromOffice(string html) => html.Contains("urn:schemas-microsoft-com:office") || OfficeMeta.IsMatch(html);

    private static Dictionary<string, string> Style(Node n)
    {
        var d = new Dictionary<string, string>();
        foreach (var part in (n.Attr("style") ?? "").Split(';', StringSplitOptions.RemoveEmptyEntries))
        {
            int colon = part.IndexOf(':');
            if (colon > 0 && colon < part.Length - 1) d[part[..colon].Trim().ToLowerInvariant()] = part[(colon + 1)..].Trim().ToLowerInvariant();
        }
        return d;
    }

    private static string RawText(Node n)
    {
        if (n.Tag.Length == 0) return n.Text;
        if (n.Tag == "br") return "\n";
        if (Skip.Contains(n.Tag)) return "";
        var inner = string.Concat(n.Kids.Select(RawText));
        return n.Tag == "div" && !inner.EndsWith('\n') ? inner + "\n" : inner;
    }

    private static readonly Regex AllowedLink = new(@"^(https?|mailto|tel):", RegexOptions.IgnoreCase | RegexOptions.Compiled);

    private sealed class Builder
    {
        public List<Block> Out = new();
        private List<Run> runs = new();

        public void Flush()
        {
            var t = runs.Tidied();
            runs = new();
            if (t.Count > 0) Out.Add(new Paragraph(t));
        }

        private void Add(string text, Run st, bool pre)
        {
            var t = text.Replace("\u00A0", " ").Replace("\u200B", "");
            if (!pre)
            {
                var o = new StringBuilder();
                bool space = runs.Count == 0 || runs[^1].Text.Length == 0 || char.IsWhiteSpace(runs[^1].Text[^1]);
                foreach (var ch in t)
                {
                    if (char.IsWhiteSpace(ch)) { if (!space) { o.Append(' '); space = true; } }
                    else { o.Append(ch); space = false; }
                }
                t = o.ToString();
            }
            if (t.Length > 0) runs.Add(st with { Text = t });
        }

        public void Walk(Node n, Run inherited, bool inheritedPre)
        {
            if (n.Tag.Length == 0) { Add(n.Text, inherited, inheritedPre); return; }
            if (Skip.Contains(n.Tag) || (n.Attr("aria-hidden") == "true" && n.Tag != "span")) return;
            var css = Style(n);
            if (css.GetValueOrDefault("display") == "none" || css.GetValueOrDefault("visibility") == "hidden") return;
            var st = inherited;
            bool pre = inheritedPre;
            switch (n.Tag)
            {
                case "b" or "strong": st = st with { Bold = true }; break;
                case "i" or "em" or "cite": st = st with { Italic = true }; break;
                case "s" or "del" or "strike": st = st with { Strike = true }; break;
                case "code" or "kbd" or "samp" or "tt": st = st with { Code = true }; break;
                case "a":
                    if (n.Attr("href") is { } h && AllowedLink.IsMatch(h)) st = st with { Link = h };
                    break;
            }
            if (css.TryGetValue("font-weight", out var w)) st = st with { Bold = w == "bold" || w == "bolder" || (int.TryParse(w, out var weight) && weight >= 600) };
            if (css.TryGetValue("font-style", out var fs)) st = st with { Italic = fs == "italic" || fs == "oblique" };
            if ((css.GetValueOrDefault("text-decoration") ?? css.GetValueOrDefault("text-decoration-line") ?? "").Contains("line-through")) st = st with { Strike = true };
            if (css.TryGetValue("white-space", out var ws)) pre = ws.StartsWith("pre") || ws == "break-spaces";

            switch (n.Tag)
            {
                case "br": runs.Add(new Run("\n")); break;
                case "hr": Flush(); Out.Add(new Rule()); break;
                case "img":
                    if (n.Attr("alt") is { Length: <= 4 } alt) Add(alt, st, pre);      // emoji images
                    break;
                case "h1" or "h2" or "h3" or "h4" or "h5" or "h6":
                    Flush();
                    var r = Inline(n, st with { Bold = inherited.Bold });
                    if (r.Count > 0) Out.Add(new Heading(n.Tag[1] - '0', r));
                    break;
                case "pre":
                    Flush();
                    var code = RawText(n).Trim('\n', '\r');
                    if (code.Length > 0) Out.Add(new CodeBlock(code.Replace("\u00A0", " ")));
                    break;
                case "blockquote":
                    Flush();
                    var quoted = new Builder();
                    foreach (var k in n.Kids) quoted.Walk(k, st, pre);
                    quoted.Flush();
                    if (quoted.Out.Count > 0) Out.Add(new Quote(quoted.Out));
                    break;
                case "ul" or "ol": Flush(); ListOf(n, st, pre); break;
                case "li":      // a selection that starts inside a list
                    Flush();
                    var wrapper = new Node("ul") { Kids = [n] };
                    ListOf(wrapper, st, pre);
                    break;
                case "table": Flush(); TableOf(n, st); break;
                default:
                    bool isBlock = BlockTags.Contains(n.Tag);
                    if (isBlock) Flush();
                    foreach (var k in n.Kids) Walk(k, st, pre);
                    if (isBlock) Flush();
                    break;
            }
        }

        private static List<Run> Inline(Node n, Run st)
        {
            var b = new Builder();
            foreach (var k in n.Kids) b.Walk(k, st, false);
            b.Flush();
            var o = new List<Run>();
            foreach (var block in b.Out)
            {
                if (o.Count > 0) o.Add(new Run("\n"));
                o.AddRange(Flatten(block));
            }
            return o.Tidied();
        }

        private void ListOf(Node n, Run st, bool pre)
        {
            var items = new List<ListItem>();
            void Visit(List<Node> kids)
            {
                foreach (var k in kids)
                {
                    switch (k.Tag)
                    {
                        case "li":
                            var b = new Builder();
                            foreach (var x in k.Kids) b.Walk(x, st, pre);
                            b.Flush();
                            // "li" wrappers holding only another list belong to the item before them.
                            if (b.Out.Count == 1 && b.Out[0] is ListBlock && items.Count > 0) items[^1].Blocks.AddRange(b.Out);
                            else if (b.Out.Count > 0) items.Add(new ListItem(b.Out, Checkbox(k)));
                            break;
                        case "ul" or "ol":
                            var nested = new Builder();
                            nested.Walk(k, st, pre);
                            if (items.Count == 0) items.Add(new ListItem(new()));
                            items[^1].Blocks.AddRange(nested.Out);
                            break;
                        case "": break;
                        default: Visit(k.Kids); break;
                    }
                }
            }
            Visit(n.Kids);
            if (items.Count == 0) return;
            bool ordered = n.Tag == "ol";
            int start = ordered && int.TryParse(n.Attr("start"), out var s) ? s : 1;
            Out.Add(new ListBlock(ordered, start, items));
        }

        private static bool? Checkbox(Node n)
        {
            foreach (var k in n.Kids)
            {
                if (k.Tag == "input" && k.Attr("type")?.ToLowerInvariant() == "checkbox") return k.Attrs.ContainsKey("checked");
                if (k.Tag != "ul" && k.Tag != "ol" && Checkbox(k) is { } c) return c;
            }
            return null;
        }

        private void TableOf(Node n, Run st)
        {
            var rows = new List<List<List<Run>>>();
            bool header = false;
            void Visit(List<Node> kids)
            {
                foreach (var k in kids)
                {
                    if (k.Tag == "tr")
                    {
                        var cells = k.Kids.Where(c => c.Tag is "td" or "th").ToList();
                        if (cells.Count == 0) continue;
                        if (rows.Count == 0) header = cells.All(c => c.Tag == "th");
                        var row = new List<List<Run>>();
                        foreach (var c in cells)
                        {
                            row.Add(Inline(c, st));
                            int span = Math.Max(1, Math.Min(50, int.TryParse(c.Attr("colspan"), out var cs) ? cs : 1));
                            for (int x = 1; x < span; x++) row.Add(new());
                        }
                        rows.Add(row);
                    }
                    else if (k.Tag.Length > 0 && k.Tag != "table") Visit(k.Kids);
                }
            }
            Visit(n.Kids);
            if (rows.Count == 0) return;
            int width = rows.Max(r => r.Count);
            foreach (var r in rows) while (r.Count < width) r.Add(new());
            Out.Add(new Table(rows, header));
        }
    }

    internal static List<Run> Flatten(Block b)
    {
        static List<Run> Join(IEnumerable<List<Run>> parts, string with = "\n")
        {
            var o = new List<Run>();
            int i = 0;
            foreach (var p in parts) { if (i++ > 0) o.Add(new Run(with)); o.AddRange(p); }
            return o;
        }
        switch (b)
        {
            case Paragraph p: return p.Runs;
            case Heading h: return h.Runs;
            case CodeBlock c: return [new Run(c.Text, Code: true)];
            case Quote q: return Join(q.Blocks.Select(Flatten));
            case ListBlock l:
                return Join(l.Items.Select((item, i) =>
                {
                    var o = new List<Run> { new(l.Ordered ? $"{l.Start + i}. " : "• ") };
                    o.AddRange(Join(item.Blocks.Select(Flatten)));
                    return o;
                }));
            case Table t: return Join(t.Rows.Select(row => Join(row, "\t")));
            default: return [];
        }
    }
}
