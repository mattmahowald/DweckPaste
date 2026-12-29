#!/bin/zsh
# Builds DweckPaste.app next to this script. "./build.sh test" makes a separate copy with its own settings.
# "./build.sh universal <folder>" makes one for Apple silicon and Intel in that folder.
set -e
cd "${0:a:h}"
name=DweckPaste; id=local.dweckpaste; mode=release
if [[ $1 == test ]]; then name=DweckPasteTest; id=local.dweckpaste.test; mode=debug; fi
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
<key>CFBundleShortVersionString</key><string>0.1.5</string>
<key>CFBundleVersion</key><string>7</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
# A lasting certificate lets macOS see each update as the same app, so it keeps its Accessibility permission.
# Without one the build still works, but the permission has to be given again every time.
cert="DweckPaste Signing"
security find-identity -p codesigning | grep -q "\"$cert\"" || { echo "No \"$cert\" certificate here, so this build is unsigned."; cert=-; }
codesign --force --sign "$cert" $app
echo "Built ${app:a}"
