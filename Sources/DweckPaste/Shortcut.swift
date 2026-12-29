import AppKit
import Carbon.HIToolbox
import SwiftUI

struct Shortcut: Equatable {
    var code: Int
    var flags: NSEvent.ModifierFlags
    var key: String

    static let standard = Shortcut(code: kVK_ANSI_V, flags: [.control, .option], key: "V")
    var isPlainPaste: Bool { key == "V" && flags == .command }
    static let usable: NSEvent.ModifierFlags = [.command, .control, .option, .shift]

    var stored: [String: Any] { ["code": code, "flags": Int(flags.rawValue), "key": key] }
    /// Nil when the user cleared the shortcut.
    static var saved: Shortcut? {
        guard let s = UserDefaults.standard.dictionary(forKey: Key.shortcut), let c = s["code"] as? Int, c >= 0,
              let f = s["flags"] as? Int, let k = s["key"] as? String else { return nil }
        return Shortcut(code: c, flags: .init(rawValue: UInt(f)), key: k)
    }
    static func save(_ s: Shortcut?) { UserDefaults.standard.set(s?.stored ?? ["code": -1], forKey: Key.shortcut) }

    var label: String {
        (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "") + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "") + key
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
    private var ref: EventHotKeyRef?
    private static var action: (() -> Void)?
    private static var installed = false

    init?(_ s: Shortcut, action: @escaping () -> Void) {
        Self.action = action
        if !Self.installed {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in HotKey.action?(); return noErr }, 1, &spec, nil, nil)
            Self.installed = true
        }
        let id = EventHotKeyID(signature: 0x4457_504B, id: 1)
        guard RegisterEventHotKey(UInt32(s.code), s.carbon, id, GetApplicationEventTarget(), 0, &ref) == noErr else { return nil }
    }
    deinit { if let ref { UnregisterEventHotKey(ref) } }
}

enum Keyboard {
    static var canPaste: Bool { AXIsProcessTrusted() }
    static func askForPermission() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    /// Presses ⌘V in the app in front.
    static func paste() {
        let src = CGEventSource(stateID: .combinedSessionState)
        let code = keyCode(for: "v") ?? CGKeyCode(kVK_ANSI_V)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)
            e?.flags = .maskCommand
            e?.post(tap: .cgAnnotatedSessionEventTap)
        }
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

extension Notification.Name { static let recordingShortcut = Notification.Name("recordingShortcut") }

/// Click, then press the new shortcut.
struct ShortcutField: View {
    @State private var shown = Shortcut.saved
    @State private var monitor: Any?

    var body: some View {
        let recording = monitor != nil
        HStack(spacing: 6) {
            Button { recording ? stop() : start() } label: {
                Text(recording ? "Press keys…" : shown?.label ?? "Click to set")
                    .font(.system(.body, design: .rounded).weight(shown == nil || recording ? .regular : .medium))
                    .foregroundStyle(shown == nil || recording ? .secondary : .primary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Click, then press the keys you want")
            .accessibilityLabel("History shortcut, \(shown?.label ?? "none")")
            if recording || shown != nil {
                Button { if recording { stop() } else { Shortcut.save(nil); shown = nil } } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help(recording ? "Cancel" : "Remove shortcut")
                .accessibilityLabel(recording ? "Cancel" : "Remove shortcut")
            }
        }
        .padding(.horizontal, 8)
        .frame(width: 150, height: 26)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(recording ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: recording ? 2 : 1))
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in shown = Shortcut.saved }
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
            Shortcut.save(s); shown = s; stop()
            return nil
        }
    }
    private func stop() {
        guard let m = monitor else { return }
        NSEvent.removeMonitor(m); monitor = nil
        NotificationCenter.default.post(name: .recordingShortcut, object: false)
    }
}
