#!/usr/bin/env bash
# Co-op vs bots matchmaking (#263): matchmaker + 2 headless clients queued `coop` 3v3.
# The matchmaker elects a host, the other client joins by the relayed invite code, both humans
# are seated on team 0 (team 1 stays AI), and the match is not ranked. The solo case (one human,
# no joiner) runs in tests/coop_queue_flow.gd through the real menu.
# #857: the two then share a public team, so they elect its QB (tests/qb_vote_client.gd drives
# both): after the toss both vote Ben, who has a career QB line, then at halftime both vote Ann.
# #916: both machines name every seat the host's way (qb_vote_client.gd prints `SEATS: ...`): the joiner
# names itself and the host from kickoff, and follows both QB swaps.
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
LISTEN_FIRST="${MMPORT:-}"   # the matchmaker port to try first; listen (wait_lib.sh) moves off a taken one (#941)
. scripts/wait_lib.sh
LOGS=".mmc-server.log .mmc-a.log .mmc-b.log"
fail() { kill_tree ${A:-} ${B:-} ${MM:-}; wait ${A:-} ${B:-} ${MM:-} 2>/dev/null; echo "MM COOP TEST FAIL: $1"; show_logs $LOGS; exit 1; }
rm -f $LOGS
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
# The fixture receives ordinary enqueues but holds matching until both clients are present.
listen .mmc-server.log "MM server on" timeout $((80 + WAIT_SECS)) "$GODOT" --headless --path . -s res://tests/mm_coop_server.gd -- --port=@PORT@ ||
  fail "matchmaker never listened on $LISTEN_PORT after ${WAITED}s"
MM=$LISTEN_PID MMPORT=$LISTEN_PORT
client() {   # client NAME RATING LOG
  timeout $((75 + WAIT_SECS)) "$GODOT" --headless --path . -s res://tests/qb_vote_client.gd -- --queue=coop --mm=127.0.0.1:"$MMPORT" --size=3 --advertise=127.0.0.1 \
    --name="$1" --rating="$2" --profile-file=user://test_mmc_$1_profile.json --leaderboard-file=user://test_mmc_$1_lb.json \
    --ranked-file=user://test_mmc_$1_ranked.json --qb-pick=Ben --qb-repick=Ann > "$3" 2>&1 &
}
client Ann 400 .mmc-a.log; A=$!
wait_for "$WAIT_SECS" "$MM $A" log_has "^MM enqueue [0-9]+ -> true" .mmc-server.log || fail "first client never reached the queue after ${WAITED}s"
# Ratings 1600 apart: a competitive window would keep them apart for a minute; coop ignores rating.
client Ben 2000 .mmc-b.log; B=$!
solo_match() { log_has '^MM formed coop 3v3: \[[0-9]+\]' .mmc-server.log; }
settled() {
  solo_match || { log_has "NET match started" .mmc-a.log .mmc-b.log && log_has "NET assigned athlete" .mmc-a.log .mmc-b.log \
    && log_has "^QB ELECTED team 0 round 2" .mmc-a.log .mmc-b.log; }
}
ok=0
wait_for "$WAIT_SECS" "$MM $A $B" settled && ok=1
# Ann hosts on athlete 0 (the QB), Ben joins on 1; round 1 swaps them, the halftime re-vote swaps them back.
S1="SEATS: 0 Ann, 1 Ben, 2 Bot, 3 Bot, 4 Bot, 5 Bot"
S2="SEATS: 0 Ben, 1 Ann, 2 Bot, 3 Bot, 4 Bot, 5 Bot"
named_in_order() { awk -v a="$S1" -v b="$S2" 'BEGIN { n = 0; want[0] = a; want[1] = b; want[2] = a } $0 == want[n] { n++ } END { exit n < 3 }' "$1"; }
both_named() { named_in_order .mmc-a.log && named_in_order .mmc-b.log; }
named=0
[ $ok -eq 1 ] && wait_for 20 "$A $B" both_named && named=1
kill_tree $A $B $MM; wait $A $B $MM 2>/dev/null
grep -hE "^MM |^QUEUE|NET match started|NET seats|NET assigned|^QB |^SEATS" .mmc-server.log .mmc-a.log .mmc-b.log
# Every process ends by kill_tree (no engine teardown), so any engine ERROR: is real (#659).
source scripts/engine_errors.sh   # the one ERROR: matcher (#280), script errors included
for log in $LOGS; do
  engine_errors "$log" && { echo "MM COOP TEST FAIL: engine errors in $log"; exit 1; }
done
if solo_match; then fail "the matchmaker formed a solo game in the two-client case"; fi
[ $ok -eq 1 ] || fail "no coop match started with a seated joiner after ${WAITED}s"
grep -qE "^MM formed coop 3v3: \[[0-9]+, [0-9]+\]" .mmc-server.log || fail "the matchmaker didn't form one coop 3v3 with both players"
grep -qE "NET match started: 3v3.*(Ann ✓, Ben ✓|Ben ✓, Ann ✓)" .mmc-a.log .mmc-b.log || fail "the started match isn't the queued 3v3 with both players"
# Both humans on team 0 (team 1 is AI), and never ranked.
grep -qE "NET seats: (Ann->0, Ben->0|Ben->0, Ann->0) \(ranked=false" .mmc-a.log .mmc-b.log || fail "coop seating/ranked line wrong"
grep -q "QUEUE matched (coop): hosting" .mmc-a.log .mmc-b.log || fail "no client hosted the coop match"
grep -q "QUEUE matched: joining" .mmc-a.log .mmc-b.log || fail "no client joined the coop match"
# #857: the host opened the vote with the QBR from its leaderboard, both panels showed it (one over
# the wire), Ben won round 1 and moved to QB on his own machine, and the halftime re-vote put Ann back.
grep -qE "^QB VOTE team 0 round 1 open: .*Ben QBR 119\.8" .mmc-a.log .mmc-b.log || fail "the host didn't open round 1 with Ben's career QBR"
for log in .mmc-a.log .mmc-b.log; do
  grep -qE "^QB VOTE seen round 1: (Ann QBR -, Ben QBR 119\.8|Ben QBR 119\.8, Ann QBR -)$" "$log" || fail "no QB vote panel with both candidates' QBR in $log"
  grep -qE "^QB VOTE seen round 2: " "$log" || fail "no halftime re-vote panel in $log"
done
grep -qE "^QB ELECTED team 0 round 1: Ben \(2 of 2 votes\)" .mmc-a.log .mmc-b.log || fail "both votes didn't elect Ben in round 1"
grep -qE "^QB ELECTED team 0 round 2: Ann \(2 of 2 votes\)" .mmc-a.log .mmc-b.log || fail "the halftime re-vote didn't elect Ann"
grep -qx "QB VOTE: you now play athlete [0-9]* (QB/LB)" .mmc-b.log || fail "Ben's machine never took the QB athlete"
grep -A1000 "you now play athlete [0-9]* (QB/LB)" .mmc-b.log | grep -qx "QB VOTE: you now play athlete [0-9]* (WR/CB)" || fail "Ben's machine didn't hand QB back at halftime"
for log in .mmc-a.log .mmc-b.log; do
  named_in_order "$log" || fail "$log didn't name the seats the host's way at kickoff, after round 1 and after halftime (want '$S1', '$S2', '$S1'; got: $(grep '^SEATS' "$log" | tr '\n' '|'))"
done
echo "MM COOP TEST PASS"
