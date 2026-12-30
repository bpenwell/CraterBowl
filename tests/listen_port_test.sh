#!/usr/bin/env bash
# #925, #941: listen (scripts/wait_lib.sh) starts every smoke matchmaker and host. A port that a
# parallel run already holds must move the listener to another port, not fail the gate. A stub
# listener stands in for Godot: on a held port it prints "STUB on N: Can't create", as Godot does,
# and either keeps running (main.gd's --matchmaker) or exits (tests/mm_coop_server.gd).
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/wait_lib.sh

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/stub" <<'STUB'
#!/usr/bin/env bash
port=${1#--port=}
echo "$$" >> "$STUB_PIDS"
if [[ "$STUB_MODE" == silent ]]; then exec sleep 30; fi
if grep -qx "$port" "$STUB_HELD" || [[ "$STUB_MODE" == all-held ]]; then
  echo "ERROR: Couldn't create an ENet host."
  echo "STUB on $port: Can't create"
  [[ "$STUB_MODE" == exits ]] && exit 1
  exec sleep 30
fi
echo "STUB on $port: OK"
exec sleep 30
STUB
chmod +x "$tmp/stub"
export STUB_HELD="$tmp/held" STUB_PIDS="$tmp/pids"
fail() { echo "LISTEN PORT TEST FAIL: $1" >&2; cat "$tmp/out" "$tmp/log" >&2 2>/dev/null; exit 1; }

# run MODE HELD_FIRST: one listen; the first try is a held port when HELD_FIRST is set.
run() {
  : > "$STUB_PIDS"; : > "$STUB_HELD"; status=0
  if [[ -n "$2" ]]; then echo 24750 > "$STUB_HELD"; fi
  LISTEN_FIRST="$2" STUB_MODE="$1" listen "$tmp/log" "STUB on" timeout 60 "$tmp/stub" --port=@PORT@ > "$tmp/out" || status=$?
}
alive() { kill -0 "$1" 2>/dev/null; }
stop() { kill_tree "$LISTEN_PID"; wait "$LISTEN_PID" 2>/dev/null || true; }

for mode in keeps-running exits; do
  run "$mode" 24750
  [[ $status == 0 ]] || fail "$mode: a held first port must move to a free one (exit $status)"
  [[ $LISTEN_PORT != 24750 && $LISTEN_PORT -ge 20000 && $LISTEN_PORT -le 31999 ]] || fail "$mode: port $LISTEN_PORT"
  grep -qx "STUB on $LISTEN_PORT: OK" "$tmp/log" || fail "$mode: the log must be the listener that bound"
  ! grep -q "ERROR:" "$tmp/log" || fail "$mode: the failed bind's ERROR: must not reach the engine-error check"
  grep -q "STUB on 24750: Can't create, try 1 of 5" "$tmp/out" || fail "$mode: the retry must say which port was taken"
  ! alive "$(head -1 "$STUB_PIDS")" || fail "$mode: the listener on the held port must be stopped"
  alive "$LISTEN_PID" || fail "$mode: the bound listener must keep running"
  stop
  echo "LISTEN PORT OK: a listener on a held port ($mode) moves to $LISTEN_PORT"
done

run keeps-running ""
[[ $status == 0 && $(wc -l < "$STUB_PIDS") -eq 1 && $LISTEN_PORT -ge 20000 && $LISTEN_PORT -le 31999 ]] ||
  fail "a free random port must bind on the first try (exit $status, port $LISTEN_PORT)"
stop
echo "LISTEN PORT OK: a free port binds on the first try"

SECONDS=0
run all-held 24750
[[ $status == 1 && $(wc -l < "$STUB_PIDS") -eq 5 && $SECONDS -lt 30 ]] ||
  fail "every port taken must give up after LISTEN_TRIES tries, not WAIT_SECS (exit $status, $SECONDS s)"
! alive "$LISTEN_PID" || fail "a listener that gave up must be stopped"
echo "LISTEN PORT OK: every port taken gives up after 5 tries"

WAIT_SECS=1 run silent ""
[[ $status == 1 && $(wc -l < "$STUB_PIDS") -eq 1 ]] || fail "a listener that never answers is not a taken port: one try (exit $status)"
! alive "$LISTEN_PID" || fail "a listener that never answered must be stopped"
echo "LISTEN PORT OK: a listener that never answers fails without retrying"
echo "LISTEN PORT TEST PASS"
