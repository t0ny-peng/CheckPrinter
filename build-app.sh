#!/bin/zsh
set -eu
cd "$0:A:h"
./swift-local build -c release --product CheckPrinter
app="dist/CheckPrinter.app"
mkdir -p "$app/Contents/"{MacOS,Resources} .build/CheckPrinter.iconset
swift -module-cache-path .build/cache Scripts/Icon.swift
iconutil -c icns .build/CheckPrinter.iconset -o "$app/Contents/Resources/CheckPrinter.icns"
# Replace the file rather than truncating a running binary with unsaved checks.
cp .build/release/CheckPrinter "$app/Contents/MacOS/CheckPrinter.new"
mv -f "$app/Contents/MacOS/CheckPrinter.new" "$app/Contents/MacOS/CheckPrinter"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>CheckPrinter</string>
<key>CFBundleIdentifier</key><string>local.checkprinter.mac</string>
<key>CFBundleIconFile</key><string>CheckPrinter</string>
<key>CFBundleExecutable</key><string>CheckPrinter</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>10</string>
<key>CFBundleShortVersionString</key><string>1.5</string>
<key>CFBundleDevelopmentRegion</key><string>zh-Hans</string>
<key>CFBundleLocalizations</key><array><string>zh-Hans</string><string>en</string></array>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
codesign --force -s - "$app"
codesign --verify --deep --strict "$app"
echo "$PWD/$app"
