using System.Net.Http;
using System.Text;
using System.Windows.Threading;
using DweckPaste.Core;
using DweckPaste.Platform;

namespace DweckPaste.Desktop;

/// Reads the words in copied pictures so search can find them. One picture at a time, newest first, away from the main thread,
/// so a long history of pictures is worked through quietly. Nothing leaves this PC.
internal sealed class PictureReader(History history, Func<bool> wanted)
{
    private bool busy;
    /// Pictures already handed over in this run, in case saving their result failed.
    private readonly HashSet<long> tried = [];
    private readonly Dispatcher main = Dispatcher.CurrentDispatcher;
    /// Runs on the main thread each time a picture's text has been saved.
    public Action? Done { get; set; }
    /// A breath between pictures keeps a big backlog from keeping the PC busy.
    private static readonly TimeSpan Pause = TimeSpan.FromSeconds(0.3);

    /// Call on the main thread after a copy, at launch, and when the setting changes.
    public void Wake()
    {
        if (busy || !wanted() || !WindowsOcr.Available) return;
        var next = history.Unread(tried.Count + 1).Where(id => !tried.Contains(id)).Cast<long?>().FirstOrDefault();
        if (next is not long id) return;
        tried.Add(id);
        if (history.ClipWithId(id)?.Image is not { } picture) { Wake(); return; }
        busy = true;
        Task.Run(() => WindowsOcr.Read(picture)).ContinueWith(read => main.BeginInvoke(new Action(async () =>
        {
            // Null means Windows couldn't read pictures just now; the picture stays unread for another day.
            if (read.Status == TaskStatus.RanToCompletion && read.Result is { } words) { history.SetWords(id, words); Done?.Invoke(); }
            await Task.Delay(Pause);
            busy = false;
            Wake();
        })));
    }
}

/// Looks up a link's title and picture the first time its card is shown. No cookies are sent or kept, and nothing on the page is run.
internal sealed class LinkPreviews(History history, Func<bool> wanted)
{
    private const int MostPage = 600_000, MostPicture = 5_000_000, MostHops = 5;
    private readonly HashSet<long> tried = [];
    private readonly Dispatcher main = Dispatcher.CurrentDispatcher;
    private readonly HttpClient web = Client();

    private static HttpClient Client()
    {
        // Redirects are followed by hand, so that a public link can't lead to something on the local network.
        var client = new HttpClient(new SocketsHttpHandler { UseCookies = false, AllowAutoRedirect = false, MaxConnectionsPerServer = 2, ConnectTimeout = TimeSpan.FromSeconds(8) }) { Timeout = TimeSpan.FromSeconds(15) };
        client.DefaultRequestHeaders.UserAgent.ParseAdd("Mozilla/5.0 (Windows NT 10.0; Win64; x64) DweckPaste");
        return client;
    }

    /// `done` runs on the main thread when something was found.
    public void Load(Clip c, Action done)
    {
        if (!wanted() || c.Page != null || c.Link is not { } link || !Page.IsSafeToVisit(link) || !tried.Add(c.Id)) return;
        Task.Run(async () =>
        {
            try
            {
                // Offline or refused: try again next time the app runs.
                if (await Get(link, MostPage, "</head>") is not var (data, type, at)) return;
                string title = "";
                byte[]? picture = null;
                if (type.Contains("html"))
                {
                    var found = Page.Read(Encoding.UTF8.GetString(data), at);
                    title = found.Title;
                    if (found.Image is { } image && Page.IsSafeToVisit(image) && await Get(image, MostPicture, null) is var (bytes, kind, _) && kind.StartsWith("image/")) picture = bytes;
                }
                await main.BeginInvoke(new Action(() => { history.SetPage(c.Id, title, picture); done(); }));
            }
            catch (Exception e) when (e is HttpRequestException or TaskCanceledException or IOException or InvalidOperationException) { }
        });
    }

    /// The first `most` bytes of what is at an address, or up to `end` when that comes sooner. Null when it wasn't there to be had.
    private async Task<(byte[] Data, string Type, Uri At)?> Get(Uri address, int most, string? end)
    {
        for (int hop = 0; hop < MostHops; hop++)
        {
            using var response = await web.GetAsync(address, HttpCompletionOption.ResponseHeadersRead);
            if ((int)response.StatusCode is >= 300 and < 400 && response.Headers.Location is { } next)
            {
                address = new Uri(address, next);
                if (!Page.IsPublic(address)) return null;
                continue;
            }
            if (response.StatusCode != System.Net.HttpStatusCode.OK) return null;
            await using var stream = await response.Content.ReadAsStreamAsync();
            var data = new MemoryStream();
            var buffer = new byte[16 * 1024];
            var stop = end == null ? null : Encoding.ASCII.GetBytes(end);
            int read;
            while ((read = await stream.ReadAsync(buffer)) > 0)
            {
                data.Write(buffer, 0, read);
                if (stop != null && data.GetBuffer().AsSpan(0, (int)data.Length).IndexOf(stop.AsSpan()) >= 0) break;
                // A picture too big to keep is no picture; a page that long has had its chance to give a title.
                if (data.Length >= most) { if (stop == null) return null; break; }
            }
            return (data.ToArray(), response.Content.Headers.ContentType?.MediaType ?? "", address);
        }
        return null;
    }
}
