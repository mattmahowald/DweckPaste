using System.Text.Json.Serialization;

namespace DweckPaste.Core;

[Flags]
public enum Modifiers { None = 0, Alt = 1, Control = 2, Shift = 4, Win = 8 }

/// A set of keys pressed together. `Key` is a Windows virtual-key code and `Name` is what the key is called.
public sealed record Shortcut(int Key, Modifiers Modifiers, string Name)
{
    public const int V = 0x56;
    /// The card bar. Windows keeps Win+V for its own clipboard history, so that is never offered.
    public static readonly Shortcut Cards = new(V, Modifiers.Control | Modifiers.Shift, "V");
    public static readonly Shortcut Paste = new(V, Modifiers.Control, "V");
    [JsonIgnore] public bool IsPlainPaste => Key == V && Modifiers == Modifiers.Control;

    [JsonIgnore] public string Label => string.Join("+", Words.Append(Name));
    private IEnumerable<string> Words
    {
        get
        {
            if (Modifiers.HasFlag(Modifiers.Control)) yield return "Ctrl";
            if (Modifiers.HasFlag(Modifiers.Alt)) yield return "Alt";
            if (Modifiers.HasFlag(Modifiers.Shift)) yield return "Shift";
            if (Modifiers.HasFlag(Modifiers.Win)) yield return "Win";
        }
    }

    /// Why Windows wouldn't let these keys be a shortcut here, or null when they are fine.
    [JsonIgnore]
    public string? Problem
    {
        get
        {
            if ((Modifiers & (Modifiers.Control | Modifiers.Alt | Modifiers.Win)) == 0) return "Add Ctrl, Alt or the Windows key.";
            if (Modifiers.HasFlag(Modifiers.Win)) return "Windows keeps shortcuts with the Windows key for itself.";
            if (Modifiers == (Modifiers.Control | Modifiers.Alt) && Key == 0x2E) return "Windows keeps Ctrl+Alt+Delete for itself.";
            if (Modifiers == Modifiers.Alt && Key is 0x09 or 0x73 or 0x1B) return "Windows keeps that one for itself.";
            if (Modifiers == Modifiers.Control && Key == 0x1B) return "Windows keeps Ctrl+Esc for itself.";
            return null;
        }
    }
}

/// What a key means while a shortcut's keys are still held down after it was pressed.
public enum Held { Nothing, Released, Escape, Next, Previous, Search, Up, Down, PageUp, PageDown, First, Last, Choose, Delete }

/// Follows the keyboard from the moment a shortcut is pressed until its keys are let go.
/// It is told about every key and answers what the key means and whether the app in front should still get it.
public sealed class HeldKeys(Shortcut shortcut, bool wholeList)
{
    private const int Shift = 0x10, Control = 0x11, Alt = 0x12, LeftWin = 0x5B, RightWin = 0x5C;
    private bool keyDown = true;        // the press that started this is still down
    /// The search field has the keyboard now, so keys are typing, and only letting go matters.
    public bool Typing { get; set; }

    private static Modifiers ModifierOf(int vk) => vk switch
    {
        Shift or 0xA0 or 0xA1 => Modifiers.Shift,
        Control or 0xA2 or 0xA3 => Modifiers.Control,
        Alt or 0xA4 or 0xA5 => Modifiers.Alt,
        LeftWin or RightWin => Modifiers.Win,
        _ => Modifiers.None,
    };

    /// `stillDown` says which modifiers are down once this key is counted. Keys this app pressed itself are never passed in.
    public (Held Meaning, bool Swallow) Key(int vk, bool down, Modifiers stillDown)
    {
        var needed = shortcut.Modifiers & ~Modifiers.Shift;
        if (ModifierOf(vk) != Modifiers.None)
            return (!down && (stillDown & needed) == 0 ? Held.Released : Held.Nothing, false);
        if (vk == shortcut.Key)
        {
            // Holding a key down repeats it, which mustn't run through the list.
            bool repeat = down && keyDown;
            keyDown = down;
            if (Typing) return (Held.Nothing, false);
            bool back = stillDown.HasFlag(Modifiers.Shift) && !shortcut.Modifiers.HasFlag(Modifiers.Shift);
            return (down && !repeat ? back ? Held.Previous : Held.Next : Held.Nothing, true);
        }
        // Esc is taken even while typing: with Ctrl held it would open the Start menu, with Ctrl+Shift the Task Manager.
        if (vk == 0x1B) return (down ? Held.Escape : Held.Nothing, true);
        if (Typing || !wholeList) return (Held.Nothing, false);
        var meaning = vk switch
        {
            0x46 => Held.Search,
            0x26 or 0x25 => Held.Up,
            0x28 or 0x27 => Held.Down,
            0x21 => Held.PageUp,
            0x22 => Held.PageDown,
            0x24 => Held.First,
            0x23 => Held.Last,
            0x0D => Held.Choose,
            0x2E or 0x08 => Held.Delete,
            _ => Held.Nothing,
        };
        return meaning == Held.Nothing ? (Held.Nothing, false) : (down ? meaning : Held.Nothing, true);
    }
}
