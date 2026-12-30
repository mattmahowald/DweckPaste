# Developing DweckPaste

- Build: `./build.sh` (needs Apple's Command Line Tools), which makes `DweckPaste.app`.
- Make the installer: `./make-installer.sh` makes `DweckPaste.dmg` for Apple silicon and Intel. It signs the DMG and has Apple notarize it, so it needs the two things below. Security software that blocks disk images will stop it.
- The version comes from the newest `v*` tag. To build one that isn't tagged yet, set it: `DWECK_VERSION=0.2.0 ./make-installer.sh`. Versions follow [semver](https://semver.org) and stay at 0.x while DweckPaste is in beta.
- Builds are signed with the Developer ID Application certificate of the team in `signing.sh`, when the keychain has one. It keeps the Accessibility permission across updates. Without it, macOS asks again after each build, and the installer can't be made. To create it: Xcode > Settings > Accounts, choose the team, Manage Certificates, +, Developer ID Application. Keep its private key private, and out of this repository.
- The installer also needs a notary login in the keychain, once per Mac. Make an app-specific password at [account.apple.com](https://account.apple.com), then run `xcrun notarytool store-credentials DweckPaste --team-id 5B9BN45Z4V` and leave the first question (the API key path) blank.
- Check: `swift run PasteCheck`. For the app: `./build.sh test`, then `open --env DWECK_SELFTEST=<folder for screenshots> --stdout results.txt DweckPasteTest.app`. It uses its own clipboard. Don't click elsewhere while it runs, because that closes the panels it is checking.
- Look at the settings window without putting it on screen: `./build.sh test`, then `open -g --env DWECK_SETTINGS=<folder> DweckPasteTest.app` draws every pane there, light and dark.
- Redraw the README's pictures: `./build.sh test`, then `open --env DWECK_PICTURES="$PWD/docs" DweckPasteTest.app`. They use made-up content.
- Don't run the binary inside the app directly: macOS 26 can then tie its menu bar icon to the app you ran it from, and hide it.
- History is saved in `~/Library/Application Support/DweckPaste/history.db`.

`Sources/PasteCore` reads and writes formats, keeps the history and decides what goes on the clipboard. `Sources/DweckPaste` is the menu bar app.

## Windows

The Windows version is in `windows/`, in C# on .NET 10 with WPF. It can't be built on a Mac, so `.github/workflows/windows.yml` is where it is built and checked, on every pull request that touches `windows/`. It has no part in the Mac release.

- On a PC with the .NET 10 SDK, from `windows/`: `dotnet build DweckPaste.slnx -c Release`, then `dotnet test --solution DweckPaste.slnx -c Release --no-build`. The tests in `tests/DweckPaste.Windows.Tests` use the real clipboard, keyboard and registry, so don't copy or type while they run.
- Make a build to hand to someone: `dotnet publish src/DweckPaste.Desktop/DweckPaste.Desktop.csproj -c Release -r win-x64 --self-contained true -o publish`. The workflow keeps the same folder as the `DweckPaste-windows-x64` artifact. It is not signed.
- Look at every window without using the app: `publish\DweckPaste.exe --showcase <folder>` draws the cards, the list, each settings pane and the other windows there, light and dark, with made-up content, and writes `report.txt` beside them. The workflow keeps them as the `screenshots` artifact.
- `src/DweckPaste.Core` is the port of `Sources/PasteCore` and knows nothing of Windows. `src/DweckPaste.Windows` is the clipboard, the app in front, the keyboard, text in pictures, the key and starting at sign-in. `src/DweckPaste.Desktop` is the notification area app. The Mac code is the specification: `tests/DweckPaste.Core.Tests` is `Sources/PasteCheck` carried over, and a test says so where Windows is meant to differ.
- The folder is `DweckPaste.Desktop` and not `DweckPaste.App` because `.gitignore` leaves out `DweckPaste.app/`, and on a Mac that matches either spelling.
- Settings are in `%APPDATA%\DweckPaste\settings.json`. History is in `%LOCALAPPDATA%\DweckPaste\history.encrypted`, an SQLite file encrypted by SQLite3 Multiple Ciphers. Its key is in `history.key` beside it, protected by Windows for the signed-in account (DPAPI), so the two files are no use on another PC or to another account. The Mac and Windows files can't read each other.
- A program is known by its file name without `.exe`, in lower case, such as `winword`. That is what the formatting rules and the ignored apps are keyed by.
- What the runner can't show is listed in the pull request that added the port: pasting into desktop Word and Outlook, the keyboard hook under real typing, antivirus and SmartScreen, and the look on a real display.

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
