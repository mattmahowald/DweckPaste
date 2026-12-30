# Developing DweckPaste

- Build: `./build.sh` (needs Apple's Command Line Tools), which makes `DweckPaste.app`.
- Make the installer: `./make-installer.sh` makes `DweckPaste.dmg` for Apple silicon and Intel. Security software that blocks disk images will stop it.
- The version number is in `build.sh`. Versions follow [semver](https://semver.org) and stay at 0.x while DweckPaste is in beta. Raise `CFBundleVersion` with each one too.
- Publish it as a normal release, not a pre-release: the README's download link goes to the latest normal one.
- Builds are signed with a certificate named "DweckPaste Signing" when the keychain has one. It keeps the Accessibility permission across updates. Without it, macOS asks again after each build. Keep its private key private, and out of this repository.
- Check: `swift run PasteCheck`. For the app: `./build.sh test`, then `open --env DWECK_SELFTEST=<folder for screenshots> --stdout results.txt DweckPasteTest.app`. It uses its own clipboard. Don't click elsewhere while it runs, because that closes the panels it is checking.
- Redraw the README's pictures: `./build.sh test`, then `open --env DWECK_PICTURES="$PWD/docs" DweckPasteTest.app`. They use made-up content.
- Don't run the binary inside the app directly: macOS 26 can then tie its menu bar icon to the app you ran it from, and hide it.
- History is saved in `~/Library/Application Support/DweckPaste/history.encrypted`. It is an SQLite file cut into 4,096-byte blocks, each stored as a 12-byte nonce, the ciphertext and a 16-byte tag (AES-GCM, with the block's number as extra data). The 256-bit key is a generic password in the login Keychain, named after the bundle identifier. A file that won't open is renamed to `history.encrypted.unreadable-…` and kept; with its key back, renaming it to `history.encrypted` restores it.
- The Keychain lets the build that saved the key read it without asking, and recognises later builds by their signature. So a build signed with the same certificate should read it silently, while an unsigned build gets macOS's "wants to use your confidential information" dialog after every rebuild. The self-test uses a temporary folder and a key in memory, so it never meets that dialog.

`Sources/PasteCore` reads and writes formats, keeps the history and decides what goes on the clipboard. `Sources/DweckPaste` is the menu bar app.
