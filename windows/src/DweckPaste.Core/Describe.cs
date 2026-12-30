using System.Globalization;

namespace DweckPaste.Core;

/// How a copy is described to the person looking at it.
public static class Describe
{
    private static bool IsFolder(string path) => path.EndsWith('\\') || path.EndsWith('/');

    public static string KindName(this Clip c)
    {
        if (c.Secret) return "Password";
        return c.Kind switch
        {
            ClipKind.Image => "Picture",
            ClipKind.Files => c.Files.Count == 1 ? IsFolder(c.Files[0]) ? "Folder" : "File" : $"{c.Files.Count} files",
            _ => c.Color != null ? "Color" : c.Link != null ? "Link" : "Text",
        };
    }

    /// A small fact for the foot of a card: a picture's size, the folder files are in, how long a text is.
    public static string Detail(this Clip c)
    {
        if (c.Secret) return "";
        switch (c.Kind)
        {
            case ClipKind.Image: return c.Text.Replace("Picture ", "");
            case ClipKind.Files:
                var parts = c.Files.Count == 0 ? [] : c.Files[0].TrimEnd('\\', '/').Split('\\', '/');
                return parts.Length >= 2 ? parts[^2] : "";
            default:
                if (c.Color != null || c.Link != null) return "";
                return $"{c.Length.ToString("N0", CultureInfo.CurrentCulture)} character{(c.Length == 1 ? "" : "s")}";
        }
    }

    /// A picture whose text has been read.
    public static bool HasWords(this Clip c) => c.Kind == ClipKind.Image && !string.IsNullOrEmpty(c.Words);
    /// Text can be edited. Pictures, files and passwords can't.
    public static bool Editable(this Clip c) => c.Kind == ClipKind.Text && !c.Secret && c.Id > 0;

    public static string Ago(this Clip c, DateTime? utcNow = null)
    {
        if (c.Date is not { } date) return "";
        var passed = (utcNow ?? DateTime.UtcNow) - date;
        static string Many(double n, string unit) => $"{(int)n} {unit}{((int)n == 1 ? "" : "s")} ago";
        if (passed.TotalSeconds < 60) return "Just now";
        if (passed.TotalMinutes < 60) return Many(passed.TotalMinutes, "minute");
        if (passed.TotalHours < 24) return Many(passed.TotalHours, "hour");
        if (passed.TotalDays < 2) return "Yesterday";
        if (passed.TotalDays < 7) return Many(passed.TotalDays, "day");
        if (passed.TotalDays < 14) return "Last week";
        if (passed.TotalDays < 30) return Many(passed.TotalDays / 7, "week");
        if (passed.TotalDays < 60) return "Last month";
        if (passed.TotalDays < 365) return Many(passed.TotalDays / 30, "month");
        return passed.TotalDays < 730 ? "Last year" : Many(passed.TotalDays / 365, "year");
    }
}
