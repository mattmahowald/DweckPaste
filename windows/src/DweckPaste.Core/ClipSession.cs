using System.Text;

namespace DweckPaste.Core;

/// Holds one copy: the untouched original, what it means, and which version is on the clipboard now.
public sealed class ClipSession(IClipboard clipboard)
{
    private List<KeyValuePair<string, byte[]>> original = [];
    private Copy? copy;
    private long ownCount = -1;         // ChangeCount after our last write
    private long readCount = -1;        // the copy that `copy` describes, or that was judged not worth changing
    private Cleanups? spotless;         // clean-ups already found to change nothing in this copy
    public Format Current { get; private set; } = Format.Original;
    /// The clean-ups in the version on the clipboard.
    public Cleanups Cleaned { get; private set; } = Cleanups.None;

    /// Rich text names a font. Segoe UI is the one Windows itself uses.
    private static readonly Look Look = new("Segoe UI");

    /// The words of a copy, and what they mean once that is needed.
    private sealed class Copy(string? html, string? plain)
    {
        public string? Html { get; } = html;
        public string? Plain { get; } = plain;
        private bool parsed;
        private List<Block>? blocks;
        public List<Block>? Blocks()
        {
            if (!parsed) { blocks = Converter.Read(Html, Plain); parsed = true; }
            return blocks;
        }
    }

    public bool IsOurs => clipboard.ChangeCount == ownCount;
    /// The clipboard holds our version rather than the copy as it was made.
    public bool Changed => IsOurs && (Current != Format.Original || !Cleaned.IsEmpty);

    /// Puts the version for `format` on the clipboard, tidied by `cleanups`. Returns false when the copy is left as it was.
    public bool Apply(Format format, Cleanups? cleanups = null)
    {
        cleanups ??= Cleanups.None;
        if (!IsOurs)
        {
            Current = Format.Original; Cleaned = Cleanups.None;
            if (format == Format.Original && cleanups.IsEmpty) return false;
            if (clipboard.ChangeCount != readCount)
            {
                spotless = null;
                copy = Read();
                original = copy == null ? [] : Snapshot();
                // Reading can make the app that copied hand over data it had only promised, which counts as a change.
                readCount = clipboard.ChangeCount;
            }
        }
        if (copy == null || original.Count == 0) return false;
        // A copy with nothing to convert can still be tidied.
        var blocks = format == Format.Original ? null : copy.Blocks();
        if (blocks == null) format = Format.Original;
        if (format == Current && cleanups == Cleaned && IsOurs) return Changed;

        List<KeyValuePair<string, byte[]>> contents;
        if (blocks != null) contents = Converter.Write(cleanups.Apply(blocks), format, Look).Select(Encoded).ToList();
        else if (cleanups != spotless && Tidied(cleanups) is { } tidy) contents = tidy;
        else
        {
            if (!cleanups.IsEmpty) spotless = cleanups;
            if (Changed) Restore();
            return false;
        }
        contents.Add(new(Flavors.Marker, [1]));
        // Windows' clipboard history and other clipboard apps already have the copy as it was made, and skip this version of it.
        contents.AddRange(Flavors.KeepOut());
        clipboard.Write(contents);
        ownCount = clipboard.ChangeCount;
        Current = format; Cleaned = cleanups;
        return true;
    }

    private static KeyValuePair<string, byte[]> Encoded(KeyValuePair<string, string> flavor) => new(flavor.Key, flavor.Key switch
    {
        Flavors.Html => CfHtml.Wrap(flavor.Value),
        Flavors.Rtf => Flavors.EncodeRtf(flavor.Value),
        _ => Flavors.EncodeText(Flavors.WindowsLines(flavor.Value)),
    });

    /// The copy in its own formats with its words tidied, or null when that changes nothing.
    /// Formats that can't be rewritten (rich text and the like) stay as they are, so no formatting is lost.
    private List<KeyValuePair<string, byte[]>>? Tidied(Cleanups c)
    {
        if (c.IsEmpty || copy == null) return null;
        var d = original.ToList();
        bool different = false;
        void Set(string format, string? old, Func<string, string> change, Func<string, byte[]> encode)
        {
            if (old == null) return;
            var n = change(old);
            if (n == old) return;
            d[d.FindIndex(p => p.Key == format)] = new(format, encode(n));
            different = true;
        }
        Set(Flavors.Text, copy.Plain, c.Apply, Flavors.EncodeText);
        Set(Flavors.Html, copy.Html, c.ApplyHtml, CfHtml.Wrap);
        if (c.Trackers && d.FindIndex(p => p.Key == Flavors.Url) is >= 0 and var at)
        {
            Set(Flavors.Url, Flavors.DecodeText(d[at].Value), Cleanups.WithoutTrackers, Flavors.EncodeText);
            // The other spelling of the same address would still carry the old one.
            if (different) d.RemoveAll(p => p.Key == Flavors.AnsiUrl);
        }
        return different ? d : null;
    }

    public void Restore()
    {
        if (!IsOurs || original.Count == 0) return;
        clipboard.Write(original);
        ownCount = clipboard.ChangeCount;
        Current = Format.Original; Cleaned = Cleanups.None;
    }

    internal void Discard()
    {
        original = []; copy = null; ownCount = -1; readCount = -1; Current = Format.Original; Cleaned = Cleanups.None;
    }

    /// Null for the copies that are never changed.
    private Copy? Read()
    {
        var formats = clipboard.Formats;
        // Passwords, files and pictures are never touched.
        if (clipboard.IsSensitive() || formats.Contains(Flavors.Files) || formats.Any(f => Flavors.Pictures.Contains(f))) return null;
        string? html = clipboard.Html(), plain = clipboard.Text();
        // Rich text from a word processor already has real bullets.
        if (html == null && formats.Contains(Flavors.Rtf) && (plain == null || plain.Any(ch => "•◦▪‣⁃".Contains(ch)))) return null;
        if (Math.Max(html == null ? 0 : Encoding.UTF8.GetByteCount(html), plain == null ? 0 : Encoding.UTF8.GetByteCount(plain)) > 5_000_000) return null;
        if (html != null && Core.Html.IsFromOffice(html)) return null;
        return html == null && plain == null ? null : new Copy(html, plain);
    }

    /// Windows makes these from the text that is there, and OLE's own notes describe a data object that will be gone.
    private static readonly HashSet<string> NotKept = [Flavors.AnsiText, Flavors.OemText, "DataObject", "Ole Private Data"];

    private List<KeyValuePair<string, byte[]>> Snapshot()
    {
        var o = new List<KeyValuePair<string, byte[]>>();
        foreach (var f in clipboard.Formats)
        {
            if (NotKept.Contains(f) || o.Any(p => p.Key == f)) continue;
            if (clipboard.Data(f) is { } d) o.Add(new(f, d));
        }
        return o;
    }
}
