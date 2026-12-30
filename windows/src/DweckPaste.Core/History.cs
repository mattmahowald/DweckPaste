using System.IO.Compression;
using System.Security.Cryptography;
using System.Text;
using Microsoft.Data.Sqlite;

namespace DweckPaste.Core;

/// Copies marked as passwords: keep in memory for one paste, never keep, or keep like any other.
public enum Passwords { Once, Never, Always }

public sealed record HistoryOptions
{
    public int Limit { get; init; }                     // 0 keeps everything
    public bool IgnoreLarge { get; init; } = true;
    public Passwords Passwords { get; init; } = Passwords.Never;
    public bool AllowBlank { get; init; }
    public bool Wraps { get; init; }
    public bool NewestFirst { get; init; } = true;      // jump to the newest copy, or stay on the last one used
    public bool MoveUsedToTop { get; init; }
    public bool Save { get; init; } = true;
    public bool Media { get; init; } = true;            // pictures and files
}

/// Something about the saved history that the person should be told.
/// Unreadable: the key was gone or the file wouldn't open with it; the file is kept at `Aside`, and a new history was started.
/// Locked: the key couldn't be fetched or kept, or the folder can't be written; what is on disk is left alone, and nothing is saved for now.
public sealed record Trouble(bool Locked, string? Aside = null)
{
    public static readonly Trouble IsLocked = new(true);
    public static Trouble Unreadable(string aside) => new(false, aside);
}

/// Every remembered copy, newest first. Only the ones being looked at are read into memory.
public sealed class History : IDisposable
{
    public int Count { get; private set; }
    public int Position { get; private set; }
    private HistoryOptions options;
    private readonly string? file;
    private readonly IKeyStore? keys;
    private readonly IPictures? pictures;
    private Store store;
    public Trouble? Trouble { get; private set; }

    /// With `keys`, the file is encrypted with a key kept there. Without, it is a plain SQLite file, as the tests use.
    public History(string? file, HistoryOptions? options = null, IKeyStore? keys = null, IPictures? pictures = null)
    {
        this.file = file; this.options = options ?? new(); this.keys = keys; this.pictures = pictures;
        (store, Trouble) = Open(this.options.Save ? file : null, keys);
        Count = (int)store.Number("SELECT count(*) FROM clips");
        Trim();
    }

    public void Dispose() => store.Dispose();

    public HistoryOptions Options
    {
        get => options;
        set
        {
            var old = options;
            options = value;
            if (value.Save != old.Save) Move();
            if (value.Limit != old.Limit) Trim();
        }
    }

    private static Store Memory() => Store.Open(null)!;

    private static (Store, Trouble?) Open(string? file, IKeyStore? keys)
    {
        if (file == null) return (Memory(), null);
        if (keys == null)
        {
            if (Store.Open(file) is { } plain) return (plain, null);
            // damaged: set it aside and start again
            TryMove(file, file + ".damaged", replace: true);
            return (Store.Open(file) ?? Memory(), null);
        }
        // An encrypted file that can't be read is never thrown away: the key may come back, from a backup or another PC.
        string? aside = null;
        void SetAside()
        {
            var to = $"{file}.unreadable-{DateTimeOffset.UtcNow.ToUnixTimeSeconds()}";
            if (!TryMove(file, to, replace: false)) return;
            TryMove(file + "-journal", to + "-journal", replace: false);
            aside = to;
        }
        Trouble? Problem() => aside == null ? null : Core.Trouble.Unreadable(aside);
        try
        {
            var key = keys.Load();
            if (key == null)
            {
                key = RandomNumberGenerator.GetBytes(32);
                keys.Save(key);
                if (File.Exists(file) && new FileInfo(file).Length > 0) SetAside();
            }
            if (Store.Open(file, key) is { } first) return (first, Problem());
            if (aside == null) SetAside();
            if (Store.Open(file, key) is { } second) return (second, Problem());
            return (Memory(), Problem() ?? Core.Trouble.IsLocked);
        }
        catch (Exception e) when (e is CryptographicException or IOException or UnauthorizedAccessException)
        {
            return (Memory(), Core.Trouble.IsLocked);
        }
    }

    private static bool TryMove(string from, string to, bool replace)
    {
        try
        {
            if (!File.Exists(from)) return false;
            File.Move(from, to, replace);
            return true;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return false; }
    }

    private const string Columns = "id, text, html, rtf, at, kind, app, pin, length(text), page, name, words";
    /// For lists: no formatting, and only the start of long texts.
    private const string Brief = "id, substr(text, 1, 1500), NULL, NULL, at, kind, app, pin, length(text), page, name, substr(words, 1, 1500)";

    private static Clip ClipFrom(SqliteDataReader r) => new(r.GetString(1), Unpack(Store.Data(r, 2)), Unpack(Store.Data(r, 3)))
    {
        Id = r.GetInt64(0), Date = Store.Date(r, 4),
        Kind = Enum.IsDefined((ClipKind)r.GetInt32(5)) ? (ClipKind)r.GetInt32(5) : ClipKind.Text,
        App = Store.Text(r, 6), Pinned = !r.IsDBNull(7), Length = r.GetInt32(8),
        Page = Store.Text(r, 9), Name = Store.Text(r, 10), Words = Store.Text(r, 11),
    };

    private List<Clip> List(string sql, params object?[] args)
    {
        var o = new List<Clip>();
        store.Run(sql, args, r => o.Add(ClipFrom(r)));
        return o;
    }

    public Clip? ClipAt(int i)
    {
        if (i < 0 || i >= Count) return null;
        // Count from the nearer end.
        return i <= Count / 2 ? List($"SELECT {Columns} FROM clips ORDER BY ord DESC LIMIT 1 OFFSET ?", i).FirstOrDefault()
                              : List($"SELECT {Columns} FROM clips ORDER BY ord LIMIT 1 OFFSET ?", Count - 1 - i).FirstOrDefault();
    }

    public Clip? ClipWithId(long id)
    {
        if (id < 0) return secrets.FirstOrDefault(s => s.Id == id);
        var c = List($"SELECT {Columns} FROM clips WHERE id = ?", id).FirstOrDefault();
        if (c?.Kind != ClipKind.Image) return c;
        byte[]? image = null;
        store.Run("SELECT data FROM clips WHERE id = ?", [id], r => image = Store.Data(r, 0));
        return c with { Image = image };
    }

    /// What was found at a link: its title and a small picture.
    public void SetPage(long id, string title, byte[]? image) =>
        store.Run("UPDATE clips SET page = ?, thumb = ? WHERE id = ?", [title, image == null ? null : Small(image), id]);

    /// Replaces a text item's words with an edited version. The formatting it was copied with no longer matches, so it goes.
    public bool SetText(long id, string text)
    {
        if (id <= 0 || text.Length == 0 || ClipWithId(id) is not { Kind: ClipKind.Text } c) return false;
        if (c.Text == text) return true;
        return store.Run("UPDATE clips SET text = ?, html = NULL, rtf = NULL, page = NULL, thumb = NULL WHERE id = ?", [text, id]);
    }

    /// The text read from a picture. Empty means it was looked at and has none, so it isn't read again.
    public void SetWords(long id, string words) => store.Run("UPDATE clips SET words = ? WHERE id = ? AND kind = 1", [words, id]);

    /// Pictures nobody has read yet, newest first.
    public List<long> Unread(int n)
    {
        var ids = new List<long>();
        store.Run("SELECT id FROM clips WHERE kind = 1 AND words IS NULL ORDER BY ord DESC LIMIT ?", [n], r => ids.Add(r.GetInt64(0)));
        return ids;
    }

    // Passwords

    /// Kept in memory only. Their ids are negative.
    private readonly List<Clip> secrets = new();
    private long nextSecret = -1;
    /// The most recently recorded copy.
    public long? Latest { get; private set; }
    public bool IsSecret(long? id) => id is long i && secrets.Any(s => s.Id == i);

    private void AddSecret(string text, string? app)
    {
        secrets.RemoveAll(s => s.Text == text);
        secrets.Insert(0, new Clip(text) { Id = nextSecret, Secret = true, App = app, Date = DateTime.UtcNow });
        Latest = nextSecret;
        nextSecret--;
    }

    /// Drops passwords nobody pasted in time. Returns the ids that went.
    public List<long> ExpireSecrets(double olderThanSeconds)
    {
        var old = secrets.Where(s => (DateTime.UtcNow - (s.Date ?? DateTime.MinValue)).TotalSeconds > olderThanSeconds).Select(s => s.Id).ToList();
        secrets.RemoveAll(s => old.Contains(s.Id));
        return old;
    }

    private static Clip Masked(Clip c) => c with { Text = "", Length = 0 };

    /// A small version of a picture.
    public byte[]? Thumb(long id)
    {
        byte[]? d = null;
        store.Run("SELECT thumb FROM clips WHERE id = ?", [id], r => d = Store.Data(r, 0));
        return d;
    }

    public Clip? Current => ClipAt(Position);
    public List<Clip> Recent(int n) => List($"SELECT {Columns} FROM clips ORDER BY ord DESC LIMIT ?", n);

    /// Pinned copies, then the newest, that contain every word of `query`, in their text, page title or picture. Formatting is left out.
    public List<Clip> Search(string query, int limit = 200, bool pinsFirst = true)
    {
        var words = query.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries)
            .Select(w => "%" + w.Replace("\\", "\\\\").Replace("%", "\\%").Replace("_", "\\_") + "%").ToList();
        var test = string.Concat(words.Select(_ => " AND (text LIKE ? ESCAPE '\\' OR page LIKE ? ESCAPE '\\' OR name LIKE ? ESCAPE '\\' OR words LIKE ? ESCAPE '\\')"));
        var args = words.SelectMany(w => new object?[] { w, w, w, w }).ToList();
        object?[] With(int n) => [.. args, n];
        // Passwords go where their time puts them. Searching never looks inside them.
        List<Clip> Mix(List<Clip> l)
        {
            if (!(query.All(char.IsWhiteSpace) || "password".Contains(query.ToLowerInvariant()))) return l;
            foreach (var s in Enumerable.Reverse(secrets))
            {
                int at = l.FindIndex(c => !c.Secret && (c.Date ?? DateTime.MinValue) <= s.Date);
                l.Insert(at < 0 ? l.Count : at, Masked(s));
            }
            return l;
        }
        if (!pinsFirst) return Mix(List($"SELECT {Brief} FROM clips WHERE 1{test} ORDER BY ord DESC LIMIT ?", With(limit)));
        var pins = List($"SELECT {Brief} FROM clips WHERE pin IS NOT NULL{test} ORDER BY pin LIMIT ?", With(limit));
        if (pins.Count >= limit) return pins;
        pins.AddRange(Mix(List($"SELECT {Brief} FROM clips WHERE pin IS NULL{test} ORDER BY ord DESC LIMIT ?", With(limit - pins.Count))));
        return pins;
    }

    /// These copies in this order, as lists show them: no formatting, no picture, and nothing of a password.
    /// Ones that are no longer here are left out.
    public List<Clip> Listed(IEnumerable<long> ids) => ids.Select(ClipWithId).OfType<Clip>().Select(c => c with
    {
        Html = null, Rtf = null, Image = null,
        Text = c.Secret ? "" : c.Text.Length > 1500 ? c.Text[..1500] : c.Text,
        Length = c.Secret ? 0 : c.Length,
    }).ToList();

    // Recording

    /// Remembers what is on the clipboard, unless it should be ignored.
    /// `secret` treats the copy as a password even when it isn't marked as one.
    public bool Record(IClipboard cb, string? app = null, bool secret = false)
    {
        var formats = cb.Formats;
        // A version this app wrote is never a new copy.
        if (formats.Contains(Flavors.Marker)) return false;
        if (options.Passwords != Passwords.Always && (secret || cb.IsSensitive()))
        {
            if (options.Passwords != Passwords.Once || cb.Text() is not { Length: > 0 and < 10_000 } t) return false;
            AddSecret(t, app);
            return true;
        }
        bool Keep(Clip c) => Add(c with { App = app });
        // Folders keep a trailing separator, so they can be told from files later without looking again.
        static string Marked(string path) => Directory.Exists(path) && !Path.EndsInDirectorySeparator(path) ? path + Path.DirectorySeparatorChar : path;
        if (options.Media && cb.Files() is { Count: > 0 } files) return Keep(Clip.FromFiles(files.Select(Marked)));
        var text = cb.Text();
        var words = text ?? "";
        // Browsers add the address to a copied picture. Word and Excel add a picture to copied text, which stays text.
        if (options.Media && (words.All(char.IsWhiteSpace) || new Clip(words).Link != null) && PngOn(cb, formats) is { } png
            && !(options.IgnoreLarge && png.Length > 20_000_000) && Clip.FromImage(png) is { } picture) return Keep(picture);
        if (text == null || text.Length == 0 || (!options.AllowBlank && text.All(char.IsWhiteSpace))) return false;
        if (options.IgnoreLarge && text.Length > 50_000) return false;
        static byte[]? Fits(byte[]? d) => d is { Length: <= 500_000 } ? d : null;
        var html = cb.Html() is { Length: > 0 } h ? Fits(Encoding.UTF8.GetBytes(h)) : null;
        var rtf = Fits(cb.Data(Flavors.Rtf)?.TakeWhile(b => b != 0).ToArray());
        return Keep(new Clip(text, html, rtf));
    }

    private byte[]? PngOn(IClipboard cb, IReadOnlyList<string> formats)
    {
        if (formats.Contains(Flavors.Png) && cb.Data(Flavors.Png) is { } png) return Png.Trimmed(png);
        if (pictures == null) return null;
        // The older form first: Windows always offers it, and what it makes of the newer one is laid out less dependably.
        foreach (var f in new[] { Flavors.Dib, Flavors.DibV5 })
            if (formats.Contains(f) && cb.Data(f) is { } dib && pictures.PngFromDib(dib) is { } made) return made;
        return null;
    }

    private byte[]? Small(byte[] png) => pictures?.Thumbnail(png, 480);

    private static double Now => (DateTime.UtcNow - DateTime.UnixEpoch).TotalSeconds;

    /// Copying something already here moves it to the top instead of adding it twice. False when it couldn't be stored.
    public bool Add(Clip c)
    {
        long? same = null;
        if (c.Image is { } d) store.Run("SELECT id FROM clips WHERE kind = 1 AND length(data) = ? AND data = ? LIMIT 1", [d.Length, d], r => same = r.GetInt64(0));
        else store.Run("SELECT id FROM clips WHERE text = ? AND kind = ? ORDER BY ord DESC LIMIT 1", [c.Text, (int)c.Kind], r => same = r.GetInt64(0));
        if (same is long id)
        {
            store.Run("UPDATE clips SET html = ?, rtf = ?, at = ?, app = ? WHERE id = ?", [Pack(c.Html), Pack(c.Rtf), Now, c.App, id]);
            Raise(id); Latest = id;
            if (options.NewestFirst) Position = 0;
            return true;
        }
        if (!Insert(c, "(SELECT coalesce(max(ord), 0) + 1 FROM clips)", Now)) return false;
        Latest = store.Number("SELECT max(id) FROM clips");
        Position = options.NewestFirst ? 0 : Position + 1;
        Trim(); Clamp();
        return true;
    }

    // Formatting is stored compressed. Brotli here, where the Mac version uses LZFSE: neither reads the other's encrypted file anyway.
    private static byte[]? Pack(byte[]? d)
    {
        if (d == null) return null;
        using var o = new MemoryStream();
        using (var z = new BrotliStream(o, CompressionLevel.Fastest)) z.Write(d);
        return o.ToArray();
    }

    private static byte[]? Unpack(byte[]? d)
    {
        if (d == null) return null;
        try
        {
            using var z = new BrotliStream(new MemoryStream(d), CompressionMode.Decompress);
            using var o = new MemoryStream();
            z.CopyTo(o);
            return o.ToArray();
        }
        catch (Exception e) when (e is InvalidDataException or InvalidOperationException or IOException) { return null; }
    }

    private bool Insert(Clip c, string ord, double? date)
    {
        if (!store.Run($"INSERT INTO clips(ord, at, text, html, rtf, kind, app, thumb, data) VALUES ({ord}, ?, ?, ?, ?, ?, ?, ?, ?)",
            [date, c.Text, Pack(c.Html), Pack(c.Rtf), (int)c.Kind, c.App, c.Image == null ? null : Small(c.Image), c.Image])) return false;
        Count++;
        return true;
    }

    /// Adds older copies below everything already here, all or nothing. The speed tests fill a history this way.
    public bool Seed(IEnumerable<Clip> clips)
    {
        int before = Count;
        if (!store.Exec("BEGIN IMMEDIATE")) return false;
        foreach (var c in clips)
        {
            if (Insert(c, "(SELECT coalesce(min(ord), 1) - 1 FROM clips)", null)) continue;
            store.Exec("ROLLBACK"); Count = before;
            return false;
        }
        if (store.Exec("COMMIT")) return true;
        store.Exec("ROLLBACK"); Count = before;
        return false;
    }

    private void Trim()
    {
        if (options.Limit <= 0 || Unpinned <= options.Limit) return;
        store.Run("DELETE FROM clips WHERE pin IS NULL AND ord <= (SELECT ord FROM clips WHERE pin IS NULL ORDER BY ord DESC LIMIT 1 OFFSET ?)", [options.Limit]);
        Recount();
    }

    public int PinnedCount => (int)store.Number("SELECT count(*) FROM clips WHERE pin IS NOT NULL");
    public int Unpinned => Count - PinnedCount;

    /// Pinned copies come first and are never removed by the limit or by clearing.
    public void Pin(long id, bool on)
    {
        store.Run($"UPDATE clips SET pin = {(on ? "(SELECT coalesce(max(pin), 0) + 1 FROM clips)" : "NULL")} WHERE id = ?", [id]);
        if (!on) Trim();
    }

    // Snippets

    /// A snippet is a pinned copy with a name. Naming a copy pins it, so the limit and clearing leave it alone;
    /// an empty name takes the name off and leaves the pin.
    public void Rename(long id, string name)
    {
        var n = name.Trim();
        store.Run("UPDATE clips SET name = ? WHERE id = ?", [n.Length == 0 ? null : n, id]);
        if (n.Length > 0 && store.Number("SELECT count(*) FROM clips WHERE id = ? AND pin IS NULL", [id]) == 1) Pin(id, true);
    }

    /// A snippet typed in rather than copied. Returns its id, or null when it couldn't be stored.
    public long? AddSnippet(string name, string text)
    {
        if (text.Length == 0 || !Add(new Clip(text)) || Latest is not long id) return null;
        Rename(id, name);
        return id;
    }

    private void Recount() { Count = (int)store.Number("SELECT count(*) FROM clips"); Clamp(); }

    // Moving about

    public void Step(int n)
    {
        if (Count == 0) return;
        int p = Position + n;
        if (Math.Abs(n) == 1 && options.Wraps) Position = (p + Count) % Count; else { Position = p; Clamp(); }
    }

    public void GoTo(int p) { Position = p; Clamp(); }
    public void GoToId(long id) { if (Has(id)) GoTo(IndexOf(id)); }
    private bool Has(long id) => store.Number("SELECT count(*) FROM clips WHERE id = ?", [id]) > 0;
    private void Clamp() => Position = Math.Max(0, Math.Min(Position, Count - 1));
    private int IndexOf(long id) => (int)store.Number("SELECT count(*) FROM clips WHERE ord > (SELECT ord FROM clips WHERE id = ?)", [id]);

    public void Delete(long id)
    {
        if (id < 0) { secrets.RemoveAll(s => s.Id == id); return; }
        if (!Has(id)) return;
        int i = IndexOf(id);
        if (!store.Run("DELETE FROM clips WHERE id = ?", [id])) return;
        if (Position > 0 && Position >= i) Position--;
        Recount();
    }

    public void Clear(bool pinnedToo = false)
    {
        secrets.Clear();
        store.Run("DELETE FROM clips" + (pinnedToo ? "" : " WHERE pin IS NULL"));
        store.Exec("VACUUM");
        Recount();
    }

    /// Call after a clip has been used.
    public void Used(long id)
    {
        if (options.MoveUsedToTop && Has(id)) Raise(id);
    }

    private void Raise(long id)
    {
        int i = IndexOf(id);
        if (i <= 0) return;
        store.Run("UPDATE clips SET ord = (SELECT max(ord) + 1 FROM clips) WHERE id = ?", [id]);
        Position = i == Position ? 0 : i > Position ? Position + 1 : Position;
        Clamp();
    }

    // Disk

    /// Space used on disk, or null when nothing is saved.
    public long? Bytes => store.File is { } f && File.Exists(f) ? new FileInfo(f).Length : null;

    /// Follows the "save to disk" setting without losing anything from this session.
    private void Move()
    {
        if (file == null) return;
        var (next, problem) = Open(options.Save ? file : null, keys);
        if (!store.CopyTo(next)) { next.Dispose(); return; }
        store.Dispose(); store = next; Trouble = problem;
        if (!options.Save)
        {
            // with everything kept beside it: the journal, and histories set aside
            var dir = Path.GetDirectoryName(Path.GetFullPath(file))!;
            var name = Path.GetFileName(file);
            foreach (var f in Directory.Exists(dir) ? Directory.GetFiles(dir) : [])
            {
                if (!Path.GetFileName(f).StartsWith(name, StringComparison.OrdinalIgnoreCase)) continue;
                try { File.Delete(f); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
            }
        }
        Recount();
    }
}
