#!/usr/bin/env bash
# Boot check for the release builds export.sh made (#913, #933). The official 4.3 release templates are
# GCC LTO builds that log engine errors the editor binary never does (godotengine/godot#95512), so
# smoke's clean runs don't vouch for an export. Each run below fails on any engine `ERROR:` line
# (scripts/engine_errors.sh), a nonzero exit or timeout, or a missing line that shows it got there:
#   - the exported Linux binary, and the Windows exe through WSL interop: a practice drill, then a whole
#     bot match with 1-minute quarters (kickoff, tackle falls, an instant replay, the final whistle,
#     players of the game; `--quit-after-match`, src/game/components/match_trace.gd);
#   - the Linux release template on the project folder (tests/ isn't exported): tests/menu_flow.gd,
#     tests/game_flow.gd, then online play: scripts/net_test.sh and mm_test.sh with every host, client and
#     matchmaker on the template (#949). Needs an up-to-date import, which export.sh does first.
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
# SIDE_LOGS (net_test.sh, mm_test.sh): the host, client and matchmaker logs it writes, each held to the same
# rule with the same allowance (#949) and moved to $LOGS/NAME/.
check() {
  local name=$1 secs=$2 log="$LOGS/$1.log" data status=0 start=$SECONDS line want missing=() logs f bad=()
  IFS='|' read -ra want <<< "$3"
  shift 3
  [ -z "${SIDE_LOGS:-}" ] || rm -f $SIDE_LOGS   # a stale log from an earlier run isn't this run's
  data=$(mktemp -d)
  # user:// is XDG_DATA_HOME on Linux, APPDATA for the Windows exe (WSLENV hands it over as a Windows path).
  XDG_DATA_HOME="$data" APPDATA="$data" WSLENV="${WSLENV:+$WSLENV:}APPDATA/p" timeout "$secs" "$@" > "$log" 2>&1 || status=$?
  rm -rf "$data"
  logs=("$log")
  if [ -n "${SIDE_LOGS:-}" ]; then
    mkdir -p "$LOGS/$name"
    for f in $SIDE_LOGS; do [ -f "$f" ] && mv "$f" "$LOGS/$name/" && logs+=("$LOGS/$name/$f"); done
  fi
  for line in "${want[@]}"; do grep -qF -- "$line" "$log" || missing+=("'$line'"); done
  for f in "${logs[@]}"; do engine_errors "$f" "$ALLOW" && bad+=("$f"); done
  if [ ${#bad[@]} -gt 0 ]; then
    echo "EXPORT BOOT FAIL $name: engine errors (${bad[*]})"; fail=1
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
  # Online play: every process on the template; NO_IMPORT skips their editor --import (the template would boot the
  # game), and ENGINE_ALLOW holds their own log checks to the same allowance (a spectator's Esc menu logs #972's pair).
  NET=(env GODOT="$TPL/linux_release.x86_64" NO_IMPORT=1 ENGINE_ALLOW="$ALLOW")
  SIDE_LOGS='.net-*.log' check template-net 600 "NET TEST PASS" "${NET[@]}" ./scripts/net_test.sh
  SIDE_LOGS='.mm-server.log .mm-a.log .mm-b.log' check template-mm 300 "MM TEST PASS (casual)" "${NET[@]}" MODE=casual ./scripts/mm_test.sh
fi
[ "$fail" = 0 ] && echo "EXPORT BOOT CHECK PASS (v$VERSION, ${SECONDS}s)" || echo "EXPORT BOOT CHECK FAIL (logs: $LOGS)"
exit "$fail"
