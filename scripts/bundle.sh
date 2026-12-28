#!/bin/bash
# Wraps the program into an app and signs it for this Mac: bundle.sh <program> <path/Name.app> [bundle id]
set -euo pipefail
cd "$(dirname "$0")/.."
A="$2/Contents"
rm -rf "$2"; mkdir -p "$A/MacOS" "$A/Resources/licenses"
cp "$1" "$A/MacOS/ConsoleShift"
cp resources/Info.plist "$A/Info.plist"
plutil -insert ConsoleShiftBuilt -date "$(date -u -r "$(stat -f %m "$1")" +%Y-%m-%dT%H:%M:%SZ)" "$A/Info.plist" # see thisBuild in Log.m
if [ -n "${3:-}" ]; then # the test app: its own settings, and files with keys must not open in it
	plutil -replace CFBundleIdentifier -string "$3" "$A/Info.plist"
	plutil -remove CFBundleDocumentTypes "$A/Info.plist"; plutil -remove UTExportedTypeDeclarations "$A/Info.plist"
fi
cp resources/AppIcon.icns "$A/Resources/"
cp resources/licenses/* "$A/Resources/licenses/"
cp LICENSE "$A/Resources/licenses/consoleshift-and-chiaki-ng.txt"
cp third_party/nanopb/LICENSE.txt "$A/Resources/licenses/nanopb.txt"
cp third_party/jerasure/License.txt "$A/Resources/licenses/jerasure.txt"
cp third_party/gf-complete/License.txt "$A/Resources/licenses/gf-complete.txt"
cp THIRD_PARTY.md "$A/Resources/licenses/"
xattr -cr "$2"
codesign --force -s - "$2" 2>/dev/null
codesign --verify --deep "$2"
