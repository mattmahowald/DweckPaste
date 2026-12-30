using System.IO.Compression;
using System.Text;
using DweckPaste.Core;
using Xunit;

namespace DweckPaste.Core.Tests;

/// The Mac version's checks are long runs of small cases. Each run is one test here, and every case that fails is reported, not just the first.
public sealed class Checks
{
    private readonly List<string> failures = new();

    public void Check(string name, string got, string want)
    {
        made++;
        if (got != want) failures.Add($"{name}\n  got:  {Show(got)}\n  want: {Show(want)}");
    }

    public void Yes(string name, bool ok) => Check(name, ok ? "true" : "false", "true");

    private static string Show(string s) => "\"" + s.Replace("\\", "\\\\").Replace("\r", "\\r").Replace("\n", "\\n").Replace("\t", "\\t") + "\"";

    private int made;

    public static void Run(Action<Checks> body)
    {
        var t = new Checks();
        body(t);
        Assert.True(t.made > 0, "a run of checks that checked nothing");
        Assert.True(t.failures.Count == 0, string.Join("\n", t.failures));
    }
}

/// A clipboard that lives in the test.
public sealed class FakeClipboard : IClipboard
{
    private List<KeyValuePair<string, byte[]>> contents = new();
    public long ChangeCount { get; private set; }
    public IReadOnlyList<string> Formats => contents.Select(p => p.Key).ToList();
    public byte[]? Data(string format) => contents.FirstOrDefault(p => p.Key == format).Value;
    public void Write(IReadOnlyList<KeyValuePair<string, byte[]>> items) { contents = items.ToList(); ChangeCount++; }
    public void Clear() { contents = new(); ChangeCount++; }

    /// A copy as an app would make it: text formats are encoded the way Windows wants them, anything else is a mark with no meaning of its own.
    public void Put(params (string Format, string Value)[] items) => Write(items.Select(i => new KeyValuePair<string, byte[]>(i.Format, i.Format switch
    {
        Flavors.Text or Flavors.Url => Flavors.EncodeText(i.Value),
        Flavors.Html => CfHtml.Wrap(i.Value),
        Flavors.Rtf => Flavors.EncodeRtf(i.Value),
        Flavors.Files => HDrop.Encode(i.Value.Split('\n')),
        Flavors.CanIncludeInHistory or Flavors.CanUploadToCloud => [0, 0, 0, 0],
        _ => Encoding.UTF8.GetBytes(i.Value.Length == 0 ? "\u0001" : i.Value),
    })).ToList());

    public void PutBytes(params (string Format, byte[] Value)[] items) => Write(items.Select(i => new KeyValuePair<string, byte[]>(i.Format, i.Value)).ToList());

    public bool Has(string format) => Formats.Contains(format);
    public string? Rtf => Data(Flavors.Rtf) is { } d ? Encoding.Latin1.GetString(d).TrimEnd('\0') : null;
    /// The copied part of the HTML, without the page Windows wraps round it.
    public string? Fragment
    {
        get
        {
            if (this.Html() is not { } page) return null;
            const string start = "<!--StartFragment-->", end = "<!--EndFragment-->";
            int a = page.IndexOf(start, StringComparison.Ordinal), b = page.IndexOf(end, StringComparison.Ordinal);
            return a < 0 || b < a ? page : page[(a + start.Length)..b];
        }
    }
    /// Text with Windows line endings read as plain line breaks, for comparing with the Mac version's expectations.
    public string? Lines => this.Text()?.Replace("\r\n", "\n");
}

/// Stands in for the Windows picture code. A "bitmap" here is a PNG behind a four-letter mark.
public sealed class FakePictures : IPictures
{
    private static readonly byte[] Mark = "DIB:"u8.ToArray();
    public byte[]? Thumbnail(byte[] png, int size) => Png.Size(png) is { } s ? TestPng.Make(size, Math.Max(1, s.Height * size / s.Width), 7) : null;
    public byte[]? PngFromDib(byte[] dib) => dib.AsSpan().StartsWith(Mark) ? dib[4..] : null;
    public byte[]? DibFromPng(byte[] png) => [.. Mark, .. png];
    public static byte[] Dib(byte[] png) => [.. Mark, .. png];
}

public static class TestPng
{
    /// A real PNG of one flat color, or of noise that doesn't compress, so it is as big as it looks.
    public static byte[] Make(int width, int height, byte shade, bool noise = false)
    {
        var raw = new byte[(width * 4 + 1) * height];
        if (noise) new Random(shade).NextBytes(raw); else Array.Fill(raw, shade);
        for (int y = 0; y < height; y++) raw[y * (width * 4 + 1)] = 0;     // each row starts with "no filter"
        using var packed = new MemoryStream();
        using (var z = new ZLibStream(packed, noise ? CompressionLevel.NoCompression : CompressionLevel.Fastest)) z.Write(raw);
        using var o = new MemoryStream();
        o.Write([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
        var header = new byte[13];
        BigEndian(header, 0, width); BigEndian(header, 4, height);
        header[8] = 8; header[9] = 6;                                       // 8 bits a channel, red green blue alpha
        Chunk(o, "IHDR", header); Chunk(o, "IDAT", packed.ToArray()); Chunk(o, "IEND", []);
        return o.ToArray();
    }

    private static void BigEndian(byte[] d, int at, int v) { d[at] = (byte)(v >> 24); d[at + 1] = (byte)(v >> 16); d[at + 2] = (byte)(v >> 8); d[at + 3] = (byte)v; }

    private static void Chunk(Stream o, string type, byte[] data)
    {
        var size = new byte[4]; BigEndian(size, 0, data.Length);
        byte[] body = [.. Encoding.ASCII.GetBytes(type), .. data];
        var crc = new byte[4]; BigEndian(crc, 0, unchecked((int)Crc(body)));
        o.Write(size); o.Write(body); o.Write(crc);
    }

    private static uint Crc(byte[] d)
    {
        uint c = 0xFFFFFFFF;
        foreach (var b in d)
        {
            c ^= b;
            for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
        }
        return ~c;
    }
}

/// A folder for one test's files, removed afterwards.
public sealed class TempFolder : IDisposable
{
    public string Path { get; } = System.IO.Path.Combine(System.IO.Path.GetTempPath(), "dweck-" + Guid.NewGuid().ToString("N"));
    public TempFolder() => Directory.CreateDirectory(Path);
    public string File(string name) => System.IO.Path.Combine(Path, name);
    public void Dispose()
    {
        try { Directory.Delete(Path, true); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
}

public static class HistoryExtras
{
    public static List<Clip> Clips(this History h) => h.Recent(1_000_000);
    public static string Texts(this History h) => string.Join(",", h.Clips().Select(c => c.Text));
    public static byte[] Utf8(this string s) => Encoding.UTF8.GetBytes(s);
}
