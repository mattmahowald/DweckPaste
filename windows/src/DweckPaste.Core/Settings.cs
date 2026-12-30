using System.Text.Json;
using System.Text.Json.Serialization;

namespace DweckPaste.Core;

/// What letting go of the Cards shortcut's keys does.
public enum Release { Moved, Always, Never }

/// What a right-click or Shift-click on the notification area icon does.
public enum TrayClicks { None, RightOptions, ShiftOptions, RightOptionsShiftSwaps, ShiftOptionsRightSwaps }

/// Everything the person can choose, with the choices the app starts with.
public sealed class Settings
{
    /// Which format each program receives. A program is known by its file name without ".exe", in lower case.
    public static readonly IReadOnlyDictionary<string, Format> DefaultRules = new Dictionary<string, Format>
    {
        ["winword"] = Format.Word,
        ["outlook"] = Format.Rich,      // classic Outlook
        ["olk"] = Format.Rich,          // new Outlook
        ["powerpnt"] = Format.Rich,
        ["ms-teams"] = Format.Rich,     // new Teams
        ["teams"] = Format.Rich,
        ["slack"] = Format.Rich,
        ["onenote"] = Format.Rich,
        ["notepad"] = Format.Plain,
    };

    /// Everything copied in these is treated as a password, marked or not.
    public static readonly IReadOnlySet<string> PasswordApps = new HashSet<string> { "1password", "keepass", "keepassxc", "bitwarden" };

    public bool Welcomed { get; set; }
    public bool ConvertingPaused { get; set; }
    public bool HistoryPaused { get; set; }
    public int Pane { get; set; }                   // the Settings pane that was open last

    // Null when the person cleared the shortcut.
    public Shortcut? Cards { get; set; } = Shortcut.Cards;
    public Shortcut? Simple { get; set; } = Shortcut.Paste;
    public Release Release { get; set; } = Release.Moved;
    public bool PanelPastes { get; set; } = true;
    public bool Wraps { get; set; }
    public bool NewestFirst { get; set; } = true;

    public int Display { get; set; } = 10;          // copies shown in the icon's menu
    public bool MenuPastes { get; set; } = true;
    public TrayClicks Clicks { get; set; } = TrayClicks.RightOptionsShiftSwaps;

    public int Keep { get; set; }                   // 0 keeps everything
    public bool Media { get; set; } = true;
    public bool PictureText { get; set; } = true;
    public bool IgnoreLarge { get; set; } = true;
    public bool AllowBlank { get; set; }
    public bool MoveUsedToTop { get; set; }
    public bool AskBeforeClearing { get; set; } = true;

    public Passwords Passwords { get; set; } = Passwords.Once;
    public bool Save { get; set; } = true;
    public bool LinkPreviews { get; set; } = true;
    public List<string> Ignored { get; set; } = [];

    public Dictionary<string, Format> Rules { get; set; } = new(DefaultRules);
    /// Clean-ups for every program that hasn't been given its own.
    public Cleanups Usual { get; set; } = Cleanups.Standard;
    /// Programs with clean-ups of their own. They are listed in `Rules` too.
    public Dictionary<string, Cleanups> Own { get; set; } = [];

    /// Where each program seen so far lives, so its name and icon can be shown later. By the same short name as the rules.
    public Dictionary<string, string> Programs { get; set; } = [];

    /// Programs without a rule keep the copy's own format.
    public Format RuleFor(string? app) => app != null && Rules.TryGetValue(app, out var f) ? f : Format.Original;
    public Cleanups CleanupsFor(string? app) => app != null && Own.TryGetValue(app, out var c) ? c : Usual;
    public void RemoveRule(string app) { Rules.Remove(app); Own.Remove(app); }
    public void ResetRules() { Rules = new(DefaultRules); Usual = Cleanups.Standard; Own = []; }

    /// One set of keys can't do both jobs, so the other shortcut gives them up.
    public void SetShortcut(bool cards, Shortcut? keys)
    {
        if (keys != null && (cards ? Simple : Cards) == keys) { if (cards) Simple = null; else Cards = null; }
        if (cards) Cards = keys; else Simple = keys;
    }

    /// With Ctrl+V as the Cards shortcut, a quick press has to paste.
    [JsonIgnore]
    public Release EffectiveRelease => Release == Release.Moved && Cards?.IsPlainPaste == true ? Release.Always : Release;

    [JsonIgnore]
    public HistoryOptions History => new()
    {
        Limit = Keep, IgnoreLarge = IgnoreLarge, Passwords = Passwords, AllowBlank = AllowBlank, Wraps = Wraps,
        NewestFirst = NewestFirst, MoveUsedToTop = MoveUsedToTop, Save = Save, Media = Media,
    };

    /// Back to how the app starts. The formatting rules, and what was paused, are kept.
    public Settings Reset() => new()
    {
        Welcomed = Welcomed, ConvertingPaused = ConvertingPaused, HistoryPaused = HistoryPaused, Pane = Pane, Rules = Rules, Usual = Usual, Own = Own, Programs = Programs,
    };
}

/// The settings, kept in a file the person could read. Use it from one thread.
public sealed class SettingsStore
{
    private static readonly JsonSerializerOptions Json = new() { WriteIndented = true, Converters = { new JsonStringEnumConverter() } };
    private readonly string? file;

    public Settings Now { get; private set; }
    /// Raised after every change, on the thread that made it.
    public event Action? Changed;

    /// Without a file the settings last only as long as the app runs, as the tests want.
    public SettingsStore(string? file)
    {
        this.file = file;
        Now = Load();
    }

    private Settings Load()
    {
        if (file == null || !File.Exists(file)) return new();
        try
        {
            return JsonSerializer.Deserialize<Settings>(File.ReadAllText(file), Json) ?? new();
        }
        catch (Exception e) when (e is JsonException or IOException or UnauthorizedAccessException or NotSupportedException)
        {
            // A file that can't be read is kept beside the new one, in case someone edited it by hand and wants it back.
            try { File.Copy(file, file + ".unreadable", overwrite: true); } catch (Exception copy) when (copy is IOException or UnauthorizedAccessException) { }
            return new();
        }
    }

    public void Change(Action<Settings> change)
    {
        change(Now);
        Save();
        Changed?.Invoke();
    }

    public void Reset()
    {
        Now = Now.Reset();
        Save();
        Changed?.Invoke();
    }

    private void Save()
    {
        if (file == null) return;
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(file))!);
            // Written beside it and moved into place, so a crash can't leave half a file.
            File.WriteAllText(file + ".new", JsonSerializer.Serialize(Now, Json));
            File.Move(file + ".new", file, overwrite: true);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
}
