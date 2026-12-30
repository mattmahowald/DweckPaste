using System.Text;

namespace DweckPaste.Core;

/// The body font and size written into rich text.
public sealed record Look(string Font = "Aptos", double Size = 12)
{
    internal static readonly double[] HeadingScale = [1.6, 1.35, 1.15, 1.0, 1.0, 1.0];
}

internal static class Rendering
{
    public static string Esc(string s) => s.Replace("&", "&amp;").Replace("<", "&lt;").Replace(">", "&gt;").Replace("\"", "&quot;");

    private static List<Run> Box(bool? c) => c is bool on ? new List<Run> { new(on ? "☑ " : "☐ ") } : new List<Run>();

    /// Adds a checkbox to the first paragraph of an item.
    public static List<Block> ItemBlocks(ListItem it)
    {
        if (it.Checked == null) return it.Blocks;
        if (it.Blocks.Count > 0 && it.Blocks[0] is Paragraph p)
            return [new Paragraph([.. Box(it.Checked), .. p.Runs]), .. it.Blocks.Skip(1)];
        return [new Paragraph(Box(it.Checked)), .. it.Blocks];
    }
}

// Semantic HTML (Outlook, Teams, Slack, OneNote …)

public static class HtmlOut
{
    public const string Meta = "<meta charset=\"utf-8\">";

    public static string Render(IEnumerable<Block> blocks) => Meta + string.Concat(blocks.Select(BlockHtml));

    internal static string Runs(IEnumerable<Run> rs) => string.Concat(rs.Select(r =>
    {
        var t = Rendering.Esc(r.Text).Replace("\n", "<br>");
        if (r.Code) t = $"<code>{t}</code>";
        if (r.Strike) t = $"<s>{t}</s>";
        if (r.Italic) t = $"<em>{t}</em>";
        if (r.Bold) t = $"<strong>{t}</strong>";
        if (r.Link is { } l) t = $"<a href=\"{Rendering.Esc(l)}\">{t}</a>";
        return t;
    }));

    internal static string BlockHtml(Block b)
    {
        switch (b)
        {
            case Paragraph p: return $"<p>{Runs(p.Runs)}</p>";
            case Heading h: return $"<h{h.Level}>{Runs(h.Runs)}</h{h.Level}>";
            case Rule: return "<hr>";
            case CodeBlock c: return $"<pre><code>{Rendering.Esc(c.Text)}</code></pre>";
            case Quote q: return $"<blockquote>{string.Concat(q.Blocks.Select(BlockHtml))}</blockquote>";
            case ListBlock l:
                var body = string.Concat(l.Items.Select(it =>
                    "<li>" + string.Concat(Rendering.ItemBlocks(it).Select((x, i) => i == 0 && x is Paragraph first ? Runs(first.Runs) : BlockHtml(x))) + "</li>"));
                return l.Ordered ? $"<ol{(l.Start == 1 ? "" : $" start=\"{l.Start}\"")}>{body}</ol>" : $"<ul>{body}</ul>";
            case Table t:
                return "<table>" + string.Concat(t.Rows.Select((row, i) =>
                {
                    var tag = t.HasHeader && i == 0 ? "th" : "td";
                    return "<tr>" + string.Concat(row.Select(cell => $"<{tag}>{Runs(cell)}</{tag}>")) + "</tr>";
                })) + "</table>";
            default: return "";
        }
    }
}

// RTF with native Word lists

public static class RtfOut
{
    /// `native` leaves fonts and headings to the destination document's own styles (Word).
    public static string Render(IEnumerable<Block> blocks, Look look, bool native = false) => new Writer(look, native).Document(blocks.ToList());

    internal sealed class Writer(Look look, bool native)
    {
        private readonly StringBuilder body = new();
        private readonly List<(bool[] Ordered, int[] Starts)> lists = new();
        private readonly HashSet<(int Id, int Level)> used = new();
        private const int Step = 360;
        private int Half => (int)(look.Size * 2);

        public string Document(List<Block> blocks)
        {
            Emit(blocks, 0);
            var s = new StringBuilder("{\\rtf1\\ansi\\ansicpg1252\\uc1\\deff0");
            // Consolas is the monospaced font every Windows has, where the Mac version names Menlo.
            s.Append($"{{\\fonttbl{{\\f0\\fnil {Text(look.Font)};}}{{\\f1\\fmodern Consolas;}}{{\\f2\\ftech\\fcharset2 Symbol;}}{{\\f3\\fmodern Courier New;}}{{\\f4\\fnil\\fcharset2 Wingdings;}}}}");
            s.Append("{\\colortbl;\\red5\\green99\\blue193;\\red242\\green242\\blue242;\\red191\\green191\\blue191;\\red89\\green89\\blue89;}");
            if (native)
            {
                s.Append($"{{\\stylesheet{{\\s0\\f0\\fs{Half} Normal;}}");
                for (int n = 1; n <= 6; n++) s.Append($"{{\\s{n}\\f0\\fs{Half}\\outlinelevel{n - 1}\\sbasedon0\\snext0 heading {n};}}");
                s.Append($"{{\\s7\\f0\\fs{Half}\\sbasedon0\\snext7 List Paragraph;}}}}");
            }
            if (lists.Count > 0)
            {
                s.Append("{\\*\\listtable").Append(string.Concat(lists.Select((l, i) => Definition(i + 1, l)))).Append('}');
                s.Append("{\\*\\listoverridetable").Append(string.Concat(lists.Select((_, i) => $"{{\\listoverride\\listid{i + 1}\\listoverridecount0\\ls{i + 1}}}"))).Append('}');
            }
            return s.Append('\n').Append(body).Append('}').ToString();
        }

        internal static string Text(string s)
        {
            var o = new StringBuilder();
            foreach (char u in s)
            {
                switch (u)
                {
                    case '\\': o.Append("\\\\"); break;
                    case '{': o.Append("\\{"); break;
                    case '}': o.Append("\\}"); break;
                    case '\n': o.Append("\\line "); break;
                    case '\t': o.Append("\\tab "); break;
                    case >= (char)0x20 and < (char)0x7F: o.Append(u); break;
                    case < (char)0x20: break;
                    default: o.Append("\\u").Append(unchecked((short)u)).Append('?'); break;
                }
            }
            return o.ToString();
        }

        private static (int Font, int Code, string Plain) Bullet(int level) =>
            new[] { (2, 0xF0B7, "\\'b7"), (3, 0x6F, "o"), (4, 0xF0A7, "\\'a7") }[level % 3];

        private static string Definition(int id, (bool[] Ordered, int[] Starts) l)
        {
            var s = new StringBuilder($"{{\\list\\listtemplateid{id}\\listhybrid");
            for (int lv = 0; lv < 9; lv++)
            {
                int at = Step * 2 * (lv + 1) - Step * lv;
                var pos = $"\\fi-{Step}\\li{at}\\lin{at}";
                if (l.Ordered[lv])
                {
                    int kind = new[] { 0, 4, 2 }[lv % 3];           // 1. a. i.
                    s.Append($"{{\\listlevel\\levelnfc{kind}\\levelnfcn{kind}\\leveljc0\\leveljcn0\\levelfollow0\\levelstartat{l.Starts[lv]}\\levelspace0\\levelindent0");
                    s.Append($"{{\\leveltext\\'02\\'0{lv}.;}}{{\\levelnumbers\\'01;}}{pos}}}");
                }
                else
                {
                    var b = Bullet(lv);
                    var ch = b.Code == 0x6F ? "o" : $"\\u{unchecked((short)(ushort)b.Code)} ?";
                    s.Append("{\\listlevel\\levelnfc23\\levelnfcn23\\leveljc0\\leveljcn0\\levelfollow0\\levelstartat1\\levelspace0\\levelindent0");
                    s.Append($"{{\\leveltext\\'01{ch};}}{{\\levelnumbers;}}\\f{b.Font}{pos}}}");
                }
            }
            return s.Append($"{{\\listname ;}}\\listid{id}}}").ToString();
        }

        private string RunsOf(IEnumerable<Run> rs, double? size = null, bool bold = false) => string.Concat(rs.Select(r =>
        {
            var c = r.Code ? "\\f1" : "\\f0";
            if (!native || r.Code) c += $"\\fs{(int)Math.Round((size ?? look.Size) * (r.Code ? 0.9 : 1) * 2, MidpointRounding.AwayFromZero)}";
            else c = $"\\fs{Half}";
            if (r.Bold || bold) c += "\\b";
            if (r.Italic) c += "\\i";
            if (r.Strike) c += "\\strike";
            if (r.Link is not { } l) return $"{{{c} {Text(r.Text)}}}";
            var url = Text(l.Replace("\"", "%22"));
            return $"{{\\field{{\\*\\fldinst{{HYPERLINK \"{url}\"}}}}{{\\fldrslt{{{c}\\cf1\\ul {Text(r.Text)}}}}}}}";
        }));

        private void Para(string props, string content) => body.Append($"\\pard\\plain{props} {content}\\par\n");

        private void Emit(List<Block> blocks, int indent, bool tight = false)
        {
            for (int i = 0; i < blocks.Count; i++)
            {
                var b = blocks[i];
                // Two tables in a row would merge into one.
                if (i > 0 && b is Table && blocks[i - 1] is Table) Para("", "");
                switch (b)
                {
                    case Paragraph p: Para($"\\li{indent}\\sa{(tight ? 60 : 160)}", RunsOf(p.Runs)); break;
                    case Heading h when native: Para($"\\s{h.Level}\\outlinelevel{h.Level - 1}", RunsOf(h.Runs)); break;
                    case Heading h:
                        Para($"\\li{indent}\\sb{(h.Level < 3 ? 240 : 160)}\\sa80\\keepn\\outlinelevel{h.Level - 1}", RunsOf(h.Runs, look.Size * Look.HeadingScale[h.Level - 1], true));
                        break;
                    case Rule: Para($"\\li{indent}\\sa160\\brdrb\\brdrs\\brdrw10\\brsp20\\brdrcf3", ""); break;
                    case CodeBlock c: Para($"\\li{indent}\\sa160\\cbpat2", RunsOf([new Run(c.Text, Code: true)])); break;
                    case Quote q: Emit(q.Blocks, indent + 480); break;
                    case ListBlock l:
                        lists.Add((new bool[9], Enumerable.Repeat(1, 9).ToArray()));
                        ListOf(l, 0, lists.Count, indent);
                        break;
                    case Table t: TableOf(t); break;
                }
            }
        }

        private void ListOf(ListBlock list, int level, int id, int indent)
        {
            int lv = Math.Min(level, 8);
            lists[id - 1].Ordered[lv] = list.Ordered;
            lists[id - 1].Starts[lv] = list.Start;
            int li = indent + Step * (lv + 2);
            for (int n = 0; n < list.Items.Count; n++)
            {
                var rest = Rendering.ItemBlocks(list.Items[n]);
                var first = new List<Run>();
                if (rest.Count > 0 && rest[0] is Paragraph p) { first = p.Runs; rest = rest.Skip(1).ToList(); }
                else if (rest.Count > 0 && rest[0] is Heading h) { first = h.Runs.Select(r => r with { Bold = true }).ToList(); rest = rest.Skip(1).ToList(); }
                var b = Bullet(lv);
                var label = list.Ordered ? $"{{\\listtext\\f0 {Number(list.Start + n, lv)}.\\tab}}" : $"{{\\listtext\\f{b.Font} {b.Plain}\\tab}}";
                bool last = n == list.Items.Count - 1 && level == 0 && rest.Count == 0;
                body.Append($"\\pard\\plain{(native ? "\\s7" : "")}\\fi-{Step}\\li{li}\\lin{li}\\sa{(last ? 160 : 40)}\\ls{id}\\ilvl{lv} {label}{RunsOf(first)}\\par\n");
                used.Add((id, lv));
                foreach (var x in rest)
                {
                    if (x is ListBlock sub)
                    {
                        // One Word list has one numbering style per level, so a clash starts a new list.
                        int deeper = Math.Min(lv + 1, 8);
                        bool clash = used.Contains((id, deeper)) && (lists[id - 1].Ordered[deeper] != sub.Ordered || (sub.Ordered && lists[id - 1].Starts[deeper] != sub.Start));
                        if (clash)
                        {
                            lists.Add((new bool[9], Enumerable.Repeat(1, 9).ToArray()));
                            ListOf(sub, level + 1, lists.Count, indent);
                        }
                        else ListOf(sub, level + 1, id, indent);
                    }
                    else Emit([x], li, true);
                }
            }
        }

        internal static string Number(int n, int level)
        {
            switch (level % 3)
            {
                case 1:
                    int at = Math.Max(n, 1) - 1;
                    return new string((char)('a' + at % 26), at / 26 + 1);
                case 2:
                    int left = n;
                    var o = new StringBuilder();
                    foreach (var (v, s) in new[] { (1000, "m"), (900, "cm"), (500, "d"), (400, "cd"), (100, "c"), (90, "xc"), (50, "l"), (40, "xl"), (10, "x"), (9, "ix"), (5, "v"), (4, "iv"), (1, "i") })
                        while (left >= v) { o.Append(s); left -= v; }
                    return o.ToString();
                default: return n.ToString();
            }
        }

        private void TableOf(Table t)
        {
            int cols = t.Rows.Count > 0 ? t.Rows[0].Count : 0;
            if (cols == 0) return;
            int width = 9360 / cols;
            for (int i = 0; i < t.Rows.Count; i++)
            {
                bool head = t.HasHeader && i == 0;
                body.Append("\\trowd\\trgaph108\\trleft0\\trautofit1").Append(head ? "\\trhdr" : "");
                for (int c = 0; c < cols; c++)
                {
                    foreach (var side in "tlbr") body.Append($"\\clbrdr{side}\\brdrs\\brdrw10\\brdrcf3");
                    if (head) body.Append("\\clcbpat2");
                    body.Append($"\\cellx{width * (c + 1)}");
                }
                body.Append('\n');
                foreach (var cell in t.Rows[i]) body.Append($"\\pard\\plain\\intbl\\sb40\\sa40 {RunsOf(cell, bold: head)}\\cell\n");
                body.Append("\\row\n");
            }
        }
    }
}

// Plain text and Markdown

public static class TextOut
{
    /// Readable text without Markdown symbols.
    public static string Plain(IEnumerable<Block> blocks) => Render(blocks, false);
    public static string Markdown(IEnumerable<Block> blocks) => Render(blocks, true);

    private static string Runs(IEnumerable<Run> rs, bool md)
    {
        if (!md) return string.Concat(rs.Select(r => r.Link is { } l && l != r.Text && !l.EndsWith(r.Text, StringComparison.Ordinal) ? $"{r.Text} ({l})" : r.Text));
        return string.Concat(rs.Select(r =>
        {
            // Markers must hug the words, so outer spaces move outside them.
            var t = r.Text.Trim();
            if (t.Length == 0) return r.Text;
            int leadLength = r.Text.Length - r.Text.TrimStart().Length;
            string lead = r.Text[..leadLength], trail = r.Text[(leadLength + t.Length)..];
            if (r.Code) t = $"`{t}`";
            if (r.Strike) t = $"~~{t}~~";
            if (r.Italic) t = $"*{t}*";
            if (r.Bold) t = $"**{t}**";
            if (r.Link is { } l) t = l == r.Text ? l : $"[{t}]({l})";
            return lead + t + trail;
        })).Replace("\n", "  \n");
    }

    private static string Render(IEnumerable<Block> blocks, bool md) => string.Join("\n\n", blocks.Select(b =>
    {
        switch (b)
        {
            case Paragraph p: return Runs(p.Runs, md);
            case Heading h: return (md ? new string('#', h.Level) + " " : "") + Runs(h.Runs, md);
            case Rule: return md ? "---" : "———";
            case CodeBlock c: return md ? $"```\n{c.Text}\n```" : c.Text;
            case Quote q: return string.Join("\n", Render(q.Blocks, md).Split('\n').Select(line => (md ? "> " : "    ") + line));
            case ListBlock l:
                return string.Join("\n", l.Items.Select((it, i) =>
                {
                    var mark = l.Ordered ? $"{l.Start + i}. " : md ? "- " : "• ";
                    var check = it.Checked is bool on ? (md ? (on ? "[x] " : "[ ] ") : (on ? "☑ " : "☐ ")) : "";
                    var pad = new string(' ', md ? mark.Length : 4);
                    var text = new StringBuilder();
                    for (int k = 0; k < it.Blocks.Count; k++)
                    {
                        if (k > 0) text.Append(it.Blocks[k] is ListBlock ? "\n" : md ? "\n\n" : "\n");
                        text.Append(Render([it.Blocks[k]], md));
                    }
                    var ls = text.ToString().Split('\n');
                    return mark + check + string.Join("\n", ls.Select((x, n) => n == 0 || x.Length == 0 ? x : pad + x));
                }));
            case Table t:
                if (!md) return string.Join("\n", t.Rows.Select(row => string.Join("\t", row.Select(cell => Runs(cell, false).Replace("\n", " ")))));
                var lines = t.Rows.Select(row => "| " + string.Join(" | ", row.Select(cell => Runs(cell, true).Replace("  \n", "<br>").Replace("|", "\\|"))) + " |").ToList();
                int cols = t.Rows.Count > 0 ? t.Rows[0].Count : 0;
                if (!t.HasHeader) lines.Insert(0, "|" + string.Concat(Enumerable.Repeat("  |", cols)));
                lines.Insert(Math.Min(1, lines.Count), "|" + string.Concat(Enumerable.Repeat(" --- |", cols)));
                return string.Join("\n", lines);
            default: return "";
        }
    }));
}
