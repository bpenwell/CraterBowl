#!/usr/bin/env bash
# check.sh's visual stage (#232): where xvfb-run exists the full gate runs scripts/visual_test.sh and a
# failing case (here a stale copy assertion) turns it red; without Xvfb, or with CHECK_VISUAL=0, it
# passes but says VISUAL SKIPPED, on its own line and in the CHECK PASS line; --fast never renders.
# Runs the real check.sh and visual_test.sh in a temp tree: Godot, xvfb-run and the other steps are stubs.
set -euo pipefail
cd "$(dirname "$0")/.."

tree="$(mktemp -d)"
trap 'rm -rf "$tree"' EXIT
mkdir -p "$tree/scripts" "$tree/tests/visual" "$tree/bin" "$tree/xvfb"
cp project.godot "$tree/"
cp scripts/check.sh scripts/visual_test.sh scripts/tick_rate.sh scripts/engine_errors.sh "$tree/scripts/"
for s in $(grep -oE '(\./scripts|tests)/[a-z_]+\.sh' scripts/check.sh | sort -u); do   # every other step passes
  [ -e "$tree/$s" ] || printf '#!/usr/bin/env bash\n' > "$tree/$s"
  chmod +x "$tree/$s"
done
# The case asserts the old taunt copy, as pause_controls_test did in #139 (PLANT=1 makes it stale).
echo 'check(row == "Taunt (wheel picks)", "taunt row copy")' > "$tree/tests/visual/copy_test.gd"
cat > "$tree/godot" <<'STUB'
#!/usr/bin/env bash
[[ "$*" == *--import* ]] && exit 0
while [[ "$1" != -s ]]; do shift; done
echo "$2" >> "$CASES"
if [[ -n "${PLANT:-}" ]]; then echo "VISUAL FAIL taunt row copy"; exit 1; fi
echo "VISUAL OK taunt row copy"
echo png > "$VISUAL_CASE_OUTPUT/capture.png"
STUB
cat > "$tree/xvfb/xvfb-run" <<'STUB'
#!/usr/bin/env bash
while [[ "$1" == -* ]]; do [[ "$1" == -s ]] && shift; shift; done
exec "$@"
STUB
chmod +x "$tree/godot" "$tree/xvfb/xvfb-run"
# No Xvfb: a PATH with only what check.sh itself calls (CI runners may have a real xvfb-run).
for t in bash env dirname date mktemp rm grep sed tail cat; do ln -s "$(command -v "$t")" "$tree/bin/$t"; done
export GODOT="$tree/godot" CASES="$tree/cases.log" TMPDIR="$tree"
with_xvfb="$tree/xvfb:$PATH"

run() {  # run <want status> <PATH> <check.sh args...>; output in $out
  local want=$1 path=$2 status=0; shift 2
  : > "$CASES"
  out="$(PATH="$path" "$tree/scripts/check.sh" "$@" 2>&1)" || status=$?
  [[ $status == "$want" ]] || fail "check.sh $* exited $status, want $want"
}
fail() { printf '%s\n' "$out" >&2; echo "CHECK VISUAL FAIL: $1" >&2; exit 1; }

run 0 "$tree/bin"
[[ "$out" == *"VISUAL SKIPPED (no Xvfb): tests/visual did not run"* && ! -s "$CASES" ]] || fail "no Xvfb must skip loudly"
[[ "$(tail -1 <<<"$out")" =~ ^CHECK\ PASS\ \([0-9]+s,\ visual\ skipped:\ no\ Xvfb\)$ ]] || fail "last line must say visual skipped"
echo "CHECK VISUAL PASS: no Xvfb passes, prints VISUAL SKIPPED and says so in the CHECK PASS line"

run 0 "$with_xvfb"
[[ "$out" == *"ok (visual)"* && "$(cat "$CASES")" == "res://tests/visual/copy_test.gd" ]] || fail "Xvfb must run tests/visual"
[[ "$(tail -1 <<<"$out")" =~ ^CHECK\ PASS\ \([0-9]+s\)$ ]] || fail "a full run's last line must not say skipped"
echo "CHECK VISUAL PASS: with Xvfb the full gate runs every tests/visual case"

PLANT=1 run 1 "$with_xvfb"
[[ "$out" == *"VISUAL FAIL taunt row copy"* && "$(tail -1 <<<"$out")" == "CHECK FAIL: visual (full log: "* ]] ||
  fail "a stale copy assertion must fail the gate"
echo "CHECK VISUAL PASS: a failing visual case (stale copy) turns the gate red"

run 0 "$with_xvfb" --fast
[[ ! -s "$CASES" && "$out" != *"== visual"* && "$(tail -1 <<<"$out")" == *"s --fast)" ]] || fail "--fast must not render"
CHECK_VISUAL=0 run 0 "$with_xvfb"
[[ ! -s "$CASES" && "$out" == *"VISUAL SKIPPED (CHECK_VISUAL=0)"* && "$out" == *"visual skipped: CHECK_VISUAL=0)" ]] ||
  fail "CHECK_VISUAL=0 must skip and say so"
echo "CHECK VISUAL PASS: --fast never renders; CHECK_VISUAL=0 skips and says so"
