import ServiceManagement
import SwiftUI

/// Shown once. The app has no Dock icon, so a first launch would otherwise look like nothing happened.
struct WelcomeView: View {
    let done: () -> Void
    @State private var allowed = Keyboard.canPaste
    @State private var login = SMAppService.mainApp.status == .enabled
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("DweckPaste is running").font(.title2.bold())
                    HStack(spacing: 4) {
                        Text("Look for this icon at the top of your screen:")
                        Image(systemName: "list.bullet.clipboard").accessibilityLabel("clipboard with a list")
                    }
                    .foregroundStyle(.secondary)
                }
            }
            item("doc.on.clipboard", "Copy and paste as usual", "Bullets and formatting from Claude or the web turn into real lists in Word and other apps.")
            item("clock", "Paste something you copied earlier", "Click the icon to see your recent copies\(Shortcut.saved(Key.shortcut).map { ", or press \($0.label)" } ?? "").")
            item("lock", "Your copies stay on this Mac", "They’re saved here so you can find them later. You can turn that off in Settings.")
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Let DweckPaste paste for you").bold()
                    Text(allowed ? "Allowed." : "Turn on DweckPaste in the list that opens. Without this, you press ⌘V yourself after choosing an item.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 16)
                if allowed { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.title2).accessibilityHidden(true) }
                else { Button("Allow…") { Keyboard.askForPermission() } }
            }
            Toggle("Open DweckPaste when I log in", isOn: Binding(get: { login }, set: { on in
                try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                login = SMAppService.mainApp.status == .enabled
            }))
            HStack { Spacer(); Button("Done", action: done).keyboardShortcut(.defaultAction) }
        }
        .padding(28)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
        .onReceive(timer) { _ in allowed = Keyboard.canPaste }
    }

    private func item(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.title3).foregroundStyle(.tint).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).bold()
                Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
