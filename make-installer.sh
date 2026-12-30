#!/bin/zsh
# Makes DweckPaste.dmg, for Apple silicon and Intel Macs, signed and notarized so it opens without a warning.
# DEVELOPING.md says how to set up the certificate and the notary login it needs.
set -e
cd "${0:a:h}"
source ./signing.sh
name=DweckPaste
# Check both before the slow part.
cert=$(developer_id)
[[ -n $cert ]] || { echo "No Developer ID Application certificate for team $team in the keychain. See DEVELOPING.md."; exit 1; }
xcrun notarytool history $notary_login > /dev/null || { echo "The notary login \"$notary_profile\" didn't work. See DEVELOPING.md."; exit 1; }
work=$(mktemp -d)
mount=""
cleanup() { [[ -n $mount ]] && hdiutil detach "$mount" -quiet -force || true; rm -rf "$work"; }
trap cleanup EXIT

disk() {
  hdiutil "$@" > "$work/hdiutil.log" 2>&1 && return 0
  echo "hdiutil $1 failed:"; cat "$work/hdiutil.log"
  echo "If security software on this Mac ejects disk images, ask whoever manages it, or build on another Mac."
  return 1
}

./build.sh universal "$work/disk"
ln -s /Applications "$work/disk/Applications"
mkdir "$work/disk/.background"
swift installer/background.swift "$work/disk/.background/background.png"

disk create -ov -volname $name -srcfolder "$work/disk" -fs HFS+ -format UDRW "$work/rw.dmg"
disk attach "$work/rw.dmg" -noautoopen -nobrowse -mountrandom "$work"
mount=$(awk -F'\t' '/Apple_HFS/ {print $3}' "$work/hdiutil.log")
# Arranging the window needs permission to control Finder. Without it the DMG still works, just plainly.
if ! osascript installer/layout.applescript "$mount" 2>"$work/layout.log"; then
  echo "Note: Finder didn't arrange the window: $(<$work/layout.log)"
fi
sync
disk detach "$mount"; mount=""
disk convert "$work/rw.dmg" -ov -format UDZO -imagekey zlib-level=9 -o "$work/$name.dmg"

codesign --sign "$cert" --timestamp "$work/$name.dmg"
echo "Sending to Apple's notary service. This usually takes a few minutes."
xcrun notarytool submit "$work/$name.dmg" $notary_login --wait
# Fails if Apple turned it down. "xcrun notarytool log <id> --keychain-profile DweckPaste" says why.
xcrun stapler staple "$work/$name.dmg"
spctl --assess --type open --context context:primary-signature --verbose "$work/$name.dmg"
mv -f "$work/$name.dmg" $name.dmg
echo "Made $PWD/$name.dmg ($(du -h $name.dmg | cut -f1 | tr -d ' '))"
