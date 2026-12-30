#!/usr/bin/env bash
# Run all headless unit tests. Exit non-zero on failure.
#   ./scripts/test.sh                            every tests/test_*.gd (what check.sh runs)
#   ./scripts/test.sh test_bot_reach.gd test_bots.gd   just these files, same checks (#900)
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
# Hang guards (#780): measured 141 s for the suite, so the caps are generous. Override with UNIT_TIMEOUT (seconds).
UNIT_TIMEOUT="${UNIT_TIMEOUT:-900}"
timeout -k 30 "$UNIT_TIMEOUT" "$GODOT" --headless --path . --import >/dev/null 2>&1
rc=$?; { [ $rc -eq 124 ] || [ $rc -eq 137 ]; } && { echo "UNIT FAIL: import timed out after ${UNIT_TIMEOUT}s (godot --import hung)"; exit 1; }
timeout -k 30 "$UNIT_TIMEOUT" "$GODOT" --headless --path . -s res://tests/run_tests.gd -- "$@" 2>&1 | tee .test-output.log
status=${PIPESTATUS[0]}
if [ "$status" -eq 124 ] || [ "$status" -eq 137 ]; then   # 137: -k killed a Godot that ignored TERM
  tail -20 .test-output.log
  echo "UNIT FAIL: tests/run_tests.gd timed out after ${UNIT_TIMEOUT}s, a test is hung (log: .test-output.log)"; exit 1
fi
if grep -qE "SCRIPT ERROR|Parse Error|still in use at exit" .test-output.log; then echo "Script errors or leaks detected"; exit 1; fi
# Engine errors (e.g. the dummy renderer's `Parameter "m" is null`, #179) don't fail a test
# by themselves, so fail the run here. Each one prints before the PASS/FAIL line of its test.
if grep -q "ERROR:" .test-output.log; then
  awk '/ERROR:/{e=e $0 "\n"; getline; e=e $0 "\n"; next} e && /^  (PASS|FAIL) /{printf "%s  in %s\n", e, $2; e=""}' .test-output.log
  echo "Engine errors detected"; exit 1
fi
exit "$status"
