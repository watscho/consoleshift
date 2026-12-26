#!/bin/bash
# Makes dist/ConsoleShift.dmg: the app, a shortcut to Applications and the first steps. The file for a GitHub release. Used by make dmg
set -euo pipefail
cd "$(dirname "$0")/.."
N=ConsoleShift; D=build/dmg
V=$(plutil -extract CFBundleShortVersionString raw "$1/Contents/Info.plist")
rm -rf "$D"; mkdir -p "$D/files" "$D/check" dist
ditto "$1" "$D/files/$N.app"
ln -s /Applications "$D/files/Applications"
sed -e 's/^# //' -e 's/\*\*//g' -e 's/`//g' docs/first-launch.md >"$D/files/READ ME FIRST.txt" # opens in TextEdit
xattr -cr "$D/files"
hdiutil create -quiet -ov -volname "$N $V" -srcfolder "$D/files" -fs HFS+ -format UDZO "$D/$N.dmg"

hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$D/check" "$D/$N.dmg"
trap 'hdiutil detach -quiet "$D/check" || true' EXIT
codesign --verify --deep --strict "$D/check/$N.app"
diff -r "$1" "$D/check/$N.app"
hdiutil detach -quiet "$D/check"; trap - EXIT
mv -f "$D/$N.dmg" dist/; rm -rf "$D"
echo "Ready: dist/$N.dmg, version $V"
shasum -a 256 "dist/$N.dmg"
