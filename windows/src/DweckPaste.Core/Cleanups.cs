using System.Text;
using System.Text.RegularExpressions;

namespace DweckPaste.Core;

public enum Quotes { Keep, Straight, Curly }

/// Tidying done to text on its way into another app. The history keeps what was copied.
/// Code is never changed: fenced blocks, `inline code`, and their HTML equivalents.
/// Trackers: take tracking parameters out of links. Invisibles: zero-width characters and non-breaking spaces.
/// Spacing: outer blank space and runs of blank lines.
public sealed record Cleanups(bool Trackers = false, bool Invisibles = false, bool Spacing = false, Quotes Quotes = Quotes.Keep)
{
    public static readonly Cleanups None = new();
    /// Only the two that remove what nobody meant to copy.
    public static readonly Cleanups Standard = new(Trackers: true, Invisibles: true);
    [System.Text.Json.Serialization.JsonIgnore] public bool IsEmpty => this == None;

    /// What came just before, so quotes know which way to face across styled runs.
    internal sealed class Context { public char? Before; }

    // Plain text

    /// Text as it was copied, which may be Markdown.
    /// Windows text usually ends its lines with CR LF. The clean-ups work on LF and the result gets its CR LF back.
    public string Apply(string text)
    {
        if (IsEmpty) return text;
        if (!text.Contains("\r\n")) return ApplyLines(text);
        return ApplyLines(text.Replace("\r\n", "\n")).Replace("\n", "\r\n");
    }

    private string ApplyLines(string text)
    {
        var lines = new List<(string Text, bool Code)>();
        var prose = new List<string>();
        string? fence = null;
        var context = new Context();
        void Flush()
        {
            if (prose.Count == 0) return;
            lines.AddRange(Span(string.Join("\n", prose), context).Split('\n').Select(l => (l, false)));
            prose.Clear();
        }
        foreach (var line in text.Split('\n'))
        {
            if (fence != null)
            {
                lines.Add((line, true));
                if (Markdown.Fence(line) is { } f && f.StartsWith(fence, StringComparison.Ordinal) && line.Trim(' ', '\t') == f) fence = null;
            }
            else if (Markdown.Fence(line) is { } f)
            {
                Flush(); fence = f; lines.Add((line, true)); context = new Context();
            }
            else prose.Add(line);
        }
        Flush();
        return Spacing ? Spaced(lines) : string.Join("\n", lines.Select(l => l.Text));
    }

    /// Prose between code blocks. `inline code` is stepped over.
    private string Span(string s, Context context)
    {
        var o = new StringBuilder();
        int at = 0;
        while (true)
        {
            int tick = s.IndexOf('`', at);
            if (tick < 0) break;
            int end = tick;
            while (end < s.Length && s[end] == '`') end++;
            int close = s.IndexOf(s[tick..end], end, StringComparison.Ordinal);
            if (close < 0) break;
            int after = close + (end - tick);
            o.Append(Characters(s[at..tick], context)).Append(s, tick, after - tick);
            context.Before = '`';
            at = after;
        }
        return o.Append(Characters(s[at..], context)).ToString();
    }

    internal string Characters(string s, Context context)
    {
        var t = s;
        if (Trackers) t = WithoutTrackersIn(t);
        if (Invisibles) t = WithoutInvisibles(t);
        if (Quotes == Quotes.Straight) t = Straightened(t);
        if (Quotes == Quotes.Curly) t = Curled(t, context.Before);
        if (t.Length > 0) context.Before = t[^1];
        return t;
    }

    // Understood copies

    /// A few words for a row in Settings, such as "links, curly quotes".
    [System.Text.Json.Serialization.JsonIgnore]
    public string Summary
    {
        get
        {
            var on = new[] { Trackers ? "links" : null, Invisibles ? "invisible characters" : null, Spacing ? "blank space" : null,
                Quotes == Quotes.Straight ? "straight quotes" : Quotes == Quotes.Curly ? "curly quotes" : null }.OfType<string>().ToList();
            return on.Count == 0 ? "nothing" : string.Join(", ", on);
        }
    }

    public List<Block> Apply(IEnumerable<Block> blocks)
    {
        if (IsEmpty) return blocks.ToList();
        var o = new List<Block>();
        foreach (var b in blocks)
        {
            switch (b)
            {
                case Paragraph p:
                    var t = RunsOf(p.Runs);
                    if (t.Count > 0 || p.Runs.Count == 0) o.Add(new Paragraph(t));
                    break;
                case Heading h: o.Add(new Heading(h.Level, RunsOf(h.Runs))); break;
                case ListBlock l: o.Add(new ListBlock(l.Ordered, l.Start, l.Items.Select(i => new ListItem(Apply(i.Blocks), i.Checked)).ToList())); break;
                case Quote q: o.Add(new Quote(Apply(q.Blocks))); break;
                case Table tb: o.Add(new Table(tb.Rows.Select(r => r.Select(RunsOf).ToList()).ToList(), tb.HasHeader)); break;
                default: o.Add(b); break;
            }
        }
        return o;
    }

    private static readonly Regex BlankRuns = new(@"\n([ \t]*\n){2,}", RegexOptions.Compiled);

    private List<Run> RunsOf(List<Run> rs)
    {
        var context = new Context();
        var o = rs.Select(r =>
        {
            if (Trackers && r.Link is { } l) r = r with { Link = WithoutTrackers(l) };
            if (r.Code) { if (r.Text.Length > 0) context.Before = r.Text[^1]; return r; }
            var text = Characters(r.Text, context);
            if (Spacing) text = BlankRuns.Replace(text, "\n\n");
            return r with { Text = text };
        }).ToList();
        return Spacing || Invisibles ? o.Tidied() : o;
    }

    // HTML

    private static readonly HashSet<string> CodeTags = ["pre", "code", "kbd", "samp", "tt", "textarea"];

    /// The same page with its words tidied. Tags, styles and code are passed through as they are.
    public string ApplyHtml(string s)
    {
        if (!(Trackers || Invisibles || Quotes != Quotes.Keep)) return s;
        var o = new StringBuilder();
        int i = 0, code = 0;
        var context = new Context();
        while (i < s.Length)
        {
            if (s[i] != '<')
            {
                int end = s.IndexOf('<', i);
                if (end < 0) end = s.Length;
                var raw = s[i..end];
                var (text, unknown) = Decoded(raw);
                var clean = code > 0 ? text : Characters(text, context);
                o.Append(clean == text ? raw : Escaped(clean, unknown));
                i = end; continue;
            }
            if (string.CompareOrdinal(s, i, "<!--", 0, 4) == 0)
            {
                int end = s.IndexOf("-->", i, StringComparison.Ordinal);
                end = end < 0 ? s.Length : end + 3;
                o.Append(s, i, end - i); i = end; continue;
            }
            int close = TagEnd(s, i);
            if (close < 0) { o.Append(s, i, s.Length - i); break; }
            var tag = s[i..(close + 1)];
            bool closing = tag.StartsWith("</", StringComparison.Ordinal);
            int nameStart = closing ? 2 : 1, nameEnd = nameStart;
            while (nameEnd < tag.Length && char.IsLetterOrDigit(tag[nameEnd])) nameEnd++;
            var name = tag[nameStart..nameEnd].ToLowerInvariant();
            i = close + 1;
            if (name is "script" or "style" && !closing)
            {
                // Their contents aren't HTML, so "<" inside means nothing.
                int end = s.IndexOf("</" + name, i, StringComparison.OrdinalIgnoreCase);
                if (end < 0) end = s.Length;
                o.Append(tag).Append(s, i, end - i); i = end; continue;
            }
            if (CodeTags.Contains(name) && !tag.EndsWith("/>", StringComparison.Ordinal)) code = Math.Max(0, code + (closing ? -1 : 1));
            if (Html.BlockTags.Contains(name) || name == "br") context = new Context();
            if (Trackers && name == "a" && !closing) tag = CleanHref(tag);
            o.Append(tag);
        }
        return o.ToString();
    }

    /// The ">" that ends the tag starting at `i`, not one inside a quoted attribute. -1 when there is none.
    private static int TagEnd(string s, int i)
    {
        char? quote = null;
        for (int k = i + 1; k < s.Length; k++)
        {
            char c = s[k];
            if (quote is char q) { if (c == q) quote = null; }
            else if (c == '"' || c == '\'') quote = c;
            else if (c == '>') return k;
        }
        return -1;
    }

    private static readonly Regex HrefRE = new(@"(\shref\s*=\s*)(?:""([^""]*)""|'([^']*)')", RegexOptions.IgnoreCase | RegexOptions.Compiled);

    private static string CleanHref(string tag)
    {
        var m = HrefRE.Match(tag);
        if (!m.Success) return tag;
        var value = m.Groups[2].Success ? m.Groups[2] : m.Groups[3];
        var url = Html.Unescape(value.Value);
        var clean = WithoutTrackers(url);
        if (clean == url) return tag;
        return tag[..value.Index] + Escaped(clean).Replace("\"", "&quot;").Replace("'", "&#39;") + tag[(value.Index + value.Length)..];
    }

    private static readonly Regex EntityRE = new("&#?[A-Za-z0-9]+;", RegexOptions.Compiled);
    private const int Placeholder = 0xF0000;        // private use, far from anything real

    /// Text with its entities read. Ones this app doesn't know are set aside and put back untouched.
    private static (string Text, List<string> Unknown) Decoded(string raw)
    {
        var unknown = new List<string>();
        if (!raw.Contains('&')) return (raw, unknown);
        var o = new StringBuilder();
        int at = 0;
        foreach (Match m in EntityRE.Matches(raw))
        {
            var value = Html.Unescape(m.Value);
            o.Append(raw, at, m.Index - at); at = m.Index + m.Length;
            if (value != m.Value) o.Append(value);
            else { o.Append(char.ConvertFromUtf32(Placeholder + unknown.Count)); unknown.Add(m.Value); }
        }
        return (o.Append(raw, at, raw.Length - at).ToString(), unknown);
    }

    /// Numbers for everything outside ASCII, so the result reads the same whatever encoding the reader assumes.
    private static string Escaped(string s, List<string>? unknown = null)
    {
        var o = new StringBuilder();
        foreach (var u in s.EnumerateRunes())
        {
            if (u.Value == '&') o.Append("&amp;");
            else if (u.Value == '<') o.Append("&lt;");
            else if (u.Value == '>') o.Append("&gt;");
            else if (u.IsAscii) o.Append((char)u.Value);
            else if (unknown != null && u.Value >= Placeholder && u.Value - Placeholder < unknown.Count) o.Append(unknown[u.Value - Placeholder]);
            else o.Append("&#").Append(u.Value).Append(';');
        }
        return o.ToString();
    }

    // The clean-ups themselves

    /// Parameters that only say where a click came from. Names must match exactly; anything else is the site's own.
    private static readonly HashSet<string> TrackerNames =
    [
        "fbclid", "gclid", "gclsrc", "dclid", "gbraid", "wbraid", "msclkid", "twclid", "ttclid", "yclid", "li_fat_id", "igshid", "igsh",
        "mc_cid", "mc_eid", "_hsenc", "_hsmi", "__hssc", "__hstc", "__hsfp", "hsctatracking", "mkt_tok", "oly_anon_id", "oly_enc_id",
        "vero_id", "vero_conv", "_openstat", "srsltid", "_ga", "_gl",
    ];

    internal static bool IsTracker(string name)
    {
        var n = name.ToLowerInvariant();
        return (n.StartsWith("utm_", StringComparison.Ordinal) && n.Length > 4) || TrackerNames.Contains(n);
    }

    /// One web address without its tracking parameters. Everything else stays exactly as written.
    public static string WithoutTrackers(string url)
    {
        if (!url.StartsWith("http://", StringComparison.OrdinalIgnoreCase) && !url.StartsWith("https://", StringComparison.OrdinalIgnoreCase)) return url;
        int q = url.IndexOf('?');
        if (q < 0) return url;
        int hash = url.IndexOf('#', q);
        if (hash < 0) hash = url.Length;
        if (url.AsSpan(0, q).Contains('#')) return url;       // the "?" belongs to the fragment
        var parts = url[(q + 1)..hash].Split('&');
        var kept = parts.Where(p => !IsTracker(p.Split('=')[0])).ToList();
        if (kept.Count == parts.Length) return url;
        return url[..q] + (kept.Count == 0 ? "" : "?" + string.Join("&", kept)) + url[hash..];
    }

    private static readonly Regex UrlRE = new(@"https?://[^\s<>""“”‘’`]+", RegexOptions.IgnoreCase | RegexOptions.Compiled);

    /// Every web address in a piece of writing.
    internal static string WithoutTrackersIn(string text)
    {
        if (!text.Contains('?') || !text.Contains("http", StringComparison.OrdinalIgnoreCase)) return text;
        var o = new StringBuilder();
        int at = 0;
        foreach (Match m in UrlRE.Matches(text))
        {
            var url = Address(m.Value);
            o.Append(text, at, m.Index - at).Append(WithoutTrackers(url));
            at = m.Index + url.Length;
        }
        return o.Append(text, at, text.Length - at).ToString();
    }

    /// Leaves off the punctuation that follows an address in a sentence, and a bracket that closes one opened before it.
    private static string Address(string s)
    {
        while (s.Length > 0)
        {
            char l = s[^1];
            if (".,;:!?'*_~".Contains(l)) { s = s[..^1]; continue; }
            char open = l switch { ')' => '(', ']' => '[', '}' => '{', _ => '\0' };
            if (open != '\0' && s.Count(c => c == l) > s.Count(c => c == open)) { s = s[..^1]; continue; }
            break;
        }
        return s;
    }

    private static bool IsInvisible(int v) => v is 0xA0 or 0xAD or (>= 0x200B and <= 0x200D) or 0x202F or 0x2060 or 0xFEFF;

    /// Zero-width characters go, and non-breaking spaces become ordinary ones.
    /// A joiner between two non-ASCII characters is kept: emoji, Arabic, Persian and Indic scripts need it.
    public static string WithoutInvisibles(string s)
    {
        var u = s.EnumerateRunes().ToList();
        if (!u.Any(r => IsInvisible(r.Value))) return s;
        var o = new StringBuilder();
        for (int i = 0; i < u.Count; i++)
        {
            switch (u[i].Value)
            {
                case 0x200B or 0x2060 or 0xFEFF or 0xAD: break;
                case 0x200C or 0x200D:
                    if (i > 0 && i + 1 < u.Count && !u[i - 1].IsAscii && !u[i + 1].IsAscii) o.Append(u[i].ToString());
                    break;
                case 0xA0 or 0x202F: o.Append(' '); break;
                default: o.Append(u[i].ToString()); break;
            }
        }
        return o.ToString();
    }

    public static string Straightened(string s) =>
        string.Create(s.Length, s, (span, src) =>
        {
            for (int i = 0; i < src.Length; i++) span[i] = "“”„‟".Contains(src[i]) ? '"' : "‘’‚‛".Contains(src[i]) ? '\'' : src[i];
        });

    /// Opening after a space, a bracket or a dash; closing, or an apostrophe, anywhere else.
    public static string Curled(string s, char? before = null)
    {
        var o = new StringBuilder(s.Length);
        char? prev = before;
        foreach (char c in s)
        {
            bool opens = prev is not char p || char.IsWhiteSpace(p) || "([{<—–-/“‘".Contains(p);
            o.Append(c switch { '"' => opens ? '“' : '”', '\'' => opens ? '‘' : '’', _ => c });
            prev = o[^1];
        }
        return o.ToString();
    }

    /// No blank space at either end, and never more than one blank line in a row. Lines inside code blocks are left be.
    private static string Spaced(List<(string Text, bool Code)> lines)
    {
        var o = new List<(string Text, bool Code)>();
        bool blank = false;
        foreach (var line in lines)
        {
            if (!line.Code && Markdown.IsBlank(line.Text)) { blank = true; continue; }
            if (blank && o.Count > 0) o.Add(("", false));
            blank = false;
            o.Add(line);
        }
        if (o.Count == 0) return "";
        // An indented first line stays indented when the next one is too: that is a block, not stray space.
        bool block = o.Count > 1 && o[1].Text.Length > 0 && o[1].Text[0] is ' ' or '\t';
        if (!o[0].Code && !block) o[0] = (o[0].Text.TrimStart(' ', '\t'), false);
        if (!o[^1].Code) o[^1] = (o[^1].Text.TrimEnd(), false);
        return string.Join("\n", o.Select(l => l.Text));
    }
}
