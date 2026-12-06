#!/usr/bin/env bash
# visual_test.sh case filter (#290): stub Godot and xvfb-run, record which cases would render.
set -euo pipefail
cd "$(dirname "$0")/.."

scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
export VISUAL_FILTER_LOG="$scratch/cases.log"
cat > "$scratch/xvfb-run" <<'STUB'
#!/usr/bin/env bash
while [[ "$1" == -* ]]; do [[ "$1" == -s ]] && shift; shift; done
exec "$@"
STUB
cat > "$scratch/godot" <<'STUB'
#!/usr/bin/env bash
[[ "$*" == *--import* ]] && { echo import >> "$VISUAL_FILTER_LOG"; exit 0; }
while [[ "$1" != -s ]]; do shift; done
echo "$2" >> "$VISUAL_FILTER_LOG"
echo png > "$VISUAL_CASE_OUTPUT/capture.png"
STUB
chmod +x "$scratch/xvfb-run" "$scratch/godot"
export PATH="$scratch:$PATH" GODOT="$scratch/godot"

run() {  # run <expected cases, newline-separated> <args...>
  local expected="$1"; shift
  : > "$VISUAL_FILTER_LOG"
  VISUAL_OUTPUT="$scratch/out" ./scripts/visual_test.sh "$@" >"$scratch/run.out" 2>&1 ||
    { cat "$scratch/run.out"; echo "VISUAL FILTER FAIL: visual_test.sh $* failed" >&2; exit 1; }
  if [[ "$(cat "$VISUAL_FILTER_LOG")" != "$expected" ]]; then
    echo "VISUAL FILTER FAIL: visual_test.sh $* ran:" >&2; cat "$VISUAL_FILTER_LOG" >&2; exit 1
  fi
}

all="import"
for test in tests/visual/*_test.gd; do all+=$'\n'"res://$test"; done
run "$all"
echo "VISUAL FILTER PASS: no argument runs every case"

odd="import"; even="import"; i=0
for test in tests/visual/*_test.gd; do
  i=$((i + 1))
  if (( i % 2 )); then odd+=$'
'"res://$test"; else even+=$'
'"res://$test"; fi
done
export VISUAL_SHARD=1/2; run "$odd"
export VISUAL_SHARD=2/2; run "$even"
unset VISUAL_SHARD
echo "VISUAL FILTER PASS: VISUAL_SHARD 1/2 and 2/2 split every case between them (#533)"

for form in kick_meter kick_meter_test tests/visual/kick_meter_test.gd; do
  run $'import\nres://tests/visual/kick_meter_test.gd' "$form"
done
echo "VISUAL FILTER PASS: one case by name, _test name or path"

run $'import\nres://tests/visual/scorebug_test.gd\nres://tests/visual/kick_meter_test.gd' scorebug kick_meter_test
echo "VISUAL FILTER PASS: several cases run in the given order"

: > "$VISUAL_FILTER_LOG"
status=0
VISUAL_OUTPUT="$scratch/out" ./scripts/visual_test.sh kick_meter no_such_case >"$scratch/run.out" 2>&1 || status=$?
if [[ "$status" == 0 || -s "$VISUAL_FILTER_LOG" ]] || ! grep -q 'unknown case(s): no_such_case' "$scratch/run.out" ||
    ! grep -qx '  kick_meter' "$scratch/run.out"; then
  cat "$scratch/run.out"; echo "VISUAL FILTER FAIL: unknown case must fail before anything runs (status $status)" >&2; exit 1
fi
echo "VISUAL FILTER PASS: an unknown case fails, runs nothing and lists the cases"

# #280: a case that exits 0 with its PNG but logs an engine error fails and repeats the error
# with its at: line after the log. An allowlisted error (host_port_in_use's bind failure) alone
# still passes. The planted one is the exit-time audio leak #657 fixed: it is no longer allowed.
cat > "$scratch/godot" <<'STUB'
#!/usr/bin/env bash
[[ "$*" == *--import* ]] && exit 0
echo png > "$VISUAL_CASE_OUTPUT/capture.png"
echo "ERROR: Couldn't create an ENet host."
echo "   at: create_server (modules/enet/enet_multiplayer_peer.cpp:52)"
[[ -z "${PLANT_ERROR:-}" ]] && exit 0
echo "ERROR: 2 resources still in use at exit (run with --verbose for details)."
echo "   at: clear (core/io/resource.cpp:604)"
STUB
VISUAL_OUTPUT="$scratch/out" ./scripts/visual_test.sh host_port_in_use >"$scratch/run.out" 2>&1 ||
  { cat "$scratch/run.out"; echo "VISUAL FILTER FAIL: an allowlisted engine error failed the case" >&2; exit 1; }
status=0
PLANT_ERROR=1 VISUAL_OUTPUT="$scratch/out" ./scripts/visual_test.sh host_port_in_use >"$scratch/run.out" 2>&1 || status=$?
if [[ "$status" == 0 ]] || ! tail -3 "$scratch/run.out" | grep -q 'ERROR: 2 resources still in use' ||
    ! tail -2 "$scratch/run.out" | grep -q 'at: clear' || ! tail -1 "$scratch/run.out" | grep -q 'VISUAL FAIL: host_port_in_use_test'; then
  cat "$scratch/run.out"; echo "VISUAL FILTER FAIL: an engine ERROR: line must fail the case (status $status)" >&2; exit 1
fi
echo "VISUAL FILTER PASS: an engine ERROR: line fails the case and is shown with its at: line (#280)"
