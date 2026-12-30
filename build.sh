#!/bin/zsh
# Builds DweckPaste.app next to this script. "./build.sh test" makes a separate copy with its own settings.
# "./build.sh universal <folder>" makes one for Apple silicon and Intel in that folder.
set -e
cd "${0:a:h}"
source ./signing.sh
name=DweckPaste; id=local.dweckpaste; mode=release
if [[ $1 == test ]]; then name=DweckPasteTest; id=local.dweckpaste.test; mode=debug; fi
# The version is the newest release tag. DWECK_VERSION says otherwise, for a version that isn't tagged yet.
version=${DWECK_VERSION:-$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null || echo 0.0.0)}
version=${version#v}
[[ $version =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || { echo "\"$version\" isn't a version like 0.2.0."; exit 1; }
# macOS wants a second number that goes up with every version: 0.2.0 is 2000, 1.2.3 is 1002003.
n=(${(s:.:)version}); number=$((n[1] * 1000000 + n[2] * 1000 + n[3]))
out=.
if [[ $1 == universal ]]; then
  out=$2
  # Building both at once needs Xcode, so build each and join them.
  for a in arm64 x86_64; do swift build -c release --product DweckPaste --triple $a-apple-macosx14.0 --scratch-path .build/$a; done
  bin=.build/DweckPaste-universal
  lipo -create .build/{arm64,x86_64}/release/DweckPaste -output $bin
else
  swift build -c $mode --product DweckPaste
  bin=.build/$mode/DweckPaste
fi
if [[ ! -f AppIcon.icns ]]; then
  tmp=$(mktemp -d)/AppIcon.iconset; mkdir -p "$tmp"
  swift icon.swift "$tmp"
  iconutil -c icns "$tmp" -o AppIcon.icns
fi
app=$out/$name.app
mkdir -p "$app"/Contents/{MacOS,Resources}
cp $bin $app/Contents/MacOS/DweckPaste
cp AppIcon.icns $app/Contents/Resources/
cat > $app/Contents/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$id</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundleExecutable</key><string>DweckPaste</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$number</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSDesktopFolderUsageDescription</key><string>$name shows a small preview of the files you copy from your Desktop. It only looks at them, and never changes or sends them. Without this, copied files show their icon instead.</string>
<key>NSDocumentsFolderUsageDescription</key><string>$name shows a small preview of the files you copy from your Documents folder. It only looks at them, and never changes or sends them. Without this, copied files show their icon instead.</string>
<key>NSDownloadsFolderUsageDescription</key><string>$name shows a small preview of the files you copy from your Downloads folder. It only looks at them, and never changes or sends them. Without this, copied files show their icon instead.</string>
<key>NSRemovableVolumesUsageDescription</key><string>$name shows a small preview of the files you copy from a removable disk. It only looks at them, and never changes or sends them. Without this, copied files show their icon instead.</string>
<key>NSNetworkVolumesUsageDescription</key><string>$name shows a small preview of the files you copy from a network disk. It only looks at them, and never changes or sends them. Without this, copied files show their icon instead.</string>
</dict></plist>
P
# A lasting certificate lets macOS see each update as the same app, so it keeps its Accessibility permission.
# Without one the build still works, but the permission has to be given again every time.
cert=$(developer_id)
[[ -n $cert ]] || { echo "No Developer ID certificate for team $team here, so this build is unsigned."; cert=-; }
# Apple only notarizes apps with the hardened runtime and a timestamp. The timestamp needs the internet, so other builds skip it.
stamp=--timestamp=none
[[ $1 == universal && $cert != - ]] && stamp=--timestamp
codesign --force --options runtime $stamp --sign "$cert" $app
echo "Built ${app:a} $version"
