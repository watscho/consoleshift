#!/bin/bash
# Redraws the pictures in docs/images from the test app: make screenshots
# Uses made-up accounts and a drawn scene, so nothing personal gets into the repository. Needs ffmpeg (brew install ffmpeg).
set -euo pipefail
cd "$(dirname "$0")/.."
command -v ffmpeg >/dev/null || { echo "ffmpeg is missing. Run: brew install ffmpeg"; exit 1; }
APP="$PWD/build/test/ConsoleShift.app"
D="$PWD/build/screenshots"; rm -rf "$D"; mkdir -p "$D/accounts/Library/Application Support/local.ps5-view"

python3 - "$D/accounts/Library/Application Support/local.ps5-view/accounts.plist" <<'PY'
import plistlib, sys
def account(name, number, uid):
    return dict(uid=uid, name=name, account=number.to_bytes(8, "little"), regist_key=b"0" * 16, rp_key=b"0" * 16, target=1000100, host="127.0.0.1")
with open(sys.argv[1], "wb") as f:
    plistlib.dump([account("Living Room", 1234567890123456789, "A"), account("Guest", 1111111111111111111, "B")], f)
PY
swift scripts/scene.swift "$D/scene.png"
ffmpeg -v error -y -loop 1 -framerate 60 -t 1 -i "$D/scene.png" -vf format=yuv420p -c:v libx265 -preset ultrafast \
	-x265-params "aud=1:bframes=0:keyint=60:repeat-headers=1:log-level=none" -crf 20 -f hevc "$D/second.h265"
for _ in $(seq 25); do cat "$D/second.h265"; done >"$D/scene.h265"

shoot() { ./tests/isolated.sh "shot-$1" "$D/$1" "$APP" "${@:2}" >/dev/null 2>&1; }
shoot accounts --homeshot "$D/accounts.png" &
shoot pair --pairshot "$D/add-account.png" &
shoot keyboard --keytest "$PWD/tests/clips/count.h265" "$D/keyboard.png" &
shoot watching --rectest "$D/scene.h265" "$D/watching.png" clip mini -delay 0.3 &
wait
for p in accounts:accounts add-account:add-account keyboard:keyboard watching:watching-big; do
	sips -s format png -Z 1600 "$D/${p#*:}.png" --out "docs/images/${p%%:*}.png" >/dev/null
done
ls docs/images
