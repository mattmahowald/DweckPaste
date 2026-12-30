using System.Buffers.Binary;

namespace DweckPaste.Core;

/// Picture work that needs Windows: the core only ever holds PNG data.
public interface IPictures
{
    /// A PNG no larger than `size` on its longer side, or null when the data isn't a picture.
    byte[]? Thumbnail(byte[] png, int size);
    /// A device-independent bitmap (CF_DIB or CF_DIBV5), as most Windows apps copy pictures, turned into a PNG.
    byte[]? PngFromDib(byte[] dib);
    /// The CF_DIB form of a PNG, which older apps want.
    byte[]? DibFromPng(byte[] png);
}

public static class Png
{
    private static readonly byte[] Signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

    /// Width and height in pixels, read from the header. Null when the data isn't a PNG.
    public static (int Width, int Height)? Size(byte[] d)
    {
        if (d.Length < 24 || !d.AsSpan(0, 8).SequenceEqual(Signature) || !d.AsSpan(12, 4).SequenceEqual("IHDR"u8)) return null;
        int w = BinaryPrimitives.ReadInt32BigEndian(d.AsSpan(16)), h = BinaryPrimitives.ReadInt32BigEndian(d.AsSpan(20));
        return w > 0 && h > 0 ? (w, h) : null;
    }

    /// The picture without anything after its last chunk. The clipboard can hand over a little more than was put there,
    /// and the same picture must always be the same bytes.
    public static byte[] Trimmed(byte[] d)
    {
        if (Size(d) == null) return d;
        for (long at = 8; at + 12 <= d.Length;)
        {
            long next = at + 12 + BinaryPrimitives.ReadUInt32BigEndian(d.AsSpan((int)at));
            if (next > d.Length) break;
            if (d.AsSpan((int)at + 4, 4).SequenceEqual("IEND"u8)) return next == d.Length ? d : d[..(int)next];
            at = next;
        }
        return d;
    }
}

/// Rules for reading the words in a picture. The reading itself is done by Windows, in the Windows layer.
public static class PictureText
{
    /// Bigger pictures than this take too long and too much memory to be worth reading.
    public const long MostPixels = 50_000_000;
    public const int MostCharacters = 20_000;

    public static bool WorthReading(byte[] png) => Png.Size(png) is { } s && s.Width >= 8 && s.Height >= 8 && (long)s.Width * s.Height <= MostPixels;

    /// The user's languages that the recogniser can read, in their order. "en-GB" settles for "en-US" when that is all there is.
    public static List<string> Usable(IEnumerable<string> wanted, IReadOnlyList<string> supported)
    {
        static string Language(string id) => id.Split('-')[0];
        var o = new List<string>();
        foreach (var w in wanted)
        {
            var m = supported.FirstOrDefault(s => s == w) ?? supported.FirstOrDefault(s => Language(s) == Language(w));
            if (m != null && !o.Contains(m)) o.Add(m);
        }
        return o;
    }

    public static string Trimmed(string words) => words.Length > MostCharacters ? words[..MostCharacters] : words;
}
