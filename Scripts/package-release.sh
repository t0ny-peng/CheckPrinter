#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../dist"
app=CheckPrinter.app
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
[[ "$version" =~ ^[0-9]+[.][0-9]+([.][0-9]+)?$ ]]
if [[ -n "${1:-}" && "$version" != "$1" ]]; then
    echo "App version does not match release tag" >&2
    exit 1
fi
arch=$(uname -m)
test "$(lipo -archs "$app/Contents/MacOS/CheckPrinter")" = "$arch"
codesign --verify --deep --strict "$app"

# Package only app files, without Finder metadata, extra attributes or user IDs.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
archive="CheckPrinter-$version-macOS-$arch.zip"
zip -q -X "$tmp/$archive" "$app/Contents/"{Info.plist,MacOS/CheckPrinter,Resources/CheckPrinter.icns,_CodeSignature/CodeResources}
(
    cd "$tmp"
    unzip -q "$archive"
    test -x "$app/Contents/MacOS/CheckPrinter"
    codesign --verify --deep --strict "$app"
    shasum -a 256 "$archive" > "$archive.sha256"
)
mv "$tmp/$archive" "$tmp/$archive.sha256" .
shasum -a 256 -c "$archive.sha256"
