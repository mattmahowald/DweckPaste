using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using Microsoft.Win32;

namespace DweckPaste.Desktop;

/// The colors this app's own surfaces use. Buttons, boxes and menus take theirs from Windows.
internal sealed record Palette(Brush Window, Brush Pane, Brush Card, Brush Stroke, Brush Text, Brush Secondary, Brush Faint, Brush Accent, Brush OnAccent, Brush Hover)
{
    private static Brush B(uint argb)
    {
        var b = new SolidColorBrush(Color.FromArgb((byte)(argb >> 24), (byte)(argb >> 16), (byte)(argb >> 8), (byte)argb));
        b.Freeze();
        return b;
    }
    // The values Windows 11's own Settings uses.
    public static readonly Palette Light = new(B(0xFFF3F3F3), B(0xFFF9F9F9), B(0xFFFFFFFF), B(0x1A000000), B(0xE4000000), B(0x9E000000), B(0x0F000000), B(0xFF005FB8), B(0xFFFFFFFF), B(0x0A000000));
    public static readonly Palette Dark = new(B(0xFF202020), B(0xFF282828), B(0xFF2D2D2D), B(0x33000000), B(0xFFFFFFFF), B(0xC8FFFFFF), B(0x14FFFFFF), B(0xFF60CDFF), B(0xFF000000), B(0x0FFFFFFF));
}

/// Small pieces every window here is built from, so they all look alike.
internal static class Ui
{
    public static Palette P { get; private set; } = Palette.Light;
    public static bool Dark { get; private set; }
    public static readonly FontFamily Icons = new("Segoe Fluent Icons, Segoe MDL2 Assets");
    public static readonly FontFamily Mono = new("Cascadia Mono, Consolas");

    public static bool WindowsIsDark()
    {
        using var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize");
        return key?.GetValue("AppsUseLightTheme") is int light && light == 0;
    }

    /// Follows Windows' choice of light or dark. Windows opened afterwards use it.
    public static void UseTheme(bool dark)
    {
        Dark = dark;
        P = dark ? Palette.Dark : Palette.Light;
        if (Application.Current is { } app) app.ThemeMode = dark ? ThemeMode.Dark : ThemeMode.Light;
    }

    public static TextBlock Text(string text, double size = 14, bool bold = false, Brush? color = null, bool wrap = true) => new()
    {
        Text = text, FontSize = size, FontWeight = bold ? FontWeights.SemiBold : FontWeights.Normal, Foreground = color ?? P.Text,
        TextWrapping = wrap ? TextWrapping.Wrap : TextWrapping.NoWrap, TextTrimming = wrap ? TextTrimming.None : TextTrimming.CharacterEllipsis,
    };

    /// One of Windows' own symbols. They say nothing to a screen reader, so whatever they sit in carries the name.
    public static TextBlock Glyph(string symbol, double size = 16, Brush? color = null)
    {
        // Its name is emptied so that the private-use character isn't read out.
        var t = new TextBlock { Text = symbol, FontFamily = Icons, FontSize = size, Foreground = color ?? P.Text, VerticalAlignment = VerticalAlignment.Center };
        AutomationProperties.SetName(t, " ");
        return t;
    }

    public static StackPanel Row(double gap, params UIElement[] children) => Stack(Orientation.Horizontal, gap, children);
    public static StackPanel Column(double gap, params UIElement[] children) => Stack(Orientation.Vertical, gap, children);
    private static StackPanel Stack(Orientation way, double gap, UIElement[] children)
    {
        var p = new StackPanel { Orientation = way };
        for (int i = 0; i < children.Length; i++)
        {
            // Added to any space the piece already asked for.
            if (i > 0 && children[i] is FrameworkElement f)
                f.Margin = way == Orientation.Horizontal ? new Thickness(f.Margin.Left + gap, f.Margin.Top, f.Margin.Right, f.Margin.Bottom) : new Thickness(f.Margin.Left, f.Margin.Top + gap, f.Margin.Right, f.Margin.Bottom);
            p.Children.Add(children[i]);
        }
        return p;
    }

    /// `left` takes the room that is over, `right` keeps its own size.
    public static Grid Split(UIElement left, UIElement right)
    {
        var g = new Grid();
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        Grid.SetColumn(right, 1);
        g.Children.Add(left); g.Children.Add(right);
        return g;
    }

    public static Button Button(string title, Action pressed, string? name = null, bool main = false)
    {
        var b = new Button { Content = title, MinWidth = 88, Padding = new Thickness(12, 5, 12, 6), IsDefault = main };
        if (name != null) AutomationProperties.SetName(b, name);
        b.Click += (_, _) => pressed();
        return b;
    }

    /// A button that is only a symbol, with its name for the tooltip and for screen readers.
    public static Button IconButton(string symbol, string name, Action pressed)
    {
        var b = new Button { Content = Glyph(symbol, 14), Width = 32, Height = 32, Padding = new Thickness(0), ToolTip = name, Background = Brushes.Transparent, BorderThickness = new Thickness(0) };
        AutomationProperties.SetName(b, name);
        b.Click += (_, _) => pressed();
        return b;
    }

    public static Border Rounded(UIElement child, Brush fill, double radius, Thickness padding = default) => new()
    {
        Child = child, Background = fill, CornerRadius = new CornerRadius(radius), Padding = padding,
    };

    /// A small key cap with what the key does, for the hints along the top of the cards.
    public static UIElement Hint(string key, string does) => Row(5,
        Rounded(Text(key, 11, color: P.Secondary, wrap: false), P.Faint, 4, new Thickness(5, 1, 5, 2)),
        Text(does, 12, color: P.Secondary, wrap: false));

    /// Has a screen reader say something that isn't where the keyboard is, such as which copy is now selected.
    public static void Announce(UIElement from, string words)
    {
        var peer = System.Windows.Automation.Peers.UIElementAutomationPeer.FromElement(from) ?? System.Windows.Automation.Peers.UIElementAutomationPeer.CreatePeerForElement(from);
        peer?.RaiseNotificationEvent(AutomationNotificationKind.Other, AutomationNotificationProcessing.MostRecent, words, "DweckPaste.Selected");
    }

    public static System.Windows.Media.Imaging.BitmapSource? Picture(byte[]? data) => data == null ? null : DweckPaste.Platform.WpfPictures.Decode(data);

    public static bool IsDown(ModifierKeys keys) => (Keyboard.Modifiers & keys) == keys;
}

/// A row that shows as many of its pieces as fit, the first ones first, against its right-hand edge.
internal sealed class FittingRow : Panel
{
    private const double Gap = 14;
    private int shown;
    private double used;

    protected override Size MeasureOverride(Size available)
    {
        double height = 0;
        shown = 0; used = 0;
        foreach (UIElement child in InternalChildren)
        {
            child.Measure(new Size(double.PositiveInfinity, available.Height));
            double next = used + (shown > 0 ? Gap : 0) + child.DesiredSize.Width;
            if (next > available.Width) break;
            used = next; shown++;
            height = Math.Max(height, child.DesiredSize.Height);
        }
        return new Size(used, height);
    }

    protected override Size ArrangeOverride(Size final)
    {
        double x = final.Width - used;
        for (int i = 0; i < InternalChildren.Count; i++)
        {
            var child = InternalChildren[i];
            if (i >= shown) { child.Arrange(new Rect(0, 0, 0, 0)); continue; }
            child.Arrange(new Rect(x, (final.Height - child.DesiredSize.Height) / 2, child.DesiredSize.Width, child.DesiredSize.Height));
            x += child.DesiredSize.Width + Gap;
        }
        return final;
    }
}

/// An on/off switch as Windows' own Settings draws it. To the keyboard and to screen readers it is a toggle button.
internal sealed class Switch : ToggleButton
{
    public Switch(string name, bool on, Action<bool> changed)
    {
        Width = 40; Height = 20; IsChecked = on; Cursor = Cursors.Hand; VerticalAlignment = VerticalAlignment.Center;
        AutomationProperties.SetName(this, name);
        Checked += (_, _) => { InvalidateVisual(); changed(true); };
        Unchecked += (_, _) => { InvalidateVisual(); changed(false); };
        IsEnabledChanged += (_, _) => InvalidateVisual();
    }

    // The look is drawn here, not taken from a template.
    protected override void OnInitialized(EventArgs e) { base.OnInitialized(e); Template = null; }

    protected override void OnRender(DrawingContext d)
    {
        bool on = IsChecked == true;
        var p = Ui.P;
        d.DrawRectangle(Brushes.Transparent, null, new Rect(0, 0, Width, Height));     // so the whole shape takes clicks
        d.PushOpacity(IsEnabled ? 1 : 0.4);
        d.DrawRoundedRectangle(on ? p.Accent : Brushes.Transparent, on ? null : new Pen(p.Secondary, 1), new Rect(0.5, 0.5, Width - 1, Height - 1), 10, 10);
        d.DrawEllipse(on ? p.OnAccent : p.Secondary, null, new Point(on ? Width - 10 : 10, 10), on ? 6 : 5, on ? 6 : 5);
        d.Pop();
    }
}
