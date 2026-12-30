import AppKit
import PasteCore
import Security

/// Finds new releases on GitHub and puts them in place of this copy.
/// Nothing is installed unless it is DweckPaste, signed by the team below, notarized by Apple and newer than what is here.
/// No cookies are sent or kept. A test build never updates itself, and neither does a copy that isn't signed by the team.
final class Updater: NSObject, URLSessionTaskDelegate {
    static let repo = "mattmahowald/DweckPaste"
    static let page = URL(string: "https://github.com/\(repo)/releases/latest")!
    static let team = "5B9BN45Z4V"                  // the same as signing.sh
    static let id = "local.dweckpaste"

    enum Problem: Error {
        case locked, download, disk, notGenuine, notNewer, stuck
        var words: String {
            switch self {
            case .locked: return "DweckPaste can’t change the folder it is in."
            case .download: return "The download didn’t finish. Check your connection and try again."
            case .disk: return "The downloaded installer couldn’t be opened."
            case .notGenuine: return "The download isn’t a genuine copy of DweckPaste, so it wasn’t installed."
            case .notNewer: return "The download isn’t newer than the version you have."
            case .stuck: return "The old version couldn’t be replaced."
            }
        }
    }

    /// The newer release, once one is known.
    private(set) var available: Update? { didSet { if available != oldValue { changed() } } }
    private(set) var installing = false { didSet { changed() } }
    var changed: () -> Void = {}
    private var answered = Date.distantPast         // when GitHub last answered
    private var timer: Timer?
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false; c.httpCookieAcceptPolicy = .never; c.urlCredentialStorage = nil
        c.timeoutIntervalForRequest = 15; c.timeoutIntervalForResource = 300
        c.httpAdditionalHeaders = ["User-Agent": "DweckPaste", "Accept": "application/vnd.github+json"]
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()

    #if DEBUG
    /// DWECK_UPDATE_FROM=0.1.0 has a test build look for updates as if it were that version, to show the badge and the menu.
    /// It still never installs one.
    private static let pretend = ProcessInfo.processInfo.environment["DWECK_UPDATE_FROM"].flatMap(Version.init)
    let version = pretend ?? Updater.bundleVersion(Bundle.main.bundleURL)
    let canInstall = false
    private var looksItself: Bool { Self.pretend != nil && !AppDelegate.staged }
    #else
    let version = Updater.bundleVersion(Bundle.main.bundleURL)
    let canInstall = Bundle.main.bundleIdentifier == Updater.id && Updater.signedByTeam
    private var looksItself: Bool { canInstall }
    #endif

    // MARK: Checking

    /// Looks shortly after launch and then about once a day. Offline, it tries again within the hour.
    func start() {
        guard looksItself else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.lookIfDue() }
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in self?.lookIfDue() }
        timer?.tolerance = 600
    }

    private func lookIfDue() {
        if Prefs.d.bool(forKey: Key.autoUpdate), Date().timeIntervalSince(answered) > 86_000 { Task { await look() } }
    }

    /// Asks GitHub for the newest release. Nil when it can't be reached, which leaves what was known as it was.
    @discardableResult
    private func look() async -> Update? {
        guard let u = try? await latest() else { return nil }
        await MainActor.run { answered = Date(); available = version.map { u.version > $0 } == true ? u : nil }
        return u
    }

    private func latest() async throws -> Update {
        let (d, r) = try await session.data(from: URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest")!)
        guard (r as? HTTPURLResponse)?.statusCode == 200, let u = Update.read(d, repo: Self.repo) else { throw Problem.download }
        return u
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest q: URLRequest, completionHandler done: @escaping (URLRequest?) -> Void) {
        done(q.url.map(Update.mayFollow) == true ? q : nil)
    }

    // MARK: Menu and icon

    /// "Update to 0.2.0…", while there is one.
    var updateItem: NSMenuItem? {
        guard let u = available else { return nil }
        let i = NSMenuItem(title: installing ? "Updating to \(u.version)…" : "Update to \(u.version)…", action: installing ? nil : #selector(update), keyEquivalent: "")
        i.target = self
        i.image = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: nil)
        return i
    }

    var checkItem: NSMenuItem {
        let i = NSMenuItem(title: "Check for Updates…", action: #selector(checkNow), keyEquivalent: "")
        i.target = self
        return i
    }

    var tip: String? { available.map { "DweckPaste \($0.version) is available. Choose Update from this menu." } }

    /// The menu bar icon with a dot at its top right corner while an update waits.
    /// It stays a template, so the dot takes the menu bar's colour and dims with the icon. A gap around it keeps it apart from the picture.
    func badged(_ icon: NSImage?) -> NSImage? {
        guard available != nil, let icon else { return icon }
        let dot: CGFloat = 6, gap: CGFloat = 1.5, s = icon.size
        let out = NSImage(size: s, flipped: false) { _ in
            icon.draw(in: NSRect(origin: .zero, size: s))
            let r = NSRect(x: s.width - dot, y: s.height - dot, width: dot, height: dot)
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: r.insetBy(dx: -gap, dy: -gap)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.black.setFill()
            NSBezierPath(ovalIn: r).fill()
            return true
        }
        out.isTemplate = true
        out.accessibilityDescription = (icon.accessibilityDescription ?? "DweckPaste") + ", update available"
        return out
    }

    @objc private func checkNow() {
        Task {
            let found = await look()
            await MainActor.run { report(found) }
        }
    }

    private func report(_ found: Update?) {
        let a = NSAlert(), have = version.map { "You have \($0)" } ?? "This copy has no version", newer = found != nil && available != nil
        if let found, newer {
            a.messageText = "DweckPaste \(found.version) is available"
            a.informativeText = have + "." + (canInstall ? " Updating keeps your history and settings." : " This copy can’t update itself, so get the new one from the download page.")
            a.addButton(withTitle: canInstall ? "Update" : "Open Download Page")
            a.addButton(withTitle: "Later")
        } else if found != nil {
            a.messageText = "DweckPaste is up to date"
            a.informativeText = have + ", the newest version."
        } else {
            a.messageText = "Couldn’t check for updates"
            a.informativeText = "GitHub didn’t answer. Check your connection and try again."
        }
        NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertFirstButtonReturn, newer { update() }
    }

    // MARK: Installing

    @objc private func update() {
        guard let u = available, !installing else { return }
        guard canInstall, let version else { NSWorkspace.shared.open(Self.page); return }
        let app = Bundle.main.bundleURL
        installing = true
        Task {
            do {
                try await Self.install(u, over: app, id: Self.id, newerThan: version, with: session)
                await MainActor.run { relaunch(app) }
            } catch {
                await MainActor.run { installing = false; failed(error) }
            }
        }
    }

    private func failed(_ error: Error) {
        // Somewhere it can't write, there is nothing to explain: the download page is the way.
        if case Problem.locked = error { NSWorkspace.shared.open(Self.page); return }
        let a = NSAlert()
        a.messageText = "Couldn’t update DweckPaste"
        a.informativeText = ((error as? Problem)?.words ?? Problem.download.words) + " The version you have is unchanged. You can get the new one from the download page."
        a.addButton(withTitle: "Open Download Page")
        a.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(Self.page) }
    }

    /// Opens the new copy once this one has quit, so the two never hold the shortcuts at once.
    private func relaunch(_ app: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        // -n, because macOS can still count this copy as running for a moment after it has gone, and would then open nothing.
        p.arguments = ["-c", "while kill -0 \"$0\" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open -n \"$1\"", "\(getpid())", app.path]
        try? p.run()
        NSApp.terminate(nil)
    }

    /// Downloads the release and puts it where `app` is. Until the last step nothing of `app` is touched, and a failure leaves it as it was.
    static func install(_ u: Update, over app: URL, id: String, newerThan version: Version, with session: URLSession) async throws {
        let fm = FileManager.default
        guard fm.isWritableFile(atPath: app.path), fm.isWritableFile(atPath: app.deletingLastPathComponent().path),
              // On the same disk as the app, so the new copy can take its place in one step.
              let work = try? fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true) else { throw Problem.locked }
        defer { try? fm.removeItem(at: work) }

        let dmg = work.appendingPathComponent("DweckPaste.dmg"), disk = work.appendingPathComponent("disk")
        guard let (file, r) = try? await session.download(from: u.dmg), (r as? HTTPURLResponse)?.statusCode == 200, r.url.map(Update.mayFollow) == true,
              (try? fm.moveItem(at: file, to: dmg)) != nil else { throw Problem.download }

        // Read-only, out of Finder's sight, and at a place nothing else knows.
        guard (try? fm.createDirectory(at: disk, withIntermediateDirectories: false)) != nil,
              run("/usr/bin/hdiutil", "attach", dmg.path, "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", disk.path).ok else { throw Problem.disk }
        defer { _ = run("/usr/bin/hdiutil", "detach", disk.path, "-force") }

        let inside = disk.appendingPathComponent("DweckPaste.app"), new = work.appendingPathComponent("DweckPaste.app")
        try verify(inside, id: id, newerThan: version)
        guard (try? fm.copyItem(at: inside, to: new)) != nil else { throw Problem.disk }
        try verify(new, id: id, newerThan: version)      // the copy is what gets installed, so it is checked too
        try swap(new, for: app)
    }

    /// What a Developer ID signature from this team looks like, for an app with this identifier.
    private static func rule(_ id: String) -> SecRequirement? {
        var r: SecRequirement?
        let s = "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
            + " and certificate leaf[subject.OU] = \"\(team)\" and identifier \"\(id)\""
        return SecRequirementCreateWithString(s as CFString, [], &r) == errSecSuccess ? r : nil
    }

    /// This copy is itself signed by the team. An unsigned or ad-hoc build isn't, and so never updates itself.
    private static var signedByTeam: Bool {
        var me: SecCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me, let rule = rule(id) else { return false }
        return SecCodeCheckValidity(me, [], rule) == errSecSuccess
    }

    static func bundleVersion(_ app: URL) -> Version? {
        (info(app)?["CFBundleShortVersionString"] as? String).flatMap(Version.init)
    }
    private static func info(_ app: URL) -> NSDictionary? { NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) }

    /// A replacement has to be a whole, unaltered DweckPaste signed by the team, pass Gatekeeper as notarized, and be newer.
    static func verify(_ app: URL, id: String, newerThan version: Version) throws {
        var code: SecStaticCode?
        let strict = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard (try? app.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == false,
              let rule = rule(id), SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, strict, rule) == errSecSuccess,
              info(app)?["CFBundleIdentifier"] as? String == id else { throw Problem.notGenuine }
        let gate = run("/usr/sbin/spctl", "--assess", "--type", "execute", "--verbose=2", app.path)
        guard gate.ok, gate.said.contains("source=Notarized Developer ID") else { throw Problem.notGenuine }
        guard let found = bundleVersion(app), found > version else { throw Problem.notNewer }
    }

    /// The old copy stays where it is until the new one is in its place, then goes with the work folder.
    private static func swap(_ new: URL, for app: URL) throws {
        // In one step where the disk can do it.
        if renamex_np(new.path, app.path, UInt32(RENAME_SWAP)) == 0 { return }
        let fm = FileManager.default, old = new.deletingLastPathComponent().appendingPathComponent("old.app")
        guard (try? fm.moveItem(at: app, to: old)) != nil else { throw Problem.stuck }
        guard (try? fm.moveItem(at: new, to: app)) != nil else { try? fm.moveItem(at: old, to: app); throw Problem.stuck }
    }

    private static func run(_ tool: String, _ args: String...) -> (ok: Bool, said: String) {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: tool); p.arguments = args
        p.standardInput = FileHandle.nullDevice; p.standardOutput = out; p.standardError = out
        guard (try? p.run()) != nil else { return (false, "") }
        let said = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        return (p.terminationStatus == 0, said)
    }

    #if DEBUG
    /// DWECK_UPDATE_TEST=<a copy of an app> puts the newest release over that copy, with every check a real update gets, and says how it went.
    /// The copy is never opened. DWECK_UPDATE_FROM sets the version it has to beat.
    /// With DWECK_UPDATE_TEST_ONLY=verify as well, it only says whether that copy would be accepted as a replacement.
    /// With DWECK_UPDATE_TEST_ONLY=relaunch, it only quits and reopens this test build once, as the end of an update does.
    func rehearse(_ path: String) {
        let beat = Self.pretend ?? Version("0.0.0")!
        if ProcessInfo.processInfo.environment["DWECK_UPDATE_TEST_ONLY"] == "relaunch" { unsetenv("DWECK_UPDATE_TEST"); relaunch(Bundle.main.bundleURL); return }
        if ProcessInfo.processInfo.environment["DWECK_UPDATE_TEST_ONLY"] == "verify" {
            do { try Self.verify(URL(fileURLWithPath: path), id: Self.id, newerThan: beat); print("accepted") } catch { print("refused: \((error as? Problem)?.words ?? "\(error)")") }
            exit(0)
        }
        Task {
            do {
                let u = try await latest()
                try await Self.install(u, over: URL(fileURLWithPath: path), id: Self.id, newerThan: beat, with: session)
                print("installed \(u.version) at \(path)")
            } catch { print("left alone: \((error as? Problem)?.words ?? "\(error)")") }
            exit(0)
        }
    }
    #endif
}
