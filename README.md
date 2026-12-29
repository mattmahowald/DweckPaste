# DweckPaste

A Mac menu bar app. When you switch to an app, it rewrites what you copied into the format that app pastes best. In Word, Markdown or web bullets become real Word lists in the document's own styles.

It also keeps a clipboard history, with the same features as Jumpcut. Press ⌃⌥V, keep the modifier keys held, tap V to go back through older copies, and let go to paste. Press F while the panel is open, or choose Search History… in the menu, to search. Nothing is dropped from the history unless you set a limit.

- Build: `./build.sh` (needs Apple's Command Line Tools), which makes `DweckPaste.app`.
- Check: `swift run PasteCheck`. For the panel and menu: `./build.sh test`, then run the binary inside `DweckPasteTest.app` with `DWECK_SELFTEST=<folder for screenshots>`. It uses the real clipboard.
- History is saved unencrypted in `~/Library/Application Support/DweckPaste/history.db`, readable only by you. Nothing is sent anywhere.
- Copies marked as passwords are not kept or converted. Files, pictures and copies from Office apps are never converted.
- Pasting for you needs the Accessibility permission. The app is signed ad hoc, so macOS asks again after each new build.

Code: `Sources/PasteCore` reads and writes formats, keeps the history and decides what goes on the clipboard. `Sources/DweckPaste` is the menu bar app.
