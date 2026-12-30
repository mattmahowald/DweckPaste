using System.Runtime.InteropServices.WindowsRuntime;
using DweckPaste.Core;
using Windows.Globalization;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;
using Windows.Storage.Streams;

namespace DweckPaste.Platform;

/// Reads the words in a picture with the text recognition built into Windows. Nothing leaves this PC.
/// Windows reads only the languages whose recognition is installed (Settings > Time & language > Language & region).
public static class WindowsOcr
{
    public static IReadOnlyList<string> Languages
    {
        get
        {
            try { return OcrEngine.AvailableRecognizerLanguages.Select(l => l.LanguageTag).ToList(); }
            catch (Exception e) when (e is System.Runtime.InteropServices.COMException or TypeLoadException or InvalidOperationException) { return []; }
        }
    }

    public static bool Available => Languages.Count > 0;

    /// The person's languages come first, in their order; failing those, whatever Windows can read.
    private static OcrEngine? Engine()
    {
        var supported = Languages;
        if (supported.Count == 0) return null;
        var usable = PictureText.Usable(Windows.System.UserProfile.GlobalizationPreferences.Languages, supported);
        return OcrEngine.TryCreateFromLanguage(new Language(usable.FirstOrDefault() ?? supported[0]));
    }

    /// The words, one line of the picture to a line. Empty when there are none; null when Windows can't read pictures here.
    /// It waits for Windows, so call it away from the main thread.
    public static string? Read(byte[] png)
    {
        if (!PictureText.WorthReading(png)) return "";
        try
        {
            if (Engine() is not { } engine) return null;
            return Task.Run(() => ReadAsync(engine, png)).GetAwaiter().GetResult();
        }
        catch (Exception e) when (e is System.Runtime.InteropServices.COMException or InvalidOperationException or ArgumentException or OutOfMemoryException)
        {
            return "";
        }
    }

    private static async Task<string> ReadAsync(OcrEngine engine, byte[] png)
    {
        using var stream = new InMemoryRandomAccessStream();
        await stream.WriteAsync(png.AsBuffer());
        stream.Seek(0);
        var decoder = await BitmapDecoder.CreateAsync(stream);
        // Windows refuses pictures past a certain size, so a bigger one is read smaller.
        double scale = Math.Min(1.0, (double)OcrEngine.MaxImageDimension / Math.Max(decoder.PixelWidth, decoder.PixelHeight));
        var transform = new BitmapTransform
        {
            ScaledWidth = Math.Max(1, (uint)(decoder.PixelWidth * scale)),
            ScaledHeight = Math.Max(1, (uint)(decoder.PixelHeight * scale)),
            InterpolationMode = BitmapInterpolationMode.Fant,
        };
        using var bitmap = await decoder.GetSoftwareBitmapAsync(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied, transform, ExifOrientationMode.IgnoreExifOrientation, ColorManagementMode.DoNotColorManage);
        var result = await engine.RecognizeAsync(bitmap);
        return PictureText.Trimmed(string.Join("\n", result.Lines.Select(l => l.Text)));
    }
}
