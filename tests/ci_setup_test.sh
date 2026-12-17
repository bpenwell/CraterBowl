#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
export APT_TEST_SOURCE="$scratch/ubuntu.sources"
export APT_TEST_LOG="$scratch/apt.log"
touch "$APT_TEST_SOURCE"

# Model the hosted runner with an unrelated broken source. Never call real sudo.
cat > "$scratch/sudo" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[[ "$1" == apt-get ]]
shift
if [[ "${1-}" != -o || "${2-}" != "Dir::Etc::SourceList=$APT_TEST_SOURCE" ||
      "${3-}" != -o || "${4-}" != Dir::Etc::SourceParts=- ]]; then
  echo "Optional APT source returned 403" >&2
  exit 100
fi
shift 4
# apt's own network timeouts must be on, or a stalled mirror hangs the job (#692).
[[ "$*" == "-o Acquire::http::Timeout=30 -o Acquire::https::Timeout=30 -o Acquire::Retries=3 "* ]]
shift 6
echo "$1" >> "$APT_TEST_LOG"
if [[ "$1" == update ]]; then
  [[ "$2" == --error-on=any ]]
  # The first APT_TEST_STALLED_UPDATES updates model a mirror that never answers.
  if (( $(grep -cx update "$APT_TEST_LOG") <= ${APT_TEST_STALLED_UPDATES:-0} )); then
    exec sleep 30
  fi
  exit "${APT_TEST_UPDATE_STATUS:-0}"
fi
[[ "$*" == "install -y xvfb xauth libgl1-mesa-dri libgl1" ]]
EOF
# Model an image without the renderer packages unless the test preinstalls them.
cat > "$scratch/dpkg-query" <<'EOF'
#!/usr/bin/env bash
if [[ "${APT_TEST_PREINSTALLED-}" == 1 ]]; then printf installed; fi
EOF
chmod +x "$scratch/sudo" "$scratch/dpkg-query"
export PATH="$scratch:$PATH"

bash scripts/install_ci_renderer.sh "$APT_TEST_SOURCE"
[[ "$(cat "$APT_TEST_LOG")" == $'update\ninstall' ]]
echo "CI SETUP PASS: renderer install ignores unrelated APT sources"

: > "$APT_TEST_LOG"
status=0
APT_TEST_UPDATE_STATUS=100 bash scripts/install_ci_renderer.sh "$APT_TEST_SOURCE" || status=$?
[[ "$status" == 100 && "$(cat "$APT_TEST_LOG")" == update ]]
echo "CI SETUP PASS: required archive failure stops renderer installation"

: > "$APT_TEST_LOG"
output="$(APT_TEST_PREINSTALLED=1 bash scripts/install_ci_renderer.sh "$APT_TEST_SOURCE")"
[[ ! -s "$APT_TEST_LOG" && "$output" == *"skipping apt"* ]]
echo "CI SETUP PASS: preinstalled renderer packages skip apt and its mirrors"

: > "$APT_TEST_LOG"
status=0
output="$(APT_STEP_TIMEOUT=1 APT_TEST_STALLED_UPDATES=2 \
  bash scripts/install_ci_renderer.sh "$APT_TEST_SOURCE" 2>&1)" || status=$?
if [[ "$status" != 124 || "$(cat "$APT_TEST_LOG")" != $'update\nupdate' ||
      "$output" != *"mirror stalled twice"* ]]; then
  printf 'CI SETUP FAIL: stalled mirror returned %s\n%s\n' "$status" "$output" >&2
  exit 1
fi
echo "CI SETUP PASS: a stalled mirror fails the step after one retry"

: > "$APT_TEST_LOG"
APT_STEP_TIMEOUT=1 APT_TEST_STALLED_UPDATES=1 bash scripts/install_ci_renderer.sh "$APT_TEST_SOURCE" 2>/dev/null
[[ "$(cat "$APT_TEST_LOG")" == $'update\nupdate\ninstall' ]]
echo "CI SETUP PASS: a mirror that stalls once recovers on the retry"

status=0
output="$(GODOT="$scratch/missing-godot" ./scripts/check.sh --fast 2>&1)" || status=$?
[[ "$status" == 1 && "$output" == *"Godot executable '$scratch/missing-godot' not found"* ]]
[[ "$output" != *"== lint"* ]]
echo "CI SETUP PASS: check.sh diagnoses missing Godot before lint"

# Give the real smoke wrapper a disposable executable. A failed boot must never start flow.
mkdir -p "$scratch/boot-project/scripts"
cp scripts/smoke.sh scripts/engine_errors.sh scripts/tick_rate.sh "$scratch/boot-project/scripts/"
cp project.godot "$scratch/boot-project/"   # tick_rate.sh reads the rate from it (#301)
cat > "$scratch/boot-godot" <<'GODOT'
#!/usr/bin/env bash
case "$*" in
  *--import*) exit 0 ;;
  *--quit-after*)
    if [[ "$SMOKE_FIXTURE_BOOT_STATUS" == 0 ]]; then
      echo "SCRIPT ERROR: fixture boot diagnostic"
    fi
    exit "$SMOKE_FIXTURE_BOOT_STATUS"
    ;;
esac
touch "$SMOKE_FIXTURE_FLOW_LOG"
echo "  FLOW FAIL fixture gameplay started unexpectedly"
exit 1
GODOT
chmod +x "$scratch/boot-godot"

expect_boot_failure() {
  local status=0 output
  output="$(GODOT="$scratch/boot-godot" XDG_DATA_HOME="$scratch/user-data" SMOKE_FIXTURE_BOOT_STATUS="$1" \
    SMOKE_FIXTURE_FLOW_LOG="$scratch/flow-started" bash "$scratch/boot-project/scripts/smoke.sh" 2>&1)" || status=$?
  if [[ "$status" != 1 || "$output" != *"$2"* || "$output" == *"SMOKE PASS"* ||
        -e "$scratch/flow-started" ]]; then
    printf 'CI SETUP FAIL: boot status %s returned %s\n%s\n' "$1" "$status" "$output" >&2
    exit 1
  fi
}
expect_boot_failure 124 "SMOKE FAIL: boot timed out after 60s"
expect_boot_failure 7 "SMOKE FAIL: boot exited with status 7"
expect_boot_failure 0 "SMOKE FAIL: errors during boot"
echo "CI SETUP PASS: smoke stops before gameplay when Godot boot fails"

python3 tests/ci_godot_download_test.py
