#!/usr/bin/env bash
# Boot check for the release builds export.sh made (#913, #933). The official 4.3 release templates are
# GCC LTO builds that log engine errors the editor binary never does (godotengine/godot#95512), so
# smoke's clean runs don't vouch for an export. Each run below fails on any engine `ERROR:` line
# (scripts/engine_errors.sh), a nonzero exit or timeout, or a missing line that shows it got there:
#   - the exported Linux binary, and the Windows exe through WSL interop: a practice drill, then a whole
#     bot match with 1-minute quarters (kickoff, tackle falls, an instant replay, the final whistle,
#     players of the game; `--quit-after-match`, src/game/components/match_trace.gd);
#   - the Linux release template on the project folder (tests/ isn't exported): tests/menu_flow.gd and
#     tests/game_flow.gd. Needs an up-to-date import, which export.sh does first.
# Every run gets a throwaway user dir. Logs: build/export-boot/<run>.log.
# Usage: ./scripts/export_boot.sh   (export.sh runs it after building; CI's export-boot job runs the
# template part, with no build/)
set -uo pipefail
cd "$(dirname "$0")/.."
. scripts/engine_errors.sh
. scripts/tick_rate.sh
VERSION="$(tr -d '[:space:]' < VERSION)"
TPL="$HOME/.local/share/godot/export_templates/4.3.stable"
# Known release-only errors, each with an open issue; drop a pattern when its issue closes.
# #972 (from #948): every embedded engine Popup (OptionButton/PopupMenu lists, tooltips, LineEdit's menu)
# misses its disconnect from root when it closes or is freed, and re-opening one logs "already connected".
# Engine-only (a bare PopupMenu does it), harmless, fixed upstream in 4.8 (godotengine/godot#89657, #87626).
ALLOW="connection from 'root:<Window#[0-9]+>'[.] Signal: '(focus_entered|tree_exited)', callable: ''|Signal '(focus_entered|tree_exited)' is already connected to given callable ''"
LOGS=build/export-boot
rm -rf "$LOGS" && mkdir -p "$LOGS"
fail=0

# check NAME SECS 'LINE|LINE...' COMMAND...: COMMAND must exit 0 within SECS, log no engine error and print every LINE.
check() {
  local name=$1 secs=$2 log="$LOGS/$1.log" data status=0 start=$SECONDS line want missing=()
  IFS='|' read -ra want <<< "$3"
  shift 3
  data=$(mktemp -d)
  # user:// is XDG_DATA_HOME on Linux, APPDATA for the Windows exe (WSLENV hands it over as a Windows path).
  XDG_DATA_HOME="$data" APPDATA="$data" WSLENV="${WSLENV:+$WSLENV:}APPDATA/p" timeout "$secs" "$@" > "$log" 2>&1 || status=$?
  rm -rf "$data"
  for line in "${want[@]}"; do grep -qF -- "$line" "$log" || missing+=("'$line'"); done
  if engine_errors "$log" "$ALLOW"; then
    echo "EXPORT BOOT FAIL $name: engine errors ($log)"; fail=1
  elif [ "$status" -ne 0 ] || [ ${#missing[@]} -gt 0 ]; then
    tail -15 "$log"
    echo "EXPORT BOOT FAIL $name: exit $status$([ ${#missing[@]} -gt 0 ] && echo ", never printed ${missing[*]}") ($log)"; fail=1
  else
    echo "EXPORT BOOT OK $name ($((SECONDS - start))s)"
  fi
}

DRILL=(--headless --quit-after 240 -- --practice=passing)
# 60000 frames is 1000 s of match time, well past a 4 x 1:00 match; --quit-after-match ends it sooner.
MATCH=(--headless --fixed-fps "$TICK_RATE" --quit-after 60000 -- --quarter-minutes=1 --toss=0 --quit-after-match)
SEEN="MATCH TRACE: tackle fall|MATCH TRACE: instant replay|PLAYERS OF THE GAME|MATCH TRACE: postgame over"
bin=build/linux/CraterBowl.x86_64
if [ -x "$bin" ]; then
  check linux-drill 60 "Crater Bowl v$VERSION (Linux)" "$bin" "${DRILL[@]}"
  check linux-match 600 "Crater Bowl v$VERSION (Linux)|$SEEN" "$bin" "${MATCH[@]}"
fi
exe=build/windows/CraterBowl.exe
if [ -f "$exe" ]; then
  if grep -qi microsoft /proc/version 2>/dev/null; then
    check windows-drill 60 "Crater Bowl v$VERSION (Windows)" "$exe" "${DRILL[@]}"
    check windows-match 600 "Crater Bowl v$VERSION (Windows)|$SEEN" "$exe" "${MATCH[@]}"
  else
    echo "EXPORT BOOT SKIP windows: the exe runs only under WSL interop (#933)"
  fi
fi
if [ -x "$TPL/linux_release.x86_64" ]; then
  check template-menu-flow 120 "MENU FLOW PASS" "$TPL/linux_release.x86_64" --headless --path . --fixed-fps "$TICK_RATE" \
    -s res://tests/menu_flow.gd -- --settings-file=user://test_menu_settings.cfg
  check template-game-flow 420 "GAME FLOW PASS" "$TPL/linux_release.x86_64" --headless --path . --fixed-fps "$TICK_RATE" \
    -s res://tests/game_flow.gd
fi
[ "$fail" = 0 ] && echo "EXPORT BOOT CHECK PASS (v$VERSION, ${SECONDS}s)" || echo "EXPORT BOOT CHECK FAIL (logs: $LOGS)"
exit "$fail"
