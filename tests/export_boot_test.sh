#!/usr/bin/env bash
# #933: scripts/export_boot.sh runs the release builds through a drill, a whole bot match and the
# menu and game flows. Stub binaries stand in for the exported build and the release template: a
# clean run passes, a release-only engine error in the match fails, a match that never reaches the
# end of the postgame fails, and the engine popup errors (#948, #972) are the only ones let through:
# another disconnect miss on root still fails.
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
chmod +x "$fixture/build/linux/CraterBowl.x86_64" "$fixture/home/.local/share/godot/export_templates/4.3.stable/linux_release.x86_64"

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
  "EXPORT BOOT OK template-game-flow" "EXPORT BOOT CHECK PASS (v$version"
expect release-error 1 "skeleton_updated" "EXPORT BOOT FAIL linux-match: engine errors" "EXPORT BOOT CHECK FAIL"
expect unfinished 1 "EXPORT BOOT FAIL linux-match: exit 0, never printed 'MATCH TRACE: postgame over'"
expect popup 0 "EXPORT BOOT OK template-menu-flow" "EXPORT BOOT CHECK PASS"
expect root-other 1 "size_changed" "EXPORT BOOT FAIL template-menu-flow: engine errors"
echo "EXPORT BOOT TEST PASS"
