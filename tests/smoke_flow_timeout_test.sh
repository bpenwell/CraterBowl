#!/usr/bin/env bash
# #406, #878: check the default deadline and the real override against disposable processes.
# #280: a flow that passes every assertion but logs an engine ERROR: fails, with its at: line.
set -euo pipefail
cd "$(dirname "$0")/.."

fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT
mkdir "$fixture/scripts"
cp scripts/smoke.sh scripts/engine_errors.sh scripts/tick_rate.sh "$fixture/scripts/"
cp project.godot "$fixture/"   # tick_rate.sh reads the rate from it (#301)
cat > "$fixture/godot" <<'GODOT'
#!/usr/bin/env bash
if [[ "$*" == *res://tests/game_flow.gd* ]]; then
  echo "  FLOW OK fixture reached the gameplay loop"
  if [[ "$FIXTURE_FLOW" == hang ]]; then
    exec sleep 3
  fi
  if [[ "$FIXTURE_FLOW" == engine_error ]]; then   # #280: every assertion passed, the engine didn't
    echo "ERROR: Lambda capture at index 0 was freed. Passed nullptr instead."
    echo "   at: operator() (modules/gdscript/gdscript_lambda_callable.cpp:209)"
    exit 0
  fi
  echo "  FLOW FAIL fixture assertion"
  exit 1
fi
GODOT
chmod +x "$fixture/godot"

expect_flow_failure() {
  local status=0
  result="$(GODOT="$fixture/godot" XDG_DATA_HOME="$fixture/user-data" \
    FIXTURE_FLOW="$1" bash "$fixture/scripts/smoke.sh" 2>&1)" || status=$?
  if [[ $status != 1 || "$result" != *"$2"* || "$result" != *"$3"* ]]; then
    printf 'SMOKE TIMEOUT TEST FAIL (%s, exit %s)\n%s\n' "$1" "$status" "$result" >&2
    exit 1
  fi
}

GAME_FLOW_TIMEOUT=1 expect_flow_failure hang "GAME FLOW FAIL: timed out after 1s" "fixture reached the gameplay loop"
GAME_FLOW_TIMEOUT=1 expect_flow_failure assertion "GAME FLOW FAIL" "FLOW FAIL fixture assertion"
[[ "$result" != *"timed out"* ]] || { printf '%s\n' "$result" >&2; exit 1; }
GAME_FLOW_TIMEOUT=1 expect_flow_failure engine_error "Lambda capture at index 0 was freed" "at: operator() (modules/gdscript/gdscript_lambda_callable.cpp:209)
GAME FLOW FAIL"

# Observe the default passed to timeout without waiting for its full deadline.
cat > "$fixture/timeout" <<'TIMEOUT'
#!/usr/bin/env bash
deadline=$1
shift
if [[ "$*" == *res://tests/game_flow.gd* ]]; then
  echo "  FLOW OK gameplay deadline: ${deadline}s"
  exit 124
fi
exec "$@"
TIMEOUT
chmod +x "$fixture/timeout"
(
  unset GAME_FLOW_TIMEOUT
  PATH="$fixture:$PATH" expect_flow_failure default "GAME FLOW FAIL: timed out after 420s" "gameplay deadline: 420s"
)
echo "SMOKE TIMEOUT TEST PASS"
