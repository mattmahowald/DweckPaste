using System.Text.RegularExpressions;

namespace DweckPaste.Core;

/// The title and picture a web page offers for link previews.
public static class Page
{
    private static readonly Regex TagRE = new(@"<meta\s([^>]*)>", RegexOptions.IgnoreCase | RegexOptions.Compiled);
    private static readonly Regex TitleRE = new(@"<title[^>]*>([^<]*)</title", RegexOptions.IgnoreCase | RegexOptions.Compiled);

    public static (string Title, Uri? Image) Read(string html, Uri baseAddress)
    {
        var meta = new Dictionary<string, string>();
        foreach (Match m in TagRE.Matches(html))
        {
            var a = Html.Attributes(m.Groups[1].Value);
            var k = (a.GetValueOrDefault("property") ?? a.GetValueOrDefault("name"))?.ToLowerInvariant();
            if (k != null && a.TryGetValue("content", out var v) && v.Length > 0) meta.TryAdd(k, v);
        }
        var title = meta.GetValueOrDefault("og:title") ?? meta.GetValueOrDefault("twitter:title") ?? "";
        if (title.Length == 0 && TitleRE.Match(html) is { Success: true } t) title = Html.Unescape(t.Groups[1].Value);
        title = string.Join(" ", title.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));
        if (title.Length > 200) title = title[..200];
        var address = meta.GetValueOrDefault("og:image:secure_url") ?? meta.GetValueOrDefault("og:image") ?? meta.GetValueOrDefault("twitter:image");
        Uri? image = address != null && Uri.TryCreate(baseAddress, address, out var u) ? u : null;
        return (title, image != null && IsPublic(image) ? image : null);
    }

    private static readonly HashSet<string> PrivateEndings = ["local", "localhost", "internal", "intranet", "lan", "home", "corp", "private", "test", "invalid", "example", "arpa"];

    /// Secure, and on the public internet as far as its name shows.
    public static bool IsPublic(Uri u)
    {
        if (!u.IsAbsoluteUri || u.Scheme != "https" || u.UserInfo.Length > 0 || u.Port != 443) return false;
        var h = u.Host.ToLowerInvariant();
        var end = h.Split('.', StringSplitOptions.RemoveEmptyEntries).LastOrDefault() ?? "";
        return h.Contains('.') && !h.Contains(':') && end.Length > 0 && !end.All(char.IsDigit) && !PrivateEndings.Contains(end);
    }

    private static readonly string[] Risky = ["token", "key", "code", "sig", "signature", "auth", "oauth", "password", "passwd", "pwd", "secret", "session", "otp", "invite", "invitation", "ticket",
        "magic", "reset", "verify", "verification", "confirm", "confirmation", "activate", "unsubscribe", "login", "signin", "logout", "sso", "hash", "credential", "jwt"];

    private static IEnumerable<string> Split(string s, Func<char, bool> keep)
    {
        int start = -1;
        for (int i = 0; i <= s.Length; i++)
        {
            bool inside = i < s.Length && keep(s[i]);
            if (inside && start < 0) start = i;
            if (!inside && start >= 0) { yield return s[start..i]; start = -1; }
        }
    }

    /// Looking at some links uses them up or gives something away: sign-in, reset and invitation links, or ones with a key inside.
    public static bool IsSafeToVisit(Uri u)
    {
        if (!IsPublic(u)) return false;
        static IEnumerable<string> Words(string s) => Split(s.ToLowerInvariant(), char.IsLetter);
        var parts = Uri.UnescapeDataString(u.AbsolutePath).Split('/', StringSplitOptions.RemoveEmptyEntries);
        var items = u.Query.TrimStart('?').Split('&', StringSplitOptions.RemoveEmptyEntries).Select(p =>
        {
            int eq = p.IndexOf('=');
            return (Name: Uri.UnescapeDataString(eq < 0 ? p : p[..eq]), Value: eq < 0 ? null : Uri.UnescapeDataString(p[(eq + 1)..].Replace('+', ' ')));
        }).ToList();
        var values = items.Where(i => i.Value != null).Select(i => i.Value!).Append(Uri.UnescapeDataString(u.Fragment.TrimStart('#')));
        if (parts.Any(p => p.Length < 40 && Words(p).Any(w => Risky.Contains(w)))) return false;
        if (items.Any(i => Words(i.Name).Any(w => Risky.Contains(w)) || Risky.Any(r => i.Name.ToLowerInvariant().EndsWith(r, StringComparison.Ordinal)))) return false;
        // Long runs of mixed letters and digits are usually private codes.
        return !parts.Concat(values).SelectMany(s => Split(s, char.IsLetterOrDigit)).Any(w => w.Length >= 20 && w.Any(char.IsDigit) && w.Any(char.IsLetter));
    }
}
