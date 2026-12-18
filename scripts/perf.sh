#!/usr/bin/env bash
# Performance gate (headless, GPU-independent). ~30s. Exit non-zero over budget.
#   1. Render budget: triangles / instances / shadow casters / materials in the real scene.
#   2. CPU budget: sim stages + scene script time per tick (tools/bench.gd).
# Budgets are deliberately ~5x current cost so machine noise never fails it; they catch
# order-of-magnitude regressions (an O(n^2) loop, a per-frame mesh rebuild, 4k-tri spheres).
# Numbers, history and how to tighten: docs/optimization/README.md + docs/optimization/LOG.md.
set -uo pipefail
cd "$(dirname "$0")/.."
. scripts/tick_rate.sh   # TICK_RATE for --fixed-fps (#301)
GODOT="${GODOT:-godot}"
# Medians (p50) shrug off one-off spikes, but they are wall-clock and include CPU-wait time, so a
# sustained competitor on the same CPU can still push them over (#879). See docs/optimization/README.md#budgets.
SIM_TICK_P50_US="${SIM_TICK_P50_US:-800}"       # measured ~130 us (7v7, all bots, idle box)
SCENE_FRAME_P50_US="${SCENE_FRAME_P50_US:-8000}" # measured ~2.5-4 ms with rigged athletes (anim ~1.6 ms); half a 60 Hz frame
# Godot resolves user:// inside this temporary directory (XDG_DATA_HOME on Linux, APPDATA on Windows, #580).
export XDG_DATA_HOME="$(mktemp -d "${TMPDIR:-/tmp}/crater-bowl-perf.XXXXXX")" || exit 1
export APPDATA="$XDG_DATA_HOME"
trap 'rm -rf "$XDG_DATA_HOME"' EXIT
ARGS=(-- --profile-file=user://test_perf_profile.json --leaderboard-file=user://test_perf_lb.json
  --ranked-file=user://test_perf_ranked.json --replay-dir=user://test_perf_replays)
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
fail=0
rb=$(timeout 60 "$GODOT" --headless --path . -s res://tests/render_budget.gd "${ARGS[@]}" 2>&1)
echo "$rb" | grep -E "^BUDGET|RENDER BUDGET|SCRIPT ERROR"
echo "$rb" | grep -q "RENDER BUDGET PASS" || fail=1
b=$(timeout 120 "$GODOT" --headless --fixed-fps "$TICK_RATE" --path . -s res://tools/bench.gd "${ARGS[@]}" --minutes=2 --frames=2400 2>&1)
echo "$b" | grep -E "^BENCH .*(p50|p99)" | sed 's/^/  /'
val() { echo "$b" | grep -E "^BENCH $1=" | head -1 | cut -d= -f2 | cut -d. -f1; }
check() {  # name measured budget
  if [ -z "$2" ]; then echo "PERF FAIL: $1 not measured (bench crashed?)"; fail=1
  elif [ "$2" -gt "$3" ]; then echo "PERF FAIL: $1 = $2 us > budget $3 us"; fail=1
  else echo "PERF OK   $1 = $2 us (budget $3)"; fi
}
check sim_tick_p50 "$(val sim_tick_p50_us)" "$SIM_TICK_P50_US"
check scene_frame_p50 "$(val scene_frame_p50_us)" "$SCENE_FRAME_P50_US"
growth=$(echo "$b" | grep -E "^BENCH scene_object_growth=" | cut -d= -f2)
# Leak = growth in BOTH of two consecutive 600-frame windows after a 1200-frame warm-up (bench pins
# the coin toss, so the scenario and its first-use allocations are the same every run: #169).
if [ "${growth:-0}" -gt 50 ]; then
  echo "PERF FAIL: objects grew by >= $growth in each of two 600-frame windows (per-frame allocation?)"; fail=1
  echo "$b" | grep '^BENCH leak_window' | sed 's/^/  /'
else echo "PERF OK   object growth = ${growth:-?} (min of two 600-frame windows)"; fi
if [ "$fail" -eq 0 ]; then
  echo "PERF PASS"
else
  # Workload and host context help distinguish a slower scene from a noisy timing sample.
  printf '%s\n' "$b" | grep -E '^BENCH (sim_ticks|scene_nodes|scene_object_windows)='
  if command -v uptime >/dev/null; then
    uptime
  fi
  echo "PERF FAIL"
fi
exit "$fail"
