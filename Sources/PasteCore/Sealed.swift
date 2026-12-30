import CryptoKit
import Foundation
import Security
import SQLite3

/// Where the history's key is kept. The app uses the login Keychain; the checks keep theirs in memory.
public struct KeyStore {
    /// Nil when there is no key yet. Throws when there may be one that can't be had just now, such as when the Keychain says no.
    public var load: () throws -> SymmetricKey?
    public var save: (SymmetricKey) throws -> Void
    public init(load: @escaping () throws -> SymmetricKey?, save: @escaping (SymmetricKey) throws -> Void) { self.load = load; self.save = save }

    public static func memory(_ key: SymmetricKey? = nil) -> KeyStore {
        var kept = key
        return KeyStore(load: { kept }, save: { kept = $0 })
    }

    /// The login Keychain. macOS lets the app that saved the key read it back without asking, and tells apps apart by how they are signed.
    public static func keychain(service: String, label: String) -> KeyStore {
        struct Refused: Error { let status: OSStatus }
        let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "history key"]
        return KeyStore(load: {
            var found: CFTypeRef?
            let s = SecItemCopyMatching(item.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 } as CFDictionary, &found)
            if s == errSecItemNotFound { return nil }
            guard s == errSecSuccess, let d = found as? Data, d.count == 32 else { throw Refused(status: s) }
            return SymmetricKey(data: d)
        }, save: { key in
            let s = SecItemAdd(item.merging([kSecValueData: key.withUnsafeBytes { Data($0) }, kSecAttrLabel: label]) { $1 } as CFDictionary, nil)
            guard s == errSecSuccess else { throw Refused(status: s) }
        })
    }
}

/// Keeps every file SQLite writes for one history encrypted: the history, its journal and its temporary files.
/// A file is cut into 4,096-byte blocks, the size of SQLite's pages, and each is stored as nonce, ciphertext and tag (AES-GCM).
/// So a change rewrites only the blocks it touches, and a block that was altered, or moved from elsewhere, won't open.
final class Sealer {
    static let block = 4096, extra = 28, stored = block + extra
    /// SQLite's own code for a read that ran past the end of the file, which Swift can't see by name.
    static let shortRead = SQLITE_IOERR | 2 << 8
    let name: String
    fileprivate let key: SymmetricKey
    private let vfs = UnsafeMutablePointer<sqlite3_vfs>.allocate(capacity: 1)
    private static var made = 0
    fileprivate static let plain = sqlite3_vfs_find(nil)!

    init(_ key: SymmetricKey) {
        self.key = key
        Self.made += 1; name = "dweckpaste-\(Self.made)"
        // Everything but files is left to the usual layer.
        vfs.initialize(to: Self.plain.pointee)
        vfs.pointee.pNext = nil
        vfs.pointee.zName = UnsafePointer(strdup(name))
        vfs.pointee.szOsFile = Int32(MemoryLayout<Handle>.size)
        vfs.pointee.pAppData = Unmanaged.passUnretained(self).toOpaque()
        vfs.pointee.xDelete = { _, name, sync in Sealer.plain.pointee.xDelete(Sealer.plain, name, sync) }
        vfs.pointee.xAccess = { _, name, flags, out in Sealer.plain.pointee.xAccess(Sealer.plain, name, flags, out) }
        vfs.pointee.xFullPathname = { _, name, n, out in Sealer.plain.pointee.xFullPathname(Sealer.plain, name, n, out) }
        vfs.pointee.xOpen = { vfs, name, file, flags, outFlags in
            let handle = UnsafeMutableRawPointer(file!).assumingMemoryBound(to: Handle.self), plain = Sealer.plain
            handle.pointee = Handle()
            let real = UnsafeMutableRawPointer.allocate(byteCount: Int(plain.pointee.szOsFile), alignment: 16)
            real.initializeMemory(as: UInt8.self, repeating: 0, count: Int(plain.pointee.szOsFile))
            let f = real.assumingMemoryBound(to: sqlite3_file.self), rc = plain.pointee.xOpen(plain, name, f, flags, outFlags)
            guard rc == SQLITE_OK else {
                if let m = f.pointee.pMethods { _ = m.pointee.xClose(f) }
                real.deallocate()
                return rc
            }
            let key = Unmanaged<Sealer>.fromOpaque(vfs!.pointee.pAppData).takeUnretainedValue().key
            handle.pointee.open = Unmanaged.passRetained(OpenFile(key, f, journal: flags & SQLITE_OPEN_MAIN_JOURNAL != 0))
            handle.pointee.base.pMethods = UnsafePointer(OpenFile.methods)
            return SQLITE_OK
        }
        sqlite3_vfs_register(vfs, 0)
    }

    deinit {
        sqlite3_vfs_unregister(vfs)
        free(UnsafeMutableRawPointer(mutating: vfs.pointee.zName))
        vfs.deallocate()
    }
}

/// What SQLite holds for an open file. It owns this memory, so the rest hangs off it.
private struct Handle {
    var base = sqlite3_file()
    var open: Unmanaged<OpenFile>?
}

private final class OpenFile {
    private let key: SymmetricKey, journal: Bool
    private let real: UnsafeMutablePointer<sqlite3_file>
    private var io: sqlite3_io_methods { real.pointee.pMethods.pointee }
    /// The disk said no. Anything else thrown is a block that won't open.
    private struct Failed: Error { let code: Int32 }

    init(_ key: SymmetricKey, _ real: UnsafeMutablePointer<sqlite3_file>, journal: Bool) { self.key = key; self.real = real; self.journal = journal }

    private static func of(_ f: UnsafeMutablePointer<sqlite3_file>?) -> OpenFile {
        UnsafeMutableRawPointer(f!).assumingMemoryBound(to: Handle.self).pointee.open!.takeUnretainedValue()
    }

    /// Version 1 offers no write-ahead log and no memory mapping, both of which would go around this layer.
    static let methods: UnsafeMutablePointer<sqlite3_io_methods> = {
        let m = UnsafeMutablePointer<sqlite3_io_methods>.allocate(capacity: 1)
        m.initialize(to: sqlite3_io_methods())
        m.pointee.iVersion = 1
        m.pointee.xClose = { f in
            let h = UnsafeMutableRawPointer(f!).assumingMemoryBound(to: Handle.self), o = h.pointee.open!.takeRetainedValue()
            h.pointee.open = nil
            let rc = o.io.xClose(o.real)
            UnsafeMutableRawPointer(o.real).deallocate()
            return rc
        }
        m.pointee.xRead = { f, to, n, at in of(f).read(UnsafeMutableRawBufferPointer(start: to, count: Int(n)), at: at) }
        m.pointee.xWrite = { f, from, n, at in of(f).write(UnsafeRawBufferPointer(start: from, count: Int(n)), at: at) }
        m.pointee.xTruncate = { f, n in of(f).truncate(to: n) }
        m.pointee.xFileSize = { f, out in
            guard let n = of(f).length() else { return SQLITE_IOERR }
            out?.pointee = n
            return SQLITE_OK
        }
        m.pointee.xSync = { f, flags in let o = of(f); return o.io.xSync(o.real, flags) }
        m.pointee.xLock = { f, level in let o = of(f); return o.io.xLock(o.real, level) }
        m.pointee.xUnlock = { f, level in let o = of(f); return o.io.xUnlock(o.real, level) }
        m.pointee.xCheckReservedLock = { f, out in let o = of(f); return o.io.xCheckReservedLock(o.real, out) }
        m.pointee.xFileControl = { f, op, arg in
            // The real file is laid out differently, so advice about its size doesn't apply to it.
            if [SQLITE_FCNTL_SIZE_HINT, SQLITE_FCNTL_CHUNK_SIZE, SQLITE_FCNTL_MMAP_SIZE].contains(op) { return SQLITE_NOTFOUND }
            let o = of(f)
            return o.io.xFileControl(o.real, op, arg)
        }
        // A write redoes its whole block, so SQLite has to treat a block as the least that an interrupted write can spoil.
        m.pointee.xSectorSize = { _ in Int32(Sealer.block) }
        m.pointee.xDeviceCharacteristics = { _ in 0 }
        return m
    }()

    /// The length SQLite sees. Only the last block can be short.
    private func length() -> Int64? {
        var n: Int64 = 0
        guard io.xFileSize(real, &n) == SQLITE_OK else { return nil }
        let s = Int64(Sealer.stored)
        return n / s * Int64(Sealer.block) + max(0, n % s - Int64(Sealer.extra))
    }

    /// A block is tied to its place in the file and to the kind of file, so it can't be swapped for another.
    private func place(_ i: Int64) -> Data { withUnsafeBytes(of: i.littleEndian) { Data($0) } + [journal ? 1 : 0] }

    private func open(_ i: Int64, _ count: Int) throws -> Data {
        var raw = Data(count: count + Sealer.extra)
        let rc = raw.withUnsafeMutableBytes { io.xRead(real, $0.baseAddress, Int32($0.count), i * Int64(Sealer.stored)) }
        guard rc == SQLITE_OK || rc == Sealer.shortRead else { throw Failed(code: rc) }
        return try AES.GCM.open(AES.GCM.SealedBox(combined: raw), using: key, authenticating: place(i))
    }

    private func seal(_ i: Int64, _ plain: Data) -> Int32 {
        guard let raw = try? AES.GCM.seal(plain, using: key, authenticating: place(i)).combined else { return SQLITE_IOERR }
        return raw.withUnsafeBytes { io.xWrite(real, $0.baseAddress, Int32($0.count), i * Int64(Sealer.stored)) }
    }

    private func read(_ out: UnsafeMutableRawBufferPointer, at start: Int64) -> Int32 {
        guard let length = length() else { return SQLITE_IOERR }
        if let p = out.baseAddress { memset(p, 0, out.count) }      // SQLite expects zeros for whatever is past the end
        let size = Int64(Sealer.block), end = min(start + Int64(out.count), length)
        var at = start
        while at < end {
            let i = at / size, from = Int(at % size), have = Int(min(size, length - i * size)), n = min(have - from, Int(end - at))
            do { try open(i, have).copyBytes(to: UnsafeMutableRawBufferPointer(rebasing: out[Int(at - start)...]), from: from ..< from + n) }
            catch let e as Failed { return e.code }
            // A journal block cut short by a crash reads as blank, which SQLite's own checksums turn away, as they would the scraps a plain file leaves.
            catch { if !journal { return SQLITE_IOERR } }
            at += Int64(n)
        }
        return end < start + Int64(out.count) ? Sealer.shortRead : SQLITE_OK
    }

    private func write(_ bytes: UnsafeRawBufferPointer, at start: Int64) -> Int32 {
        guard let length = length() else { return SQLITE_IOERR }
        // SQLite may write beyond the end. The gap is filled, so that every block before the end is a sealed one.
        var data = Data(bytes), at = start
        if at > length { data = Data(count: Int(at - length)) + data; at = length }
        let size = Int64(Sealer.block), end = at + Int64(data.count)
        var taken = 0
        while at < end {
            let i = at / size, from = Int(at % size), had = Int(max(0, min(size, length - i * size))), n = min(Sealer.block - from, Int(end - at))
            var plain = data.subdata(in: taken ..< taken + n)
            if from > 0 || n < had {        // part of a block: the rest of it stays
                // One that won't open was spoiled by an interrupted write, and SQLite is writing it afresh from its journal.
                var whole: Data
                do { whole = try open(i, had) } catch let e as Failed { return e.code } catch { whole = Data(count: had) }
                if whole.count < from + n { whole.append(Data(count: from + n - whole.count)) }
                whole.replaceSubrange(from ..< from + n, with: plain); plain = whole
            }
            let rc = seal(i, plain)
            guard rc == SQLITE_OK else { return rc }
            at += Int64(n); taken += n
        }
        return SQLITE_OK
    }

    private func truncate(to n: Int64) -> Int32 {
        guard let length = length() else { return SQLITE_IOERR }
        guard n < length else { return SQLITE_OK }
        let size = Int64(Sealer.block), i = n / size, keep = Int(n % size)
        if keep > 0 {       // the block that becomes the last is sealed again at its new length
            guard let whole = try? open(i, Int(min(size, length - i * size))) else { return SQLITE_IOERR }
            let rc = seal(i, whole.prefix(keep))
            guard rc == SQLITE_OK else { return rc }
        }
        return io.xTruncate(real, i * Int64(Sealer.stored) + Int64(keep > 0 ? keep + Sealer.extra : 0))
    }
}
