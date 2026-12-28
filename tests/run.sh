#!/bin/bash
# Runs the self-tests: tests/run.sh <test app> [name of one test]
# No console, controller or permission is needed. Windows appear for up to two minutes; do not close them. With CONSOLESHIFT_QUIET=1 they are
# invisible and never take the focus, so somebody can go on using the Mac.
# With CONSOLESHIFT_VIRTUAL=1 they run one after another and may take longer, for the virtual Macs of GitHub. That takes 16 minutes.
# CONSOLESHIFT_PART=1/3 runs every third test, beginning with the first, so that three Macs can share them.
# Every test runs in its own copy of the app with its own settings and home folder, so your accounts are never touched.
set -uo pipefail
APP="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; ONLY="${2:-}"
HERE="$(cd "$(dirname "$0")" && pwd)"; CLIPS="$HERE/clips"
OUT="$(dirname "$HERE")/build/test/results"
rm -rf "$OUT"; mkdir -p "$OUT"
NAMES=(); PIDS=(); COUNT=0; PART=${CONSOLESHIFT_PART:-1/1}
# These watch the time or count frames. On a virtual Mac both are uneven, so there a failure is shown but proves nothing
TIMED=" keyboard playback report numbers auto cable air share delay sharp ultra "
[ "$(ioreg -n Root -d1 | grep -c '"CGSSessionScreenIsLocked"=Yes')" = 0 ] || echo "The screen is locked, so tests that count frames on it will fail."
! pmset -g | grep -Eq 'powermode +1$' || echo "Low Power Mode is on: macOS may show only every second frame, then the tests delay and sharp fail."

# start <name> <seconds allowed> <text that must be in the output> <arguments...>
start() {
	local name=$1 limit=$2 want=$3; shift 3
	[ -z "${CONSOLESHIFT_VIRTUAL:-}" ] || limit=$((limit * 2))
	[ -z "$ONLY" ] || [ "$ONLY" = "$name" ] || return 0
	[ $((COUNT++ % ${PART#*/})) = $((${PART%/*} - 1)) ] || return 0
	local dir="$OUT/$name"; mkdir -p "$dir"
	(
		"$HERE/isolated.sh" "$name" "$dir/home" "$APP" "$@" >"$dir/output.txt" 2>"$dir/errors.txt" & run=$!
		( sleep "$limit"; pkill -P $run ) 2>/dev/null & guard=$!
		wait $run; code=$?
		pkill -P $guard 2>/dev/null; kill $guard 2>/dev/null
		if [ $code -ne 0 ]; then { echo "exit code $code"; grep '^FAIL' "$dir/output.txt"; } >"$dir/failed"
		elif grep -q '^FAIL' "$dir/output.txt"; then grep '^FAIL' "$dir/output.txt" >"$dir/failed"
		elif ! grep -qF -- "$want" "$dir/output.txt"; then echo "missing in the output: $want" >"$dir/failed"
		fi
	) 2>/dev/null &
	NAMES+=("$name"); PIDS+=($!)
	[ -z "${CONSOLESHIFT_VIRTUAL:-}" ] || wait $!
}

start accounts   10 'saved 1, read back the same 1'  --listtest
start connect    20 'connect done'                   --connecttest
start losses     10 'losses ok'                      --losstest
start log        10 'log ok'                         --logtest
start side       20 'side ok'                        --sidetest
start psn        60 'psn ok'                         --psntest way
start psn-asleep 60 'psn ok'                         --psntest asleep
start online     60 'online done'                    --onlinetest list "$OUT/online.png"
start online-psn 90 'online done'                    --onlinetest psn "$OUT/online-psn.png"
start nickname   20 'window closed: searching 0'     --nicktest
start mouse      10 'mouse ok'                       --mousetest
start shortcuts  15 'shortcuts ok'                   --shortcuttest
start presets    20 'presets ok'                     --presettest "$OUT/presets.png"
start sound      20 'slider 0.35 -> 0.35'            --soundtest "$OUT/sound.png"
start home       20 'volume up: '                    --hometest "$OUT/home.png"
start keyboard   60 'keys done'                      --keytest "$CLIPS/count.h265" "$OUT/keyboard.png"
start controller 45 'end'                            --padtest "$CLIPS/count.h265" "$OUT/controller.png"
start playback   50 'playback ok'                         --selftest "$CLIPS/count.h265" 200 "$OUT/playback.png"
start timing     45 'timing ok'                      --timingtest "$CLIPS/count.h265"
start report     45 'report ok'                      --reporttest "$CLIPS/count.h265" "$OUT/report.csv"
start numbers    45 'numbers done'                   --numbertest "$CLIPS/count.h265" "$OUT/numbers.png"
wait # in two halves: with all of them at once, those above that count milliseconds failed on a busy Mac
start auto       50 'auto ok'                        --autotest "$CLIPS/count.h265" "$OUT/auto.png"
start recording  45 'after stop: Recording saved'    --rectest "$CLIPS/count.h265" "$OUT/recording.png" clip mini -delay 0.3
start hdr        45 'after stop: Recording saved'    --rectest "$CLIPS/ramp.h265" "$OUT/hdr.png" hdr -delay 1
start typing     45 'typing done'                    --typetest "$CLIPS/count.h265" "$OUT/typing.png"
start devices    30 'devices done'                   --devicetest
start cable      60 'cable done'                     --cabletest
start air        60 'air done'                       --airtest
start mic        45 'mic done'                       --mictest "$CLIPS/count.h265" "$OUT/mic.png"
start share      45 'share done'                     --sharetest "$CLIPS/count.h265" "$OUT/share.png"
start share-hdr  45 'share done'                     --sharetest "$CLIPS/ramp.h265" "$OUT/share-hdr.png" hdr
start quit       30 'quit done'                      --endtest rest "$OUT/quit.png"
start quit-on    15 'quit done'                      --endtest on
start quit-mac   15 'quit done'                      --endtest mac
start icon       90 'icon done'                      --icontest "$OUT/icon.png"
start hint-loss  50 'shown: '                        --hinttest "$CLIPS/count.h265" loss yes "$OUT/hint-loss.png"
start hint-late  50 'hidden, delay 1.0'              --hinttest "$CLIPS/count.h265" late yes "$OUT/hint-late.png"
start hint-sides 20 'sides ok'                       --hinttest "$CLIPS/count.h265" sides - "$OUT/hint-sides.png"
start hint-clean 50 'end: shown 0'                   --hinttest "$CLIPS/count.h265" clean - "$OUT/hint-clean.png"
wait # the next three count every frame on screen, so each needs the computer for itself
start delay      40 'delay ok'                       --delaytest "$CLIPS/count.h265" 0.15,0.05,0.15,0.05,0.15,0.05,0.15,0.05,0.1,0
wait
start sharp      45 'sharp done'                     --sharptest "$CLIPS/count.h265" "$OUT/sharp.png"
wait
start ultra      75 'ultra ok'                       --ultratest "$CLIPS/count.h265" "$CLIPS/ramp.h265" "$OUT/ultra.png"
# these run only by their names: a minute of measuring, and a check of a real DualSense, on a USB cable or over Bluetooth
[ "$ONLY" != pace ] || start pace 120 'pace ok'       --pacetest "$CLIPS/count.h265" "$OUT/pace.csv"
[ "$ONLY" != dualsense ] || start dualsense 60 'dualsense ok' --sensetest
[ ${#NAMES[@]} -gt 0 ] || { echo "No test named \"$ONLY\""; exit 1; }

bad=0
for i in "${!NAMES[@]}"; do
	wait "${PIDS[$i]}" 2>/dev/null; n=${NAMES[$i]}
	if [ ! -f "$OUT/$n/failed" ]; then printf 'ok    %s\n' "$n"; continue; fi
	word=FAIL; [ -n "${CONSOLESHIFT_VIRTUAL:-}" ] && [[ "$TIMED" == *" $n "* ]] && word=late || bad=1
	printf '%-5s %-11s %s\n' "$word" "$n" "$(head -3 "$OUT/$n/failed" | tr '\n' ';')"
done
case "$ONLY" in pace | dualsense) cat "$OUT/$ONLY/output.txt" ;; esac
echo "Output and pictures: build/test/results"
exit $bad
