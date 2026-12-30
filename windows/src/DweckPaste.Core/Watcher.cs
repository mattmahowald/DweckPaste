using System.Text;

namespace DweckPaste.Core;

/// Decides what belongs on the clipboard as copies happen and apps come to the front.
public sealed class Watcher
{
    private readonly IClipboard clipboard;
    private readonly IPictures? pictures;
    private readonly Func<string?, Format> rule;
    public ClipSession Session { get; }
    /// Called for each new copy, before anything is converted.
    public Action? OnCopy { get; set; }
    /// Clean-ups for a paste into `front` of words that came from `origin`. None until the app says otherwise.
    public Func<string?, string?, Cleanups> CleanupsFor { get; set; } = (_, _) => Cleanups.None;
    public string? Front { get; private set; }  // active app
    private string? source;                     // app the current copy came from
    private string? origin;                     // app its words came from, which a remembered copy keeps
    private long seen;
    private bool manual;                        // chosen from the menu: keep until the next copy
    private bool paused;

    public Watcher(IClipboard clipboard, string? front, Func<string?, Format> rule, IPictures? pictures = null)
    {
        this.clipboard = clipboard; this.pictures = pictures; this.rule = rule;
        Front = front;
        Session = new ClipSession(clipboard);
        seen = clipboard.ChangeCount;
    }

    public bool Paused
    {
        get => paused;
        set { paused = value; if (value) Pause(); else Prepare(); }
    }

    public bool Converted => Session.Changed;

    public void NoticeCopy()
    {
        if (clipboard.ChangeCount == seen) return;
        seen = clipboard.ChangeCount;
        if (Session.IsOurs) return;
        source = Front; origin = Front; manual = false;
        OnCopy?.Invoke();
        // Recording a copy reads it, and reading can count as a change.
        seen = clipboard.ChangeCount;
    }

    public void Activated(string? id)
    {
        NoticeCopy();           // a copy made just before switching still belongs to the previous app
        Front = id;
        Prepare();
    }

    public void RuleChanged() { manual = false; Prepare(); }

    private void Prepare()
    {
        NoticeCopy();
        if (paused || manual) return;
        // Pasting back where it came from needs no help.
        if (Front == source) Session.Apply(Format.Original); else Session.Apply(rule(Front), CleanupsFor(Front, origin));
        seen = clipboard.ChangeCount;
    }

    public bool ConvertNow(Format f)
    {
        NoticeCopy();
        manual = Session.Apply(f, CleanupsFor(Front, origin));
        seen = clipboard.ChangeCount;
        return manual;
    }

    /// Puts a remembered copy on the clipboard, in the right format for the app in front.
    /// `plain` leaves out all formatting and isn't converted.
    public void Place(Clip c, bool plain = false)
    {
        var contents = new List<KeyValuePair<string, byte[]>>();
        if (c.Kind == ClipKind.Files && !plain)
        {
            contents.Add(new(Flavors.Files, HDrop.Encode(c.Files.Select(f => f.Length > 3 ? Path.TrimEndingDirectorySeparator(f) : f))));
            contents.Add(new(Flavors.DropEffect, [1, 0, 0, 0]));       // copy, not move
        }
        else if (c.Image is { } png)
        {
            contents.Add(new(Flavors.Png, png));
            if (pictures?.DibFromPng(png) is { } dib) contents.Add(new(Flavors.Dib, dib));     // older apps want this
        }
        else
        {
            contents.Add(new(Flavors.Text, Flavors.EncodeText(c.Text)));
            if (c.Secret) contents.AddRange(Flavors.KeepOut());         // other clipboard apps leave these alone
            if (!plain && c.Html is { } h) contents.Add(new(Flavors.Html, CfHtml.Wrap(Encoding.UTF8.GetString(h))));
            if (!plain && c.Rtf is { } r) contents.Add(new(Flavors.Rtf, [.. r, 0]));
        }
        clipboard.Write(contents);
        seen = clipboard.ChangeCount;
        source = null; origin = c.App; manual = plain;
        Prepare();
    }

    /// Empties the clipboard if it still holds `text`, in either form.
    public void Forget(string text)
    {
        if (!Session.IsOurs && clipboard.Text() != text) return;
        ForgetAll();
    }

    public long ChangeCount => clipboard.ChangeCount;
    /// Empties the clipboard unless something else has been copied since.
    public void ForgetIfUnchangedSince(long n) { if (clipboard.ChangeCount == n) ForgetAll(); }
    public void ForgetAll() { Session.Discard(); clipboard.Clear(); seen = clipboard.ChangeCount; }

    public void RestoreNow() { Session.Restore(); seen = clipboard.ChangeCount; manual = true; }
    private void Pause() { Session.Restore(); seen = clipboard.ChangeCount; manual = false; }
}
