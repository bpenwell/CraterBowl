#!/usr/bin/env bash
# #258: smoke.sh run alone uses the player's real user dir. Its scratch saves must be gone after
# every exit path (an early failure, a late failure, SIGTERM mid-run), stale ones from a killed run
# must not carry into the next run, and the player's own files must stay put.
set -euo pipefail
cd "$(dirname "$0")/.."

fixture="$(mktemp -d)"
# The fixture user dir goes in the variable Godot reads: APPDATA on Windows, so a smoke.sh that
# guards XDG there leaves the scratch saves behind (#497). The other variable is unset, as Godot
# ignores it: check.sh exports both, and the fixtures would follow its APPDATA on Linux (#597).
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) userdata_var=APPDATA other_var=XDG_DATA_HOME ;;
  *) userdata_var=XDG_DATA_HOME other_var=APPDATA ;;
esac
trap 'rm -rf "$fixture"' EXIT
mkdir "$fixture/scripts"
cp scripts/smoke.sh scripts/engine_errors.sh scripts/tick_rate.sh "$fixture/scripts/"
cp project.godot "$fixture/"   # tick_rate.sh reads the rate from it (#301)
# Stand-in for the net test: writes its scratch saves, then fails.
cat > "$fixture/scripts/net_test.sh" <<'NET'
#!/usr/bin/env bash
d="${APPDATA:-$XDG_DATA_HOME}/crater-bowl"   # user://: APPDATA on Windows, XDG elsewhere
mkdir -p "$d/test_net_replays" && touch "$d/test_net_lb.json" "$d/test_net_hostloss_settings.cfg" "$d/test_net_replays/a.replay"
echo "NET TEST FAIL (fixture)"; exit 1
NET
chmod +x "$fixture/scripts/net_test.sh"
cat > "$fixture/godot" <<'GODOT'
#!/usr/bin/env bash
d="${APPDATA:-$XDG_DATA_HOME}/crater-bowl"   # user://: APPDATA on Windows, XDG elsewhere
case "$*" in
  *--quit-after*) [[ "$FIXTURE" == boot ]] && exit 1; exit 0 ;;
  *res://tests/game_flow.gd*)
    mkdir -p "$d/test_flow_replays" && touch "$d/test_flow_profile.json" "$d/test_flow_settings.cfg" "$d/test_flow_replays/a.replay"
    echo "  FLOW OK fixture"
    if [[ "$FIXTURE" == term ]]; then touch "$d/../flow-started"; exec sleep 2; fi ;;
  *res://tests/menu_flow.gd*) touch "$d/test_menu_settings.cfg" "$d/test_menu_profile.json" ;;
esac
exit 0
GODOT
chmod +x "$fixture/godot"

# The player's real saves, plus leftovers a SIGKILLed earlier run couldn't clean.
seed() {
  rm -rf "$fixture/user-data"; mkdir -p "$fixture/user-data/crater-bowl/test_mm_b_replays"
  local d="$fixture/user-data/crater-bowl"
  echo '{"xp":7}' > "$d/profile.json"; echo '[audio]' > "$d/settings.cfg"
  touch "$d/test_mm_profile.json" "$d/test_menu_settings.cfg" "$d/test_coop_settings.cfg" "$d/test_mmc_a_profile.json"
}
check_clean() {   # CASE STATUS OUTPUT
  local d="$fixture/user-data/crater-bowl" left
  left="$(cd "$d" && ls -d test_* 2>/dev/null || true)"
  if [[ -n "$left" || "$(cat "$d/profile.json")" != '{"xp":7}' || "$(cat "$d/settings.cfg")" != '[audio]' ]]; then
    printf 'SMOKE CLEANUP TEST FAIL (%s, exit %s): left [%s]\n%s\n' "$1" "$2" "$left" "$3" >&2; exit 1
  fi
}
run_smoke() { env -u "$other_var" GODOT="$fixture/godot" "$userdata_var=$fixture/user-data" FIXTURE="$1" bash "$fixture/scripts/smoke.sh" 2>&1; }

# Early failure: boot fails before any scenario runs; the stale leftovers still go.
seed; status=0; out="$(run_smoke boot)" || status=$?
[[ $status == 1 && "$out" == *"SMOKE FAIL"* ]] || { printf 'boot: exit %s\n%s\n' "$status" "$out" >&2; exit 1; }
check_clean boot "$status" "$out"

# Late failure: game_flow, menu_flow and the net test write their saves, then the net test fails.
seed; status=0; out="$(run_smoke net)" || status=$?
[[ $status == 1 && "$out" == *"NET TEST FAIL (fixture)"* ]] || { printf 'net: exit %s\n%s\n' "$status" "$out" >&2; exit 1; }
check_clean net "$status" "$out"

# SIGTERM while game_flow is running.
seed; env -u "$other_var" GODOT="$fixture/godot" "$userdata_var=$fixture/user-data" FIXTURE=term bash "$fixture/scripts/smoke.sh" > "$fixture/term.log" 2>&1 &
pid=$!
for _ in $(seq 100); do [[ -e "$fixture/user-data/flow-started" ]] && break; sleep 0.1; done
[[ -e "$fixture/user-data/flow-started" ]] || { cat "$fixture/term.log" >&2; echo "game_flow fixture never started" >&2; exit 1; }
kill -TERM "$pid"; status=0; wait "$pid" || status=$?
[[ $status == 143 ]] || { printf 'term: exit %s\n' "$status" >&2; cat "$fixture/term.log" >&2; exit 1; }
check_clean term "$status" "$(cat "$fixture/term.log")"
echo "SMOKE CLEANUP TEST PASS"
