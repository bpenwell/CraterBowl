#!/usr/bin/env bash
# #933: scripts/export_boot.sh runs the release builds through a drill, a whole bot match and the
# menu and game flows. Stub binaries stand in for the exported build and the release template: a
# clean run passes, a release-only engine error in the match fails, a match that never reaches the
# end of the postgame fails, and the engine popup errors (#948, #972) are the only ones let through:
# another disconnect miss on root still fails. Online play (#949): stub net_test.sh and mm_test.sh, which
# check their logs like the real ones, must get the template, no editor import and the allowance; an
# unexpected error in a client or matchmaker log fails, named, and a stale log from an earlier run doesn't count.
set -euo pipefail
cd "$(dirname "$0")/.."

fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT
mkdir -p "$fixture/scripts" "$fixture/build/linux" "$fixture/home/.local/share/godot/export_templates/4.3.stable"
cp scripts/export_boot.sh scripts/engine_errors.sh scripts/tick_rate.sh "$fixture/scripts/"
cp project.godot VERSION "$fixture/"
version="$(tr -d '[:space:]' < VERSION)"
cat > "$fixture/build/linux/CraterBowl.x86_64" <<GAME
#!/usr/bin/env bash
echo "Crater Bowl v$version (Linux)"
GAME
cat >> "$fixture/build/linux/CraterBowl.x86_64" <<'GAME'
[ -n "${XDG_DATA_HOME:-}" ] || { echo "ERROR: no throwaway user dir"; exit 1; }
case "$*" in *--quit-after-match*)
  echo "MATCH TRACE: tackle fall"
  if [ "$FIXTURE" = release-error ]; then
    echo "ERROR: Attempt to disconnect a nonexistent connection from 'Skeleton3D:<Skeleton3D#1>'. Signal: 'skeleton_updated', callable: ''."
    echo "   at: _disconnect (core/object/object.cpp:1462)"
  fi
  echo "MATCH TRACE: instant replay"
  echo "PLAYERS OF THE GAME: A (QB 9.0)"
  [ "$FIXTURE" = unfinished ] || echo "MATCH TRACE: postgame over, quitting" ;;
esac
GAME
cat > "$fixture/home/.local/share/godot/export_templates/4.3.stable/linux_release.x86_64" <<'TPL'
#!/usr/bin/env bash
case "$*" in
  *menu_flow.gd*)
    if [ "$FIXTURE" = popup ]; then
      echo "ERROR: Attempt to disconnect a nonexistent connection from 'root:<Window#60213429512>'. Signal: 'focus_entered', callable: ''."
      echo "   at: _disconnect (core/object/object.cpp:1462)"
      echo "ERROR: Signal 'tree_exited' is already connected to given callable '' in that object."
    fi
    if [ "$FIXTURE" = root-other ]; then
      echo "ERROR: Attempt to disconnect a nonexistent connection from 'root:<Window#60213429512>'. Signal: 'size_changed', callable: ''."
    fi
    echo "MENU FLOW PASS" ;;
  *game_flow.gd*) echo "GAME FLOW PASS" ;;
esac
TPL
# net_test.sh / mm_test.sh stand-in: a log per process, then it fails on an engine error in one, as the real ones do.
cat > "$fixture/scripts/net_test.sh" <<'NET'
#!/usr/bin/env bash
cd "$(dirname "$0")/.."
. scripts/engine_errors.sh
case "$0" in
  *mm_test.sh) word=MM logs=".mm-server.log .mm-a.log .mm-b.log" pass="MM TEST PASS ($MODE)" ;;
  *) word=NET logs=".net-host.log .net-client.log .net-watch.log" pass="NET TEST PASS" ;;
esac
[ "${NO_IMPORT:-}" = 1 ] && [ "$GODOT" = "$HOME/.local/share/godot/export_templates/4.3.stable/linux_release.x86_64" ] ||
  { echo "$word TEST FAIL: not on the template without an import (GODOT=$GODOT)"; exit 1; }
for log in $logs; do echo "$word OK" > "$log"; done
case "$word-$FIXTURE" in
  NET-net-popup) printf '%s\n' "ERROR: Attempt to disconnect a nonexistent connection from 'root:<Window#37195089140>'. Signal: 'focus_entered', callable: ''." \
    "ERROR: Attempt to disconnect a nonexistent connection from 'root:<Window#37195089140>'. Signal: 'tree_exited', callable: ''." >> .net-watch.log ;;
  NET-net-error) echo "ERROR: Condition \"!is_inside_tree()\" is true. Returning: Transform3D()" >> .net-client.log ;;
  MM-mm-error) echo "ERROR: Attempt to disconnect a nonexistent connection from 'SceneTree'. Signal: 'node_removed', callable: ''." >> .mm-server.log ;;
esac
for log in $logs; do engine_errors "$log" && { echo "$word TEST FAIL: engine errors in $log"; exit 1; }; done
echo "$pass"
NET
cp "$fixture/scripts/net_test.sh" "$fixture/scripts/mm_test.sh"
echo "ERROR: from an earlier run" > "$fixture/.net-stale.log"
chmod +x "$fixture/build/linux/CraterBowl.x86_64" "$fixture/home/.local/share/godot/export_templates/4.3.stable/linux_release.x86_64" \
  "$fixture/scripts/net_test.sh" "$fixture/scripts/mm_test.sh"

run() { HOME="$fixture/home" FIXTURE="$1" bash "$fixture/scripts/export_boot.sh" 2>&1; }
expect() {   # CASE WANT_STATUS TEXT...: the run exits WANT_STATUS and prints every TEXT
  local name=$1 want=$2 status=0 out t; shift 2
  out="$(run "$name")" || status=$?
  [ "$status" = "$want" ] || { printf 'EXPORT BOOT TEST FAIL (%s): exit %s, want %s\n%s\n' "$name" "$status" "$want" "$out" >&2; exit 1; }
  for t in "$@"; do
    grep -qF -- "$t" <<< "$out" || { printf 'EXPORT BOOT TEST FAIL (%s): no "%s"\n%s\n' "$name" "$t" "$out" >&2; exit 1; }
  done
}

expect clean 0 "EXPORT BOOT OK linux-drill" "EXPORT BOOT OK linux-match" "EXPORT BOOT OK template-menu-flow" \
  "EXPORT BOOT OK template-game-flow" "EXPORT BOOT OK template-net" "EXPORT BOOT OK template-mm" "EXPORT BOOT CHECK PASS (v$version"
expect release-error 1 "skeleton_updated" "EXPORT BOOT FAIL linux-match: engine errors" "EXPORT BOOT CHECK FAIL"
expect unfinished 1 "EXPORT BOOT FAIL linux-match: exit 0, never printed 'MATCH TRACE: postgame over'"
expect popup 0 "EXPORT BOOT OK template-menu-flow" "EXPORT BOOT CHECK PASS"
expect root-other 1 "size_changed" "EXPORT BOOT FAIL template-menu-flow: engine errors"
expect net-popup 0 "EXPORT BOOT OK template-net" "EXPORT BOOT CHECK PASS"
expect net-error 1 "is_inside_tree" "EXPORT BOOT FAIL template-net: engine errors" "build/export-boot/template-net/.net-client.log"
expect mm-error 1 "node_removed" "EXPORT BOOT FAIL template-mm: engine errors" "build/export-boot/template-mm/.mm-server.log"
echo "EXPORT BOOT TEST PASS"
