namespace DweckPaste.Core;

/// A stretch of text with one set of styles. "\n" inside Text is a line break.
public readonly record struct Run(string Text, bool Bold = false, bool Italic = false, bool Strike = false, bool Code = false, string? Link = null)
{
    public bool SameStyle(Run o) => Bold == o.Bold && Italic == o.Italic && Strike == o.Strike && Code == o.Code && Link == o.Link;
}

public sealed class ListItem(List<Block> blocks, bool? isChecked = null)
{
    public List<Block> Blocks { get; } = blocks;
    public bool? Checked { get; } = isChecked;
}

public abstract class Block;
public sealed class Paragraph(List<Run> runs) : Block { public List<Run> Runs { get; } = runs; }
public sealed class Heading(int level, List<Run> runs) : Block { public int Level { get; } = level; public List<Run> Runs { get; } = runs; }
public sealed class ListBlock(bool ordered, int start, List<ListItem> items) : Block
{
    public bool Ordered { get; } = ordered;
    public int Start { get; } = start;
    public List<ListItem> Items { get; } = items;
}
public sealed class CodeBlock(string text) : Block { public string Text { get; } = text; }
public sealed class Quote(List<Block> blocks) : Block { public List<Block> Blocks { get; } = blocks; }
public sealed class Table(List<List<List<Run>>> rows, bool hasHeader) : Block
{
    public List<List<List<Run>>> Rows { get; } = rows;
    public bool HasHeader { get; } = hasHeader;
}
public sealed class Rule : Block;

public static class RunLists
{
    public static string Plain(this IEnumerable<Run> runs) => string.Concat(runs.Select(r => r.Text));

    /// Joins neighbours that share a style and trims the outer whitespace.
    public static List<Run> Tidied(this IEnumerable<Run> runs)
    {
        var o = new List<Run>();
        foreach (var r in runs)
        {
            if (r.Text.Length == 0) continue;
            if (o.Count > 0 && o[^1].SameStyle(r)) o[^1] = o[^1] with { Text = o[^1].Text + r.Text };
            else o.Add(r);
        }
        while (o.Count > 0)
        {
            var t = o[0].Text.TrimStart();
            if (t.Length == 0) o.RemoveAt(0); else { o[0] = o[0] with { Text = t }; break; }
        }
        while (o.Count > 0)
        {
            var t = o[^1].Text.TrimEnd();
            if (t.Length == 0) o.RemoveAt(o.Count - 1); else { o[^1] = o[^1] with { Text = t }; break; }
        }
        return o;
    }

    /// Splits at line breaks, keeping styles.
    public static List<List<Run>> Lines(this IEnumerable<Run> runs)
    {
        var o = new List<List<Run>> { new() };
        foreach (var r in runs)
        {
            var parts = r.Text.Split('\n');
            for (int i = 0; i < parts.Length; i++)
            {
                if (i > 0) o.Add(new());
                if (parts[i].Length > 0) o[^1].Add(r with { Text = parts[i] });
            }
        }
        return o;
    }

    public static List<Run> DroppingPrefix(this IEnumerable<Run> runs, int n)
    {
        int left = n;
        var o = new List<Run>();
        foreach (var r in runs)
        {
            if (left >= r.Text.Length) { left -= r.Text.Length; continue; }
            o.Add(r with { Text = r.Text[left..] });
            left = 0;
        }
        return o;
    }
}

public static class Bullets
{
    public static readonly HashSet<char> Glyphs = ['•', '◦', '▪', '▫', '‣', '⁃', '●', '○', '■', '·', '∙', '\uF0B7'];

    /// Turns paragraphs that merely look like bullets ("• text") into real lists.
    public static List<Block> Promote(List<Block> blocks)
    {
        var o = new List<Block>();
        void AddItem(List<Run> runs)
        {
            var item = new ListItem([new Paragraph(runs)]);
            if (o.Count > 0 && o[^1] is ListBlock { Ordered: false } l) l.Items.Add(item);
            else o.Add(new ListBlock(false, 1, [item]));
        }
        foreach (var b in blocks)
        {
            switch (b)
            {
                case Paragraph p:
                    var lines = p.Runs.Lines();
                    if (!lines.Any(l => IsFake(l.Plain()))) { o.Add(b); break; }
                    var pending = new List<Run>();
                    void Flush()
                    {
                        var t = pending.Tidied();
                        if (t.Count > 0) o.Add(new Paragraph(t));
                        pending = new();
                    }
                    foreach (var line in lines)
                    {
                        var s = line.Plain();
                        if (IsFake(s))
                        {
                            Flush();
                            int lead = s.Length - s.TrimStart().Length;
                            AddItem(line.DroppingPrefix(lead + 1).Tidied());
                        }
                        else
                        {
                            if (pending.Count > 0) pending.Add(new Run("\n"));
                            pending.AddRange(line);
                        }
                    }
                    Flush();
                    break;
                case ListBlock l:
                    // A fresh list, so items added to a promoted neighbour never land in the caller's blocks.
                    o.Add(new ListBlock(l.Ordered, l.Start, l.Items.Select(i => new ListItem(Promote(i.Blocks), i.Checked)).ToList()));
                    break;
                case Quote q: o.Add(new Quote(Promote(q.Blocks))); break;
                default: o.Add(b); break;
            }
        }
        return o;
    }

    private static bool IsFake(string s)
    {
        var t = s.TrimStart();
        return t.Length >= 2 && Glyphs.Contains(t[0]) && char.IsWhiteSpace(t[1]);
    }
}
