#!/bin/zsh
# Makes DweckPaste.dmg, for Apple silicon and Intel Macs. Needs only Apple's Command Line Tools.
set -e
cd "${0:a:h}"
name=DweckPaste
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
cp installer/how-to-open.txt "$work/disk/If macOS blocks DweckPaste.txt"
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
mv -f "$work/$name.dmg" $name.dmg
echo "Made $PWD/$name.dmg ($(du -h $name.dmg | cut -f1 | tr -d ' '))"
