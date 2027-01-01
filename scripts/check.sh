#!/usr/bin/env bash
# The one gate. Run before every commit that touches code.
#   ./scripts/check.sh          full: lint + unit + perf + smoke (flow, net, matchmaking) + visual
#   ./scripts/check.sh --fast   lint + unit + perf (what the pre-commit hook runs)
# visual is scripts/visual_test.sh (tests/visual) and needs xvfb-run. Without it, or with CHECK_VISUAL=0
# (CI's check job: its visual shards run the suite), it says VISUAL SKIPPED and so does the last line (#232).
# Runtimes drift with machine load, so they live in docs/TESTING.md, not here.
# Never opens a window. See docs/TESTING.md.
set -uo pipefail
cd "$(dirname "$0")/.."
godot_bin="${GODOT:-godot}"
if ! command -v "$godot_bin" >/dev/null; then
  echo "CHECK FAIL: setup. Godot executable '$godot_bin' not found. Install Godot or set GODOT to its path." >&2
  exit 1
fi
start=$(date +%s)
# Isolate user:// (Godot reads $XDG_DATA_HOME on Linux, $APPDATA on Windows, #580): tests can never
# touch the player's real saves/settings, and edits the user (or another session) makes mid-run
# can't fail the guard. A fresh empty dir also shows how a first-time player boots (no profile,
# no settings). tests/test_harness.gd fails if user:// resolves outside it.
export XDG_DATA_HOME="$(mktemp -d "${TMPDIR:-/tmp}/fl-userdata.XXXXXX")"
export APPDATA="$XDG_DATA_HOME"
trap 'rm -rf "$XDG_DATA_HOME"' EXIT
step() {
  local name=$1; shift
  echo "== $name"
  if "$@" > "${TMPDIR:-/tmp}/fl-check-$$-$name.log" 2>&1; then
    echo "   ok ($name)"
    grep -h "SIZE WARN" "${TMPDIR:-/tmp}/fl-check-$$-$name.log" | sed 's/^/   /'   # warnings survive a pass
    rm -f "${TMPDIR:-/tmp}/fl-check-$$-$name.log"
  else
    tail -25 "${TMPDIR:-/tmp}/fl-check-$$-$name.log"; echo "CHECK FAIL: $name (full log: ${TMPDIR:-/tmp}/fl-check-$$-$name.log)"; exit 1
  fi
}
step lint ./scripts/lint.sh
step lint-git bash tests/lint_git_test.sh
step unit ./scripts/test.sh
step perf-context bash tests/perf_failure_context_test.sh
step perf ./scripts/perf.sh
if [ "${1:-}" != "--fast" ]; then
  step unit-filter bash tests/unit_filter_test.sh
  step smoke-timeout bash tests/smoke_flow_timeout_test.sh
  step smoke-cleanup bash tests/smoke_cleanup_test.sh
  step smoke-ports bash tests/listen_port_test.sh
  step smoke ./scripts/smoke.sh
  # Last: the longest stage. No earlier stage runs a visual case's check()s (copy, layout) (#232).
  if [ "${CHECK_VISUAL:-1}" = 0 ]; then skipped="CHECK_VISUAL=0"
  elif ! command -v xvfb-run >/dev/null; then skipped="no Xvfb"
  else
    export VISUAL_OUTPUT="${VISUAL_OUTPUT:-$XDG_DATA_HOME/visual}"   # ~200 PNGs: gone with the temp dir
    step visual ./scripts/visual_test.sh
  fi
  [ -z "${skipped:-}" ] || echo "== visual
   VISUAL SKIPPED ($skipped): tests/visual did not run, so its check()s are not covered here. CI's visual
   jobs run it; locally, ./scripts/visual_test.sh where Xvfb exists (docs/TESTING.md)."
fi
echo "CHECK PASS ($(( $(date +%s) - start ))s${1:+ $1}${skipped:+, visual skipped: $skipped})"
