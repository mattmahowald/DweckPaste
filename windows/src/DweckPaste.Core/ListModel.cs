namespace DweckPaste.Core;

/// What a list of copies is showing: which ones, which is selected, and what is typed in its search.
/// The card bar and the simple list each have one.
public sealed class ListModel(History history, bool pinsFirst = true)
{
    public const int Page = 100;
    private int limit = Page;
    private string query = "";
    private readonly List<long> marked = [];

    public History History { get; } = history;
    /// Raised whenever what should be on screen has changed.
    public event Action? Changed;

    public IReadOnlyList<Clip> Clips { get; private set; } = [];
    public int Selected { get; private set; }
    public bool Previewing { get; private set; }
    /// The simple list's search field is showing.
    public bool Searching { get; private set; }
    /// When set, the list is just these copies in this order: the ones waiting to be pasted one after another.
    public IReadOnlyList<long>? Only { get; private set; }
    /// Cards picked to be pasted together, in the order they were picked.
    public IReadOnlyList<long> Marked => marked;

    public string Query
    {
        get => query;
        set
        {
            if (value == query) return;
            query = value; limit = Page;
            Load(); Selected = 0;
            Changed?.Invoke();
        }
    }

    public Clip? Clip => Selected >= 0 && Selected < Clips.Count ? Clips[Selected] : null;

    private void Load() => Clips = Only != null ? History.Listed(Only) : History.Search(query, limit, pinsFirst);
    private int IndexOf(long? id) => id == null ? -1 : Clips.ToList().FindIndex(c => c.Id == id);
    private void Clamp() => Selected = Math.Max(0, Math.Min(Selected, Clips.Count - 1));

    public void Select(int i) { Selected = i; Clamp(); Changed?.Invoke(); }
    public void SetPreviewing(bool on) { Previewing = on; Changed?.Invoke(); }
    public void SetSearching(bool on) { Searching = on; Changed?.Invoke(); }

    /// Adds a card to the ones to paste together, or takes it out again. False when it can't be joined to others:
    /// only text can, and a password never is.
    public bool Mark(Clip c)
    {
        if (!marked.Remove(c.Id))
        {
            if (c.Kind != ClipKind.Text || c.Secret) return false;
            marked.Add(c.Id);
        }
        Changed?.Invoke();
        return true;
    }
    public void Unmark() { marked.Clear(); Changed?.Invoke(); }

    /// For the card bar: starts at the newest copy, or at the one used last.
    public void Open()
    {
        query = ""; limit = Page; Previewing = false; Only = null; marked.Clear();
        Load();
        Selected = Math.Max(0, History.Options.NewestFirst ? Clips.ToList().FindIndex(c => !c.Pinned) : IndexOf(History.Current?.Id));
        Changed?.Invoke();
    }

    /// For the simple list: starts at one item, or at the top when it isn't near.
    public void OpenAt(long? id, IReadOnlyList<long>? only = null)
    {
        Only = only; query = ""; limit = Page;
        Load();
        Selected = Math.Max(0, IndexOf(id));
        Changed?.Invoke();
    }

    public void More()
    {
        if (Clips.Count != limit) return;
        limit += Page;
        Load();
        Changed?.Invoke();
    }

    public void Move(int n)
    {
        if (Clips.Count == 0) return;
        if (Selected + n >= Clips.Count - 5 && Clips.Count == limit) { limit += Page; Load(); }
        int to = Selected + n;
        if (Math.Abs(n) == 1 && History.Options.Wraps && (to < 0 || to >= Clips.Count)) Selected = to < 0 ? Clips.Count - 1 : 0;
        else Selected = Math.Max(0, Math.Min(to, Clips.Count - 1));
        Changed?.Invoke();
    }

    public void Delete(long id)
    {
        History.Delete(id);
        marked.Remove(id);
        Load(); Clamp();
        Changed?.Invoke();
    }

    public void Pin(Clip c)
    {
        History.Pin(c.Id, !c.Pinned);
        Load();
        int at = IndexOf(c.Id);
        if (at >= 0) Selected = at; else Clamp();
        Changed?.Invoke();
    }

    /// A copy made, or something learned about one, while the list is open. Keeps the same item selected.
    public void Arrived()
    {
        var id = Clip?.Id;
        Load();
        int at = IndexOf(id);
        if (at >= 0) Selected = at; else Clamp();
        Changed?.Invoke();
    }
}
