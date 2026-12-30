namespace DweckPaste.Core;

public enum Format { Word, Rich, Markdown, Plain, Original }

public static class Formats
{
    public static readonly Format[] All = [Format.Word, Format.Rich, Format.Markdown, Format.Plain, Format.Original];

    public static string Title(this Format f) => f switch
    {
        Format.Word => "Word document",
        Format.Rich => "Rich text",
        Format.Markdown => "Markdown",
        Format.Plain => "Clean plain text",
        _ => "Leave unchanged",
    };
}

public static class Converter
{
    /// Understands a copy, or returns null when there is nothing worth changing.
    public static List<Block>? Read(string? html, string? plain)
    {
        if (html != null && Html.IsFromOffice(html)) return null;
        var fromHtml = html != null ? Html.Parse(html) : new List<Block>();
        if (fromHtml.Any(IsStructured)) return fromHtml;
        if (plain != null && Markdown.LooksLikeMarkdown(plain)) return Markdown.Parse(plain);
        return fromHtml.Count == 0 ? null : fromHtml;
    }

    internal static bool IsStructured(Block b) => b is not Paragraph p || p.Runs.Any(r => r.Bold || r.Italic || r.Link != null);

    /// Clipboard format → contents, as text. The clipboard session encodes each one for Windows.
    public static Dictionary<string, string> Write(IReadOnlyList<Block> blocks, Format f, Look look) => f switch
    {
        Format.Word => new() { [Flavors.Rtf] = RtfOut.Render(blocks, look, native: true), [Flavors.Text] = TextOut.Plain(blocks) },
        Format.Rich => new() { [Flavors.Html] = HtmlOut.Render(blocks), [Flavors.Rtf] = RtfOut.Render(blocks, look), [Flavors.Text] = TextOut.Plain(blocks) },
        Format.Markdown => new() { [Flavors.Text] = TextOut.Markdown(blocks) },
        Format.Plain => new() { [Flavors.Text] = TextOut.Plain(blocks) },
        _ => new(),
    };
}
