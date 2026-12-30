# Developing DweckPaste

- Build: `./build.sh` (needs Apple's Command Line Tools), which makes `DweckPaste.app`.
- Make the installer: `./make-installer.sh` makes `DweckPaste.dmg` for Apple silicon and Intel. It signs the DMG and has Apple notarize it, so it needs the two things below. Security software that blocks disk images will stop it.
- The version comes from the newest `v*` tag. To build one that isn't tagged yet, set it: `DWECK_VERSION=0.2.0 ./make-installer.sh`. Versions follow [semver](https://semver.org) and stay at 0.x while DweckPaste is in beta.
- Builds are signed with the Developer ID Application certificate of the team in `signing.sh`, when the keychain has one. It keeps the Accessibility permission across updates. Without it, macOS asks again after each build, and the installer can't be made. To create it: Xcode > Settings > Accounts, choose the team, Manage Certificates, +, Developer ID Application. Keep its private key private, and out of this repository.
- The installer also needs a notary login in the keychain, once per Mac. Make an app-specific password at [account.apple.com](https://account.apple.com), then run `xcrun notarytool store-credentials DweckPaste --team-id 5B9BN45Z4V` and leave the first question (the API key path) blank.
- Check: `swift run PasteCheck`. For the app: `./build.sh test`, then `open --env DWECK_SELFTEST=<folder for screenshots> --stdout results.txt DweckPasteTest.app`. It uses its own clipboard. Don't click elsewhere while it runs, because that closes the panels it is checking.
- Look at the settings window without putting it on screen: `./build.sh test`, then `open -g --env DWECK_SETTINGS=<folder> DweckPasteTest.app` draws every pane there, light and dark.
- Redraw the README's pictures: `./build.sh test`, then `open --env DWECK_PICTURES="$PWD/docs" DweckPasteTest.app`. They use made-up content.
- Try the updater: `./build.sh test`, then `open -n --env DWECK_UPDATE_FROM=0.1.0 DweckPasteTest.app` looks for updates as if it were 0.1.0, and shows the dot and the menu item. A test build never installs one. Add `--env DWECK_UPDATE_SHOTS=<folder>` to draw the icon, the menu and what Check for Updates says there. To run a real install without touching anything installed, copy any app to a scratch folder and `open -n --env DWECK_UPDATE_TEST=<that copy> --stdout result.txt DweckPasteTest.app`: it downloads the newest release, checks it, and puts it over the copy.
- Don't run the binary inside the app directly: macOS 26 can then tie its menu bar icon to the app you ran it from, and hide it.
- History is saved in `~/Library/Application Support/DweckPaste/history.encrypted`. It is an SQLite file cut into 4,096-byte blocks, each stored as a 12-byte nonce, the ciphertext and a 16-byte tag (AES-GCM, with the block's number as extra data). The 256-bit key is a generic password in the login Keychain, named after the bundle identifier. A file that won't open is renamed to `history.encrypted.unreadable-…` and kept; with its key back, renaming it to `history.encrypted` restores it.
- The Keychain lets the build that saved the key read it without asking, and recognises later builds by their signature. So a build signed with the same certificate should read it silently, while an unsigned build gets macOS's "wants to use your confidential information" dialog after every rebuild. The self-test uses a temporary folder and a key in memory, so it never meets that dialog.

`Sources/PasteCore` reads and writes formats, keeps the history and decides what goes on the clipboard. `Sources/DweckPaste` is the menu bar app.

## Releasing

Push a tag from `main`, such as `git tag v0.2.0 && git push origin v0.2.0`. `.github/workflows/release.yml` then runs the checks, makes the signed and notarized DMG, and publishes it as the latest release, with notes GitHub writes from the merged pull requests. If a run fails before publishing, fix the cause and re-run it from the Actions tab. Never move a tag that has been published.

Installed copies update themselves from that release (`Sources/DweckPaste/Updater.swift`), so these have to stay as they are:

- The release's file is named `DweckPaste.dmg`, and the app inside it `DweckPaste.app`. A release without that file is ignored.
- The tag is `v` and three numbers. The app compares it with its own version, and only installs a higher one.
- The app is signed with the Developer ID certificate of the team in `signing.sh`, with the identifier `local.dweckpaste`, and is notarized. The updater refuses anything else, so a change of team or identifier needs a release that knows both, before the change. The team is also written in `Updater.swift`.
- Prereleases and drafts are never offered.

It needs these secrets, under Settings > Secrets and variables > Actions:

| Secret | What it is |
|---|---|
| `CERTIFICATE_P12` | The Developer ID Application certificate with its private key, exported from Keychain Access (login > My Certificates) as a .p12, in base64 |
| `CERTIFICATE_PASSWORD` | The password chosen for that .p12 |
| `NOTARY_KEY` | The contents of the .p8 of an App Store Connect team API key with the Developer role |
| `NOTARY_KEY_ID` | That key's ID |
| `NOTARY_ISSUER` | The issuer ID shown above the list of keys |

The certificate expires on January 28, 2028. Replace the first two secrets before then. Versions already released keep working.
