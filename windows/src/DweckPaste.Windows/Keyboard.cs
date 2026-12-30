using System.Runtime.InteropServices;
using DweckPaste.Core;

namespace DweckPaste.Platform;

/// Shortcuts that work from any program. Windows sends them to this object's hidden window. Make it on the main thread.
public sealed class HotKeys : IDisposable
{
    private readonly MessageWindow window;
    private readonly Dictionary<int, Action> actions = new();
    private int next = 1;

    public HotKeys() => window = new MessageWindow(m =>
    {
        if (m.Msg == Native.WM_HOTKEY && actions.TryGetValue((int)m.WParam, out var action)) action();
    });

    /// False when Windows or another program already has these keys.
    public bool Register(Shortcut s, Action action)
    {
        int id = next++;
        // The Modifiers values are the ones Windows uses. A held key must not press the shortcut over and over.
        if (!Native.RegisterHotKey(window.Handle, id, (uint)s.Modifiers | Native.MOD_NOREPEAT, (uint)s.Key)) return false;
        actions[id] = action;
        return true;
    }

    public void Clear()
    {
        foreach (var id in actions.Keys) Native.UnregisterHotKey(window.Handle, id);
        actions.Clear();
    }

    public void Dispose() { Clear(); window.Dispose(); }
}

public static class Keyboard
{
    private const int Shift = 0x10, Control = 0x11, Alt = 0x12, LeftWin = 0x5B, RightWin = 0x5C;

    public static bool IsDown(int key) => (Native.GetAsyncKeyState(key) & 0x8000) != 0;

    public static Modifiers Down =>
        (IsDown(Control) ? Modifiers.Control : 0) | (IsDown(Shift) ? Modifiers.Shift : 0) | (IsDown(Alt) ? Modifiers.Alt : 0) | (IsDown(LeftWin) || IsDown(RightWin) ? Modifiers.Win : 0);

    /// Presses or lets go of keys, as if at the keyboard. False when Windows didn't take them all.
    internal static bool Send(params (int Key, bool Down)[] keys)
    {
        var inputs = keys.Select(k => new Native.INPUT
        {
            type = Native.INPUT_KEYBOARD,
            ki = new Native.KEYBDINPUT { wVk = (ushort)k.Key, dwFlags = k.Down ? 0 : Native.KEYEVENTF_KEYUP },
        }).ToArray();
        return Native.SendInput((uint)inputs.Length, inputs, Marshal.SizeOf<Native.INPUT>()) == inputs.Length;
    }

    /// Presses Ctrl+V in the program in front. Other modifiers still held are let go first, or the program would see a different shortcut.
    /// Windows doesn't let this reach a program running as administrator unless this one is too. False when nothing was sent.
    public static bool Paste()
    {
        var keys = new List<(int, bool)>();
        foreach (var held in new[] { 0xA0, 0xA1, 0xA4, 0xA5, LeftWin, RightWin })
            if (IsDown(held)) keys.Add((held, false));
        bool control = IsDown(Control);
        if (!control) keys.Add((Control, true));
        keys.Add((Shortcut.V, true));
        keys.Add((Shortcut.V, false));
        if (!control) keys.Add((Control, false));
        return Send(keys.ToArray());
    }
}

/// Watches every key while a shortcut is held, so the list can be worked without taking the keyboard from the program in front.
/// It is installed only for those moments: nothing here sees ordinary typing. Make and dispose it on the main thread.
public sealed class HeldKeysHook : IDisposable
{
    private readonly Native.HookProc callback;      // kept, so it isn't collected while Windows still calls it
    private readonly IntPtr hook;
    private readonly HeldKeys keys;
    private readonly Action<Held> heard;

    public bool Installed => hook != IntPtr.Zero;
    public bool Typing { set => keys.Typing = value; }

    private readonly System.Windows.Threading.Dispatcher dispatcher = System.Windows.Threading.Dispatcher.CurrentDispatcher;
    /// Only the tests set this: on a build machine there is nobody to press real keys.
    internal bool CountInjected { get; set; }

    public HeldKeysHook(Shortcut shortcut, bool wholeList, Action<Held> heard)
    {
        keys = new HeldKeys(shortcut, wholeList);
        this.heard = heard;
        callback = Heard;
        hook = Native.SetWindowsHookExW(Native.WH_KEYBOARD_LL, callback, Native.GetModuleHandleW(null), 0);
    }

    private IntPtr Heard(int code, IntPtr wParam, IntPtr lParam)
    {
        if (code < 0) return Native.CallNextHookEx(hook, code, wParam, lParam);
        var k = Marshal.PtrToStructure<Native.KBDLLHOOKSTRUCT>(lParam);
        // Keys this app presses itself (the paste) are not the person's.
        if ((k.flags & Native.LLKHF_INJECTED) != 0 && !CountInjected) return Native.CallNextHookEx(hook, code, wParam, lParam);
        bool down = wParam == Native.WM_KEYDOWN || wParam == Native.WM_SYSKEYDOWN;
        var (meaning, swallow) = keys.Key((int)k.vkCode, down, After((int)k.vkCode, down));
        // Windows drops a hook that is slow to answer, so the work happens after this returns.
        if (meaning != Held.Nothing) dispatcher.BeginInvoke(new Action(() => heard(meaning)));
        return swallow ? 1 : Native.CallNextHookEx(hook, code, wParam, lParam);
    }

    /// Windows hasn't counted this key yet when it asks, so it is counted here.
    private static Modifiers After(int key, bool down)
    {
        var now = Keyboard.Down;
        Modifiers one = key switch { 0x10 or 0xA0 or 0xA1 => Modifiers.Shift, 0x11 or 0xA2 or 0xA3 => Modifiers.Control, 0x12 or 0xA4 or 0xA5 => Modifiers.Alt, 0x5B or 0x5C => Modifiers.Win, _ => Modifiers.None };
        if (one == Modifiers.None) return now;
        if (down) return now | one;
        // The key on the other side of the keyboard may still be down.
        int other = key switch { 0xA0 => 0xA1, 0xA1 => 0xA0, 0xA2 => 0xA3, 0xA3 => 0xA2, 0xA4 => 0xA5, 0xA5 => 0xA4, 0x5B => 0x5C, 0x5C => 0x5B, _ => 0 };
        return other != 0 && Keyboard.IsDown(other) ? now | one : now & ~one;
    }

    public void Dispose() { if (hook != IntPtr.Zero) Native.UnhookWindowsHookEx(hook); }
}
