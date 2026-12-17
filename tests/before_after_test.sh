#!/usr/bin/env bash
# A rendered fixture must propagate an assertion failure even after a PNG was saved.
# The fixture preloads a new shared helper that only --carry puts in the base tree (#619).
# Both captures must inherit the default freeze or the caller's live-render override (#835).
set -euo pipefail
cd "$(dirname "$0")/.."

scratch="$(mktemp -d)"
out="$(realpath -m "${BEFORE_AFTER_TEST_OUTPUT:-$scratch}")"
fixture=tests/visual/before_after_status_fixture_test.gd
helper=tests/flow/before_after_status_helper.gd
for f in "$fixture" "$helper"; do
  if [[ -e "$f" ]]; then
    echo "BEFORE/AFTER TEST FAIL: $f already exists" >&2
    rmdir "$scratch"
    exit 1
  fi
done
trap 'rm -f "$fixture" "$helper"; rm -rf "$scratch"' EXIT
mkdir -p "$out"

cat > "$helper" <<'GDSCRIPT'
const TEXT := "Before/after test capture"
GDSCRIPT

cat > "$fixture" <<'GDSCRIPT'
extends "res://tests/visual/harness.gd"

const Helper := preload("res://tests/flow/before_after_status_helper.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var side := OS.get_environment("VISUAL_CASE_OUTPUT").get_file()
	var freeze := OS.get_environment("VISUAL_FREEZE")
	var settings_dir := OS.get_environment("BEFORE_AFTER_TEST_SETTINGS_DIR")
	var setting := FileAccess.open(settings_dir.path_join(side + ".freeze"), FileAccess.WRITE)
	setting.store_string(freeze)
	setting.close()
	var label := Label.new()
	label.text = "%s (VISUAL_FREEZE=%s)" % [Helper.TEXT, freeze]
	label.position = Vector2(48, 48)
	label.add_theme_font_size_override("font_size", 36)
	root.add_child(label)
	await capture("before-exit")
	if side == "visual-after":
		var pixel := ColorRect.new()
		pixel.position = Vector2(64, 112)
		pixel.size = Vector2.ONE
		pixel.color = Color.WHITE
		root.add_child(pixel)
	await capture("one-pixel")
	check(side != "visual-" + OS.get_environment("BEFORE_AFTER_TEST_FAIL_SIDE"), "fixture assertion after capture")
	finish()
GDSCRIPT

run_fixture() {
  BEFORE_AFTER_TEST_SETTINGS_DIR="$out/fail-$1" BEFORE_AFTER_TEST_FAIL_SIDE="$1" \
    ./scripts/before_after.sh --base=HEAD --out="$out/fail-$1" \
    --carry="$helper" visual before_after_status_fixture
}

shot=before_after_status_fixture-before-exit.png
status=0
VISUAL_FREEZE=0 run_fixture after > "$out/fail-after.log" 2>&1 || status=$?
cat "$out/fail-after.log"
if [[ $status -eq 0 ]] || grep -q '^BEFORE/AFTER OK' "$out/fail-after.log"; then
  echo "BEFORE/AFTER TEST FAIL: a branch assertion failure reported success" >&2
  exit 1
fi
grep -q '^VISUAL FAIL fixture assertion after capture' "$out/fail-after.log"
test -s "$out/fail-after/before/$shot"
test -s "$out/fail-after/after/$shot"

unset VISUAL_FREEZE
run_fixture before > "$out/fail-before.log" 2>&1
cat "$out/fail-before.log"
grep -qF "(carried $helper into the base tree)" "$out/fail-before.log"
grep -q '^before: visual checks failed on the base' "$out/fail-before.log"
grep -q '^BEFORE/AFTER OK' "$out/fail-before.log"
test -s "$out/fail-before/compare/$shot"
test -s "$out/fail-before/compare/before_after_status_fixture-one-pixel.png"
if ! grep -Eq '^PAIR before_after_status_fixture-before-exit changed=0[.]0% .* UNCHANGED$' "$out/fail-before.log"; then
  echo "BEFORE/AFTER TEST FAIL: identical images should be marked UNCHANGED" >&2
  exit 1
fi
if ! grep -Fq 'PAIR before_after_status_fixture-one-pixel changed=<0.1% ' "$out/fail-before.log" ||
     grep -Eq '^PAIR before_after_status_fixture-one-pixel .* UNCHANGED$' "$out/fail-before.log"; then
  echo "BEFORE/AFTER TEST FAIL: a one-pixel difference should report <0.1%" >&2
  exit 1
fi

for side in before after; do
  if [[ $(cat "$out/fail-before/visual-$side.freeze") != 1 ]]; then
    echo "BEFORE/AFTER TEST FAIL: $side should freeze visual captures by default" >&2
    exit 1
  fi
  if [[ $(cat "$out/fail-after/visual-$side.freeze") != 0 ]]; then
    echo "BEFORE/AFTER TEST FAIL: $side should honor VISUAL_FREEZE=0" >&2
    exit 1
  fi
done

echo "BEFORE/AFTER TEST PASS"
