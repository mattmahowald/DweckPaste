import ServiceManagement
import SwiftUI

/// Shown once. The app has no Dock icon, so a first launch would otherwise look like nothing happened.
struct WelcomeView: View {
    let done: () -> Void
    @State private var allowed = Keyboard.canPaste
    @State private var login = SMAppService.mainApp.status == .enabled
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: Theme.Space.xxl) {
            VStack(spacing: Theme.Space.sm) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84).accessibilityHidden(true)
                Text("DweckPaste is running").font(Theme.Fonts.hero)
                HStack(spacing: Theme.Space.xs) {
                    Text("Look for this icon at the top of your screen:")
                    Image(systemName: "list.bullet.clipboard").accessibilityLabel("clipboard with a list")
                }
                .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                item("doc.on.clipboard", "Copy and paste as usual", "Bullets and formatting from Claude or the web turn into real lists in Word and other apps.")
                item("clock.arrow.circlepath", "Paste something you copied earlier", "Click the icon to see your recent copies\(Shortcut.saved(Key.shortcut).map { ", or press \($0.label)" } ?? "").")
                item("lock.shield", "Your copies stay on this Mac", "They’re saved here so you can find them later. You can turn that off in Settings.")
            }
            .padding(.horizontal, Theme.Space.lg)
            GroupBox {
                VStack(spacing: Theme.Space.md) {
                    HStack {
                        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                            Text("Let DweckPaste paste for you")
                            Text(allowed ? "Allowed." : "Turn on DweckPaste in the list that opens. Without this, you press ⌘V yourself after choosing an item.")
                                .font(Theme.Fonts.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: Theme.Space.lg)
                        if allowed {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.Colors.success).font(Theme.Fonts.title)
                                .accessibilityHidden(true).transition(.scale.combined(with: .opacity))
                        } else { Button("Allow…") { Keyboard.openPermission() } }
                    }
                    Divider()
                    Toggle(isOn: Binding(get: { login }, set: { on in
                        try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                        login = SMAppService.mainApp.status == .enabled
                    })) { Text("Open DweckPaste when I log in").frame(maxWidth: .infinity, alignment: .leading) }
                        .toggleStyle(.switch).controlSize(.small)
                }
                .padding(Theme.Space.sm)
            }
            Button(action: done) { Text("Done").frame(maxWidth: 220) }
                .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, Theme.Space.xxl).padding(.top, Theme.Space.xl).padding(.bottom, Theme.Space.xxl)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
        .motion(Theme.Motion.appear, value: allowed)
        .onReceive(timer) { _ in allowed = Keyboard.canPaste }
    }

    /// One thing the app does, the way macOS introduces a new feature: a symbol in the brand color, a name, a line about it.
    private func item(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.lg) {
            Image(systemName: icon).font(Theme.Fonts.feature).symbolRenderingMode(.hierarchical).foregroundStyle(Theme.Colors.brand).frame(width: 40).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(title).font(Theme.Fonts.headline)
                Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
