using System.IO;
using System.Security.Cryptography;
using DweckPaste.Core;

namespace DweckPaste.Platform;

/// The history's key, in a file only the signed-in Windows user can turn back into the key.
/// Windows protects it with that person's sign-in, so another account or another PC gets nothing from the file.
public sealed class ProtectedKeys(string file) : IKeyStore
{
    // Ties the protected file to this use, so it can't be swapped for something else this user protected.
    private static readonly byte[] Purpose = "DweckPaste history key"u8.ToArray();

    public byte[]? Load()
    {
        if (!File.Exists(file)) return null;
        // Throws when Windows won't give the key back, which is different from there being no key.
        return ProtectedData.Unprotect(File.ReadAllBytes(file), Purpose, DataProtectionScope.CurrentUser);
    }

    public void Save(byte[] key)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(file))!);
        // Written beside it and moved into place, so a crash can't leave half a key.
        var fresh = file + ".new";
        File.WriteAllBytes(fresh, ProtectedData.Protect(key, Purpose, DataProtectionScope.CurrentUser));
        File.Move(fresh, file, overwrite: true);
    }
}
