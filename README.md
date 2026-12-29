# DweckPaste

A Mac menu bar app. When you switch to an app, it rewrites what you copied into the format that app pastes best. In Word, Markdown or web bullets become real Word lists in the document's own styles.

It also keeps a clipboard history of text, links, colors, pictures and files. There are two ways in, and you can change both shortcuts.

**⌘V, the simple list.** A quick press pastes as usual. Keep ⌘ held to see your history, tap V to go further back, and let go to paste. Press Esc to get out, or tap F to search: you can then let go, type, and press Return.

**⇧⌘V, the cards.**

- Tap the shortcut and type to search, or use the arrow keys. Return pastes, ⇧Return pastes plain text, ⌥Return only copies, and ⌘1 to ⌘9 paste by number.
- Or keep ⇧⌘ held, tap V to move along, and let go to paste.
- Space previews, ⌥P pins an item to the front, ⌘Delete removes it, Esc closes.
- Option-click the menu bar icon to pause the history. Add Shift to skip only the next copy.

Nothing is dropped from the history unless you set a limit. Passwords are different: a copy marked as a password shows only as "Password", stays in memory, and disappears after one paste or 5 minutes. A password copied from an ordinary note or web page looks like any other text, so it is kept.

## Install

You need macOS 14 or later, on any Mac.

1. **[Download DweckPaste](https://github.com/mattmahowald/DweckPaste/releases/latest/download/DweckPaste.dmg)** and open the downloaded file.
2. Drag DweckPaste onto Applications, then open it from your Applications folder.
3. macOS will warn that it can't check the app, because DweckPaste isn't registered with Apple. Click **Done**, not Move to Trash.
4. Open **System Settings > Privacy & Security**, scroll down to **Security**, and click **Open Anyway** next to DweckPaste. Confirm with your password or Touch ID.

DweckPaste appears as a clipboard icon at the top of your screen, and a welcome window shows you how it works.

**Letting it paste for you:** choosing an old copy can paste it straight away if you turn on DweckPaste in **System Settings > Privacy & Security > Accessibility**. Without that, press ⌘V yourself.

**Updating:** quit DweckPaste, then repeat the steps above and choose Replace. Your history and settings are kept. If pasting from history stops working, remove DweckPaste from the Accessibility list and add it again.

**Removing it:** quit DweckPaste and drag it to the Trash. To delete your history too, delete the folder `~/Library/Application Support/DweckPaste`.

## For developers

- Build: `./build.sh` (needs Apple's Command Line Tools), which makes `DweckPaste.app`.
- Make the installer: `./make-installer.sh` makes `DweckPaste.dmg` for Apple silicon and Intel. The version number is in `build.sh`. Versions follow [semver](https://semver.org) and stay at 0.x while DweckPaste is in beta. Raise `CFBundleVersion` with each one too.
- Builds are signed with a certificate named "DweckPaste Signing" when the keychain has one. It keeps the Accessibility permission across updates. Keep its private key private, and out of this repository.
- Check: `swift run PasteCheck`. For the bar and menu: `./build.sh test`, then `open --env DWECK_SELFTEST=<folder for screenshots> --stdout results.txt DweckPasteTest.app`. Don't run the binary inside the app directly: macOS 26 can then tie its menu bar icon to the app you ran it from, and hide it. It uses its own clipboard.
- History is saved unencrypted in `~/Library/Application Support/DweckPaste/history.db`, readable only by you. The only thing that uses the network is link previews: showing a link's card visits its site once for a title and picture. Turn that off in Settings.
- Copies marked as passwords are never converted or written to disk. Files, pictures and copies from Office apps are never converted.
- Pasting for you needs the Accessibility permission. The app is signed ad hoc, so macOS asks again after each new build.

Code: `Sources/PasteCore` reads and writes formats, keeps the history and decides what goes on the clipboard. `Sources/DweckPaste` is the menu bar app.
