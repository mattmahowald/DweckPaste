# Developing DweckPaste

- Build: `./build.sh` (needs Apple's Command Line Tools), which makes `DweckPaste.app`.
- Make the installer: `./make-installer.sh` makes `DweckPaste.dmg` for Apple silicon and Intel. Security software that blocks disk images will stop it.
- The version number is in `build.sh`. Versions follow [semver](https://semver.org) and stay at 0.x while DweckPaste is in beta. Raise `CFBundleVersion` with each one too.
- Publish it as a normal release, not a pre-release: the README's download link goes to the latest normal one.
- Builds are signed with a certificate named "DweckPaste Signing" when the keychain has one. It keeps the Accessibility permission across updates. Without it, macOS asks again after each build. Keep its private key private, and out of this repository.
- Check: `swift run PasteCheck`. For the app: `./build.sh test`, then `open --env DWECK_SELFTEST=<folder for screenshots> --stdout results.txt DweckPasteTest.app`. It uses its own clipboard. Don't click elsewhere while it runs, because that closes the panels it is checking.
- Look at the settings window without putting it on screen: `./build.sh test`, then `open -g --env DWECK_SETTINGS=<folder> DweckPasteTest.app` draws every pane there, light and dark.
- Redraw the README's pictures: `./build.sh test`, then `open --env DWECK_PICTURES="$PWD/docs" DweckPasteTest.app`. They use made-up content.
- Don't run the binary inside the app directly: macOS 26 can then tie its menu bar icon to the app you ran it from, and hide it.
- History is saved in `~/Library/Application Support/DweckPaste/history.db`.

`Sources/PasteCore` reads and writes formats, keeps the history and decides what goes on the clipboard. `Sources/DweckPaste` is the menu bar app.
