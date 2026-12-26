#!/bin/bash
# Checks this Mac and installs the two libraries the build needs: make setup
set -uo pipefail
ok=1; say() { printf '%-9s %s\n' "$1" "$2"; }

[ "$(uname -m)" = arm64 ] && say ok "Apple silicon" || { say missing "A Mac with Apple silicon (M1 or newer) is needed"; ok=0; }
v=$(sw_vers -productVersion)
[ "${v%%.*}" -ge 26 ] && say ok "macOS $v" || { say missing "macOS 26 or newer is needed, this Mac has $v"; ok=0; }
if xcrun --find clang >/dev/null 2>&1; then say ok "Apple's command line tools"
else say missing "Apple's command line tools. Run: xcode-select --install"; ok=0; fi

BREW="${HOMEBREW_PREFIX:-/opt/homebrew}"
need=()
[ -f "$BREW/opt/openssl@3/lib/libcrypto.a" ] && say ok "OpenSSL 3" || need+=(openssl@3)
[ -f "$BREW/opt/opus/lib/libopus.a" ] && say ok "Opus" || need+=(opus)
if [ ${#need[@]} -gt 0 ]; then
	brew=$(command -v brew || echo "$BREW/bin/brew")
	if [ -x "$brew" ]; then
		echo "Installing with Homebrew: ${need[*]}"
		"$brew" install "${need[@]}" || ok=0
	else say missing "${need[*]}. Install Homebrew from https://brew.sh, then run make setup again"; ok=0; fi
fi
[ $ok = 1 ] && echo "Everything is ready. Next: make install" || { echo "Fix what is marked as missing and run make setup again."; exit 1; }
