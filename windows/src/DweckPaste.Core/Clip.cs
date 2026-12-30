using System.Globalization;
using System.Text;

namespace DweckPaste.Core;

public enum ClipKind { Text = 0, Image = 1, Files = 2 }

/// One remembered copy. Formatting is kept so an old copy still pastes well.
public sealed record Clip(string Text, byte[]? Html = null, byte[]? Rtf = null)
{
    public long Id { get; init; }                   // 0 until it is in the history
    public string Text { get; init; } = Text;
    /// The HTML page as UTF-8, without the clipboard's header.
    public byte[]? Html { get; init; } = Html;
    public byte[]? Rtf { get; init; } = Rtf;
    public DateTime? Date { get; init; }            // UTC
    public ClipKind Kind { get; init; }
    public string? App { get; init; }               // the program it was copied from, as its file name without ".exe", in lower case
    public bool Pinned { get; init; }
    public string? Name { get; init; }              // a snippet's name: a pinned copy that was given one
    public byte[]? Image { get; init; }             // the picture itself as PNG, only when fetched by id
    public string? Page { get; init; }              // a link's page title; empty when it has none, null when not looked up
    public string? Words { get; init; }             // the text in a picture; empty when it has none, null when not read yet
    public bool Secret { get; init; }               // a password: never saved, and its text is left out of lists
    public int Length { get; init; } = Text.Length; // full length of the text; lists carry only its beginning

    /// A picture. Null when the data isn't a PNG.
    public static Clip? FromImage(byte[] png) =>
        Png.Size(png) is { } s ? new Clip($"Picture {s.Width} × {s.Height}") { Kind = ClipKind.Image, Image = png } : null;

    /// Files, remembered by where they are. The caller gives folders a trailing backslash.
    public static Clip FromFiles(IEnumerable<string> paths) => new(string.Join("\n", paths)) { Kind = ClipKind.Files };

    public IReadOnlyList<string> Files => Kind == ClipKind.Files ? Text.Split('\n', StringSplitOptions.RemoveEmptyEntries) : [];

    private static string LastPart(string path) => path.TrimEnd('\\', '/').Split('\\', '/')[^1];

    /// First line, short enough for a menu.
    public string Title => Secret ? "Password" : Name ?? FirstLine(40);

    public string FirstLine(int max)
    {
        if (Secret) return "Password";
        if (Kind == ClipKind.Files && Files.Count > 0) return LastPart(Files[0]) + (Files.Count > 1 ? $" and {Files.Count - 1} more" : "");
        // A picture is easier to tell apart by what it says than by its size.
        if (Kind == ClipKind.Image && Words?.Split('\n', '\r').FirstOrDefault(l => l.Length > 0) is { } w) return new Clip("Picture: " + w).FirstLine(max);
        var line = Text.TrimStart();
        int end = line.IndexOfAny(['\n', '\r']);
        if (end >= 0) line = line[..end];
        if (line.Length == 0) return "(blank)";
        return line.Length > max ? line[..max] + "…" : line;
    }

    /// The web address, when the copy is nothing else.
    public Uri? Link
    {
        get
        {
            var t = Text.Trim();
            if (Kind != ClipKind.Text || t.Length >= 2100 || t.Any(char.IsWhiteSpace)) return null;
            if (!Uri.TryCreate(t, UriKind.Absolute, out var u) || u.Scheme is not ("http" or "https") || u.Host.Length == 0) return null;
            return u;
        }
    }

    /// Red, green, blue and opacity for a hex color such as #1A2B3C. Without the # it needs both letters and digits, so words don't count.
    public double[]? Color
    {
        get
        {
            var t = Text.Trim();
            bool hash = t.StartsWith('#');
            if (hash) t = t[1..];
            if (Kind != ClipKind.Text || !t.All(char.IsAsciiHexDigit)) return null;
            if (hash ? t.Length is not (3 or 6 or 8) : !(t.Length == 6 && t.Any(char.IsLetter) && t.Any(char.IsDigit))) return null;
            var full = t.Length == 3 ? string.Concat(t.Select(c => $"{c}{c}")) : t;
            ulong n = ulong.Parse(full, NumberStyles.HexNumber, CultureInfo.InvariantCulture), v = full.Length == 6 ? n << 8 | 255 : n;
            return new[] { 24, 16, 8, 0 }.Select(shift => (v >> shift & 255) / 255.0).ToArray();
        }
    }

    /// Several copies as one, each starting on a new line, in the order given.
    /// Passwords, pictures and files are left out. Null when nothing is left.
    public static Clip? Merged(IEnumerable<Clip> clips)
    {
        var parts = clips.Where(c => !c.Secret && c.Kind == ClipKind.Text).ToList();
        if (parts.Count == 0) return null;
        static string Trimmed(string t) => t.TrimEnd('\n', '\r');
        var c = new Clip(string.Join("\n", parts.Select(p => Trimmed(p.Text))));
        // Plain copies stay plain. Once one part has formatting, the whole block is written out again,
        // so each part keeps its lists and bold when the block is converted for the app it lands in.
        if (!parts.Any(p => p.Html != null)) return c;
        var blocks = parts.SelectMany(p => Converter.Read(p.Html != null ? Encoding.UTF8.GetString(p.Html) : null, p.Text) ?? Paragraphs(Trimmed(p.Text))).ToList();
        return c with { Html = Encoding.UTF8.GetBytes(HtmlOut.Render(blocks)) };
    }

    /// Text as it stands: a blank line starts a new paragraph, and nothing is read as Markdown.
    private static List<Block> Paragraphs(string text)
    {
        var o = new List<List<string>> { new() };
        foreach (var line in text.Replace("\r\n", "\n").Split('\n', '\r'))
        {
            if (line.All(char.IsWhiteSpace)) { if (o[^1].Count > 0) o.Add(new()); }
            else o[^1].Add(line);
        }
        return o.Where(p => p.Count > 0).Select(p => (Block)new Paragraph([new Run(string.Join("\n", p))])).ToList();
    }
}
