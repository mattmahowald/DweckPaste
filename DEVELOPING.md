# Developing DweckPaste

- Build: `./build.sh` (needs Apple's Command Line Tools), which makes `DweckPaste.app`.
- Make the installer: `./make-installer.sh` makes `DweckPaste.dmg` for Apple silicon and Intel. It signs the DMG and has Apple notarize it, so it needs the two things below. Security software that blocks disk images will stop it.
- The version comes from the newest `v*` tag. To build one that isn't tagged yet, set it: `DWECK_VERSION=0.2.0 ./make-installer.sh`. Versions follow [semver](https://semver.org) and stay at 0.x while DweckPaste is in beta.
- Builds are signed with the Developer ID Application certificate of the team in `signing.sh`, when the keychain has one. It keeps the Accessibility permission across updates. Without it, macOS asks again after each build, and the installer can't be made. To create it: Xcode > Settings > Accounts, choose the team, Manage Certificates, +, Developer ID Application. Keep its private key private, and out of this repository.
- The installer also needs a notary login in the keychain, once per Mac. Make an app-specific password at [account.apple.com](https://account.apple.com), then run `xcrun notarytool store-credentials DweckPaste --team-id 5B9BN45Z4V` and leave the first question (the API key path) blank.
- Run the release checks with `swift run PasteCheck` and `DWECK_SELFTEST="" swift run DweckPaste`. The second command runs the shortcut and paste tests without opening panels. Both commands return a nonzero status on failure.
- To exercise the windows, run `./build.sh test`, then `mkdir -p .screenshots` and `open -gnW --env DWECK_SELFTEST="$PWD/.screenshots" --stdout "$PWD/.screenshots/results.txt" DweckPasteTest.app`. Check the final pass and failure counts in the log because `open` does not forward the app’s exit status. Avoid clicking elsewhere during the run. The tests use isolated preferences, in-memory history, a private clipboard, simulated shortcuts and local preview data.
- Look at the settings window without putting it on screen: `./build.sh test`, then `open -g --env DWECK_SETTINGS=<folder> DweckPasteTest.app` draws every pane there, light and dark.
- Redraw the README's pictures: `./build.sh test`, then `open --env DWECK_PICTURES="$PWD/docs" DweckPasteTest.app`. They use made-up content.
- Don't run the binary inside the app directly: macOS 26 can then tie its menu bar icon to the app you ran it from, and hide it.
- History is saved in `~/Library/Application Support/DweckPaste/history.db`.

`Sources/PasteCore` reads and writes formats, keeps the history and decides what goes on the clipboard. `Sources/DweckPaste` is the menu bar app.

## Releasing

Push a tag from `main`, such as `git tag v0.2.0 && git push origin v0.2.0`. `.github/workflows/release.yml` then runs the checks, makes the signed and notarized DMG, and publishes it as the latest release, with notes GitHub writes from the merged pull requests. If a run fails before publishing, fix the cause and re-run it from the Actions tab. Never move a tag that has been published.

It needs these secrets, under Settings > Secrets and variables > Actions:

| Secret | What it is |
|---|---|
| `CERTIFICATE_P12` | The Developer ID Application certificate with its private key, exported from Keychain Access (login > My Certificates) as a .p12, in base64 |
| `CERTIFICATE_PASSWORD` | The password chosen for that .p12 |
| `NOTARY_KEY` | The contents of the .p8 of an App Store Connect team API key with the Developer role |
| `NOTARY_KEY_ID` | That key's ID |
| `NOTARY_ISSUER` | The issuer ID shown above the list of keys |

The certificate expires on January 28, 2028. Replace the first two secrets before then. Versions already released keep working.
