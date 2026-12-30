using Microsoft.Win32;

namespace DweckPaste.Platform;

/// Whether Windows starts the app when this person signs in. It is the per-user list, so it needs no administrator.
public sealed class StartAtSignIn(string name, string program)
{
    private const string Run = @"Software\Microsoft\Windows\CurrentVersion\Run";
    /// Started this way, the app goes straight to the notification area without a welcome.
    public const string Flag = "--signed-in";
    private string Command => $"\"{program}\" {Flag}";

    public bool Enabled
    {
        get
        {
            using var key = Registry.CurrentUser.OpenSubKey(Run);
            // An entry for a copy of the app somewhere else doesn't count: it would start that one.
            return key?.GetValue(name) is string command && command.Equals(Command, StringComparison.OrdinalIgnoreCase);
        }
        set
        {
            using var key = Registry.CurrentUser.CreateSubKey(Run);
            if (value) key.SetValue(name, Command);
            else key.DeleteValue(name, throwOnMissingValue: false);
        }
    }
}
