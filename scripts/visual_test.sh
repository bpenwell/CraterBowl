#!/usr/bin/env bash
# Run each rendered integration test with isolated saves and output.
#   ./scripts/visual_test.sh                      # every tests/visual/*_test.gd (what CI runs)
#   ./scripts/visual_test.sh kick_meter scorebug  # just these cases, in this order (#290)
# A case may be named kick_meter, kick_meter_test or tests/visual/kick_meter_test.gd.
set -euo pipefail
# VISUAL_OUTPUT=/abs/dir keeps the captures. VISUAL_CASE_TIMEOUT=N (seconds, default 180) is the
# per-case budget: camera_framing_test alone took ~132 s on llvmpipe at load 12-15 (#281).
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
# Resolve every requested case before anything runs, so a typo fails instead of passing on zero cases.
tests=()
unknown=()
for arg in "$@"; do
  name="$(basename "$arg" .gd)"
  name="${name%_test}"
  if [ -f "tests/visual/${name}_test.gd" ]; then
    tests+=("tests/visual/${name}_test.gd")
  else
    unknown+=("$arg")
  fi
done
if [ "${#unknown[@]}" -ne 0 ]; then
  echo "VISUAL FAIL: unknown case(s): ${unknown[*]}. Nothing was run. Cases:" >&2
  for test in tests/visual/*_test.gd; do echo "  $(basename "$test" _test.gd)" >&2; done
  exit 2
fi
[ "$#" -ne 0 ] || tests=(tests/visual/*_test.gd)
command -v xvfb-run >/dev/null || { echo "Install Xvfb and xauth to run visual tests." >&2; exit 2; }
output="$(realpath -m "${VISUAL_OUTPUT:-$(mktemp -d)}")"
mkdir -p "$output"
case_timeout="${VISUAL_CASE_TIMEOUT:-180}"
# VISUAL_FREEZE=1 (default) pins randomness, shader TIME, menu music and the lobby drift so two
# runs render the same pixels (#319, src/game/visual_freeze.gd). VISUAL_FREEZE=0 renders them live.
export VISUAL_FREEZE="${VISUAL_FREEZE:-1}"
# VISUAL_SHARD=k/n runs every n-th case from the k-th, so CI splits the suite over parallel jobs (#533).
shard_n="${VISUAL_SHARD:-1/1}"; shard_k="${shard_n%/*}"; shard_n="${shard_n#*/}"
# Fresh user:// per process: each case gets its own empty XDG_DATA_HOME (Godot's user:// lives
# there) and XDG_CONFIG_HOME, so nothing one case saves (settings, profile, replays) can leak into
# a later case, whatever the order (#236). XDG_CACHE_HOME stays shared: it only holds Mesa's
# compiled-shader cache, which keeps llvmpipe from recompiling every shader for every case.
userdata="$(mktemp -d)"
trap 'rm -rf "$userdata"' EXIT
export XDG_CACHE_HOME="$userdata/cache"
fresh_userdata() {
  local dir; dir="$(mktemp -d "$userdata/$1.XXXXXX")"
  export XDG_DATA_HOME="$dir/data" XDG_CONFIG_HOME="$dir/config"
}
# A case fails on any engine `ERROR:` line in its log (#280), except these, which cases log at exit
# on main today. Each has an open issue; remove its entry with the fix, never add one without.
#   #657: `N resources still in use at exit`   #658: gles3 `Texture with GL ID of N: leaked`
source scripts/engine_errors.sh
known_errors='resources still in use at exit|Texture with GL ID of [0-9]+: leaked'
fresh_userdata import
timeout 180 "$GODOT" --headless --path . --import

for test in "${tests[@]}"; do
  name="$(basename "$test" .gd)"
  i=$(( ${i:-0} + 1 )); [ $(( (i - 1) % shard_n + 1 )) -eq "$shard_k" ] || continue
  export VISUAL_CASE_OUTPUT="$(mktemp -d "$output/$name.XXXXXX")"
  fresh_userdata "$name"
  log="$VISUAL_CASE_OUTPUT/run.log"
  status=0
  env -u WAYLAND_DISPLAY LIBGL_ALWAYS_SOFTWARE=1 timeout "$case_timeout" \
      xvfb-run -a -s '-screen 0 1280x720x24' "$GODOT" --path . \
      --display-driver x11 --rendering-driver opengl3 --audio-driver Dummy \
      --resolution 1280x720 --fixed-fps 60 -s "res://$test" >"$log" 2>&1 || status=$?
  if [ "$status" -ne 0 ]; then
    cat "$log"
    if [ "$status" -eq 124 ]; then
      echo "VISUAL FAIL: $name timed out after ${case_timeout}s (raise VISUAL_CASE_TIMEOUT if the machine is just slow)." >&2
    else
      echo "VISUAL FAIL: $name exited with status $status." >&2
    fi
    exit 1
  fi
  cat "$log"
  allow="$known_errors"
  # The engine reports the bind failure this case provokes (#299).
  [ "$name" != host_port_in_use_test ] || allow+="|Couldn't create an ENet host"
  if engine_errors "$log" "$allow" >&2 ||
      ! find "$VISUAL_CASE_OUTPUT" -maxdepth 1 -name '*.png' -size +0c -print -quit | grep -q .; then
    echo "VISUAL FAIL: $name logged the engine error(s) above or produced no PNG." >&2
    exit 1
  fi
done
echo "VISUAL PASS ($output)"
