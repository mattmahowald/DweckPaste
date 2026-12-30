namespace DweckPaste.Core;

/// Where the history's key is kept. The app protects it with Windows' data protection for the signed-in user; the tests keep theirs in memory.
public interface IKeyStore
{
    /// Null when there is no key yet. Throws when there may be one that can't be had just now.
    byte[]? Load();
    void Save(byte[] key);
}

public sealed class MemoryKeys(byte[]? key = null) : IKeyStore
{
    private byte[]? kept = key;
    public byte[]? Load() => kept;
    public void Save(byte[] key) => kept = key;
}
