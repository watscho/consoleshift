#!/bin/bash
# Makes dist/ConsoleShift-<version>.zip: the app together with its complete source code, as the AGPL requires. Used by make package
set -euo pipefail
cd "$(dirname "$0")/.."
V=$(plutil -extract CFBundleShortVersionString raw resources/Info.plist)
N="ConsoleShift-$V"; D=build/package
rm -rf "$D"; mkdir -p "$D/$N/source" "$D/check" dist
cp -R "$1" "$D/$N/"
rsync -a --exclude /build --exclude /dist --exclude .git --exclude .DS_Store ./ "$D/$N/source/"
cp docs/first-launch.md "$D/$N/READ ME FIRST.md"
xattr -cr "$D/$N"
(cd "$D" && rm -f "$N.zip" && ditto -c -k --norsrc --keepParent "$N" "$N.zip" && ditto -x -k "$N.zip" check)
codesign --verify --deep "$D/check/$N/ConsoleShift.app"
diff -r "$D/$N" "$D/check/$N"
mv "$D/$N.zip" dist/; rm -rf "$D"
echo "Ready: dist/$N.zip"
