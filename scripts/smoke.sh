#!/usr/bin/env bash
# Boot the main scene headless for N frames; fail on any script/engine error.
set -uo pipefail
cd "$(dirname "$0")/.."
. scripts/tick_rate.sh   # TICK_RATE for --fixed-fps (#301)
# Guard the same user data directory Godot uses, including isolated runs: Windows Godot ignores XDG
# and reads %APPDATA% (#497). crater-bowl is project.godot's custom_user_dir_name.
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) USERDATA="$(cygpath -u "$APPDATA")/crater-bowl" ;;
  *) USERDATA="${XDG_DATA_HOME:-$HOME/.local/share}/crater-bowl" ;;
esac
# Smoke's own scratch saves: user://test_{flow,menu,net,mm,mmc,coop}_* (game_flow, menu_flow, net,
# mm, and #263's co-op queue).
# Run alone, smoke uses the player's real user dir, so clear them before starting (a SIGKILLed run
# can't clean up) and on every exit path: each failure's `exit 1`, Ctrl-C and SIGTERM (#258).
clean_test_saves() { rm -rf "$USERDATA"/test_{flow,menu,net,mm,mmc,coop}_*; }
clean_test_saves
trap clean_test_saves EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
before=$(ls -l --time-style=+%s "$USERDATA"/{profile,leaderboard,ranked}.json "$USERDATA"/settings.cfg "$USERDATA"/replays 2>/dev/null)
GODOT="${GODOT:-godot}"
FRAMES="${FRAMES:-300}"
BOOT_TIMEOUT=60
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
timeout "$BOOT_TIMEOUT" "$GODOT" --headless --path . --quit-after "$FRAMES" > .smoke-output.log 2>&1
boot=$?
cat .smoke-output.log
case "$boot" in
  0) ;;
  124) echo "SMOKE FAIL: boot timed out after ${BOOT_TIMEOUT}s (log: .smoke-output.log)"; exit 1 ;;
  *) echo "SMOKE FAIL: boot exited with status $boot (log: .smoke-output.log)"; exit 1 ;;
esac
# Every single-process run below fails on any engine `ERROR:` line and prints it with its `at:`
# line (#280); the boot also fails on a warning's `at:` line. That includes the dummy renderer's
# mesh spam (`Parameter "m" is null`), which src/game/headless_mesh_guard.gd removes (#92).
# net_test.sh, mm_test.sh and mm_coop_test.sh check every host, client and matchmaker log with it too (#659).
source scripts/engine_errors.sh
if grep -E "SCRIPT ERROR|Parse Error|ERROR:|at: " .smoke-output.log | grep -q .; then
  echo "SMOKE FAIL: errors during boot"; exit 1
fi
echo "SMOKE PASS ($FRAMES frames)"
# The full gameplay flow and its segments can take more than four minutes on WSL (#878).
GAME_FLOW_TIMEOUT="${GAME_FLOW_TIMEOUT:-420}"
timeout "$GAME_FLOW_TIMEOUT" "$GODOT" --headless --path . --fixed-fps "$TICK_RATE" -s res://tests/game_flow.gd > .flow-output.log 2>&1
flow=$?
if [ "$flow" -eq 124 ]; then
  tail -20 .flow-output.log
  echo "GAME FLOW FAIL: timed out after ${GAME_FLOW_TIMEOUT}s (log: .flow-output.log)"
  exit 1
fi
grep -E "FLOW|GAME FLOW" .flow-output.log
if engine_errors .flow-output.log || [ $flow -ne 0 ]; then echo "GAME FLOW FAIL"; exit 1; fi
# Out-of-game flow: real menu scene + Launch autoload + in-process matchmaker
timeout 90 "$GODOT" --headless --path . --fixed-fps "$TICK_RATE" -s res://tests/menu_flow.gd -- --settings-file=user://test_menu_settings.cfg > .menu-flow.log 2>&1
menu=$?
grep -E "MENU (OK|FAIL|FLOW)" .menu-flow.log | grep -vE "MENU OK" ; echo "menu checks ok: $(grep -c 'MENU OK' .menu-flow.log)"
if engine_errors .menu-flow.log || [ $menu -ne 0 ]; then echo "MENU FLOW FAIL"; exit 1; fi
# Two-process online test (host + client over localhost)
./scripts/net_test.sh || exit 1
# Lobby seat cap (#54): in-process host + 8 joiners over localhost, on a port listen moves off when it's taken (#925)
. scripts/wait_lib.sh
listen .net-capacity.log "NET host on" timeout 60 "$GODOT" --headless --path . -s res://tests/net_capacity.gd -- --port=@PORT@ && wait "$LISTEN_PID"
cap=$?
grep -E "CAP FAIL|NET CAPACITY" .net-capacity.log
if engine_errors .net-capacity.log || [ $cap -ne 0 ]; then echo "NET CAPACITY FAIL"; exit 1; fi
# Matchmaking: matchmaker + 2 queued clients
# A failing run prints its whole output (what never happened + log tails), not just the verdict (#283).
for mode in casual competitive party chaos dupname; do
  MODE=$mode ./scripts/mm_test.sh > .mm-test.log 2>&1
  tail -1 .mm-test.log | grep -q "MM TEST PASS" || { cat .mm-test.log; echo "MM TEST FAIL ($mode)"; exit 1; }
done
echo "MM TEST PASS"
# Co-op vs bots queue (#263): host + matched client on one side, then solo coop through the real menu
./scripts/mm_coop_test.sh > .mm-coop-test.log 2>&1
tail -1 .mm-coop-test.log | grep -q "MM COOP TEST PASS" || { cat .mm-coop-test.log; echo "MM COOP TEST FAIL"; exit 1; }
timeout 90 "$GODOT" --headless --path . --fixed-fps "$TICK_RATE" -s res://tests/coop_queue_flow.gd -- --settings-file=user://test_coop_settings.cfg > .coop-flow.log 2>&1
coop=$?
grep -E "COOP (FAIL|FLOW)" .coop-flow.log; echo "coop checks ok: $(grep -c 'COOP OK' .coop-flow.log)"
if engine_errors .coop-flow.log || [ $coop -ne 0 ]; then tail -20 .coop-flow.log; echo "COOP FLOW FAIL"; exit 1; fi
after=$(ls -l --time-style=+%s "$USERDATA"/{profile,leaderboard,ranked}.json "$USERDATA"/settings.cfg "$USERDATA"/replays 2>/dev/null)
if [ "$before" != "$after" ]; then echo "USER DATA TOUCHED BY TESTS: $after"; exit 1; fi
echo "USER DATA UNTOUCHED"
