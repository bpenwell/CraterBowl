#!/usr/bin/env bash
# #879: keep the measured workload and machine load in a failed performance gate.
set -euo pipefail
cd "$(dirname "$0")/.."

fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
cat > "$fixture/godot" <<'GODOT'
#!/usr/bin/env bash
case "$*" in
  *res://tests/render_budget.gd*)
    echo "RENDER BUDGET PASS"
    ;;
  *res://tools/bench.gd*)
    cat <<EOF
BENCH sim_tick_p50_us=380
BENCH sim_ticks=7200
BENCH scene_frame_p50_us=$FIXTURE_SCENE_US
BENCH scene_nodes=868
BENCH scene_object_growth=0
BENCH scene_object_windows=71,0
EOF
    ;;
esac
GODOT
cat > "$fixture/uptime" <<'UPTIME'
#!/usr/bin/env bash
echo "fixture load average"
UPTIME
chmod +x "$fixture/godot" "$fixture/uptime"

run_perf() {
  PATH="$fixture:$PATH" GODOT="$fixture/godot" FIXTURE_SCENE_US="$1" \
    SIM_TICK_P50_US=800 SCENE_FRAME_P50_US=8000 bash scripts/perf.sh
}

pass=$(run_perf 6500)
[[ "$pass" == *"PERF PASS"* && "$pass" != *"fixture load average"* ]] || {
  printf '%s\n' "$pass"
  exit 1
}

status=0
failure=$(run_perf 8134) || status=$?
[[ $status == 1 && "$failure" == *"scene_frame_p50 = 8134 us > budget 8000 us"* &&
  "$failure" == *"BENCH sim_ticks=7200"* && "$failure" == *"BENCH scene_nodes=868"* &&
  "$failure" == *"BENCH scene_object_windows=71,0"* && "$failure" == *"fixture load average"* ]] || {
  printf '%s\n' "$failure"
  exit 1
}
echo "PERF FAILURE CONTEXT TEST PASS"
