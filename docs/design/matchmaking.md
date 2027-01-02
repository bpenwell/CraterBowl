# Matchmaker: pending hosts

The matchmaker protocol, queue rules and host election are in `docs/design/netcode.md` ("Matchmaker").
This doc owns three rules that sit on top of them: what happens between electing a host and relaying its
invite code (#303), the per-peer packet cap (#55), and new-player protection (#29).
Which protocol versions it queues, each only with itself during a rollout (`--accept-versions`, #222),
is in netcode.md "Version handshake".

## The rule

When `matchmaker.gd:tick` forms a match, `mm_server.gd` sends the elected host `match/host` and keeps
`pending[host] = {others, match, deadline}`. `others` are the other players' queue entries, not just
their ids. The match is relayed (`match/join` + code to every other) only when the host answers
`hosting` with a valid `code` before `deadline`.

The host **fails** if any of these happens first:

| Trigger | Where | Typical cause |
|---|---|---|
| The host disconnects from the matchmaker | `_on_peer_left` | It couldn't bind its game port and went back to the menu (#299/#305), crashed, or quit |
| No `hosting` within `HOST_REPLY_TIMEOUT` = 10 s | `_process`, before `tick` | It hung, or died without ENet noticing yet |
| `hosting` with an empty or malformed `code` | `hosting` handler | Nothing to join. Only a String in the exact `XXXXX-XXXXX` form `InviteCode.encode` makes passes (`InviteCode.is_canonical`, #55); anything else (lowercase, no dash, extra characters, more than 48 bits, not a String) is never relayed |

On failure `_drop_pending` erases the pending match and calls `Matchmaker.requeue(others)`:

- **The others keep their original `since`.** They have already waited at least a full match wait, so
  they go back as the oldest players in their group and re-form first. A casual group already past
  `CASUAL_WAIT` matches on the same tick (the timeout check runs before `tick` for that reason). We
  chose this over "back of the queue" because none of them did anything wrong. Nothing is sent to
  them: their clients never left "searching", so a re-queue is invisible except that a match now forms.
- **A connected host whose order expires receives `match/cancel` (#308).** This applies whether the
  frame tick observes the deadline first or the late invite code arrives first. Later replies are
  ignored. The cancelling server keeps the other players' wait times. The host closes its game
  connection, uses its existing matchmaker connection to enqueue solo, and starts a fresh wait.
  Reliable ordering on channel 0 keeps the reply from the old order ahead of the new enqueue.
- **Parties shrink to who came back.** If the failed host was in a party, its friends return with
  `party_size` set to the members re-queued, and a lone survivor queues solo. Otherwise the party
  could never be complete again and would wait forever.
- A joiner that disconnects while its host is pending is removed from `others`, so it is never
  re-queued.

## Why 10 seconds

A healthy host answers in the frame it receives the order: `main.gd` rebuilds the world and creates
the lobby synchronously in the `host_match` callback, then sends `hosting`. So the normal reply is
one round trip. 10 s leaves room for a slow world rebuild on weak hardware and for ENet resending
over a lossy link. It is shorter than ENet's own disconnect timeout (5–30 s), which is all the
disconnect path would otherwise have for a host that died silently. The joiners have already waited
8–15 s for the match to form, so a longer deadline would double their wait for nothing.

## Rate limit (#55)

`mm_server._on_packet` counts each peer's packets in one-second windows (`src/net/rate_limit.gd`) and
drops everything past `RATE_MAX` = 20 in a window, before decoding it. The first drop per peer per
window prints `MM rate cap: peer N over 20 messages/s`. The peer stays connected: a flood costs the
server a counter increment per packet, not a `list` reply (the costliest answer: up to 50 lobbies).

Why 20: a real client sends about one packet every 3 s (the server browser's `list` every 3 s, the lobby
advertiser's `register` every 5 s, one `enq`, at most one `hosting`, one solo retry). 20/s is far above that
and still bounds a flooder to 20 replies a second. Raise it only with a client that legitimately sends more.

## New-player protection (#29)

Every number lives in `src/sim/new_player.gd` (`NewPlayer`): the gate (`RANKED_LEVEL` 5, `RANKED_GAMES`
10), placements (`PLACEMENT_GAMES` 5, `PLACEMENT_K_MULT` 2) and the casual weight (`CASUAL_GAMES_WEIGHT`
5 rating points a game, `CASUAL_GAMES_CAP` 100 games).

- **The gate is on the matchmaker.** `enq` carries the client's `level` and `games` (finished matches,
  `profile.games`). `mm_server` refuses a `competitive` enqueue unless `NewPlayer.ranked_unlocked(level,
  games)` (level ≥ 5 or games ≥ 10) with `refused` and `why = NewPlayer.lock_reason(...)`, before the
  queue sees it; a client that sends neither (an older build, which a version bump keeps away anyway)
  reads as level 0 with 0 matches. The menu disables its Ranked button and says why (`src/ui/ranked_gate.gd`)
  so nobody queues to be turned away, but the menu is only the courtesy: the check is here.
  It is only as good as the numbers: level and matches come from the player's own `profile.json`, like
  the rating they queue with, so a tampered client can claim them (#28 owns trustworthy progression).
  Casual and co-op are never gated.
- **Casual weighs experience.** `Matchmaker._units` gives each unit a `skill`: in casual the average
  `NewPlayer.casual_skill(rating, games)` = rating + 5 × min(games, 100); every other queue uses the
  rating. Casual still has no window (waits never grow), but after the longest waiter it takes the
  closest skill first (ties: longest waiting), and `unit_teams` balances the draft by skill. So when more
  than a match is queued, a newcomer (1000, 0 games) plays other newcomers before a regular who never
  played ranked (1000, 100+ games = 1500), and two regulars in one match are split. When fewer than a
  full match are queued everybody plays, as before. Rejected: a casual window. It would make the
  newest players, who are the fewest, wait longest.
- **Placements are on the host.** The host's `ranked.gd` gives a player's first `PLACEMENT_GAMES`
  results of a season `K × PLACEMENT_K_MULT` (64), then the provisional 48 to 10 games, then 32, and
  `label()` reads `1032 Placement 3/5 (2-1)` instead of a tier until the fifth result. Per season, not
  lifetime, because `games` already resets each season and the soft reset halfway to 1000 is what a
  placement re-sorts. Clients only show the host's label and delta, so this part changes no wire.

## Tests

`tests/test_mm_pending_host.gd` drives the real `mm_server.gd` with the clock and socket stubbed:
host disconnect, timeout and empty code each re-queue the others and form a new match with a
different host; a host that answers in time is relayed unchanged; a joiner that left is not
re-queued; a failed host's party friend re-queues as a solo. The test also covers cancellation
at the deadline and verifies that a late code never reaches joiners, and that a malformed code
(#55) re-queues the others like an empty one.
`tests/test_net_rate_limits.gd` floods the real `mm_server.gd` with `RATE_MAX + 50` `list` packets in one
instant: the flooder gets `RATE_MAX` answers, another client is still answered and can queue, and the
flooder is answered again the next second.

`tests/test_new_player.gd` (#29) drives the real `mm_server.gd` with the socket stubbed: a level-4 player
with 3 matches, a client that sends neither field and mistyped fields are refused ranked with the reason,
level 5 or 10 matches queue, casual and co-op never ask. It also covers `k_for` and the placement label,
that an over-full casual queue groups regulars and newcomers apart, that the draft splits two regulars,
and that competitive ignores games played. `MODE=competitive` / `dupname` in `scripts/mm_test.sh` queue
with `--level=5`.

`tests/visual/matchmaker_host_timeout_test.gd` uses loopback ENet and advances the server clock
when the real host replies. It checks the host re-enqueues without its old party, releases its
game port and shows the training-ground search again.
