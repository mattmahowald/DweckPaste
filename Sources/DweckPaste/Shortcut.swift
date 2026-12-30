import AppKit
import Carbon.HIToolbox
import SwiftUI

struct Shortcut: Equatable {
    var code: Int
    var flags: NSEvent.ModifierFlags
    var key: String

    static let cards = Shortcut(code: kVK_ANSI_V, flags: [.command, .shift], key: "V")
    static let paste = Shortcut(code: kVK_ANSI_V, flags: .command, key: "V")
    static let jumpcut = Shortcut(code: kVK_ANSI_V, flags: [.control, .option], key: "V")
    var isPlainPaste: Bool { key == "V" && flags == .command }
    static let usable: NSEvent.ModifierFlags = [.command, .control, .option, .shift]

    var stored: [String: Any] { ["code": code, "flags": Int(flags.rawValue), "key": key] }
    /// Nil when the user cleared the shortcut.
    static func saved(_ key: String) -> Shortcut? {
        guard let s = Prefs.d.dictionary(forKey: key), let c = s["code"] as? Int, c >= 0,
              let f = s["flags"] as? Int, let k = s["key"] as? String else { return nil }
        return Shortcut(code: c, flags: .init(rawValue: UInt(f)), key: k)
    }
    static func save(_ s: Shortcut?, _ key: String) {
        // One set of keys can't do both jobs.
        if let s { for k in Key.shortcuts where k != key && saved(k) == s { save(nil, k) } }
        Prefs.d.set(s?.stored ?? ["code": -1], forKey: key)
    }

    var label: String {
        (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "") + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "") + key
    }
    /// The same, in words, for VoiceOver.
    var spoken: String {
        ((flags.contains(.control) ? ["Control"] : []) + (flags.contains(.option) ? ["Option"] : []) + (flags.contains(.shift) ? ["Shift"] : [])
            + (flags.contains(.command) ? ["Command"] : []) + [key]).joined(separator: " ")
    }
    var carbon: UInt32 {
        var m = 0
        if flags.contains(.command) { m |= cmdKey }; if flags.contains(.option) { m |= optionKey }
        if flags.contains(.control) { m |= controlKey }; if flags.contains(.shift) { m |= shiftKey }
        return UInt32(m)
    }
}

/// A system-wide shortcut. Needs no permission.
final class HotKey {
    static var unavailable = Set<String>() {
        didSet { NotificationCenter.default.post(name: .shortcutAvailability, object: nil) }
    }
    #if DEBUG
    static var refuse: Shortcut?
    static var pretend: pid_t?      // the self-test's stand-in for another app pressing the keys
    #endif
    private var ref: EventHotKeyRef?
    private static var actions: [UInt32: () -> Void] = [:]
    private static var installed = false
    /// While a shortcut's action runs: the process that sent the keys, or 0 when they came from a keyboard.
    static var sender: pid_t = 0
    private static var next: UInt32 = 1
    let id: UInt32

    init?(_ s: Shortcut, action: @escaping () -> Void) {
        id = Self.next; Self.next += 1
        if !Self.installed {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            guard InstallEventHandler(GetApplicationEventTarget(), { _, e, _ in
                var k = EventHotKeyID()
                GetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &k)
                HotKey.sender = e.flatMap { CopyEventCGEvent($0)?.takeRetainedValue() }.map { pid_t($0.getIntegerValueField(.eventSourceUnixProcessID)) } ?? 0
                #if DEBUG
                if let p = HotKey.pretend { HotKey.sender = p }
                #endif
                HotKey.actions[k.id]?(); HotKey.sender = 0; return noErr
            }, 1, &spec, nil, nil) == noErr else { return nil }
            Self.installed = true
        }
        #if DEBUG
        if AppDelegate.staged {
            guard s != Self.refuse else { return nil }
            Self.actions[id] = action
            return
        }
        #endif
        guard RegisterEventHotKey(UInt32(s.code), s.carbon, EventHotKeyID(signature: 0x4457_504B, id: id), GetApplicationEventTarget(), 0, &ref) == noErr else { return nil }
        Self.actions[id] = action
    }
    deinit { Self.actions[id] = nil; if let ref { UnregisterEventHotKey(ref) } }
}

/// What is physically held down. With ⌘ held, Esc is ⌘Esc, which macOS can take for itself before any window sees it.
enum Held {
    static var modifiers: () -> NSEvent.ModifierFlags = { NSEvent.modifierFlags }
    static var escape: () -> Bool = { CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(kVK_Escape)) }
    /// Keeps a key from doing anything else while a shortcut is held.
    static func claim(_ code: Int, _ s: Shortcut, _ action: @escaping () -> Void) -> HotKey? {
        HotKey(Shortcut(code: code, flags: s.flags, key: ""), action: action)
    }
}

/// Pauses macOS's own shortcuts for as long as it is kept, so ⌘Space reaches the list instead of opening Spotlight.
/// This app's shortcuts pause too, and arrive at the key window as ordinary keys. macOS allows it only with the
/// Accessibility permission, and lifts it by itself if the app quits. Keep it only while keys are held.
final class SystemShortcutsPaused {
    private let token: UnsafeMutableRawPointer
    init?() {
        #if DEBUG
        if AppDelegate.staged { return nil }
        #endif
        guard Keyboard.canPaste, let t = PushSymbolicHotKeyMode(OptionBits(kHIHotKeyModeAllDisabled)) else { return nil }
        token = t
    }
    deinit { PopSymbolicHotKeyMode(token) }
}

enum Keyboard {
    /// The self-test replaces system input and focus without posting real keystrokes.
    static var trusted: () -> Bool = { AXIsProcessTrusted() }
    static var press: (pid_t) -> Bool = pressPaste
    // Spotlight and other nonactivating panels can own the keyboard while the workspace
    // still reports the application behind them, so ask who has the keyboard first.
    static var focusedApplication: () -> AXUIElement? = {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), kAXFocusedApplicationAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    static var frontmostApplication: () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }

    /// Slack, Chrome and other Chromium apps can fail to answer the focus question while they have the keyboard.
    /// Overlays like Spotlight do, so when nobody answers, the keyboard belongs to the app in front.
    static func destination() -> pid_t? {
        guard let app = focusedApplication() else { return frontmostApplication() }
        var pid: pid_t = 0
        guard AXUIElementGetPid(app, &pid) == .success, pid > 0 else { return nil }
        return pid
    }

    static var schedule: (Double, @escaping () -> Void) -> Void = { delay, paste in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: paste)
    }
    static var canPaste: Bool { trusted() }

    /// Dictation and automation apps paste by pressing ⌘V themselves. Screen sharing and the on-screen keyboard
    /// press keys for a person, and like the rest of macOS they live in /System.
    static func isAutomated(_ sender: pid_t) -> Bool {
        guard sender > 0, sender != getpid() else { return false }
        var path = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(sender, &path, UInt32(path.count)) > 0 else { return true }
        let p = String(cString: path)
        return !p.hasPrefix("/System/") || p.hasSuffix("/System Events")
    }
    static func askForPermission() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }
    /// macOS asks only once, so this also opens the list where DweckPaste is switched on.
    static func openPermission() {
        askForPermission()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    /// Send directly to the chosen process so the global shortcuts can stay registered.
    private static func pressPaste(_ pid: pid_t) -> Bool {
        let src = CGEventSource(stateID: .combinedSessionState)
        let code = keyCode(for: "v") ?? CGKeyCode(kVK_ANSI_V)
        guard let down = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: false) else { return false }
        for e in [down, up] { e.flags = .maskCommand; e.postToPid(pid) }
        return true
    }

    /// Finds the key that types `c` with ⌘ held, on any keyboard layout.
    private static func keyCode(for c: String) -> CGKeyCode? {
        guard let s = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let p = TISGetInputSourceProperty(s, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw in
            let layout = raw.baseAddress!.assumingMemoryBound(to: UCKeyboardLayout.self)
            for k in 0..<UInt16(128) {
                var dead: UInt32 = 0, n = 0, ch = [UniChar](repeating: 0, count: 4)
                UCKeyTranslate(layout, k, UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8), UInt32(LMGetKbdType()),
                               OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &n, &ch)
                if n > 0, String(utf16CodeUnits: ch, count: n) == c { return CGKeyCode(k) }
            }
            return nil
        }
    }
}

extension Notification.Name {
    static let recordingShortcut = Notification.Name("recordingShortcut")
    static let shortcutAvailability = Notification.Name("shortcutAvailability")
}

/// Click, then press the new shortcut. A standard button, so it looks right on every macOS.
struct ShortcutField: View {
    let key: String, name: String
    @State private var unavailable = HotKey.unavailable
    @State private var shown: Shortcut?
    @State private var monitor: Any?
    init(_ key: String, _ name: String) { self.key = key; self.name = name; _shown = State(initialValue: Shortcut.saved(key)) }

    var body: some View {
        let recording = monitor != nil
        HStack(spacing: Theme.Space.sm) {
            if unavailable.contains(key), !recording {
                Label("In use", systemImage: "exclamationmark.triangle").help("Couldn’t register this shortcut. Try a different combination.")
            }
            if shown != nil && !recording {
                Button { Shortcut.save(nil, key); shown = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.borderless)
                    .help("Remove shortcut")
                    .accessibilityLabel("Remove the \(name) shortcut")
            }
            Button { recording ? stop() : start() } label: {
                HStack(spacing: Theme.Space.xs) {
                    if recording { Image(systemName: "record.circle").symbolEffect(.pulse, isActive: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion).accessibilityHidden(true) }
                    Text(recording ? "Press the keys…" : shown?.label ?? "Record Shortcut")
                }
                .foregroundStyle(recording ? Theme.Colors.accent : .primary)
                .frame(minWidth: 96)
            }
            .help(recording ? "Press Esc to cancel" : "Click, then press the keys you want")
            .accessibilityLabel("\(name) shortcut")
            .accessibilityValue(recording ? "Recording. Press the keys you want, or Escape to cancel." : shown?.spoken ?? "None")
            .accessibilityHint("Records a new shortcut")
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in shown = Shortcut.saved(key) }
        .onReceive(NotificationCenter.default.publisher(for: .shortcutAvailability)) { _ in unavailable = HotKey.unavailable }
        .onDisappear { stop() }
    }

    private func start() {
        NotificationCenter.default.post(name: .recordingShortcut, object: true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let f = e.modifierFlags.intersection(Shortcut.usable)
            if e.keyCode == UInt16(kVK_Escape) && f.isEmpty { stop(); return nil }
            guard !f.intersection([.command, .control, .option]).isEmpty,
                  let k = e.charactersIgnoringModifiers?.uppercased(), !k.isEmpty else { NSSound.beep(); return nil }
            let s = Shortcut(code: Int(e.keyCode), flags: f, key: k == " " ? "Space" : k)
            Shortcut.save(s, key); shown = s; stop()
            return nil
        }
    }
    private func stop() {
        guard let m = monitor else { return }
        NSEvent.removeMonitor(m); monitor = nil
        NotificationCenter.default.post(name: .recordingShortcut, object: false)
    }
}
