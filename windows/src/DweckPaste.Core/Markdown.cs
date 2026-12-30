using System.Text;
using System.Text.RegularExpressions;

namespace DweckPaste.Core;

public static class Markdown
{
    // Detection

    /// True when plain text is clearly Markdown (or typed bullets), so ordinary prose is left alone.
    public static bool LooksLikeMarkdown(string text)
    {
        var lines = Split(text);
        var filled = lines.Where(l => !IsBlank(l)).ToList();
        if (filled.Count == 0) return false;
        int items = filled.Count(l => MarkerOf(l) != null);
        if (items >= 2 || (items == 1 && MarkerOf(filled[0]) != null)) return true;
        for (int i = 0; i < lines.Count; i++)
        {
            var l = lines[i];
            if (Fence(l) != null) return true;
            if (HeadingOf(l) != null && (i + 1 == lines.Count || IsBlank(lines[i + 1]))) return true;
            if (i + 1 < lines.Count && l.Contains('|') && IsTableRule(lines[i + 1])) return true;
        }
        return InlineHint.IsMatch(text);
    }

    private static readonly Regex InlineHint = new(@"\*\*[^\s*][^\n]*?\*\*|\[[^\]\n]+\]\((https?://|mailto:)[^)\s]+\)", RegexOptions.Compiled);

    // Blocks

    public static List<Block> Parse(string text) => Bullets.Promote(Blocks(Split(text)));

    internal static List<string> Split(string t) =>
        t.Replace("\r\n", "\n").Replace("\r", "\n").Replace("\t", "    ").Replace("\u00A0", " ").Split('\n').ToList();

    internal static bool IsBlank(string s) => s.All(char.IsWhiteSpace);
    internal static int Indent(string s) { int n = 0; while (n < s.Length && s[n] == ' ') n++; return n; }
    private static int Leading(string s, char c, int from = 0) { int n = from; while (n < s.Length && s[n] == c) n++; return n - from; }

    internal readonly record struct ListMarker(int Indent, bool Ordered, int Number, int Width, string Content);

    internal static ListMarker? MarkerOf(string line)
    {
        if (IsRule(line)) return null;
        int ind = Indent(line);
        var rest = line[ind..];
        if (rest.Length == 0) return null;
        char c = rest[0];
        if ("-*+–".Contains(c) || Bullets.Glyphs.Contains(c))
        {
            var after = rest[1..];
            if (after.Length == 0 || after[0] != ' ') return null;
            int sp = Leading(after, ' ');
            if (after.Length <= sp) return null;
            return new ListMarker(ind, false, 0, 1 + sp, after[sp..]);
        }
        int digits = 0;
        while (digits < rest.Length && rest[digits] >= '0' && rest[digits] <= '9') digits++;
        if (digits < 1 || digits > 3) return null;
        var tail = rest[digits..];
        if (tail.Length < 2 || (tail[0] != '.' && tail[0] != ')') || tail[1] != ' ') return null;
        var body = tail[1..];
        int spaces = Leading(body, ' ');
        if (body.Length <= spaces) return null;
        return new ListMarker(ind, true, int.Parse(rest[..digits]), digits + 1 + spaces, body[spaces..]);
    }

    private static readonly Regex ClosingHashes = new(@"\s+#+$", RegexOptions.Compiled);

    internal static (int Level, string Text)? HeadingOf(string line)
    {
        if (Indent(line) >= 4) return null;
        var t = line.Trim();
        int n = Leading(t, '#');
        if (n < 1 || n > 6 || t.Length <= n || t[n] != ' ') return null;
        var body = ClosingHashes.Replace(t[n..].Trim(), "");
        return body.Length == 0 ? null : (n, body);
    }

    internal static bool IsRule(string line)
    {
        var t = new string(line.Where(ch => !char.IsWhiteSpace(ch)).ToArray());
        if (t.Length < 3 || !"-*_".Contains(t[0])) return false;
        return t.All(ch => ch == t[0]);
    }

    internal static string? Fence(string line)
    {
        var t = line.TrimStart(' ');
        foreach (var c in "`~")
        {
            int n = Leading(t, c);
            if (n >= 3 && !t[n..].Contains(c)) return new string(c, n);
        }
        return null;
    }

    private static readonly Regex TableRule = new(@"^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$", RegexOptions.Compiled);
    internal static bool IsTableRule(string line) => line.Contains('-') && TableRule.IsMatch(line) && line.Contains('|');

    private static readonly Regex Break = new(@"<br\s*/?>", RegexOptions.Compiled);

    internal static List<List<Run>> Cells(string line)
    {
        var t = line.Trim();
        if (t.StartsWith('|')) t = t[1..];
        if (t.EndsWith('|') && !t.EndsWith("\\|")) t = t[..^1];
        var cells = new List<StringBuilder> { new() };
        bool esc = false, code = false;
        foreach (var c in t)
        {
            if (esc) { cells[^1].Append(c == '|' ? "|" : "\\" + c); esc = false; continue; }
            if (c == '\\') { esc = true; continue; }
            if (c == '`') code = !code;
            if (c == '|' && !code) cells.Add(new()); else cells[^1].Append(c);
        }
        if (esc) cells[^1].Append('\\');
        return cells.Select(cell => Inline(Break.Replace(cell.ToString(), "\n")).Tidied()).ToList();
    }

    internal static string Dedent(string line, int n) => line[Math.Min(n, Indent(line))..];

    private static readonly Regex Checkbox = new(@"^\[[ xX]\]\s+", RegexOptions.Compiled);

    internal static List<Block> Blocks(List<string> lines)
    {
        var o = new List<Block>();
        var para = new List<string>();
        int i = 0;
        void Flush()
        {
            if (para.Count == 0) return;
            var runs = Inline(JoinSoft(para)).Tidied();
            if (runs.Count > 0) o.Add(new Paragraph(runs));
            para = new();
        }
        while (i < lines.Count)
        {
            var line = lines[i];
            if (IsBlank(line)) { Flush(); i++; continue; }
            if (Fence(line) is { } f)
            {
                Flush();
                int ind = Indent(line);
                var body = new List<string>();
                i++;
                while (i < lines.Count)
                {
                    var t = lines[i].Trim();
                    if (t.StartsWith(f, StringComparison.Ordinal) && t.All(ch => ch == f[0])) break;
                    body.Add(Dedent(lines[i], ind)); i++;
                }
                i++;
                o.Add(new CodeBlock(string.Join("\n", body)));
                continue;
            }
            if (HeadingOf(line) is { } h) { Flush(); o.Add(new Heading(h.Level, Inline(h.Text).Tidied())); i++; continue; }
            if (IsRule(line)) { Flush(); o.Add(new Rule()); i++; continue; }
            if (line.Contains('|') && i + 1 < lines.Count && IsTableRule(lines[i + 1]))
            {
                Flush();
                var rows = new List<List<List<Run>>> { Cells(line) };
                int width = rows[0].Count;
                i += 2;
                while (i < lines.Count && !IsBlank(lines[i]) && lines[i].Contains('|')) { rows.Add(Cells(lines[i])); i++; }
                rows = rows.Select(r => r.Concat(Enumerable.Range(0, Math.Max(0, width - r.Count)).Select(_ => new List<Run>())).Take(width).ToList()).ToList();
                o.Add(new Table(rows, true));
                continue;
            }
            if (line.TrimStart(' ').StartsWith('>'))
            {
                Flush();
                var inner = new List<string>();
                while (i < lines.Count && !IsBlank(lines[i]))
                {
                    var t = lines[i].TrimStart(' ');
                    if (t.StartsWith('>')) { t = t[1..]; if (t.StartsWith(' ')) t = t[1..]; }
                    else if (MarkerOf(t) != null || HeadingOf(t) != null) break;
                    inner.Add(t); i++;
                }
                o.Add(new Quote(Blocks(inner)));
                continue;
            }
            if (MarkerOf(line) is { } m) { Flush(); o.Add(ListOf(lines, ref i, m)); continue; }
            para.Add(line); i++;
        }
        Flush();
        return o;
    }

    private static Block ListOf(List<string> lines, ref int i, ListMarker first)
    {
        var items = new List<ListItem>();
        while (i < lines.Count && MarkerOf(lines[i]) is { } m && m.Ordered == first.Ordered && m.Indent <= first.Indent + 1)
        {
            var body = new List<string> { m.Content };
            bool blank = false;
            i++;
            while (i < lines.Count)
            {
                var l = lines[i];
                if (IsBlank(l)) { blank = true; body.Add(""); i++; continue; }
                int ind = Indent(l);
                // Nested content may be indented less than CommonMark asks for: chat apps often use two spaces.
                bool nested = ind >= m.Indent + 2;
                bool lazy = !blank && MarkerOf(l) == null && HeadingOf(l) == null && Fence(l) == null && !IsRule(l);
                if (!nested && !lazy) break;
                body.Add(Dedent(l, Math.Min(ind, m.Indent + m.Width))); i++;
                blank = false;
            }
            bool? isChecked = null;
            var box = Checkbox.Match(body[0]);
            if (box.Success) { isChecked = !body[0].StartsWith("[ ]"); body[0] = body[0][box.Length..]; }
            items.Add(new ListItem(Blocks(body), isChecked));
        }
        return new ListBlock(first.Ordered, first.Ordered ? first.Number : 1, items);
    }

    /// Hard-wrapped prose is re-flowed; short lines (addresses, sign-offs) keep their breaks.
    private static string JoinSoft(List<string> lines)
    {
        var o = new StringBuilder();
        bool EndsWith(string s) => o.Length >= s.Length && o.ToString(o.Length - s.Length, s.Length) == s;
        for (int i = 0; i < lines.Count; i++)
        {
            var l = lines[i];
            var t = l.Trim();
            if (i == 0) { o.Append(t); if (l.EndsWith("  ")) o.Append("  "); continue; }
            bool hard = EndsWith("  ") || EndsWith("\\") || lines[i - 1].Length < 60;
            while (o.Length > 0 && (o[^1] == ' ' || (hard && o[^1] == '\\'))) o.Length--;
            o.Append(hard ? "\n" : " ").Append(t);
            if (l.EndsWith("  ")) o.Append("  ");
        }
        return o.ToString();
    }

    // Inline

    internal static List<Run> Inline(string s) => Inline(s.ToCharArray(), new Run(""));

    private static readonly (char[] Mark, Func<Run, Run> Apply)[] Delimiters =
    [
        (['*', '*'], r => r with { Bold = true }), (['_', '_'], r => r with { Bold = true }),
        (['~', '~'], r => r with { Strike = true }),
        (['*'], r => r with { Italic = true }), (['_'], r => r with { Italic = true }),
    ];

    private static readonly Regex AutoLink = new(@"^(https?://|mailto:)\S+$", RegexOptions.Compiled);

    private static List<Run> Inline(char[] c, Run style)
    {
        var o = new List<Run>();
        var buf = new StringBuilder();
        int i = 0;
        void Flush() { if (buf.Length > 0) { o.Add(style with { Text = buf.ToString() }); buf.Clear(); } }
        char? At(int k) => k >= 0 && k < c.Length ? c[k] : null;
        bool Matches(char[] d, int k)
        {
            if (k < 0 || k + d.Length > c.Length) return false;
            for (int j = 0; j < d.Length; j++) if (c[k + j] != d[j]) return false;
            return true;
        }
        int Ticks(int k) { int n = k; while (n < c.Length && c[n] == '`') n++; return n - k; }

        int? Close(char[] d, int from)
        {
            int k = from;
            while (k + d.Length <= c.Length)
            {
                if (c[k] == '\\') { k += 2; continue; }
                if (c[k] == '`')
                {
                    int e = Array.IndexOf(c, '`', k + 1);
                    if (e >= 0) { k = e + 1; continue; }
                }
                if (d.Length == 1 && c[k] == d[0] && At(k + 1) == d[0])      // ** inside *…*
                {
                    int e = k;
                    while (At(e) == d[0]) e++;
                    if ((e - k) % 2 == 0) { k = e; continue; }
                    k = e - 1;
                }
                if (Matches(d, k) && k > from && !char.IsWhiteSpace(c[k - 1]))
                {
                    if (d.Length == 2 && At(k + 2) == d[0]) k += 1;     // *** closes the inner * first
                    if (d[0] == '_' && At(k + d.Length) is char n && (char.IsLetter(n) || char.IsNumber(n))) { k += d.Length; continue; }
                    return k;
                }
                k += 1;
            }
            return null;
        }

        while (i < c.Length)
        {
            char ch = c[i];
            if (ch == '\\' && At(i + 1) is char next && next < 128 && (char.IsPunctuation(next) || char.IsSymbol(next))) { buf.Append(next); i += 2; continue; }
            if (ch == '`')
            {
                int n = Ticks(i), k = i + n;
                while (k < c.Length)
                {
                    int m = Ticks(k);
                    if (m == n) break;
                    k += Math.Max(m, 1);
                }
                if (k < c.Length)
                {
                    Flush();
                    var text = new string(c, i + n, k - (i + n));
                    if (n > 1) text = text.Trim(' ', '\t');
                    o.Add(style with { Code = true, Text = text });
                    i = k + n; continue;
                }
                buf.Append('`', n); i += n; continue;
            }
            bool handled = false;
            foreach (var (d, apply) in Delimiters)
            {
                if (!Matches(d, i)) continue;
                if (At(i + d.Length) is not char n || char.IsWhiteSpace(n)) continue;
                if (d[0] == '_' && At(i - 1) is char p && (char.IsLetter(p) || char.IsNumber(p))) continue;
                if (d.Length == 1 && n == d[0]) continue;
                if (Close(d, i + d.Length) is not int e) continue;
                Flush();
                o.AddRange(Inline(c[(i + d.Length)..e], apply(style)));
                i = e + d.Length; handled = true; break;
            }
            if (handled) continue;
            bool isImage = ch == '!' && At(i + 1) == '[';
            if (ch == '[' || isImage)
            {
                if (LinkAt(c, i + (isImage ? 2 : 1)) is { } link)
                {
                    Flush();
                    o.AddRange(Inline(link.Label, isImage ? style : style with { Link = link.Url }));
                    i = link.End; continue;
                }
            }
            if (ch == '<')
            {
                int e = Array.IndexOf(c, '>', i);
                if (e >= 0)
                {
                    var u = new string(c, i + 1, e - i - 1);
                    if (AutoLink.IsMatch(u)) { Flush(); o.Add(style with { Text = u, Link = u }); i = e + 1; continue; }
                }
            }
            buf.Append(ch); i++;
        }
        Flush();
        return o;
    }

    private static (char[] Label, string Url, int End)? LinkAt(char[] c, int s)
    {
        int depth = 1, k = s;
        while (k < c.Length)
        {
            if (c[k] == '[') depth++;
            else if (c[k] == ']') { depth--; if (depth == 0) break; }
            k++;
        }
        if (k + 1 >= c.Length || c[k + 1] != '(') return null;
        int e = k + 2;
        depth = 1;
        while (e < c.Length)
        {
            if (c[e] == '(') depth++;
            else if (c[e] == ')') { depth--; if (depth == 0) break; }
            e++;
        }
        if (e >= c.Length) return null;
        var url = new string(c, k + 2, e - (k + 2)).Split(' ', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault() ?? "";
        return url.Length == 0 ? null : (c[s..k], url, e + 1);
    }
}
