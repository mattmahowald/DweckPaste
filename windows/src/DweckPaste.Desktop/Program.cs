using System.Windows;
using DweckPaste.Platform;

namespace DweckPaste.Desktop;

/// Where this person's settings and history are kept.
internal static class Places
{
    public const string Name = "DweckPaste";
    private static string In(Environment.SpecialFolder folder, string file) => Path.Combine(Environment.GetFolderPath(folder), Name, file);
    /// Settings follow the person to other PCs on a work network. The history stays on this one.
    public static string Settings => In(Environment.SpecialFolder.ApplicationData, "settings.json");
    public static string History => In(Environment.SpecialFolder.LocalApplicationData, "history.encrypted");
    public static string Key => In(Environment.SpecialFolder.LocalApplicationData, "history.key");
    public static StartAtSignIn StartAtSignIn => new(Name, Environment.ProcessPath ?? "");
}

internal static class Program
{
    private const string Running = @"Local\DweckPaste.Running", Show = @"Local\DweckPaste.ShowSettings";

    [STAThread]
    private static int Main(string[] args)
    {
        int at = Array.IndexOf(args, "--showcase");
        if (at >= 0) return Showcase.Run(at + 1 < args.Length ? args[at + 1] : "showcase");

        // Opening the app a second time shows the first one's settings, as there is no other window to bring forward.
        using var only = new Mutex(true, Running, out bool first);
        using var show = new EventWaitHandle(false, EventResetMode.AutoReset, Show);
        if (!first) { show.Set(); return 0; }

        // The notification area menu and the few standard dialogs come from Windows Forms, which draws them the modern way only when asked.
        System.Windows.Forms.Application.EnableVisualStyles();
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        Ui.UseTheme(Ui.WindowsIsDark());
        using var controller = new AppController(quiet: args.Contains(StartAtSignIn.Flag));
        var waiting = new Thread(() => { while (show.WaitOne()) app.Dispatcher.BeginInvoke(new Action(controller.OpenSettings)); }) { IsBackground = true };
        waiting.Start();
        return app.Run();
    }
}
