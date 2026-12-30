using System.Diagnostics;
using System.IO;
using System.Text;
using DweckPaste.Core;
using DweckPaste.Core.Tests;
using Xunit;
using WpfClipboard = System.Windows.Clipboard;
using static DweckPaste.Platform.Tests.Desk;

namespace DweckPaste.Platform.Tests;

/// Real data on this machine's real clipboard, written and read through the clipboard layer,
/// and checked against other readers and writers that Windows ships: WPF, Windows Forms, the rich edit control and PowerShell.
[Collection(Desk.OneAtATime)]
public class ClipboardTests
{
    private const string Accented = "Zażółć gęślą jaźń 😀\r\nline two";

    [Fact]
    public void TextGoesThereAndBack() => Desk.Run(t =>
    {
        using var cb = new Win32Clipboard();
        long before = cb.ChangeCount;
        cb.Write([Item(Flavors.Text, Flavors.EncodeText(Accented))]);
        t.Yes("writing counts as a change", cb.ChangeCount > before);
        t.Check("text comes back", cb.Text() ?? "(none)", Accented);
        t.Yes("Windows offers the older text forms beside it", cb.Formats.Contains(Flavors.AnsiText));
        t.Check("another reader sees the same text", WpfClipboard.GetText(), Accented);

        WpfClipboard.SetText("written by someone else");
        t.Check("text another program wrote", cb.Text() ?? "(none)", "written by someone else");

        long filled = cb.ChangeCount;
        cb.Clear();
        t.Yes("clearing counts as a change", cb.ChangeCount > filled);
        t.Check("nothing left", $"{cb.Formats.Count}", "0");
        t.Yes("no text left", cb.Text() == null);
        t.Yes("a format that isn't there", cb.Data("No Such Format") == null);
    });

    [Fact]
    public void ReadingIsNotAChange() => Desk.Run(t =>
    {
        using var cb = new Win32Clipboard();
        cb.Write([Item(Flavors.Text, Flavors.EncodeText("stays put")), Item(Flavors.Html, CfHtml.Wrap("<p>stays put</p>"))]);
        long before = cb.ChangeCount;
        _ = cb.Formats; _ = cb.Text(); _ = cb.Html(); _ = cb.Data(Flavors.AnsiText); _ = cb.IsSensitive();
        t.Check("reading every format", $"{cb.ChangeCount - before}", "0");

        // A program can promise its data and hand it over only when someone asks. Asking mustn't look like a new copy.
        WpfClipboard.SetDataObject(new System.Windows.DataObject(System.Windows.DataFormats.UnicodeText, "promised"), copy: false);
        Pump();
        before = cb.ChangeCount;
        t.Check("promised text arrives", cb.Text() ?? "(none)", "promised");
        _ = cb.Data(Flavors.AnsiText);
        t.Check("reading what was promised", $"{cb.ChangeCount - before}", "0");
        cb.Clear();
    });

    [Fact]
    public void ACopyIsNoticed() => Desk.Run(t =>
    {
        using var cb = new Win32Clipboard();
        int heard = 0;
        cb.Changed += () => heard++;
        WpfClipboard.SetText("a copy made elsewhere");
        t.Yes("Windows says so", PumpUntil(() => heard > 0));
        t.Check("and it is there", cb.Text() ?? "(none)", "a copy made elsewhere");
    });

    [Fact]
    public void HtmlGoesThereAndBack() => Desk.Run(t =>
    {
        using var cb = new Win32Clipboard();
        const string html = "<p>Hello <b>bold</b> and <i>italic</i> – ünïcödé</p>";
        cb.Write([Item(Flavors.Html, CfHtml.Wrap(html)), Item(Flavors.Text, Flavors.EncodeText("Hello bold and italic – ünïcödé"))]);
        t.Yes("the page comes back with the copied part in it", (cb.Html() ?? "").Contains(html));

        // The offsets in the header have to point at exactly the copied part, in bytes, in what Windows really holds.
        var raw = cb.Data(Flavors.Html) ?? [];
        var header = Encoding.ASCII.GetString(raw, 0, Math.Min(raw.Length, 200));
        int Offset(string name) => int.Parse(header.Split(name + ":")[1][..10]);
        int from = Offset("StartFragment"), to = Offset("EndFragment");
        t.Check("the header points at the copied part", Encoding.UTF8.GetString(raw, from, to - from), html);
        t.Check("and at the whole page", Encoding.UTF8.GetString(raw, Offset("StartHTML"), 6), "<html>");

        var seen = WpfClipboard.GetData(System.Windows.DataFormats.Html) as string ?? "";
        t.Yes("another reader finds the same HTML", seen.Contains("<b>bold</b>") && seen.Contains("StartFragment"));
    });

    [Fact]
    public void HtmlFromAnotherProgramIsRead() => Desk.Run(t =>
    {
        // Windows PowerShell builds the format its own way, with its own header.
        using var shell = Process.Start(new ProcessStartInfo("powershell.exe", "-NoProfile -STA -Command \"Set-Clipboard -AsHtml -Value '<p>From <b>PowerShell</b> &amp; back</p>'\"") { UseShellExecute = false, CreateNoWindow = true });
        t.Yes("PowerShell ran", shell != null && shell.WaitForExit(60_000) && shell.ExitCode == 0);
        using var cb = new Win32Clipboard();
        var page = cb.Html() ?? "";
        t.Yes("its HTML is found", page.Contains("<p>From <b>PowerShell</b> &amp; back</p>"));
        t.Yes("without its header", !page.Contains("StartFragment:"));
        var blocks = Converter.Read(page, cb.Text());
        var runs = (blocks?.FirstOrDefault() as Paragraph)?.Runs ?? [];
        t.Check("and understood", string.Join("|", runs.Select(r => (r.Bold ? "B:" : "") + r.Text)), "From |B:PowerShell| & back");
    });

    private const string Page = "<h1>Title</h1><p>Some <b>bold</b> words</p><ul><li>one</li><li>two</li></ul>";

    [Fact]
    public void ConvertedCopyIsReadByRealRichText() => Desk.Run(t =>
    {
        using var cb = new Win32Clipboard();
        cb.Write([Item(Flavors.Html, CfHtml.Wrap(Page)), Item(Flavors.Text, Flavors.EncodeText("Title\r\nSome bold words\r\none\r\ntwo"))]);
        var session = new ClipSession(cb);
        t.Yes("converted for Word", session.Apply(Format.Word, Cleanups.Standard));
        t.Yes("still this app's own version", session.IsOurs);
        var formats = cb.Formats;
        foreach (var f in new[] { Flavors.Rtf, Flavors.Text, Flavors.Marker, Flavors.ExcludeFromMonitors, Flavors.CanIncludeInHistory, Flavors.CanUploadToCloud })
            t.Yes($"the converted copy carries {f}", formats.Contains(f));
        t.Yes("Word is given rich text only, so it can't choose the web page instead", !formats.Contains(Flavors.Html));
        t.Yes("which Windows' own history is told to leave alone", cb.Data(Flavors.CanIncludeInHistory) is { Length: >= 4 } d && BitConverter.ToUInt32(d) == 0);

        // The rich edit control is what WordPad was built on, and the nearest thing to Word on a machine without Office.
        using var box = new System.Windows.Forms.RichTextBox();
        box.CreateControl();
        var richText = System.Windows.Forms.DataFormats.GetFormat(System.Windows.Forms.DataFormats.Rtf);
        System.Drawing.Font? Font(string word) { box.Select(box.Text.IndexOf(word, StringComparison.Ordinal), word.Length); return box.SelectionFont; }
        box.Paste(richText);
        t.Yes("rich edit shows every part", new[] { "Title", "Some bold words", "one", "two" }.All(box.Text.Contains));
        t.Yes("with the bold word bold", Font("bold")?.Bold == true);
        t.Yes("and the words beside it not", Font("Some")?.Bold == false && Font("words")?.Bold == false);

        // Other apps don't have Word's heading styles, so for them a heading is written out as larger, bold text.
        t.Yes("converted for other apps", session.Apply(Format.Rich, Cleanups.Standard));
        t.Yes("which get the web page form as well", cb.Formats.Contains(Flavors.Html) && cb.Formats.Contains(Flavors.Rtf) && (cb.Html() ?? "").Contains("<h1>Title</h1>"));
        box.Clear();
        box.Paste(richText);
        t.Yes("rich edit shows every part again", new[] { "Title", "Some bold words", "one", "two" }.All(box.Text.Contains));
        t.Yes("the heading is larger than the text, and bold", Font("Title")?.Size > Font("Some")?.Size && Font("Title")?.Bold == true);

        // WPF reads rich text with a parser of its own.
        var document = new System.Windows.Documents.FlowDocument();
        var range = new System.Windows.Documents.TextRange(document.ContentStart, document.ContentEnd);
        using (var rtf = new MemoryStream(cb.Data(Flavors.Rtf) ?? [])) range.Load(rtf, System.Windows.DataFormats.Rtf);
        using var xaml = new MemoryStream();
        range.Save(xaml, System.Windows.DataFormats.Xaml);
        var markup = Encoding.UTF8.GetString(xaml.ToArray());
        t.Yes("WPF reads it too", range.Text.Contains("Some bold words") && range.Text.Contains("two"));
        t.Yes("and sees the bold", markup.Contains("FontWeight=\"Bold\""));

        session.Restore();
        t.Yes("the original copy comes back", (cb.Html() ?? "").Contains(Page) && !cb.Formats.Contains(Flavors.Marker) && !cb.Formats.Contains(Flavors.Rtf));
    });

    [Fact]
    public void TheAppInFrontDecidesTheFormat() => Desk.Run(t =>
    {
        using var cb = new Win32Clipboard();
        var watcher = new Watcher(cb, "chrome", id => id switch { "winword" => Format.Word, "slack" => Format.Rich, "notepad" => Format.Plain, _ => Format.Original });
        int copies = 0;
        watcher.OnCopy = () => copies++;
        cb.Write([Item(Flavors.Html, CfHtml.Wrap(Page)), Item(Flavors.Text, Flavors.EncodeText("Title\r\nSome bold words\r\none\r\ntwo"))]);
        watcher.NoticeCopy();
        t.Check("one copy", $"{copies}", "1");
        t.Yes("left alone where it was copied", !cb.Formats.Contains(Flavors.Marker));
        watcher.Activated("winword");
        t.Yes("rich text for Word", cb.Formats.Contains(Flavors.Rtf) && cb.Formats.Contains(Flavors.Marker));
        watcher.Activated("notepad");
        t.Yes("plain text for Notepad", !cb.Formats.Contains(Flavors.Rtf) && !cb.Formats.Contains(Flavors.Html) && (cb.Text() ?? "").Contains("Some bold words"));
        t.Yes("with line ends Notepad shows", (cb.Text() ?? "").Contains("\r\n") && !(cb.Text() ?? "").Replace("\r\n", "").Contains('\n'));
        watcher.Activated("explorer");
        t.Yes("the original for an app without a rule", (cb.Html() ?? "").Contains(Page) && !cb.Formats.Contains(Flavors.Marker));
        watcher.NoticeCopy();
        t.Check("and none of that was a new copy", $"{copies}", "1");
    });

    [Fact]
    public void PasswordsAreRecognised() => Desk.Run(t =>
    {
        using var cb = new Win32Clipboard();
        var text = Item(Flavors.Text, Flavors.EncodeText("hunter2"));
        byte[] no = [0, 0, 0, 0], yes = [1, 0, 0, 0];
        cb.Write([text]);
        t.Yes("an ordinary copy", !cb.IsSensitive());
        cb.Write([text, Item(Flavors.ExcludeFromMonitors, [])]);
        t.Yes("marked to keep out of clipboard apps", cb.IsSensitive());
        t.Yes("the mark has a name Windows knows", cb.Formats.Contains("ExcludeClipboardContentFromMonitorProcessing"));
        cb.Write([text, Item(Flavors.CanIncludeInHistory, no)]);
        t.Yes("marked to keep out of Windows' history", cb.IsSensitive());
        cb.Write([text, Item(Flavors.CanIncludeInHistory, yes)]);
        t.Yes("marked as fine for Windows' history", !cb.IsSensitive());
        cb.Write([text, Item(Flavors.CanUploadToCloud, no)]);
        t.Yes("kept off the cloud only", !cb.IsSensitive());
        cb.Write([text, Item(Flavors.ViewerIgnore, [])]);
        t.Yes("the older mark", cb.IsSensitive());

        using var history = new History(null, new HistoryOptions { Passwords = Passwords.Never });
        t.Yes("a password isn't remembered", !history.Record(cb, "keepass") && history.Count == 0);
        cb.Write([text]);
        t.Yes("the same words unmarked are", history.Record(cb, "notepad") && history.Count == 1);
        cb.Clear();
    });

    [Fact]
    public void PicturesGoThereAndBack() => Desk.Run(t =>
    {
        using var cb = new Win32Clipboard();
        var pictures = new WpfPictures();
        var png = WpfPictures.Encode(Corners(64, 40));
        var dib = pictures.DibFromPng(png);
        t.Yes("a PNG becomes a bitmap", dib != null);
        cb.Write([Item(Flavors.Png, png), Item(Flavors.Dib, dib ?? [])]);
        t.Check("the PNG comes back whole", Convert.ToHexString(Png.Trimmed(cb.Data(Flavors.Png) ?? [])), Convert.ToHexString(png));

        // Windows makes the newer bitmap form out of the older one by itself.
        var back = pictures.PngFromDib(cb.Data(Flavors.DibV5) ?? []);
        t.Check("the bitmap Windows makes from it", $"{(back == null ? null : Png.Size(back))}", "(64, 40)");
        if (back != null && WpfPictures.Decode(back) is { } decoded)
        {
            t.Check("top left", Pixel(decoded, 2, 2), "255,255");
            t.Check("top right", Pixel(decoded, 61, 2), "0,255");
            t.Check("bottom left", Pixel(decoded, 2, 37), "255,0");
            t.Check("bottom right", Pixel(decoded, 61, 37), "0,0");
        }
        var seen = WpfClipboard.GetImage();
        t.Check("another reader gets the picture", $"{seen?.PixelWidth}x{seen?.PixelHeight}", "64x40");
        t.Check("the right way up", seen == null ? "" : Pixel(seen, 2, 2) + " " + Pixel(seen, 61, 37), "255,255 0,0");

        using var history = new History(null, new HistoryOptions(), null, pictures);
        t.Yes("a picture is remembered", history.Record(cb, "mspaint"));
        var clip = history.Latest is long id ? history.ClipWithId(id) : null;
        t.Check("as a picture", $"{clip?.Kind}", "Image");
        t.Check("of the same size", $"{(clip?.Image == null ? null : Png.Size(clip.Image))}", "(64, 40)");

        // A screenshot tool copies only a bitmap.
        WpfClipboard.SetImage(Corners(30, 20));
        Pump();
        t.Yes("a bitmap from another program is remembered", history.Record(cb, "snippingtool"));
        var shot = history.Latest is long last ? history.ClipWithId(last) : null;
        t.Check("at its size", $"{(shot?.Image == null ? null : Png.Size(shot.Image))}", "(30, 20)");
        t.Check("the right way up too", shot?.Image != null && WpfPictures.Decode(shot.Image) is { } p ? Pixel(p, 1, 1) + " " + Pixel(p, 28, 18) : "", "255,255 0,0");

        var big = WpfPictures.Encode(Corners(1000, 500));
        var small = pictures.Thumbnail(big, 480);
        t.Check("a thumbnail", $"{(small == null ? null : Png.Size(small))}", "(480, 240)");
        t.Yes("not a picture", pictures.Thumbnail([1, 2, 3], 480) == null && pictures.PngFromDib([1, 2, 3]) == null && pictures.DibFromPng([1, 2, 3]) == null);
        cb.Clear();
    });

    [Fact]
    public void FilesGoThereAndBack() => Desk.Run(t =>
    {
        using var cb = new Win32Clipboard();
        using var folder = new TempFolder();
        var file = folder.File("Quarterly résumé.txt");
        File.WriteAllText(file, "x");
        var inner = folder.File("Inner folder");
        Directory.CreateDirectory(inner);

        cb.Write([Item(Flavors.Files, HDrop.Encode([file, inner]))]);
        var seen = WpfClipboard.GetFileDropList();
        t.Check("another reader gets the files", string.Join("|", seen.Cast<string>()), $"{file}|{inner}");
        t.Check("and so does this one", string.Join("|", cb.Files()), $"{file}|{inner}");

        // As File Explorer copies them.
        var dropped = new System.Collections.Specialized.StringCollection { inner, file };
        WpfClipboard.SetFileDropList(dropped);
        Pump();
        t.Check("files another program copied", string.Join("|", cb.Files()), $"{inner}|{file}");
        using var history = new History(null, new HistoryOptions());
        t.Yes("are remembered", history.Record(cb, "explorer"));
        var clip = history.Latest is long id ? history.ClipWithId(id) : null;
        t.Check("as files", $"{clip?.Kind}", "Files");
        t.Check("with the folder marked as one", string.Join("|", clip?.Files ?? []), $"{inner}{Path.DirectorySeparatorChar}|{file}");
        cb.Clear();
    });
}
