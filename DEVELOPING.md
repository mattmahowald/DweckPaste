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
- Try the updater: `./build.sh test`, then `open -n --env DWECK_UPDATE_FROM=0.1.0 DweckPasteTest.app` looks for updates as if it were 0.1.0, and shows the dot and the menu item. A test build never installs one. Add `--env DWECK_UPDATE_SHOTS=<folder>` to draw the icon, the menu and what Check for Updates says there. To run a real install without touching anything installed, copy any app to a scratch folder and `open -n --env DWECK_UPDATE_TEST=<that copy> --stdout result.txt DweckPasteTest.app`: it downloads the newest release, checks it, and puts it over the copy.
- Don't run the binary inside the app directly: macOS 26 can then tie its menu bar icon to the app you ran it from, and hide it.
- History is saved in `~/Library/Application Support/DweckPaste/history.db`.

`Sources/PasteCore` reads and writes formats, keeps the history and decides what goes on the clipboard. `Sources/DweckPaste` is the menu bar app.

## Design system

The look is called Native teal: stock macOS, with the logo's teal where the system would use blue. There is a browsable reference with every token, component and screen at <https://claude.ai/artifact/KK6BcdPAG9fNUJgYqR8dP9> (private to its owner until shared).

- `Sources/DweckPaste/Theme.swift` holds every color, font, gap, corner and motion, and the shared pieces (`Keycap`, `KeyHint`, `SearchWell`, `WellButton`, `PickBadge`, `Glass`, `.cardChrome`, `.textWell`). A view that needs a color, font, gap or corner the theme doesn't have gets a new token there. Sizes that belong to one layout stay in that view.
- The teal is the app's accent color, in `Assets.xcassets/AccentColor.colorset`, so macOS paints switches, focus rings and default buttons with it, and a person's own accent color in System Settings still wins. `Theme.Colors.brand` is the teal that never changes. `icon.swift` uses the same teal; change them together.
- `build.sh` compiles the asset catalog into `Assets.car` when it is missing or the colors have changed since (it keeps their checksum in `Assets.car.sha256`). That step needs Xcode, so `Assets.car` is kept in the repository for Macs with only the Command Line Tools.
- Floating panels sit on glass (`Glass.panel`): Liquid Glass on macOS 26 and later, the popover material before that.
- See every surface, light and dark, without putting it on screen: `./build.sh test`, then `open -g --env DWECK_GALLERY=<folder> DweckPasteTest.app`. Glass can't be drawn off screen, so `open --env DWECK_GLASS=<folder> DweckPasteTest.app` shows the panels over a made-up backdrop and photographs them (add `--env DWECK_DARK=1` for dark).
- The README's pictures keep their names when redrawn, so a pull request shows each one before and after.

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

## Website

`site/` is <https://dweckpaste.app>: plain HTML, CSS and a little JavaScript, with no build step. The top strip and footer are repeated in each page, so change them in all four. To look at it, serve the folder, for example `python3 -m http.server --directory site`.

- The page can be seen as it was copied (⌘Z) or pasted (⌘V). That is the `raw` class on `<html>`, and `assets/site.css` holds both looks.
- The demos use made-up copies and never read the clipboard. Keep it that way: the privacy page says so.
- The site makes claims about privacy, shortcuts and formatting. When the app changes one of those, change the README and the site too.
- `.github/workflows/site.yml` publishes the folder to GitHub Pages when it changes on `main`. It is separate from releases, and the app's updater doesn't use the site.
- Visitors reach the site through Cloudflare's proxy, which provides the HTTPS certificate. The DNS records for `dweckpaste.app` and `www` are proxied, encryption is set to Full, and Always Use HTTPS is on. Don't set encryption to Full (strict) or turn the proxy off unless GitHub has issued its own certificate for the domain, or the site stops opening. The privacy page mentions Cloudflare, so change it too if this changes.
- Cloudflare caches `site.css` and `site.js` for four hours, so the workflow adds a version to their addresses on each deploy. Give any other file a new name when you replace it, or purge it in Cloudflare.
- The custom domain is set under Settings > Pages. GitHub ignores a `CNAME` file when a workflow publishes the site, so there isn't one.
- The fonts are Figtree and JetBrains Mono, under the SIL Open Font License. Their licenses are beside them.
