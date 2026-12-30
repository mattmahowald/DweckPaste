using System.Diagnostics;
using System.Text;

namespace DweckPaste.Platform;

/// Which program a window belongs to. A program is known by its file name without ".exe", in lower case: "winword", "slack".
public static class Apps
{
    public static IntPtr ForegroundWindow => Native.GetForegroundWindow();

    public static string? IdOf(IntPtr window) => PathOf(window) is { } p ? IdOfPath(p) : null;
    public static string IdOfPath(string path) => Path.GetFileNameWithoutExtension(path).ToLowerInvariant();

    /// The program's file. Null for windows of programs this one isn't allowed to ask about.
    public static string? PathOf(IntPtr window)
    {
        if (window == IntPtr.Zero) return null;
        Native.GetWindowThreadProcessId(window, out uint process);
        var path = PathOfProcess(process);
        // Apps from the Store live inside a frame that belongs to Windows. The app itself owns a window within it.
        if (path == null || !IdOfPath(path).Equals("applicationframehost", StringComparison.Ordinal)) return path;
        string? inner = null;
        Native.EnumChildWindows(window, (child, _) =>
        {
            Native.GetWindowThreadProcessId(child, out uint owner);
            if (owner == process) return true;
            inner = PathOfProcess(owner);
            return inner == null;
        }, IntPtr.Zero);
        return inner ?? path;
    }

    private static string? PathOfProcess(uint process)
    {
        var handle = Native.OpenProcess(Native.PROCESS_QUERY_LIMITED_INFORMATION, false, process);
        if (handle == IntPtr.Zero) return null;
        try
        {
            var name = new StringBuilder(1024);
            uint size = (uint)name.Capacity;
            return Native.QueryFullProcessImageNameW(handle, 0, name, ref size) ? name.ToString(0, (int)size) : null;
        }
        finally { Native.CloseHandle(handle); }
    }

    /// Windows doesn't pass key presses from an ordinary program to one running as administrator.
    /// True when this window is one that pasting can't reach, as far as can be told.
    public static bool IsOutOfReach(IntPtr window)
    {
        if (window == IntPtr.Zero || Environment.IsPrivilegedProcess) return false;
        Native.GetWindowThreadProcessId(window, out uint process);
        var handle = Native.OpenProcess(Native.PROCESS_QUERY_LIMITED_INFORMATION, false, process);
        if (handle == IntPtr.Zero) return true;
        try
        {
            if (!Native.OpenProcessToken(handle, Native.TOKEN_QUERY, out var token)) return true;
            try { return Native.GetTokenInformation(token, Native.TokenElevation, out uint elevated, sizeof(uint), out _) && elevated != 0; }
            finally { Native.CloseHandle(token); }
        }
        finally { Native.CloseHandle(handle); }
    }

    /// Puts another program's window back in front, as it was before one of this app's windows took the keyboard.
    public static bool BringToFront(IntPtr window) => window != IntPtr.Zero && Native.IsWindow(window) && Native.SetForegroundWindow(window);

    /// Keeps one of this app's windows off the taskbar and out of Alt+Tab, and says whether showing or clicking it takes the keyboard.
    public static void MakePanel(IntPtr window, bool takesKeyboard)
    {
        long style = Native.GetWindowLongPtr(window, Native.GWL_EXSTYLE).ToInt64() | Native.WS_EX_TOOLWINDOW;
        style = takesKeyboard ? style & ~Native.WS_EX_NOACTIVATE : style | Native.WS_EX_NOACTIVATE;
        Native.SetWindowLongPtr(window, Native.GWL_EXSTYLE, new IntPtr(style));
    }

    /// What the program calls itself, for showing to people: "Microsoft Word" for winword.exe.
    public static string NameOfPath(string path)
    {
        try
        {
            var described = FileVersionInfo.GetVersionInfo(path).FileDescription;
            if (!string.IsNullOrWhiteSpace(described)) return described.Trim();
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or ArgumentException) { }
        return Path.GetFileNameWithoutExtension(path);
    }

    /// Every program with a window open, by id, with its file. For choosing an app in Settings.
    public static Dictionary<string, string> Running()
    {
        var found = new Dictionary<string, string>();
        foreach (var p in Process.GetProcesses())
        {
            try
            {
                if (p.MainWindowHandle != IntPtr.Zero && PathOf(p.MainWindowHandle) is { } path) found.TryAdd(IdOfPath(path), path);
            }
            catch (Exception e) when (e is InvalidOperationException or System.ComponentModel.Win32Exception) { }
            finally { p.Dispose(); }
        }
        return found;
    }
}

/// Tells when another program's window comes to the front. Make it on the main thread.
public sealed class ForegroundWatcher : IDisposable
{
    private readonly Native.WinEventProc callback;      // kept, so it isn't collected while Windows still calls it
    private readonly IntPtr hook;
    public event Action<IntPtr>? Changed;

    public ForegroundWatcher()
    {
        callback = (_, _, window, _, _, _, _) => Changed?.Invoke(window);
        hook = Native.SetWinEventHook(Native.EVENT_SYSTEM_FOREGROUND, Native.EVENT_SYSTEM_FOREGROUND, IntPtr.Zero, callback, 0, 0, Native.WINEVENT_OUTOFCONTEXT | Native.WINEVENT_SKIPOWNPROCESS);
    }

    public void Dispose() { if (hook != IntPtr.Zero) Native.UnhookWinEvent(hook); }
}
