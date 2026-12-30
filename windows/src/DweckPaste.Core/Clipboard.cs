using System.Buffers.Binary;
using System.Text;

namespace DweckPaste.Core;

/// The clipboard as bytes by format name. Standard formats go by their constant's name ("CF_UNICODETEXT"),
/// registered ones by the name they were registered with ("HTML Format").
public interface IClipboard
{
    /// Goes up every time the contents change.
    long ChangeCount { get; }
    IReadOnlyList<string> Formats { get; }
    byte[]? Data(string format);
    /// Replaces everything on the clipboard.
    void Write(IReadOnlyList<KeyValuePair<string, byte[]>> contents);
    void Clear();
}

public static class Flavors
{
    public const string Text = "CF_UNICODETEXT";
    public const string AnsiText = "CF_TEXT";
    public const string OemText = "CF_OEMTEXT";
    public const string Html = "HTML Format";
    public const string Rtf = "Rich Text Format";
    public const string Png = "PNG";
    public const string Dib = "CF_DIB";
    public const string DibV5 = "CF_DIBV5";
    public const string Bitmap = "CF_BITMAP";
    public const string Files = "CF_HDROP";
    public const string DropEffect = "Preferred DropEffect";
    public const string Url = "UniformResourceLocatorW";
    public const string AnsiUrl = "UniformResourceLocator";

    /// On every version this app writes, so it can tell its own from a copy someone made.
    public const string Marker = "DweckPaste.Converted";

    // What Windows asks password managers to add. See "Clipboard Formats" in the Windows documentation.
    public const string ExcludeFromMonitors = "ExcludeClipboardContentFromMonitorProcessing";
    public const string CanIncludeInHistory = "CanIncludeInClipboardHistory";
    public const string CanUploadToCloud = "CanUploadToCloudClipboard";
    /// An older convention that KeePass and others still use.
    public const string ViewerIgnore = "Clipboard Viewer Ignore";

    public static readonly string[] Pictures = [Png, Dib, DibV5, Bitmap];
    private static readonly byte[] No = [0, 0, 0, 0];

    /// Text as Windows wants it: UTF-16 with a closing zero.
    public static byte[] EncodeText(string s) => Encoding.Unicode.GetBytes(s + "\0");
    public static string DecodeText(byte[] d)
    {
        var s = Encoding.Unicode.GetString(d, 0, d.Length - d.Length % 2);
        int end = s.IndexOf('\0');
        return end < 0 ? s : s[..end];
    }
    public static byte[] EncodeRtf(string rtf) => Encoding.Latin1.GetBytes(rtf + "\0");
    /// Lines end with CR LF on Windows. Notepad and plain text boxes show a lone LF as no break at all.
    public static string WindowsLines(string s) => s.Replace("\r\n", "\n").Replace("\n", "\r\n");

    /// The three formats that tell Windows' own clipboard history, cloud clipboard and other clipboard apps to leave a copy alone.
    public static IEnumerable<KeyValuePair<string, byte[]>> KeepOut() =>
    [
        new(ExcludeFromMonitors, No), new(CanIncludeInHistory, No), new(CanUploadToCloud, No),
    ];
}

/// What is on a clipboard, read as the things the rest of the app works with.
public static class ClipboardReading
{
    public static string? Text(this IClipboard c) => c.Data(Flavors.Text) is { } d ? Flavors.DecodeText(d) : null;
    /// The HTML document on the clipboard, without the offsets Windows puts in front of it.
    public static string? Html(this IClipboard c) => c.Data(Flavors.Html) is { } d ? CfHtml.Read(d) : null;
    public static List<string> Files(this IClipboard c) => c.Data(Flavors.Files) is { } d ? HDrop.Decode(d) : [];

    /// A password manager marked this copy as one to keep out of clipboard histories.
    /// "Don't upload to the cloud" alone isn't that: plenty of ordinary copies ask for it.
    public static bool IsSensitive(this IClipboard c)
    {
        var formats = c.Formats;
        if (formats.Contains(Flavors.ExcludeFromMonitors) || formats.Contains(Flavors.ViewerIgnore)) return true;
        return formats.Contains(Flavors.CanIncludeInHistory) && c.Data(Flavors.CanIncludeInHistory) is { Length: >= 4 } d && BinaryPrimitives.ReadUInt32LittleEndian(d) == 0;
    }
}

/// The "HTML Format" clipboard format: the page as UTF-8, behind a header that says where it and the copied part begin and end, counted in bytes.
public static class CfHtml
{
    private const string StartMark = "<!--StartFragment-->", EndMark = "<!--EndFragment-->";
    private const string Header = "Version:0.9\r\nStartHTML:{0:D10}\r\nEndHTML:{1:D10}\r\nStartFragment:{2:D10}\r\nEndFragment:{3:D10}\r\n";

    public static byte[] Wrap(string html)
    {
        bool whole = html.Contains(StartMark) && html.IndexOf(EndMark, StringComparison.Ordinal) > html.IndexOf(StartMark, StringComparison.Ordinal);
        var page = whole ? html : "<html><body>\r\n" + StartMark + html + EndMark + "\r\n</body></html>";
        int start = page.IndexOf(StartMark, StringComparison.Ordinal) + StartMark.Length, end = page.IndexOf(EndMark, StringComparison.Ordinal);
        int head = string.Format(Header, 0, 0, 0, 0).Length;
        int startBytes = Encoding.UTF8.GetByteCount(page.AsSpan(0, start)), endBytes = Encoding.UTF8.GetByteCount(page.AsSpan(0, end));
        var body = Encoding.UTF8.GetBytes(page);
        var header = Encoding.ASCII.GetBytes(string.Format(Header, head, head + body.Length, head + startBytes, head + endBytes));
        // The closing zero comes after EndHTML: some readers stop at it, others at the offset.
        return [.. header, .. body, 0];
    }

    /// The page between StartHTML and EndHTML, or the copied part alone when the header gives no page.
    public static string Read(byte[] d)
    {
        int Offset(string name)
        {
            var key = Encoding.ASCII.GetBytes(name + ":");
            int at = d.AsSpan(0, Math.Min(d.Length, 2048)).IndexOf(key);
            if (at < 0) return -1;
            int i = at + key.Length, n = 0;
            bool any = false, negative = i < d.Length && d[i] == '-';
            if (negative) i++;
            for (; i < d.Length && d[i] is >= (byte)'0' and <= (byte)'9'; i++) { n = n * 10 + (d[i] - '0'); any = true; }
            return any && !negative ? n : -1;
        }
        string Slice(int from, int to) => from >= 0 && to > from && to <= d.Length ? Encoding.UTF8.GetString(d, from, to - from) : "";
        var page = Slice(Offset("StartHTML"), Offset("EndHTML"));
        if (page.Length == 0) page = Slice(Offset("StartFragment"), Offset("EndFragment"));
        if (page.Length == 0 && Offset("Version") < 0) page = Encoding.UTF8.GetString(d);
        return page.TrimEnd('\0');
    }
}

/// The CF_HDROP format: a list of file paths, as File Explorer copies them.
public static class HDrop
{
    private const int HeaderSize = 20;

    public static byte[] Encode(IEnumerable<string> paths)
    {
        var names = Encoding.Unicode.GetBytes(string.Concat(paths.Select(p => p + "\0")) + "\0");
        var d = new byte[HeaderSize + names.Length];
        BinaryPrimitives.WriteUInt32LittleEndian(d, HeaderSize);                 // pFiles: where the names start
        BinaryPrimitives.WriteUInt32LittleEndian(d.AsSpan(16), 1);               // fWide: the names are UTF-16
        names.CopyTo(d, HeaderSize);
        return d;
    }

    public static List<string> Decode(byte[] d)
    {
        if (d.Length < HeaderSize) return [];
        int at = (int)BinaryPrimitives.ReadUInt32LittleEndian(d);
        bool wide = BinaryPrimitives.ReadUInt32LittleEndian(d.AsSpan(16)) != 0;
        if (at < HeaderSize || at > d.Length) return [];
        var names = wide ? Encoding.Unicode.GetString(d, at, (d.Length - at) & ~1) : Encoding.Latin1.GetString(d, at, d.Length - at);
        int end = names.IndexOf("\0\0", StringComparison.Ordinal);
        return (end < 0 ? names : names[..end]).Split('\0', StringSplitOptions.RemoveEmptyEntries).ToList();
    }
}
