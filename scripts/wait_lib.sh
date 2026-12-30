# Shared waits and port picking for the multi-process smoke scripts (net_test.sh, mm_test.sh, mm_coop_test.sh). Source it.
# A loaded machine (load average 20-60 on WSL) can take many times longer to boot Godot than an
# idle one, so never wait for process startup with a fixed sleep or a fixed-count poll (#283):
# poll until a generous deadline, stop early when the process being waited on has exited, and on
# failure say what never happened and show the tail of the logs.

# Seconds to wait for one startup step (host listening, invite code printed, match started).
# Also the extra headroom added to each process's `timeout` cap, which is only a hang guard.
WAIT_SECS="${WAIT_SECS:-90}"
WAITED=0

# wait_for SECS "PIDS" CMD...: run CMD every 0.1 s until it succeeds (return 0), SECS pass, or
# any process in PIDS (space-separated, may be empty) has exited (return 1). Sets WAITED (s).
wait_for() {
  local start=$SECONDS end=$((SECONDS + $1)) pids=$2 p
  shift 2
  while :; do
    "$@" && { WAITED=$((SECONDS - start)); return 0; }
    for p in $pids; do
      kill -0 "$p" 2>/dev/null || { WAITED=$((SECONDS - start)); "$@"; return; }
    done
    [ "$SECONDS" -ge "$end" ] && { WAITED=$((SECONDS - start)); return 1; }
    sleep 0.1
  done
}

# kill_tree PID...: SIGKILL what runs under each PID (the godot under `timeout`; SIGKILL on timeout
# itself would orphan it). Git Bash has no pkill, so there it taskkills timeout's Windows process
# tree (#248). Use it, not `kill`, to stop a godot: under Git Bash a plain `kill` makes the native
# process call ExitProcess from an injected thread, so C++ statics tear down under a live engine and
# the log fills with bogus "Unreferenced static string" / "Pages in use" errors (#622).
kill_tree() {
  local p
  for p in "$@"; do
    case "$(uname -s)" in
      MINGW*|MSYS*|CYGWIN*) taskkill //F //T //PID "$(cat "/proc/$p/winpid" 2>/dev/null)" >/dev/null 2>&1 ;;
      *) pkill -9 -P "$p" 2>/dev/null ;;
    esac
  done
}

# log_has REGEX FILE...: some FILE has a line matching the extended regex.
log_has() { grep -qE -- "$1" "${@:2}" 2>/dev/null; }

# show_logs FILE...: the last LOG_TAIL (default 20) lines of each log, for a failure message.
show_logs() {
  local f
  for f in "$@"; do
    echo "--- last ${LOG_TAIL:-20} lines of $f"
    tail -n "${LOG_TAIL:-20}" "$f" 2>/dev/null
  done
}

# listen LOG LINE CMD...: start a listener (matchmaker or game host) in the background on a free UDP port.
# Every CMD argument's @PORT@ becomes the port; its output goes to LOG. The listener prints
# "LINE PORT: OK" once bound and "LINE PORT: <error>" when it can't bind (a port a parallel run holds
# gives "Can't create"): then it's killed and started again on another port, up to LISTEN_TRIES times
# (#925, #941). The first try is LISTEN_FIRST when set (mm_test.sh passes MMPORT), else random in
# 20000-31999, below the Linux and Windows ephemeral ranges. Sets LISTEN_PORT and LISTEN_PID.
# Returns 1 when the listener never says OK; it's stopped then, and WAITED is the last try's wait.
LISTEN_TRIES="${LISTEN_TRIES:-5}"
listen() {
  local log=$1 line=$2 try first=${LISTEN_FIRST:-}
  shift 2
  for ((try = 1; try <= LISTEN_TRIES; try++)); do
    LISTEN_PORT=${first:-$((20000 + RANDOM % 12000))}
    first=""
    "${@//@PORT@/$LISTEN_PORT}" > "$log" 2>&1 &
    LISTEN_PID=$!
    if wait_for "$WAIT_SECS" "$LISTEN_PID" log_has "^$line $LISTEN_PORT: " "$log"; then
      log_has "^$line $LISTEN_PORT: OK" "$log" && return 0
      echo "listen: $(grep -m1 -E "^$line $LISTEN_PORT: " "$log"), try $try of $LISTEN_TRIES; trying another port"
    fi
    kill_tree "$LISTEN_PID"; wait "$LISTEN_PID" 2>/dev/null
    log_has "^$line $LISTEN_PORT: " "$log" || return 1   # never answered: not a taken port
  done
  return 1
}
