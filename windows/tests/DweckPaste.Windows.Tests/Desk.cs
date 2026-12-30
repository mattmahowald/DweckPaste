using System.Runtime.ExceptionServices;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using DweckPaste.Core.Tests;
using Xunit;

namespace DweckPaste.Platform.Tests;

/// These tests use the real clipboard, registry and keyboard of the machine they run on.
/// Each runs on a thread of the kind Windows wants for that, and handles its messages by hand.
internal static class Desk
{
    /// There is one clipboard and one keyboard, so every test class is in this collection, and its tests take turns.
    public const string OneAtATime = "the machine's own clipboard";

    public static void Run(Action<Checks> body)
    {
        Exception? failed = null;
        var thread = new Thread(() =>
        {
            try { Checks.Run(body); }
            catch (Exception e) { failed = e; }
        });
        thread.SetApartmentState(ApartmentState.STA);
        thread.Start();
        thread.Join();
        if (failed != null) ExceptionDispatchInfo.Capture(failed).Throw();
    }

    /// Lets waiting window messages through, as an app's main loop would.
    public static void Pump(int milliseconds = 50)
    {
        var until = Environment.TickCount64 + milliseconds;
        do { System.Windows.Forms.Application.DoEvents(); Thread.Sleep(5); } while (Environment.TickCount64 < until);
    }

    public static bool PumpUntil(Func<bool> done, int milliseconds = 3000)
    {
        var until = Environment.TickCount64 + milliseconds;
        while (!done() && Environment.TickCount64 < until) Pump(20);
        return done();
    }

    public static KeyValuePair<string, byte[]> Item(string format, byte[] data) => new(format, data);

    /// A picture whose corners are four different colours, so a flipped or mirrored copy shows.
    public static BitmapSource Corners(int width, int height)
    {
        var pixels = new byte[width * height * 4];
        for (int y = 0; y < height; y++)
            for (int x = 0; x < width; x++)
            {
                int at = (y * width + x) * 4;
                pixels[at] = (byte)(x < width / 2 ? 255 : 0);           // blue on the left
                pixels[at + 1] = (byte)(y < height / 2 ? 255 : 0);      // green at the top
                pixels[at + 2] = 64;
                pixels[at + 3] = 255;
            }
        var picture = BitmapSource.Create(width, height, 96, 96, PixelFormats.Bgra32, null, pixels, width * 4);
        picture.Freeze();
        return picture;
    }

    /// "blue,green" of one pixel, as 0 or 255.
    public static string Pixel(BitmapSource picture, int x, int y)
    {
        var plain = new FormatConvertedBitmap(picture, PixelFormats.Bgra32, null, 0);
        var one = new byte[4];
        plain.CopyPixels(new System.Windows.Int32Rect(x, y, 1, 1), one, 4, 0);
        return $"{one[0]},{one[1]}";
    }

    /// Black words on white, big enough to read easily.
    public static byte[] Words(string words)
    {
        var visual = new DrawingVisual();
        using (var draw = visual.RenderOpen())
        {
            draw.DrawRectangle(Brushes.White, null, new System.Windows.Rect(0, 0, 1000, 240));
            var text = new FormattedText(words, System.Globalization.CultureInfo.InvariantCulture, System.Windows.FlowDirection.LeftToRight,
                new Typeface("Segoe UI"), 64, Brushes.Black, 1.0);
            draw.DrawText(text, new System.Windows.Point(40, 70));
        }
        var target = new RenderTargetBitmap(1000, 240, 96, 96, PixelFormats.Pbgra32);
        target.Render(visual);
        target.Freeze();
        return WpfPictures.Encode(target);
    }

    public static bool Contains(byte[] haystack, byte[] needle) => haystack.AsSpan().IndexOf(needle) >= 0;
}
