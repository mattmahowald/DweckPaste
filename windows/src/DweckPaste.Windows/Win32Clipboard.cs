using System.Runtime.InteropServices;
using System.Text;
using DweckPaste.Core;

namespace DweckPaste.Platform;

/// A window nobody sees, which is how Windows sends an app its messages.
internal sealed class MessageWindow : System.Windows.Forms.NativeWindow, IDisposable
{
    private readonly Action<System.Windows.Forms.Message> received;
    public MessageWindow(Action<System.Windows.Forms.Message> received)
    {
        this.received = received;
        CreateHandle(new System.Windows.Forms.CreateParams { Parent = Native.HWND_MESSAGE });
    }
    protected override void WndProc(ref System.Windows.Forms.Message m) { received(m); base.WndProc(ref m); }
    public void Dispose() => DestroyHandle();
}

/// The real clipboard. Make and use it on one thread that handles window messages: the app's main thread.
public sealed class Win32Clipboard : IClipboard, IDisposable
{
    private static readonly Dictionary<uint, string> Standard = new()
    {
        [1] = "CF_TEXT", [2] = "CF_BITMAP", [3] = "CF_METAFILEPICT", [4] = "CF_SYLK", [5] = "CF_DIF", [6] = "CF_TIFF", [7] = "CF_OEMTEXT", [8] = "CF_DIB", [9] = "CF_PALETTE",
        [10] = "CF_PENDATA", [11] = "CF_RIFF", [12] = "CF_WAVE", [13] = "CF_UNICODETEXT", [14] = "CF_ENHMETAFILE", [15] = "CF_HDROP", [16] = "CF_LOCALE", [17] = "CF_DIBV5",
    };
    /// The standard formats that are plain memory. The others are handles to drawings, which can't be copied as bytes.
    private static readonly HashSet<uint> Memory = [1, 4, 5, 6, 7, 8, 10, 11, 12, 13, 15, 16, 17];

    private readonly MessageWindow window;
    private long rendered;      // how much of the sequence number is other apps handing over what they had promised
    /// Something on the clipboard changed. Raised on the thread that made this object.
    public event Action? Changed;

    public Win32Clipboard()
    {
        window = new MessageWindow(m => { if (m.Msg == Native.WM_CLIPBOARDUPDATE) Changed?.Invoke(); });
        Native.AddClipboardFormatListener(window.Handle);
    }

    public void Dispose()
    {
        Native.RemoveClipboardFormatListener(window.Handle);
        window.Dispose();
    }

    /// Windows counts a change when an app that copied with a promise finally hands the data over.
    /// That happens while this app is reading, and isn't a new copy, so it is taken off again.
    public long ChangeCount => Native.GetClipboardSequenceNumber() - rendered;

    private static string NameOf(uint id)
    {
        if (Standard.TryGetValue(id, out var known)) return known;
        var name = new StringBuilder(256);
        return Native.GetClipboardFormatNameW(id, name, name.Capacity) > 0 ? name.ToString() : $"#{id}";
    }

    private static uint IdOf(string name)
    {
        foreach (var (id, known) in Standard) if (known == name) return id;
        return name.StartsWith('#') ? 0 : Native.RegisterClipboardFormatW(name);
    }

    private static bool IsMemory(uint id) => Memory.Contains(id) || id >= 0xC000;

    /// Another app may have the clipboard open for a moment. Null when it stays that way.
    private T? Opened<T>(bool reading, Func<T> work)
    {
        for (int attempt = 0; attempt < 20; attempt++)
        {
            if (!Native.OpenClipboard(window.Handle)) { Thread.Sleep(10); continue; }
            uint before = Native.GetClipboardSequenceNumber();
            try { return work(); }
            finally
            {
                // While it is open here nobody else can change it, so any change during a read is a promise being kept.
                if (reading) rendered += Native.GetClipboardSequenceNumber() - before;
                Native.CloseClipboard();
            }
        }
        return default;
    }

    public IReadOnlyList<string> Formats => Opened(true, () =>
    {
        var names = new List<string>();
        for (uint f = Native.EnumClipboardFormats(0); f != 0; f = Native.EnumClipboardFormats(f)) names.Add(NameOf(f));
        return names;
    }) ?? [];

    public byte[]? Data(string format)
    {
        uint id = IdOf(format);
        if (id == 0 || !IsMemory(id)) return null;
        return Opened(true, () =>
        {
            if (!Native.IsClipboardFormatAvailable(id)) return null;
            var handle = Native.GetClipboardData(id);
            if (handle == IntPtr.Zero) return null;
            var at = Native.GlobalLock(handle);
            if (at == IntPtr.Zero) return null;
            try
            {
                var d = new byte[(int)Math.Min((ulong)Native.GlobalSize(handle), int.MaxValue / 2)];
                Marshal.Copy(at, d, 0, d.Length);
                return d;
            }
            finally { Native.GlobalUnlock(handle); }
        });
    }

    public void Write(IReadOnlyList<KeyValuePair<string, byte[]>> contents) => Opened(false, () =>
    {
        Native.EmptyClipboard();
        foreach (var (format, data) in contents)
        {
            uint id = IdOf(format);
            if (id == 0 || !IsMemory(id)) continue;
            // Windows refuses a block of no size, and a mark needs no contents.
            var handle = Native.GlobalAlloc(Native.GMEM_MOVEABLE, (UIntPtr)Math.Max(1, data.Length));
            if (handle == IntPtr.Zero) continue;
            var at = Native.GlobalLock(handle);
            Marshal.Copy(data, 0, at, data.Length);
            Native.GlobalUnlock(handle);
            // Once it is on the clipboard the memory is Windows'. Until then it is ours to free.
            if (Native.SetClipboardData(id, handle) == IntPtr.Zero) Native.GlobalFree(handle);
        }
        return true;
    });

    public void Clear() => Opened(false, () => Native.EmptyClipboard());
}
