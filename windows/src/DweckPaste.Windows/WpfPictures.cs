using System.Buffers.Binary;
using System.IO;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using DweckPaste.Core;

namespace DweckPaste.Platform;

/// Picture work done with Windows' own imaging. Safe to call from any thread.
public sealed class WpfPictures : IPictures
{
    private const int FileHeader = 14, InfoHeader = 40;

    public static BitmapSource? Decode(byte[] data)
    {
        try
        {
            using var stream = new MemoryStream(data);
            var frame = BitmapDecoder.Create(stream, BitmapCreateOptions.PreservePixelFormat, BitmapCacheOption.OnLoad).Frames[0];
            frame.Freeze();
            return frame;
        }
        catch (Exception e) when (e is NotSupportedException or FileFormatException or ArgumentException or IOException or InvalidOperationException or System.Runtime.InteropServices.COMException or OverflowException)
        {
            return null;
        }
    }

    public static byte[] Encode(BitmapSource picture)
    {
        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(picture));
        using var stream = new MemoryStream();
        encoder.Save(stream);
        return stream.ToArray();
    }

    public byte[]? Thumbnail(byte[] png, int size)
    {
        if (Decode(png) is not { } picture) return null;
        int longer = Math.Max(picture.PixelWidth, picture.PixelHeight);
        if (longer <= size) return png;
        double scale = (double)size / longer;
        var small = new TransformedBitmap(picture, new ScaleTransform(scale, scale));
        small.Freeze();
        return Encode(small);
    }

    /// The clipboard's bitmap is a .bmp file without the first 14 bytes, which say where the pixels start.
    public byte[]? PngFromDib(byte[] dib)
    {
        if (dib.Length < InfoHeader) return null;
        uint header = BinaryPrimitives.ReadUInt32LittleEndian(dib);
        int bits = BinaryPrimitives.ReadUInt16LittleEndian(dib.AsSpan(14));
        uint compression = BinaryPrimitives.ReadUInt32LittleEndian(dib.AsSpan(16)), used = BinaryPrimitives.ReadUInt32LittleEndian(dib.AsSpan(32));
        if (header < InfoHeader || header > dib.Length || used > 256) return null;
        uint palette = used != 0 ? used : bits <= 8 ? 1u << bits : 0;
        // The oldest header keeps its colour masks after it; the newer ones have them inside.
        uint masks = header == InfoHeader ? compression == 3 ? 12u : compression == 6 ? 16u : 0 : 0;
        // When Windows itself makes the newer form from a plain bitmap, it repeats the three masks after the header as well.
        if (header > InfoHeader && compression == 3)
        {
            long width = BinaryPrimitives.ReadInt32LittleEndian(dib.AsSpan(4)), height = Math.Abs((long)BinaryPrimitives.ReadInt32LittleEndian(dib.AsSpan(8)));
            long pixels = (width * bits + 31) / 32 * 4 * height;
            if (header + palette * 4 + 12 + pixels <= dib.Length) masks = 12;
        }
        var file = new byte[FileHeader + dib.Length];
        file[0] = (byte)'B'; file[1] = (byte)'M';
        BinaryPrimitives.WriteUInt32LittleEndian(file.AsSpan(2), (uint)file.Length);
        BinaryPrimitives.WriteUInt32LittleEndian(file.AsSpan(10), FileHeader + header + masks + palette * 4);
        dib.CopyTo(file, FileHeader);
        return Decode(file) is { } picture ? Encode(picture) : null;
    }

    /// 32 bits a pixel, bottom row first. See-through parts are put on white: most programs that want this form ignore transparency.
    public byte[]? DibFromPng(byte[] png)
    {
        if (Decode(png) is not { } decoded) return null;
        var picture = new FormatConvertedBitmap(decoded, PixelFormats.Pbgra32, null, 0);
        int w = picture.PixelWidth, h = picture.PixelHeight, stride = w * 4;
        if ((long)stride * h > int.MaxValue - InfoHeader) return null;
        var pixels = new byte[stride * h];
        picture.CopyPixels(pixels, stride, 0);
        var dib = new byte[InfoHeader + pixels.Length];
        BinaryPrimitives.WriteUInt32LittleEndian(dib, InfoHeader);
        BinaryPrimitives.WriteInt32LittleEndian(dib.AsSpan(4), w);
        BinaryPrimitives.WriteInt32LittleEndian(dib.AsSpan(8), h);
        BinaryPrimitives.WriteUInt16LittleEndian(dib.AsSpan(12), 1);
        BinaryPrimitives.WriteUInt16LittleEndian(dib.AsSpan(14), 32);
        BinaryPrimitives.WriteUInt32LittleEndian(dib.AsSpan(20), (uint)pixels.Length);
        for (int y = 0; y < h; y++)
        {
            var from = pixels.AsSpan((h - 1 - y) * stride, stride);
            var to = dib.AsSpan(InfoHeader + y * stride, stride);
            for (int x = 0; x < stride; x += 4)
            {
                int clear = 255 - from[x + 3];
                to[x] = (byte)(from[x] + clear); to[x + 1] = (byte)(from[x + 1] + clear); to[x + 2] = (byte)(from[x + 2] + clear); to[x + 3] = 255;
            }
        }
        return dib;
    }
}
