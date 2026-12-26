#!/bin/bash
# Runs the test app without touching the user's accounts and settings: isolated.sh <name> <home folder> <app> <arguments...>
# CFFIXED_USER_HOME moves files such as the accounts, but NOT the settings: those follow the bundle id. So every run gets its own copy
# of the app with its own id.
set -uo pipefail
name=$1; home=$2; app=$3; shift 3
id="local.consoleshift-test-$name"; copy="$home/Test.app"
mkdir -p "$home/Movies"; rm -rf "$copy"; cp -R "$app" "$copy"
plutil -replace CFBundleIdentifier -string "$id" "$copy/Contents/Info.plist"
codesign --force -s - "$copy" 2>/dev/null
CFFIXED_USER_HOME="$home" "$copy/Contents/MacOS/ConsoleShift" "$@"
code=$?
defaults delete "$id" >/dev/null 2>&1
rm -rf "$copy" "$HOME/Library/Preferences/$id.plist"
exit $code
