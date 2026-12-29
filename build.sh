#!/bin/zsh
# Builds DweckPaste.app next to this script. "./build.sh test" makes a separate copy with its own settings.
set -e
cd "${0:a:h}"
name=DweckPaste; id=local.dweckpaste; mode=release
if [[ $1 == test ]]; then name=DweckPasteTest; id=local.dweckpaste.test; mode=debug; fi
swift build -c $mode --product DweckPaste
if [[ ! -f AppIcon.icns ]]; then
  tmp=$(mktemp -d)/AppIcon.iconset; mkdir -p "$tmp"
  swift icon.swift "$tmp"
  iconutil -c icns "$tmp" -o AppIcon.icns
fi
app=$name.app
mkdir -p $app/Contents/{MacOS,Resources}
cp .build/$mode/DweckPaste $app/Contents/MacOS/DweckPaste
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
<key>CFBundleShortVersionString</key><string>1.2</string>
<key>CFBundleVersion</key><string>3</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force --sign - $app
echo "Built $PWD/$app"
