using System.Reflection;
using DweckPaste.Core;
using Forms = System.Windows.Forms;

namespace DweckPaste.Desktop;

/// The icon in the notification area and its menu.
internal sealed class Tray : IDisposable
{
    private readonly AppController app;
    private readonly Forms.NotifyIcon icon;
    private Forms.ContextMenuStrip? open;
    private bool swapped;       // this menu was opened with the swap click

    public Tray(AppController app)
    {
        this.app = app;
        icon = new Forms.NotifyIcon { Icon = OwnIcon(), Text = "DweckPaste", Visible = true };
        icon.MouseUp += Clicked;
    }

    public void Dispose() { icon.Visible = false; icon.Dispose(); open?.Dispose(); }

    private static System.Drawing.Icon OwnIcon()
    {
        var path = Environment.ProcessPath;
        return path != null && System.Drawing.Icon.ExtractAssociatedIcon(path) is { } own ? own : System.Drawing.SystemIcons.Application;
    }

    /// What pointing at the icon says. Windows allows 127 characters.
    public void Show(string tip) => icon.Text = tip.Length > 127 ? tip[..127] : tip;

    public void Say(string title, string text) => icon.ShowBalloonTip(5000, title, text, Forms.ToolTipIcon.Info);

    private void Clicked(object? sender, Forms.MouseEventArgs e)
    {
        bool right = e.Button == Forms.MouseButtons.Right, shift = Forms.Control.ModifierKeys.HasFlag(Forms.Keys.Shift);
        if (e.Button is not (Forms.MouseButtons.Left or Forms.MouseButtons.Right)) return;
        bool options = false;
        swapped = false;
        switch (app.Store.Now.Clicks)
        {
            case TrayClicks.RightOptions: options = right; break;
            case TrayClicks.ShiftOptions: options = shift; break;
            case TrayClicks.RightOptionsShiftSwaps: options = right; swapped = shift && !right; break;
            case TrayClicks.ShiftOptionsRightSwaps: options = shift; swapped = right && !shift; break;
        }
        app.Watcher.NoticeCopy();
        open?.Dispose();
        open = Menu(options);
        icon.ContextMenuStrip = open;
        // Windows Forms opens the menu by itself only for a right-click. This is the same door, for either button:
        // it puts the menu by the icon and closes it when the person clicks away.
        var show = typeof(Forms.NotifyIcon).GetMethod("ShowContextMenu", BindingFlags.Instance | BindingFlags.NonPublic);
        if (show != null) show.Invoke(icon, null); else open.Show(Forms.Cursor.Position);
        icon.ContextMenuStrip = null;       // so the next click comes here again
    }

    private static Forms.ToolStripMenuItem Item(string title, Action? chosen = null, bool ticked = false)
    {
        // An ampersand would otherwise underline the next letter.
        var item = new Forms.ToolStripMenuItem(title.Replace("&", "&&")) { Checked = ticked, Enabled = chosen != null };
        if (chosen != null) item.Click += (_, _) => chosen();
        return item;
    }

    internal Forms.ContextMenuStrip Menu(bool options)
    {
        var now = app.Store.Now;
        var history = app.History;
        var menu = new Forms.ContextMenuStrip { ShowImageMargin = false, ShowCheckMargin = true };
        var items = menu.Items;
        foreach (var c in history.Search("", now.Display))
        {
            long id = c.Id;
            var mark = c.Pinned ? "📌 " : c.Secret ? "🔑 " : c.Kind == ClipKind.Image ? "🖼 " : c.Kind == ClipKind.Files ? "📄 " : "";
            var item = Item(mark + c.Title, () => app.Use(id, now.MenuPastes != swapped));
            item.ToolTipText = c.Text.Length > 500 ? c.Text[..500] : c.Text;
            if (options)
            {
                item.DropDownItems.Add(Item("Paste", () => app.Use(id, paste: true)));
                item.DropDownItems.Add(Item("Copy", () => app.Use(id, paste: false)));
                if (!c.Secret) item.DropDownItems.Add(Item(c.Pinned ? "Unpin" : "Pin", () => history.Pin(id, !c.Pinned)));
                item.DropDownItems.Add(Item("Delete", () => app.Delete(id)));
            }
            items.Add(item);
        }
        if (history.Count == 0) items.Add(Item("No copies yet"));
        items.Add(new Forms.ToolStripSeparator());
        if (history.Count > 0)
        {
            var all = Item("Show All…", app.OpenBar);
            all.ShortcutKeyDisplayString = now.Cards?.Label;
            items.Add(all);
            items.Add(Item("Clear History…", app.ClearHistory));
        }
        items.Add(Item("New Snippet…", () => app.OpenSnippet(null)));
        items.Add(Item("Pause History", app.PauseHistory, now.HistoryPaused));
        items.Add(Item("Skip the Next Copy", app.SkipOne, app.SkipNext));
        items.Add(Item("Paste Copies in Order" + (app.Stack.Active ? $" ({app.Stack.Ids.Count} waiting)" : ""), app.ToggleStack, app.Stack.Active));
        items.Add(new Forms.ToolStripSeparator());

        var watcher = app.Watcher;
        bool converted = watcher.Converted;
        items.Add(Item(watcher.Paused ? "Converting is paused" : !converted ? "Clipboard is unchanged"
            : watcher.Session.Current == Format.Original ? "Clipboard tidied for pasting" : $"Clipboard converted: {watcher.Session.Current.Title()}"));
        if (watcher.Front is { } front)
        {
            var rule = Item($"When Pasting into {Source.Of(front).Name}", () => { });
            foreach (var f in Formats.All) rule.DropDownItems.Add(Item(f.Title(), () => app.SetRule(front, f), now.RuleFor(front) == f));
            items.Add(rule);
        }
        var convert = Item("Convert Clipboard Now", () => { });
        foreach (var f in Formats.All.Where(f => f != Format.Original)) convert.DropDownItems.Add(Item(f.Title(), () => app.ConvertNow(f)));
        items.Add(convert);
        if (converted) items.Add(Item("Restore Original Copy", app.RestoreOriginal));
        items.Add(Item("Pause Converting", app.TogglePause, watcher.Paused));
        items.Add(new Forms.ToolStripSeparator());

        foreach (var keys in app.Refused) items.Add(Item($"{keys.Label} is in use by Windows or another app"));
        if (app.OutOfReach) items.Add(Item("Can't paste into the app in front: it runs as administrator"));
        var settings = Item("Settings…", app.OpenSettings);
        items.Add(settings);
        items.Add(Item("About DweckPaste", app.About));
        items.Add(Item("Quit DweckPaste", app.Quit));
        return menu;
    }
}
