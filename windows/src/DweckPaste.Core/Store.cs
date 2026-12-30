using System.Text;
using Microsoft.Data.Sqlite;

namespace DweckPaste.Core;

/// The history on disk, or in memory when `file` is null. Newest has the highest `ord`.
/// With a key, SQLite3 Multiple Ciphers encrypts every page on its way to disk, journal included, and the rest of the code never sees the difference.
internal sealed class Store : IDisposable
{
    private readonly SqliteConnection db;
    private readonly Dictionary<string, SqliteCommand> cache = new();
    public string? File { get; }
    public byte[]? Key { get; }

    private static readonly (string Name, string Type)[] Added =
    [
        ("kind", "INTEGER NOT NULL DEFAULT 0"), ("app", "TEXT"), ("pin", "INTEGER"), ("thumb", "BLOB"), ("data", "BLOB"), ("page", "TEXT"), ("name", "TEXT"), ("words", "TEXT"),
    ];

    // Names the encrypting SQLite as the one to load, before the first connection is made.
    static Store() => SQLitePCL.Batteries_V2.Init();

    private Store(SqliteConnection db, string? file, byte[]? key) { this.db = db; File = file; Key = key; }

    /// Null when the file can't be opened, isn't a healthy history, or doesn't open with this key.
    public static Store? Open(string? file, byte[]? key = null)
    {
        static bool isPlain(string f)
        {
            try
            {
                using var s = System.IO.File.OpenRead(f);
                var head = new byte[16];
                return s.Read(head) == 16 && Encoding.ASCII.GetString(head) == "SQLite format 3\0";
            }
            catch (IOException) { return false; }
        }
        SqliteConnection? c = null;
        try
        {
            if (file != null) Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(file))!);
            // A key must never be used on a file that isn't encrypted: new copies would be written in the clear.
            if (file != null && key != null && System.IO.File.Exists(file) && isPlain(file)) return null;
            var options = new SqliteConnectionStringBuilder
            {
                DataSource = file ?? ":memory:",
                // Without pooling the file is let go the moment the store closes, so it can be moved or removed.
                Pooling = false,
                DefaultTimeout = 1,
            };
            if (file != null && key != null) options.Password = Convert.ToHexString(key);
            c = new SqliteConnection(options.ToString());
            c.Open();
            var s = new Store(c, file, file == null ? null : key);
            // Decrypting costs more than reading, so more of an encrypted history is kept in memory once read: up to 32 MB, not SQLite's usual 2.
            if (s.Key != null) s.Exec("PRAGMA cache_size=-32000");
            // Temporary tables stay in memory, so nothing unencrypted is written beside the history.
            // secure_delete overwrites deleted copies instead of leaving them readable in the file.
            bool sound = s.Exec("PRAGMA temp_store=MEMORY") && s.Exec("PRAGMA secure_delete=ON")
                && s.Exec("CREATE TABLE IF NOT EXISTS clips(id INTEGER PRIMARY KEY AUTOINCREMENT, ord INTEGER NOT NULL, at REAL, text TEXT NOT NULL, html BLOB, rtf BLOB)")
                && s.Exec("CREATE UNIQUE INDEX IF NOT EXISTS clips_ord ON clips(ord)");
            if (!sound) { s.Dispose(); return null; }
            // The same columns the Mac version added over time, so the two read each other's unencrypted files.
            var have = new HashSet<string>();
            s.Run("SELECT name FROM pragma_table_info('clips')", [], r => have.Add(r.GetString(0)));
            foreach (var (name, type) in Added)
                if (!have.Contains(name) && !s.Exec($"ALTER TABLE clips ADD COLUMN {name} {type}")) { s.Dispose(); return null; }
            s.Exec("CREATE INDEX IF NOT EXISTS clips_pin ON clips(pin) WHERE pin IS NOT NULL");
            // Finds the pictures still to be read without going through the whole history.
            s.Exec("CREATE INDEX IF NOT EXISTS clips_unread ON clips(ord) WHERE kind = 1 AND words IS NULL");
            return s;
        }
        catch (Exception e) when (e is SqliteException or IOException or UnauthorizedAccessException or InvalidOperationException)
        {
            c?.Dispose();
            return null;
        }
    }

    public void Dispose()
    {
        foreach (var c in cache.Values) c.Dispose();
        cache.Clear();
        db.Dispose();
    }

    public bool Exec(string sql)
    {
        try
        {
            using var c = db.CreateCommand();
            c.CommandText = sql;
            c.ExecuteNonQuery();
            return true;
        }
        catch (SqliteException) { return false; }
    }

    /// "?" placeholders, in order, as the Mac version writes them.
    private SqliteCommand Prepared(string sql)
    {
        if (cache.TryGetValue(sql, out var known)) return known;
        var text = new StringBuilder();
        int n = 0;
        foreach (char ch in sql)
        {
            if (ch == '?') text.Append("$p").Append(++n); else text.Append(ch);
        }
        var c = db.CreateCommand();
        c.CommandText = text.ToString();
        for (int i = 1; i <= n; i++) c.Parameters.Add(new SqliteParameter { ParameterName = "$p" + i });
        return cache[sql] = c;
    }

    /// Runs a statement; `row` is called for each result.
    public bool Run(string sql, object?[]? args = null, Action<SqliteDataReader>? row = null)
    {
        try
        {
            var c = Prepared(sql);
            for (int i = 0; i < c.Parameters.Count; i++) c.Parameters[i].Value = args != null && i < args.Length ? args[i] ?? DBNull.Value : DBNull.Value;
            using var r = c.ExecuteReader();
            while (r.Read()) row?.Invoke(r);
            return true;
        }
        catch (SqliteException) { return false; }
    }

    public long Number(string sql, object?[]? args = null)
    {
        long n = 0;
        Run(sql, args, r => n = r.IsDBNull(0) ? 0 : r.GetInt64(0));
        return n;
    }

    /// Copies everything into `other`, replacing what is there. Row by row: an encrypted file and a plain one don't share a page layout.
    public bool CopyTo(Store other)
    {
        var columns = new List<string>();
        Run("SELECT name FROM pragma_table_info('clips')", [], r => columns.Add(r.GetString(0)));
        var names = string.Join(", ", columns);
        var insert = $"INSERT INTO clips({names}) VALUES ({string.Join(", ", columns.Select(_ => "?"))})";
        if (!other.Exec("BEGIN IMMEDIATE")) return false;
        bool ok = other.Run("DELETE FROM clips");
        ok = ok && Run($"SELECT {names} FROM clips ORDER BY ord", [], r =>
        {
            var values = new object?[columns.Count];
            for (int i = 0; i < values.Length; i++) values[i] = r.IsDBNull(i) ? null : r.GetValue(i);
            ok = ok && other.Run(insert, values);
        }) && ok;
        if (ok && other.Exec("COMMIT")) return true;
        other.Exec("ROLLBACK");
        return false;
    }

    public static string? Text(SqliteDataReader r, int c) => r.IsDBNull(c) ? null : r.GetString(c);
    public static byte[]? Data(SqliteDataReader r, int c) => r.IsDBNull(c) ? null : r.GetFieldValue<byte[]>(c);
    public static DateTime? Date(SqliteDataReader r, int c) => r.IsDBNull(c) ? null : DateTime.UnixEpoch.AddSeconds(r.GetDouble(c));
}
