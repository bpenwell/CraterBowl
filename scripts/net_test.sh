#!/usr/bin/env bash
# Two-process network test: headless host (5v5) + headless client (default 7v7, must adopt host size).
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
# A prior run can cross the tenth-game achievement threshold and alter the XP assertion (#419).
profile_dir="$(mktemp -d)" || exit 1
trap 'rm -rf "$profile_dir"' EXIT
godot_profile_dir="$profile_dir"
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) godot_profile_dir="$(cygpath -m "$profile_dir")" || exit 1 ;;
esac
host_profile="$godot_profile_dir/host.json"
client_profile="$godot_profile_dir/client.json"
watch_profile="$godot_profile_dir/watch.json"
. scripts/wait_lib.sh   # wait_for / log_has / show_logs / kill_tree: deadline polls, never fixed counts (#283)
source scripts/engine_errors.sh   # the one ERROR: matcher (#280); every log is checked at the end
# Every host, one-process cases included, starts through listen (wait_lib.sh): a free port, and a
# port a parallel run holds ("NET host on N: Can't create") moves the host to another one (#925).
# NO_IMPORT=1: GODOT is a release template (export_boot.sh, #949), which has no --import (it would boot the
# game and never exit); import with the editor binary first.
[ -n "${NO_IMPORT:-}" ] || "$GODOT" --headless --path . --import >/dev/null 2>&1 || true
if ! listen .net-host.log "NET host on" timeout $((115 + 2 * WAIT_SECS)) "$GODOT" --headless --path . -s res://tests/net_host.gd -- --host --port=@PORT@ --playclock=4 --no-kickoff --size=5 --start-when-ready --advertise=127.0.0.1 --name=Ann --profile-file="$host_profile" --leaderboard-file=user://test_net_lb.json --ranked-file=user://test_net_ranked.json --replay-dir=user://test_net_replays; then
  echo "NET TEST FAIL: host never listened on $LISTEN_PORT after ${WAITED}s"; show_logs .net-host.log; exit 1
fi
HOST=$LISTEN_PID
# Join the private lobby by its invite code (printed by the host).
CODE_RE="invite code: [0-9A-Z]{5}-[0-9A-Z]{5}"
if ! wait_for "$WAIT_SECS" "$HOST" log_has "$CODE_RE" .net-host.log; then
  kill_tree "$HOST"; wait "$HOST" 2>/dev/null
  echo "NET TEST FAIL: host never printed its invite code after ${WAITED}s"; show_logs .net-host.log; exit 1
fi
CODE=$(grep -oE "$CODE_RE" .net-host.log | head -1 | awk '{print $3}')
echo "invite code: $CODE"
# #868: the game joins by the same code with --watch (the menu's WATCH) and waits in the lobby
# before the player arrives; it watches the start, then leaves through the Esc menu.
WATCH_LOBBY="$(mktemp -u)"
timeout $((35 + WAIT_SECS)) "$GODOT" --headless --path . -s res://tests/net_client.gd -- --join="$CODE" --watch --lobby-file="$WATCH_LOBBY" --name=Watcher --settings-file=user://test_net_watch_settings.cfg --profile-file="$watch_profile" > .net-watch.log 2>&1 &
WATCH=$!
if ! wait_for "$WAIT_SECS" "$WATCH" test -f "$WATCH_LOBBY"; then
  kill_tree "$WATCH" "$HOST"; wait "$WATCH" "$HOST" 2>/dev/null
  echo "NET TEST FAIL: the spectator never reached the lobby after ${WAITED}s"; show_logs .net-watch.log .net-host.log; exit 1
fi
rm -f "$WATCH_LOBBY"
# #934: the client runs its final checks by FINAL_DEADLINE (90 s after launch) plus ~20 s of rematch, so its cap
# sits above that, and the host's (115 + 2 * WAIT_SECS) above the client's plus the startup waits before it.
timeout $((110 + WAIT_SECS)) "$GODOT" --headless --path . -s res://tests/net_client.gd -- --join="$CODE" --name=Ann --equip=number:88 --profile-file="$client_profile" > .net-client.log 2>&1
status=$?
wait "$WATCH"; watch_status=$?
kill_tree "$HOST"; wait "$HOST" 2>/dev/null
grep -E "NET " .net-client.log
grep -E "NET (OK|FAIL|WATCH)" .net-watch.log
if [ $status -ne 0 ]; then
  show_logs .net-client.log .net-host.log; echo "NET TEST FAIL"; exit 1
fi
if [ $watch_status -ne 0 ]; then
  show_logs .net-watch.log .net-host.log; echo "NET TEST FAIL (spectator)"; exit 1
fi
# #102: the host keys ranked records by the joiner's install id, sent as a lobby action.
CID=$(grep -oE "NET client install id [0-9a-f]{16,32}" .net-client.log | awk '{print $5}')
if [ -z "$CID" ] || ! grep -q "NET host got install id $CID" .net-host.log; then
  echo "NET TEST FAIL: host didn't receive the client's install id (client '${CID:-<none>}', host: $(grep 'NET host got install id' .net-host.log | head -1))"; exit 1
fi
echo "NET install id reached the host: $CID"
# #695: both voted Shuffle at FINAL, the joiner rated above the host: the new match swaps their sides (the client checks its own).
if ! grep -qx "NET host rematch shuffled by rating: host team 0 -> 1, peer team 1 -> 0" .net-host.log; then
  echo "NET TEST FAIL: rematch shuffle ($(grep -E 'NET (host rematch|rematch started)' .net-host.log | head -2))"; exit 1
fi
grep -E "NET (host rematch|rematch started)" .net-host.log
# host_loss LABEL HOST_LOG CLIENT_LOG CLIENT_ARGS HOST_ARGS...: a client (net_client.gd
# --host-loss) whose host dies (SIGKILL: no goodbye packet) once the client says it's armed must
# return to the menu with "Host disconnected" (#56). #86: the client's silence watchdog, not ENet's
# 5-30 s peer timeout, must do it: within DROP_AFTER (+ slack, asserted in net_client.gd).
host_loss() {
  local label=$1 hlog=$2 clog=$3 cargs=$4 port; shift 4
  if ! listen "$hlog" "NET host on" timeout $((80 + WAIT_SECS)) "$GODOT" --headless --path . -- --host --port=@PORT@ "$@" --no-kickoff --profile-file="$host_profile" --leaderboard-file=user://test_net_lb.json --ranked-file=user://test_net_ranked.json; then
    echo "NET TEST FAIL ($label): host never listened on $LISTEN_PORT after ${WAITED}s"; show_logs "$hlog"; exit 1
  fi
  HOST=$LISTEN_PID port=$LISTEN_PORT
  ARMED="$(mktemp -u)"
  # shellcheck disable=SC2086  # $cargs: zero or more flags
  timeout $((70 + WAIT_SECS)) "$GODOT" --headless --path . -s res://tests/net_client.gd -- --join=127.0.0.1 --port="$port" --host-loss $cargs --armed-file="$ARMED" --settings-file=user://test_net_hostloss_settings.cfg --profile-file="$client_profile" > "$clog" 2>&1 &
  CLIENT=$!
  wait_for "$WAIT_SECS" "$CLIENT" test -f "$ARMED" || echo "NET client never armed for the $label after ${WAITED}s; killing the host anyway"
  kill_tree "$HOST"   # SIGKILL the host godot: no goodbye packet
  wait "$HOST" 2>/dev/null
  wait "$CLIENT"; status=$?
  rm -f "$ARMED"
  grep -E "NET " "$clog"
  if [ $status -ne 0 ]; then
    show_logs "$clog" "$hlog"; echo "NET TEST FAIL ($label)"; exit 1
  fi
  # #800: the watchdog clock skips the part of a frame past SILENCE_STEP_MAX, so a starved client
  # (parallel check.sh) legitimately lets ENet's own timeout win. Accept that only when the client
  # reports >= 0.5 s of its own hitches; otherwise the watchdog must have fired.
  hitch=$(grep -oE "[0-9.]+s of it our own hitches" "$clog" | head -1 | cut -d's' -f1)
  if ! grep -q "NET host lost (silent" "$clog" && ! awk -v h="${hitch:-0}" 'BEGIN{exit !(h>=0.5)}'; then
    echo "NET TEST FAIL ($label): the silence watchdog didn't fire ($(grep 'NET host lost' "$clog"))"; exit 1
  fi
}
host_loss "host loss" .net-host2.log .net-hostloss.log "" --no-lobby
# #175: the host dies while the client waits, unready, in its quiet private lobby. The host's
# lobby heartbeat arms the same watchdog there (it used to wait for ENet's timeout).
host_loss "lobby host loss" .net-host4.log .net-lobbyloss.log --in-lobby --advertise=127.0.0.1
# Version handshake (#165): a client forced to protocol v0 must be refused by a current
# host with the readable reason on its join screen, via the existing refuse() path.
if ! listen .net-host3.log "NET host on" timeout $((40 + WAIT_SECS)) "$GODOT" --headless --path . -- --host --port=@PORT@ --no-kickoff --advertise=127.0.0.1 --profile-file="$host_profile" --leaderboard-file=user://test_net_lb.json --ranked-file=user://test_net_ranked.json; then
  echo "NET TEST FAIL (version mismatch): host never listened on $LISTEN_PORT after ${WAITED}s"; show_logs .net-host3.log; exit 1
fi
HOST=$LISTEN_PID
timeout $((30 + WAIT_SECS)) "$GODOT" --headless --path . -s res://tests/net_version_client.gd -- --join=127.0.0.1 --port="$LISTEN_PORT" --protocol-version=0 --profile-file="$client_profile" > .net-version.log 2>&1
status=$?
kill_tree "$HOST"; wait "$HOST" 2>/dev/null
grep -E "NET " .net-version.log
if [ $status -ne 0 ] || ! grep -q "NET refused peer .*Update Crater Bowl" .net-host3.log; then
  grep -E "NET refused" .net-version.log .net-host3.log | head; show_logs .net-version.log .net-host3.log; echo "NET TEST FAIL (version mismatch)"; exit 1
fi
# One-process cases (they host and join themselves): listen until the host is up, then wait for the verdict.
# #513: a peer seated mid-down gets the custom calls already in effect (one process: main hosts, a bare client joins).
# #916: and the host's seat table, which a second joiner enters and leaves again.
listen .net-late-join.log "NET host on" timeout $((30 + WAIT_SECS)) "$GODOT" --headless --path . -s res://tests/net_late_join.gd -- --port=@PORT@ --no-kickoff --profile-file="$host_profile" && wait "$LISTEN_PID"
status=$?
grep -E "NET (FAIL|LATE)" .net-late-join.log
if [ $status -ne 0 ]; then
  show_logs .net-late-join.log; echo "NET TEST FAIL (late join)"; exit 1
fi
# #793: delta snapshots over real ENet, the joiner's link dropping snapshots and delivering some late.
listen .net-delta.log "NET host on" timeout $((30 + WAIT_SECS)) "$GODOT" --headless --path . -s res://tests/net_delta.gd -- --port=@PORT@ --no-kickoff --profile-file="$host_profile" && wait "$LISTEN_PID"
status=$?
grep -E "NET (FAIL|DELTA)" .net-delta.log
if [ $status -ne 0 ]; then
  show_logs .net-delta.log; echo "NET TEST FAIL (delta snapshots)"; exit 1
fi
# #863: team / all text chat through the host: routing, a spoofed or oversize line, the rate cap, host and local mute.
listen .net-text-chat.log "NET host on" timeout $((30 + WAIT_SECS)) "$GODOT" --headless --path . -s res://tests/net_text_chat.gd -- --port=@PORT@ --no-kickoff --profile-file="$host_profile" && wait "$LISTEN_PID"
status=$?
grep -E "NET (FAIL|TEXT CHAT)" .net-text-chat.log
if [ $status -ne 0 ]; then
  show_logs .net-text-chat.log; echo "NET TEST FAIL (text chat)"; exit 1
fi
# #842: an actual client disconnects while carrying the ball; the bot finishes the same down.
listen .net-carrier-drop.log "NET host on" timeout $((30 + WAIT_SECS)) "$GODOT" --headless --path . -s res://tests/net_carrier_drop.gd -- --port=@PORT@ --no-kickoff --profile-file="$host_profile" && wait "$LISTEN_PID"
status=$?
grep -E "NET (FAIL|CARRIER DROP)" .net-carrier-drop.log
if [ $status -ne 0 ]; then
  show_logs .net-carrier-drop.log; echo "NET TEST FAIL (carrier disconnect)"; exit 1
fi
# #856: private seat picks, the host and five clients in one process; two ask for the last open seat at once.
listen .net-lobby-seats.log "NET host on" timeout $((40 + WAIT_SECS)) "$GODOT" --headless --path . -s res://tests/net_lobby_seats.gd -- --port=@PORT@ --profile-file="$host_profile" && wait "$LISTEN_PID"
status=$?
grep -E "NET (OK|FAIL|LOBBY SEATS)" .net-lobby-seats.log
if [ $status -ne 0 ] || ! grep -q "NET LOBBY SEATS PASS" .net-lobby-seats.log; then
  show_logs .net-lobby-seats.log; echo "NET TEST FAIL (lobby seats)"; exit 1
fi
# #698: 1v1 Catching in a private lobby (--mode=duel): the joiner plays the rival, its catches
# score on both sides, and its winning catch puts the result card up on both (host + client checks).
if ! listen .net-host5.log "NET host on" timeout $((60 + WAIT_SECS)) "$GODOT" --headless --path . -s res://tests/net_duel_host.gd -- --host --port=@PORT@ --mode=duel --start-when-ready --advertise=127.0.0.1 --profile-file="$host_profile" --leaderboard-file=user://test_net_lb.json --ranked-file=user://test_net_ranked.json; then
  echo "NET TEST FAIL (duel): host never listened on $LISTEN_PORT after ${WAITED}s"; show_logs .net-host5.log; exit 1
fi
HOST=$LISTEN_PID
timeout $((60 + WAIT_SECS)) "$GODOT" --headless --path . -s res://tests/net_duel_client.gd -- --join=127.0.0.1 --port="$LISTEN_PORT" --name=Bo --profile-file="$client_profile" > .net-duel.log 2>&1
status=$?
wait_for "$WAIT_SECS" "$HOST" log_has "NET DUEL HOST " .net-host5.log
kill_tree "$HOST"; wait "$HOST" 2>/dev/null
grep -E "NET (DUEL|OK|FAIL)" .net-duel.log .net-host5.log
if [ $status -ne 0 ] || ! grep -q "NET DUEL HOST PASS" .net-host5.log; then
  show_logs .net-duel.log .net-host5.log; echo "NET TEST FAIL (duel)"; exit 1
fi
# #152: the hurry-up preset in a private 3v3 Classic lobby: the joiner sees the host's U, then the same
# short lineup and PLAY :12 after an in-bounds tackle, and the normal ones after an out-of-bounds whistle.
if ! listen .net-host6.log "NET host on" timeout $((60 + WAIT_SECS)) "$GODOT" --headless --path . -s res://tests/net_hurry_up_host.gd -- --host --port=@PORT@ --size=3 --no-kickoff --start-when-ready --advertise=127.0.0.1 --profile-file="$host_profile" --leaderboard-file=user://test_net_lb.json --ranked-file=user://test_net_ranked.json; then
  echo "NET TEST FAIL (hurry-up): host never listened on $LISTEN_PORT after ${WAITED}s"; show_logs .net-host6.log; exit 1
fi
HOST=$LISTEN_PID
timeout $((45 + WAIT_SECS)) "$GODOT" --headless --path . -s res://tests/net_hurry_up_client.gd -- --join=127.0.0.1 --port="$LISTEN_PORT" --name=Bo --profile-file="$client_profile" > .net-hurry.log 2>&1
status=$?
wait_for "$WAIT_SECS" "$HOST" log_has "NET HURRY HOST " .net-host6.log
kill_tree "$HOST"; wait "$HOST" 2>/dev/null
grep -E "NET (HURRY|OK|FAIL)" .net-hurry.log .net-host6.log
if [ $status -ne 0 ] || ! grep -q "NET HURRY HOST PASS" .net-host6.log; then
  show_logs .net-hurry.log .net-host6.log; echo "NET TEST FAIL (hurry-up)"; exit 1
fi
# Any engine ERROR: fails, script errors included. Hosts end by kill_tree (no engine teardown, #622);
# Clients quit normally; net_client.gd drains its sounds first, or one still playing leaks at exit (#659).
for log in .net-client.log .net-watch.log .net-hostloss.log .net-lobbyloss.log .net-version.log .net-late-join.log .net-delta.log .net-carrier-drop.log .net-text-chat.log .net-duel.log .net-hurry.log \
    .net-host.log .net-host2.log .net-host3.log .net-host4.log .net-host5.log .net-host6.log .net-lobby-seats.log; do
  engine_errors "$log" && { echo "NET TEST FAIL: engine errors in $log"; exit 1; }
done
# #645: Godot warns when an unreliable packet (a snapshot) passes ENet's MTU and gets fragmented.
if grep -n "above the MTU" .net-host.log .net-host2.log .net-host3.log .net-host4.log .net-host5.log .net-carrier-drop.log .net-delta.log .net-host6.log; then
  echo "NET TEST FAIL: a host sent an unreliable packet over ENet's MTU"; exit 1
fi
echo "NET TEST PASS"
