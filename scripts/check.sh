#!/usr/bin/env bash
# The one gate. Run before every commit that touches code.
#   ./scripts/check.sh          full: lint + unit + perf + smoke (flow, net, matchmaking)
#   ./scripts/check.sh --fast   lint + unit + perf (what the pre-commit hook runs)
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
step unit ./scripts/test.sh
step perf-context bash tests/perf_failure_context_test.sh
step perf ./scripts/perf.sh
if [ "${1:-}" != "--fast" ]; then
  step smoke-timeout bash tests/smoke_flow_timeout_test.sh
  step smoke-cleanup bash tests/smoke_cleanup_test.sh
  step smoke ./scripts/smoke.sh
fi
echo "CHECK PASS ($(( $(date +%s) - start ))s${1:+ $1})"
