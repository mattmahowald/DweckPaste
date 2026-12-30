using DweckPaste.Core;
using Xunit;

namespace DweckPaste.Core.Tests;

/// The settings file, the rules for each program, and the lists of copies. On the Mac these live in the app and its self-test.
public class SettingsTests
{
    [Fact]
    public void SettingsStartSensiblyAndAreKept() => Checks.Run(t =>
    {
        using var folder = new TempFolder();
        var file = folder.File("settings.json");
        var store = new SettingsStore(file);
        var s = store.Now;
        t.Check("cards shortcut", s.Cards?.Label ?? "", "Ctrl+Shift+V");
        t.Check("simple list shortcut", s.Simple?.Label ?? "", "Ctrl+V");
        t.Check("passwords last for one paste", $"{s.Passwords}", "Once");
        t.Yes("history is saved", s.Save && s.History.Save);
        t.Check("Word gets Word formatting", $"{s.RuleFor("winword")}", "Word");
        foreach (var app in new[] { "outlook", "olk", "powerpnt", "ms-teams", "teams", "slack", "onenote" }) t.Check($"{app} gets rich text", $"{s.RuleFor(app)}", "Rich");
        t.Check("Notepad gets plain text", $"{s.RuleFor("notepad")}", "Plain");
        t.Check("a program without a rule", $"{s.RuleFor("chrome")}", "Original");
        t.Check("no program at all", $"{s.RuleFor(null)}", "Original");
        t.Yes("usual clean-ups", s.CleanupsFor("winword") == Cleanups.Standard);

        int told = 0;
        store.Changed += () => told++;
        store.Change(x =>
        {
            x.Keep = 1000; x.Passwords = Passwords.Never; x.Rules["chrome"] = Format.Markdown; x.Rules.Remove("notepad");
            x.Own["slack"] = new Cleanups(Quotes: Quotes.Curly); x.Ignored.Add("keepass"); x.SetShortcut(cards: true, null);
            x.SetShortcut(cards: false, new Shortcut(0x43, Modifiers.Control | Modifiers.Alt, "C"));
        });
        t.Check("a change is announced", $"{told}", "1");
        var again = new SettingsStore(file).Now;
        t.Check("kept: how many", $"{again.Keep}", "1000");
        t.Check("kept: passwords", $"{again.Passwords}", "Never");
        t.Check("kept: a new rule", $"{again.RuleFor("chrome")}", "Markdown");
        t.Check("kept: a removed rule", $"{again.RuleFor("notepad")}", "Original");
        t.Check("kept: one program's clean-ups", again.CleanupsFor("slack").Summary, "curly quotes");
        t.Check("kept: the usual clean-ups", again.CleanupsFor("winword").Summary, "links, invisible characters");
        t.Check("kept: ignored programs", string.Join(",", again.Ignored), "keepass");
        t.Yes("kept: a cleared shortcut", again.Cards == null);
        t.Check("kept: a new shortcut", again.Simple?.Label ?? "", "Ctrl+Alt+C");
        t.Check("history options follow", $"{again.History.Limit} {again.History.Passwords}", "1000 Never");

        store.Reset();
        var reset = new SettingsStore(file).Now;
        t.Check("reset: settings go back", $"{reset.Keep} {reset.Passwords} {reset.Cards?.Label}", "0 Once Ctrl+Shift+V");
        t.Check("reset: rules are kept", $"{reset.RuleFor("chrome")}", "Markdown");
        reset.ResetRules();
        t.Check("rules reset on their own", $"{reset.RuleFor("chrome")} {reset.RuleFor("notepad")} {reset.Own.Count}", "Original Plain 0");

        File.WriteAllText(file, "{ not json");
        var fresh = new SettingsStore(file);
        t.Check("a file that can't be read gives the usual settings", $"{fresh.Now.Display}", "10");
        t.Yes("and is kept beside the new one", File.Exists(file + ".unreadable"));
        File.WriteAllText(file, "{ \"Display\": 25 }");
        t.Check("a file with only some settings", $"{new SettingsStore(file).Now.Display} {new SettingsStore(file).Now.Simple?.Label}", "25 Ctrl+V");
        t.Check("no file at all", $"{new SettingsStore(null).Now.Display}", "10");
    });

    [Fact]
    public void ShortcutsDontShareKeys() => Checks.Run(t =>
    {
        var s = new Settings();
        s.SetShortcut(cards: true, Shortcut.Paste);
        t.Yes("taking the other's keys clears the other", s.Cards == Shortcut.Paste && s.Simple == null);
        t.Check("Ctrl+V for the cards means a quick press pastes", $"{s.EffectiveRelease}", "Always");
        s.SetShortcut(cards: true, Shortcut.Cards);
        t.Check("otherwise as chosen", $"{s.EffectiveRelease}", "Moved");
        t.Yes("a bare letter isn't a shortcut", new Shortcut(0x41, Modifiers.None, "A").Problem != null && new Shortcut(0x41, Modifiers.Shift, "A").Problem != null);
        t.Yes("Alt+Tab is Windows' own", new Shortcut(0x09, Modifiers.Alt, "Tab").Problem != null);
        t.Yes("Win+V is Windows' own", new Shortcut(Shortcut.V, Modifiers.Win, "V").Problem != null);
        t.Yes("Ctrl+Alt+V is fine", new Shortcut(Shortcut.V, Modifiers.Control | Modifiers.Alt, "V").Problem == null);
    });

    [Fact]
    public void HeldKeysMeanTheRightThings() => Checks.Run(t =>
    {
        const int control = 0x11, leftControl = 0xA2, shift = 0x10, v = Shortcut.V, f = 0x46, escape = 0x1B, down = 0x28, a = 0x41, enter = 0x0D;
        const Modifiers ctrl = Modifiers.Control;
        var keys = new HeldKeys(Shortcut.Paste, wholeList: true);
        string Key(HeldKeys k, int vk, bool isDown, Modifiers held) { var (m, s) = k.Key(vk, isDown, held); return $"{m}{(s ? " kept" : "")}"; }
        t.Check("the key still down from the first press", Key(keys, v, true, ctrl), "Nothing kept");
        t.Check("let go", Key(keys, v, false, ctrl), "Nothing kept");
        t.Check("pressed again", Key(keys, v, true, ctrl), "Next kept");
        t.Check("held, repeating", Key(keys, v, true, ctrl), "Nothing kept");
        t.Check("let go again", Key(keys, v, false, ctrl), "Nothing kept");
        t.Check("Shift goes down", Key(keys, shift, true, ctrl | Modifiers.Shift), "Nothing");
        t.Check("with Shift, back", Key(keys, v, true, ctrl | Modifiers.Shift), "Previous kept");
        t.Check("Shift comes up, Ctrl still held", Key(keys, shift, false, ctrl), "Nothing");
        t.Check("F searches", Key(keys, f, true, ctrl), "Search kept");
        t.Check("its release is kept too", Key(keys, f, false, ctrl), "Nothing kept");
        t.Check("down arrow", Key(keys, down, true, ctrl), "Down kept");
        t.Check("Return chooses", Key(keys, enter, true, ctrl), "Choose kept");
        t.Check("any other key passes", Key(keys, a, true, ctrl), "Nothing");
        t.Check("Esc cancels", Key(keys, escape, true, ctrl), "Escape kept");
        t.Check("one Ctrl up while the other is down", Key(keys, leftControl, false, ctrl), "Nothing");
        t.Check("Ctrl up", Key(keys, control, false, Modifiers.None), "Released");

        var typing = new HeldKeys(Shortcut.Paste, wholeList: true) { Typing = true };
        t.Check("while typing a search, F is a letter", Key(typing, f, true, ctrl), "Nothing");
        t.Check("and V with Ctrl pastes into the search", Key(typing, v, true, ctrl), "Nothing");
        t.Check("Esc still cancels", Key(typing, escape, true, ctrl), "Escape kept");
        t.Check("letting go is still heard", Key(typing, control, false, Modifiers.None), "Released");

        var cards = new HeldKeys(Shortcut.Cards, wholeList: false);
        t.Check("for the cards, only the shortcut's key", Key(cards, v, false, ctrl | Modifiers.Shift) + "; " + Key(cards, v, true, ctrl | Modifiers.Shift), "Nothing kept; Next kept");
        t.Check("other keys go to the cards' own window", Key(cards, f, true, ctrl | Modifiers.Shift), "Nothing");
        t.Check("Shift up doesn't end it", Key(cards, shift, false, ctrl), "Nothing");
        t.Check("Ctrl up does", Key(cards, control, false, Modifiers.None), "Released");
    });

    [Fact]
    public void ListsFollowTheHistory() => Checks.Run(t =>
    {
        using var h = new History(null, new HistoryOptions());
        foreach (var text in new[] { "one", "two", "three", "four" }) h.Add(new Clip(text));
        var ids = h.Recent(4).ToDictionary(c => c.Text, c => c.Id);
        h.Pin(ids["one"], true);

        var bar = new ListModel(h);
        int told = 0;
        bar.Changed += () => told++;
        bar.Open();
        string Shown(ListModel m) => string.Join(",", m.Clips.Select(c => c.Text));
        t.Check("pinned first, then newest", Shown(bar), "one,four,three,two");
        t.Check("starts at the newest copy", bar.Clip?.Text ?? "", "four");
        t.Yes("and says it changed", told > 0);
        bar.Move(1); t.Check("next", bar.Clip?.Text ?? "", "three");
        bar.Move(10); t.Check("stops at the end", bar.Clip?.Text ?? "", "two");
        bar.Move(1); t.Check("doesn't wrap unless asked", bar.Clip?.Text ?? "", "two");
        h.Options = h.Options with { Wraps = true };
        bar.Move(1); t.Check("wraps when asked", bar.Clip?.Text ?? "", "one");
        bar.Move(-1); t.Check("both ways", bar.Clip?.Text ?? "", "two");

        bar.Query = "t"; t.Check("search", Shown(bar), "three,two");
        t.Check("search starts at the top", $"{bar.Selected}", "0");
        bar.Query = ""; bar.Select(2);
        h.Add(new Clip("five")); bar.Arrived();
        t.Check("a new copy arrives", Shown(bar), "one,five,four,three,two");
        t.Check("and the same card stays selected", bar.Clip?.Text ?? "", "three");

        t.Yes("text can be picked", bar.Mark(bar.Clips[1]) && bar.Mark(bar.Clips[3]));
        t.Check("in the order picked", string.Join(",", bar.Marked.Select(id => h.ClipWithId(id)?.Text)), "five,three");
        t.Yes("picking again unpicks", bar.Mark(bar.Clips[1]) && bar.Marked.Count == 1);
        t.Yes("a picture can't be picked", !bar.Mark(new Clip("Picture 1 × 1") { Kind = ClipKind.Image, Id = 99 }));
        t.Yes("nor a password", !bar.Mark(new Clip("") { Secret = true, Id = 98 }));
        bar.Delete(ids["three"]);
        t.Check("deleting unpicks and keeps the place", $"{bar.Marked.Count} {bar.Clip?.Text}", "0 two");
        bar.Pin(bar.Clips[1]);
        t.Check("pinning moves the card and follows it", $"{Shown(bar)} {bar.Clip?.Text}", "one,five,four,two five");

        var list = new ListModel(h, pinsFirst: false);
        list.OpenAt(ids["two"]);
        t.Check("the simple list is by time alone", Shown(list), "five,four,two,one");
        t.Check("and starts where asked", list.Clip?.Text ?? "", "two");
        list.OpenAt(null, [ids["two"], ids["four"]]);
        t.Check("only the copies waiting, in their order", Shown(list), "two,four");
        list.OpenAt(12345); t.Check("an item that isn't there starts at the top", $"{list.Selected}", "0");

        h.Options = h.Options with { NewestFirst = false };
        h.GoToId(ids["four"]); bar.Open();
        t.Check("or starts at the item used last", bar.Clip?.Text ?? "", "four");
    });

    [Fact]
    public void CopiesAreDescribed() => Checks.Run(t =>
    {
        var now = new DateTime(2026, 12, 29, 12, 0, 0, DateTimeKind.Utc);
        string Ago(TimeSpan passed) => (new Clip("x") { Date = now - passed }).Ago(now);
        t.Check("seconds", Ago(TimeSpan.FromSeconds(20)), "Just now");
        t.Check("a minute", Ago(TimeSpan.FromSeconds(90)), "1 minute ago");
        t.Check("minutes", Ago(TimeSpan.FromMinutes(12)), "12 minutes ago");
        t.Check("hours", Ago(TimeSpan.FromHours(5)), "5 hours ago");
        t.Check("yesterday", Ago(TimeSpan.FromHours(30)), "Yesterday");
        t.Check("days", Ago(TimeSpan.FromDays(3)), "3 days ago");
        t.Check("weeks", Ago(TimeSpan.FromDays(16)), "2 weeks ago");
        t.Check("months", Ago(TimeSpan.FromDays(100)), "3 months ago");
        t.Check("no date", new Clip("x").Ago(now), "");

        t.Check("text", new Clip("hello") { Id = 1 }.KindName() + ": " + new Clip("hello").Detail(), "Text: 5 characters");
        t.Check("one character", new Clip("a").Detail(), "1 character");
        t.Check("a link", new Clip("https://example.com/a").KindName() + new Clip("https://example.com/a").Detail(), "Link");
        t.Check("a color", new Clip("#1A2B3C").KindName(), "Color");
        t.Check("a picture", Clip.FromImage(TestPng.Make(30, 20, 128))!.KindName() + ": " + Clip.FromImage(TestPng.Make(30, 20, 128))!.Detail(), "Picture: 30 × 20");
        var file = Clip.FromFiles([@"C:\Users\me\Documents\Plan.docx"]);
        t.Check("a file", file.KindName() + " in " + file.Detail(), "File in Documents");
        t.Check("a folder", Clip.FromFiles([@"C:\Users\me\Documents\"]).KindName(), "Folder");
        t.Check("several files", Clip.FromFiles([@"C:\a\b.txt", @"C:\a\c.txt"]).KindName(), "2 files");
        t.Check("a password", new Clip("") { Secret = true }.KindName() + new Clip("") { Secret = true }.Detail(), "Password");
        t.Yes("text in the history can be edited", new Clip("x") { Id = 1 }.Editable() && !new Clip("x").Editable() && !new Clip("") { Id = 2, Secret = true }.Editable());
        t.Yes("a picture with words", (Clip.FromImage(TestPng.Make(30, 20, 128))! with { Words = "hi" }).HasWords() && !Clip.FromImage(TestPng.Make(30, 20, 128))!.HasWords());
    });
}
