namespace DweckPaste.Core;

/// Copies waiting to be pasted one after another, in the order they were copied.
public sealed class PasteStack
{
    private readonly List<long> ids = new();

    /// Oldest first. Each copy is here once.
    public IReadOnlyList<long> Ids => ids;
    /// On from the moment collecting starts until the last copy has been pasted.
    public bool Active { get; private set; }

    public long? Next => ids.Count > 0 ? ids[0] : null;
    public void Start() => Active = true;
    public void Stop() { ids.Clear(); Active = false; }

    /// A new copy joins the end. One already waiting keeps its place.
    public void Add(long id)
    {
        if (Active && !ids.Contains(id)) ids.Add(id);
    }

    /// Call when a copy has been pasted, in turn or not, or is no longer in the history.
    /// Taking the last one ends the stack, so pasting goes back to normal.
    public void Remove(long id)
    {
        if (!ids.Remove(id)) return;
        if (ids.Count == 0) Active = false;
    }
}
