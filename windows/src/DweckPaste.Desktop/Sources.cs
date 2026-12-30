using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using DweckPaste.Platform;

namespace DweckPaste.Desktop;

/// A program's name, icon and a color taken from the icon, dark enough for white text.
internal sealed record Source(string Name, ImageSource? Icon, Color Tint)
{
    private static readonly Color Plain = Color.FromRgb(92, 102, 117);
    /// For the programs with rules from the start, which may not have been seen on this PC yet.
    private static readonly Dictionary<string, string> Familiar = new()
    {
        ["winword"] = "Word", ["outlook"] = "Outlook", ["olk"] = "Outlook (new)", ["powerpnt"] = "PowerPoint", ["ms-teams"] = "Teams",
        ["teams"] = "Teams (classic)", ["slack"] = "Slack", ["onenote"] = "OneNote", ["notepad"] = "Notepad", ["dweckpaste"] = "DweckPaste",
    };
    private static readonly Dictionary<string, Source> Known = new();
    /// Where a program lives, by its short name. Set by the app once the settings are read.
    public static Func<string, string?> PathOf { get; set; } = _ => null;

    public static Source Of(string? id)
    {
        if (id == null) return new("", null, Plain);
        if (Known.TryGetValue(id, out var known)) return known;
        var path = PathOf(id);
        bool found = path != null && File.Exists(path);
        var icon = found ? IconOf(path!) : null;
        var source = new Source(Familiar.GetValueOrDefault(id) ?? (found ? Apps.NameOfPath(path!) : id), icon, icon is BitmapSource b ? TintOf(b) : Plain);
        // A program not seen yet may turn up later, with its icon.
        if (found) Known[id] = source;
        return source;
    }

    public static void Forget() => Known.Clear();

    private static ImageSource? IconOf(string path)
    {
        try
        {
            using var icon = System.Drawing.Icon.ExtractAssociatedIcon(path);
            if (icon == null) return null;
            var picture = Imaging.CreateBitmapSourceFromHIcon(icon.Handle, Int32Rect.Empty, BitmapSizeOptions.FromEmptyOptions());
            picture.Freeze();
            return picture;
        }
        catch (Exception e) when (e is IOException or ArgumentException or System.ComponentModel.Win32Exception or System.Runtime.InteropServices.COMException or UnauthorizedAccessException) { return null; }
    }

    private static double Linear(double v) => v <= 0.04045 ? v / 12.92 : Math.Pow((v + 0.055) / 1.055, 2.4);
    private static double Light(double[] v) => Linear(v[0]) * 0.2126 + Linear(v[1]) * 0.7152 + Linear(v[2]) * 0.0722;

    internal static Color TintOf(BitmapSource icon)
    {
        var plain = new FormatConvertedBitmap(icon, PixelFormats.Bgra32, null, 0);
        int w = plain.PixelWidth, h = plain.PixelHeight;
        var pixels = new byte[w * h * 4];
        plain.CopyPixels(pixels, w * 4, 0);
        // Colorful pixels count most, so a white icon with a blue mark comes out blue.
        double[] sum = [0, 0, 0];
        double total = 0;
        for (int i = 0; i < pixels.Length; i += 4)
        {
            if (pixels[i + 3] <= 127) continue;
            double b = pixels[i] / 255.0, g = pixels[i + 1] / 255.0, r = pixels[i + 2] / 255.0;
            double most = Math.Max(r, Math.Max(g, b)), least = Math.Min(r, Math.Min(g, b));
            double saturation = most == 0 ? 0 : (most - least) / most, weight = saturation * saturation * most + 0.005;
            sum[0] += r * weight; sum[1] += g * weight; sum[2] += b * weight; total += weight;
        }
        if (total <= 0) return Plain;
        var v = sum.Select(x => x / total).ToArray();
        // White text needs a contrast of at least 4.5 to 1.
        while (Light(v) > 0.18) v = v.Select(x => x * 0.95).ToArray();
        return Color.FromRgb((byte)(v[0] * 255), (byte)(v[1] * 255), (byte)(v[2] * 255));
    }
}
