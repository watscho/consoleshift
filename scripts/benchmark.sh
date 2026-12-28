#!/bin/bash
# Measures what a Remote Play app costs this Mac while a game is on its screen: make benchmark, or for another app
#   ./scripts/benchmark.sh chiaki
# It only watches a program that is already running. It connects to nothing, needs no password and sends nothing.
# Each run adds a line to build/benchmark.csv and shows them all. How to compare fairly: docs/benchmarks.md
set -uo pipefail
cd "$(dirname "$0")/.."
name="${1:-ConsoleShift}"; seconds="${2:-60}"; out=build/benchmark.csv
[[ "$seconds" =~ ^[0-9]+$ && "$seconds" -ge 10 ]] || { echo "The second value is the number of seconds, at least 10"; exit 1; }
pids=($(pgrep -x "$name"))
[ ${#pids[@]} = 1 ] || { echo "\"$name\" has to be open exactly once, there are ${#pids[@]}. The name is the one in Activity Monitor"; exit 1; }
app=${pids[0]}
# macOS decodes and puts the picture together in programs of its own, for every app
screen=$(pgrep -x WindowServer | head -1)
decoder=$(pgrep -x VTDecoderXPCService | tr '\n' ' ')
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT

battery() { ioreg -rn AppleSmartBattery | sed -n "s/^ *\"$1\" = //p" | head -1; }
gpu() { ioreg -rc IOAccelerator -d 1 | grep -o '"Device Utilization %"=[0-9]*' | head -1 | cut -d= -f2; }
plugged=$(battery ExternalConnected)

every=2; rounds=$((seconds / every))
args=(-pid "$app"); for p in $screen $decoder; do args+=(-pid "$p"); done
echo "Measuring $name for $seconds seconds. Leave the game on the screen and do nothing else on this Mac…"
top -l $((rounds + 1)) -s $every "${args[@]}" -stats pid,cpu,mem,power > "$work/top" 2>/dev/null &
for ((i = 0; i < rounds; i++)); do
	sleep $every
	gpu >> "$work/gpu"
	a=$(battery InstantAmperage) v=$(battery Voltage) # mA and mV. Below zero while the battery is in use, printed without its sign
	[ -n "$a" ] && [ -n "$v" ] && echo "$a $v" >> "$work/watt"
done
wait
kill -0 "$app" 2>/dev/null || { echo "$name was closed meanwhile"; exit 1; }

# The first round of top counts since the program was started, so it is left out. $1: the programs, $2: the column
mean() {
	awk -v who=" $1 " -v col="$2" -v rounds="$rounds" '
		/^PID/ { round++; next }
		round > 1 && index(who, " " $1 " ") {
			v = $col; k = 1
			if (v ~ /G/) k = 1024; else if (v ~ /K/) k = 1 / 1024
			gsub(/[^0-9.]/, "", v); sum += v * k; n = round - 1
		}
		END { if (n) printf "%.1f", sum / n; else printf "-" }' "$work/top"
}
average() { awk '{ s += $1; n++ } END { if (n) printf "%.0f", s / n; else printf "-" }' "$work/gpu"; }
watts() { # only on battery: with a power supply the battery says nothing about the use
	[ "$plugged" = No ] && [ -s "$work/watt" ] || { printf -- -; return; }
	python3 - "$work/watt" <<-'PY'
		import sys
		w = []
		for line in open(sys.argv[1]):
		    a, v = (int(x) for x in line.split())
		    if a >= 1 << 63: a -= 1 << 64
		    w.append(-a * v / 1e6)
		print(f"{sum(w) / len(w):.1f}", end="")
	PY
}

[ -f "$out" ] || { mkdir -p build; echo "app,seconds,cpu_pct,screen_cpu_pct,decoder_cpu_pct,memory_mb,energy_impact,gpu_pct_whole_mac,watts_whole_mac" > "$out"; }
echo "$name,$seconds,$(mean "$app" 2),$(mean "$screen" 2),$(mean "$decoder" 2),$(mean "$app" 3),$(mean "$app" 4),$(average),$(watts)" >> "$out"
echo
column -s, -t "$out"
echo
[ "$plugged" = No ] || echo "Watts are measured only on battery: pull the power cable out and run it again."
