using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using DweckPaste.Core;
using DweckPaste.Platform;

namespace DweckPaste.Desktop;

/// `DweckPaste.exe --showcase <folder>` draws every window with a made-up history and saves each as a picture.
/// It is how the app's look is checked on a build machine, where nobody is watching. It reads and changes nothing of the person's own.
internal static class Showcase
{
    public static int Run(string folder)
    {
        Directory.CreateDirectory(folder);
        var report = new List<string>();
        int result = 0;
        try
        {
            _ = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
            Source.PathOf = id => Programs.GetValueOrDefault(id);
            report.Add($"Windows: {Environment.OSVersion.Version}");
            report.Add($"Windows' icon font installed: {Fonts.SystemFontFamilies.Any(f => f.Source.Contains("Segoe Fluent Icons"))}");
            report.Add($"Languages Windows can read in pictures: {string.Join(", ", WindowsOcr.Languages.DefaultIfEmpty("none"))}");
            foreach (bool dark in new[] { false, true })
            {
                Ui.UseTheme(dark);
                Source.Forget();
                Draw(folder, dark ? "dark" : "light", report);
            }
        }
        catch (Exception e)
        {
            report.Add($"FAILED: {e}");
            result = 1;
        }
        File.WriteAllLines(Path.Combine(folder, "report.txt"), report);
        return result;
    }

    private static readonly string System32 = Environment.GetFolderPath(Environment.SpecialFolder.System);
    /// Programs a build machine has, so some cards carry a real icon and its color.
    private static readonly Dictionary<string, string> Programs = new()
    {
        ["notepad"] = Path.Combine(System32, "notepad.exe"),
        ["explorer"] = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe"),
        ["powershell"] = Path.Combine(System32, @"WindowsPowerShell\v1.0\powershell.exe"),
        ["msedge"] = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), @"Microsoft\Edge\Application\msedge.exe"),
        ["chrome"] = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), @"Google\Chrome\Application\chrome.exe"),
    };

    private static void Draw(string folder, string theme, List<string> report)
    {
        using var history = Seeded();
        var store = new SettingsStore(null);
        store.Change(s => { s.Ignored.Add("keepassxc"); s.Own["slack"] = s.Usual with { Quotes = Quotes.Straight }; });
        var context = new SettingsContext(store, history, _ => { }, () => [], () => { }, () => false, _ => { });
        void Save(string name, Window window, bool screen = false)
        {
            var file = Path.Combine(folder, $"{name}-{theme}.png");
            Shoot(window, file, screen ? Path.Combine(folder, $"{name}-{theme}-screen.png") : null, report);
            report.Add($"{Path.GetFileName(file)}: {new FileInfo(file).Length:N0} bytes");
        }

        // As wide as the bar would be on this machine's screen.
        double wide = Math.Min(1400, SystemParameters.WorkArea.Width - 72);
        var cards = new ListModel(history);
        cards.Open();
        var bar = new CardsFrame(CardsView.SearchBox(), () => { });
        bar.Show(cards, pastes: true, (_, _) => { });
        Save("cards", Desk(bar, wide, CardBar.BarHeight));

        cards.Move(2);
        cards.SetPreviewing(true);
        var chosen = history.ClipWithId(cards.Clip!.Id)!;
        var both = new DockPanel { LastChildFill = false };
        var preview = new Border { Child = CardsView.Preview(chosen, Ui.Picture(chosen.Image ?? history.Thumb(chosen.Id))), Width = Math.Min(680, wide - 40), Height = 300, Margin = new Thickness(0, 0, 0, 12) };
        var under = new CardsFrame(CardsView.SearchBox(), () => { }) { Height = CardBar.BarHeight };
        under.Show(cards, pastes: true, (_, _) => { });
        DockPanel.SetDock(under, Dock.Bottom); DockPanel.SetDock(preview, Dock.Bottom);
        both.Children.Add(under); both.Children.Add(preview);
        Save("cards-preview", Desk(both, wide, CardBar.BarHeight + 312));

        var searched = new ListModel(history);
        searched.Open();
        var box = CardsView.SearchBox();
        box.Text = "invoice";
        searched.Query = "invoice";
        var found = new CardsFrame(box, () => { });
        found.Show(searched, pastes: true, (_, _) => { });
        Save("cards-search", Desk(found, wide, CardBar.BarHeight));

        var several = new ListModel(history);
        several.Open();
        foreach (var c in several.Clips.Where(c => c.Kind == ClipKind.Text && !c.Pinned).Take(2).ToList()) several.Mark(c);
        var picking = new CardsFrame(CardsView.SearchBox(), () => { });
        picking.Show(several, pastes: true, (_, _) => { });
        Save("cards-several", Desk(picking, wide, CardBar.BarHeight));

        var list = new ListModel(history, pinsFirst: false);
        list.OpenAt(history.Current?.Id);
        list.Move(1);
        var simple = new ListFrame(new TextBox());
        simple.Show(list, _ => { });
        Save("list", Desk(simple, SimpleList.ListWidth, Math.Min(list.Clips.Count, 10) * SimpleList.RowHeight + 16));

        var looking = new ListModel(history, pinsFirst: false);
        looking.OpenAt(null);
        looking.SetSearching(true);
        var words = new TextBox { Text = "meeting", FontSize = 14, BorderThickness = new Thickness(0), Background = Brushes.Transparent, VerticalContentAlignment = VerticalAlignment.Center };
        looking.Query = "meeting";
        var finding = new ListFrame(words);
        finding.Show(looking, _ => { });
        Save("list-search", Desk(finding, SimpleList.ListWidth, Math.Max(looking.Clips.Count, 1) * SimpleList.RowHeight + 16 + SimpleList.FieldHeight));

        for (int pane = 0; pane < SettingsWindow.Panes.Length; pane++)
            Save($"settings-{pane + 1}-{SettingsWindow.Panes[pane].Name.ToLowerInvariant()}", new SettingsWindow(context, pane), screen: pane == 0);

        Save("welcome", new WelcomeWindow(Shortcut.Cards, () => false, _ => { }));
        var text = history.Search("", 50).First(c => c.Editable() && c.Name == null && c.App == "outlook");
        Save("editor", new Editor(history, pastes: true, text.Id, (_, _) => { }));
        Save("snippet", new SnippetWindow(history, history.Search("", 50).First(c => c.Name != null)));
        Save("tidy", new TidyWindow(context, "slack", "Slack"));
    }

    /// A stand-in for the desktop behind the bar and the list, which have no window frame of their own.
    private static Window Desk(FrameworkElement piece, double width, double height)
    {
        piece.Width = width; piece.Height = height;
        var desk = new SolidColorBrush(Ui.Dark ? Color.FromRgb(38, 50, 66) : Color.FromRgb(118, 148, 178));
        return new Window
        {
            Content = new Border { Background = desk, Padding = new Thickness(24), Child = piece },
            WindowStyle = WindowStyle.None, ResizeMode = ResizeMode.NoResize, SizeToContent = SizeToContent.WidthAndHeight, ShowInTaskbar = false,
        };
    }

    private static void Settle()
    {
        for (int i = 0; i < 3; i++) Dispatcher.CurrentDispatcher.Invoke(() => { }, DispatcherPriority.ApplicationIdle);
    }

    /// Shows the window for real, so everything is laid out and styled as it would be in use, then saves what it drew.
    private static void Shoot(Window window, string file, string? screenFile, List<string> report)
    {
        window.ShowActivated = screenFile != null; window.WindowStartupLocation = WindowStartupLocation.Manual; window.Left = 30; window.Top = 30;
        window.Show();
        Settle();
        var content = (FrameworkElement)window.Content;
        double width = content.ActualWidth, height = content.ActualHeight;
        var drawn = new DrawingVisual();
        using (var d = drawn.RenderOpen())
        {
            d.DrawRectangle(window.Background ?? Ui.P.Window, null, new Rect(0, 0, width, height));
            d.DrawRectangle(new VisualBrush(content) { Stretch = Stretch.None }, null, new Rect(0, 0, width, height));
        }
        // Twice the size, as on a sharp laptop screen.
        var picture = new RenderTargetBitmap((int)Math.Ceiling(width * 2), (int)Math.Ceiling(height * 2), 192, 192, PixelFormats.Pbgra32);
        picture.Render(drawn);
        File.WriteAllBytes(file, WpfPictures.Encode(picture));
        if (screenFile != null) report.Add($"{Path.GetFileName(screenFile)}: {Screen(screenFile)}");
        window.Close();
        Settle();
    }

    /// The screen itself, frame and all, when the machine has one to copy from.
    private static string Screen(string file)
    {
        try
        {
            Thread.Sleep(700);      // long enough for the window to have been put on the screen
            Settle();
            int width = (int)(SystemParameters.PrimaryScreenWidth * VisualScale), height = (int)(SystemParameters.PrimaryScreenHeight * VisualScale);
            using var picture = new System.Drawing.Bitmap(width, height);
            using (var g = System.Drawing.Graphics.FromImage(picture)) g.CopyFromScreen(0, 0, 0, 0, picture.Size);
            picture.Save(file, System.Drawing.Imaging.ImageFormat.Png);
            return $"{width} × {height}, {new FileInfo(file).Length:N0} bytes";
        }
        catch (Exception e) when (e is System.ComponentModel.Win32Exception or System.Runtime.InteropServices.ExternalException or ArgumentException or InvalidOperationException)
        {
            return $"the screen couldn't be copied here ({e.Message})";
        }
    }

    private static double VisualScale
    {
        get
        {
            using var g = System.Drawing.Graphics.FromHwnd(IntPtr.Zero);
            return g.DpiX / 96.0;
        }
    }

    private static byte[] Chart()
    {
        var drawn = new DrawingVisual();
        using (var d = drawn.RenderOpen())
        {
            d.DrawRectangle(Brushes.White, null, new Rect(0, 0, 640, 360));
            var bars = new[] { 120.0, 180, 150, 240, 290 };
            for (int i = 0; i < bars.Length; i++) d.DrawRectangle(new SolidColorBrush(Color.FromRgb(0, 95, 184)), null, new Rect(70 + i * 105, 320 - bars[i], 70, bars[i]));
            var title = new FormattedText("Quarterly results", System.Globalization.CultureInfo.InvariantCulture, FlowDirection.LeftToRight, new Typeface("Segoe UI"), 30, Brushes.Black, 1);
            d.DrawText(title, new Point(70, 12));
        }
        var picture = new RenderTargetBitmap(640, 360, 96, 96, PixelFormats.Pbgra32);
        picture.Render(drawn);
        return WpfPictures.Encode(picture);
    }

    private static History Seeded()
    {
        var history = new History(null, new HistoryOptions(), null, new WpfPictures());
        void Add(Clip clip, string? page = null, string? words = null)
        {
            history.Add(clip);
            if (history.Latest is not long id) return;
            if (page != null) history.SetPage(id, page, null);
            if (words != null) history.SetWords(id, words);
        }
        Add(new Clip("Hi Sam,\r\n\r\nThanks for sending the invoice. Two things before I approve it:\r\n\r\n- the March hours look doubled\r\n- the PO number is missing") { App = "outlook" });
        Add(new Clip("#1E90FF") { App = "msedge" });
        Add(Clip.FromFiles([@"C:\Users\sam\Documents\Budget 2027.xlsx"]) with { App = "explorer" });
        Add(new Clip("https://learn.microsoft.com/windows/apps/design/") { App = "msedge" }, page: "Design and code Windows apps");
        Add(new Clip("Get-ChildItem -Recurse -Filter *.log | Remove-Item") { App = "powershell" });
        Add(Clip.FromImage(Chart())! with { App = "chrome" }, words: "Quarterly results");
        Add(new Clip("## Agenda for the team meeting\r\n\r\n1. Hiring update\r\n2. **Launch date**\r\n3. Questions") { App = "chrome" });
        Add(new Clip("Invoice 2041 is due on 14 January.") { App = "notepad" });
        Add(new Clip("The meeting moved to 3 pm on Thursday.") { App = "slack" });
        history.AddSnippet("Email signature", "Sam Rivera\r\nOperations\r\n555 0100");
        return history;
    }
}
