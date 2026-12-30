#!/usr/bin/env bash
# test.sh file filter (#900): named files run alone and in order; an unknown
# name fails before any test runs. Real Godot (GODOT or godot): the filter lives in tests/run_tests.gd.
set -uo pipefail
cd "$(dirname "$0")/.."
fail() { printf '%s\n' "$out" | tail -20 >&2; echo "UNIT FILTER FAIL: $1" >&2; exit 1; }

out="$(./scripts/test.sh test_export_preset.gd tests/test_hand_floor 2>&1)" || fail "test.sh with two files failed"
ran="$(sed -nE 's/^  (PASS|FAIL) ([^:]+)::.*/\2/p' <<<"$out" | uniq)"
[[ "$ran" == $'test_export_preset.gd\ntest_hand_floor.gd' ]] || fail "test.sh test_export_preset.gd tests/test_hand_floor ran: $(echo $ran)"
echo "UNIT FILTER PASS: named files (name or path, .gd optional) run alone, in the given order"

status=0; out="$(./scripts/test.sh test_hand_floor.gd no_such_test.gd 2>&1)" || status=$?
[[ $status != 0 && "$out" == *"UNIT FAIL: unknown test file(s): no_such_test.gd."* && "$out" != *"PASS "* ]] ||
  fail "an unknown file must fail before anything runs (status $status)"
echo "UNIT FILTER PASS: an unknown file fails with its name and runs nothing"
