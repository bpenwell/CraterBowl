# Netcode

Scope: how online play is built — the listen-server session, wire messages, validation, snapshots,
prediction/interpolation, lobby, matchmaker, invite codes and UPnP. Feature-level behavior (what players
see when hosting, joining, queueing) lives in `docs/features/` (online play). Layering and the tick loop:
`docs/design/architecture.md`. Voice (planned, ENet channel 2): `docs/design/voice-chat.md`.

## Topology and rates

- **Listen server.** The host runs the authoritative sim and also plays as peer 1 (`main.gd:LOCAL_PLAYER`).
  Clients talk only to the host. `NetSession` (`src/net/net_session.gd`) is a `Node` with its own
  `SceneMultiplayer`, used only for raw `send_bytes` / `peer_packet` (no RPCs). Its client-to-client relay is
  disabled because clients communicate only with the host. Why: high-level RPCs and
  `MultiplayerSynchronizer` tie sim state to scene nodes, which fights the pure sim, while our own snapshot codec
  keeps bandwidth explicit and testable. Lockstep was rejected as too fragile over the internet with 14 athletes.
- Game port `NetSession.DEFAULT_PORT = 24565`, `MAX_PEERS = 13` player connections (7v7 minus the host).
  Direct-hosted lobbies reserve four more ENet connections for spectators (#867). Queue hosts use
  `main_menu.gd:QUEUE_HOST_PORT = 24566` from the menu, or a random 25000–29999 if `--host-port` isn't given.
- **Rates:** sim 60 Hz (physics tick); client input sent every tick (60 Hz); snapshots at 30 Hz in LIVE and
  15 Hz in PRESNAP and DEAD, plus always on the tick the phase changes (`src/net/snapshot_rate.gd`, #164); clients render others `INTERP_DELAY = 0.1` s
  in the past, so even the 15 Hz stream (67 ms apart) has a snapshot on each side of the drawn time.
- Encoding: every message is a `Dictionary` → `var_to_bytes`; receivers use `bytes_to_var` (never
  decodes objects) and drop anything that isn't a Dictionary. Routing key is `msg.k`. The exception is
  the snapshot: since protocol 35 it travels in a binary format ([Snapshot wire format](#snapshot-wire-format-164)),
  told apart by its first byte, and since protocol 64 mostly as a delta on the client's last acked one
  ([Delta snapshots](#delta-snapshots-793)).
- Channels (`NetSession._send`): reliable → `TRANSFER_MODE_RELIABLE` on channel 0; unreliable →
  `TRANSFER_MODE_UNRELIABLE_ORDERED` on channel 1.

## Peer / athlete assignment

- `host(port, assign, release)`: `main.gd:_host_game` passes `roster.auto_assign(peer)` / `roster.release(peer)`.
- `_on_peer_connected` admits nobody yet: the peer waits in `_awaiting_hello` until its `hello` passes the
  [version handshake](#version-handshake-165). A peer that never says hello is refused after `HELLO_TIMEOUT` (5 s).
- `_admit` (after a matching hello): if `lobby_mode` and the lobby is open, the peer joins `lobby.players` (named
  from its hello, [Display names](#display-names-973)) with **no athlete**, unless `lobby.is_full()` (`players.size() >= capacity()`, capacity = 2 × the size's slots),
  which refuses it. Otherwise (`--no-lobby`, or a match already running) it is auto-assigned at once;
  `-1` (no free slot) refuses it. So every lobby player is guaranteed a seat at start (#54).
- `refuse(id, reason)`: sends `refused` and drops the peer `REFUSE_GRACE` (1 s) later. The delay is
  needed because ENet's `disconnect_peer` discards queued reliable packets, so a same-tick disconnect
  would lose the reason. A well-behaved client hangs up as soon as `refused` arrives.
- `set_assignment(id, aid)` records `peer_athlete[id]` and sends `welcome`. `main.gd:_start_from_lobby`
  seats every lobby player (competitive: `roster.auto_assign_team` by the matchmaker's team split,
  keyed by the player's seat token, display name only as a fallback; else `auto_assign`; #59).
- `_on_peer_disconnected`: removes from lobby, frees the athlete (`release_fn`), drops its input. The
  slot goes back to a bot. There is no rejoin (#17).
- **Spectator admission (#867).** A client explicitly requests a viewer place with `hello.watch = true`.
  A direct-hosted lobby admits up to four viewer peers separately from `lobby.players` and
  `peer_athlete`. They receive lobby state and heartbeats while waiting. On match start, or on
  admission during a match, the host sends a versioned `welcome` with `watch = true` and `aid = -1`,
  followed by the current custom calls. The client accepts that welcome only for a viewer request
  and emits `spectator_started`. Live viewers receive the same snapshots with an empty `ack`.
  The host gates gameplay input and actions on athlete assignment and lobby actions on player
  membership, so viewers take no seat or ready vote. Disconnecting releases the viewer place.
  The lobby state carries the count (#898): `Spectators` keeps `lobby.watchers` at the places taken
  (waiting or live) on admission and disconnect, and both emit `lobby_changed`, so every player and
  viewer gets a fresh `lobby` state and its screen reads `Watching: N/4`. A queue lobby (`expected > 0`)
  takes no viewers and sends `watchers = -1`, which hides the count. Added in protocol 61.
  The game joins as a viewer from the menu's WATCH or `--join=CODE --watch` (#868): `main._join_game`
  passes the flag to `join()`, `in_lobby()` holds until `watching`, `spectator_started` runs
  `adopt_host_rules()` (the host's size and rules, as a seat's `welcome` does), and `main.spectating()`
  skips prediction, input and reconcile.
- Client side, `join()` hooks `SceneMultiplayer.server_disconnected`. If the client wasn't refused (a refused
  client hangs up on purpose), `NetSession` emits `host_lost`, and `main.gd:_on_host_lost` calls
  `Launch.go_to_menu("Host disconnected")`. It keeps the match overview if the post-game had already started (#56).
  If the initial connection never reaches the host (bad code, host not listening), ENet's `connection_failed`
  makes `NetSession._on_connection_failed` emit `connection_failed`, and `main.gd` sends the client back to the
  menu with "Couldn't reach the host" (`_show_connection_failure(HOST_UNREACHABLE_STATUS)`, #85).
- Host-silence watchdog (#86, client): once seated (`my_athlete >= 0`, the host then sends a snapshot
  every other tick), `_process` adds wall-clock time since the previous frame, capped at
  `SILENCE_STEP_MAX` (0.25 s) per frame, to `host_silence`; any packet from peer 1 (`_heard_host`) zeroes it.
  `STALL_AFTER` (2 s) emits `host_stalled` (`src/game/link_banner.gd` shows "Connection to host lost…"),
  a packet after that emits `host_recovered`, and `DROP_AFTER` (4 s) goes through `_lose_host` →
  `host_lost` and closes the peer. `_lose_host` sends `host_lost` once per session, whether the watchdog or
  ENet's `server_disconnected` gets there first. A reconnect (#17) would replace the `DROP_AFTER` branch.
  In the lobby (#175) the host has nothing to say while nothing changes, so `_beat_lobby` sends `hb` to
  its lobby players every `LOBBY_BEAT` (1 s) until the match starts; a client arms the same watchdog
  (`_host_beats`) once it hears one, with the same thresholds, and snapshots take over from the start.
  Why not a shorter ENet timeout: [online.md](../features/online.md#design-decisions).

## Messages — game session (`net_session.gd:_on_packet`)

Packets owned by a helper (`qc`/`qc_line`, `ping`/`ping_at`, `tc`/`tc_line`, `nq`) reach it through one
table, `NetSession._routes` (packet kind → helper with `receive(from, msg)`, #901), and the helper makes the
receiver checks below. A new family adds its kinds to that table and doesn't need a `match` arm.

| `k` | Direction | Delivery | Payload | Receiver checks |
|---|---|---|---|---|
| `hello` | C→S | reliable, ch 0, first message | `v` (protocol version, int), `build` (VERSION file, informational), `n` (display name, #973), optional boolean `watch` | from a peer in `_awaiting_hello`, once; `P.version_refusal(v)` must be `""`, else `refuse(id, why, true)`; `n` through `Lobby.clean_name`, junk dropped ([Display names](#display-names-973)). See [Version handshake](#version-handshake-165) |
| `in` | C→S | unreliable-ordered, ch 1, every tick | `dir`, `spr`, `seq`, `block` (Grab), `low` (Low, #517), `reach` (the held catch reach, #822; built by `P.input_packet`); `sa` (the newest snapshot tick the client applied, only when it changed; -1 asks for a keyframe; `SnapshotDelta.stamp`, protocol 64, #793) | sender has an athlete; `P.sanitize_input`; `seq` must exceed the last queued or consumed sequence; `sa` an int, kept as the peer's delta baseline if newer (`SnapshotDelta.ack`) |
| `act` | C→S | reliable, ch 0 | `act` (action dict) | sender has an athlete; `P.is_action(act)` (Dictionary with a String `a`, else dropped); queued as `[peer, aid, act]`, fields validated when applied; ≤ 30/s per peer with `lact` (#55) |
| `lact` | C→S | reliable, ch 0 | `act` = `{"a":"ready"}` / `{"a":"name","n":…}` (cleaned like `hello.n`; the game itself names itself in `hello` since #973) / `{"a":"seat","s":…}` (queue matches, #59) / `{"a":"slot","s":…}` (private seat pick, int, #856) / `{"a":"id","i":…}` (install id, 16–32 hex chars, #102) | sender is in `lobby.players` and the lobby is open; `act` is a Dictionary; ≤ 30/s per peer with `act` (#55) |
| `refused` | S→C | reliable, ch 0 | `why` (reason text), `v` (server protocol version, only on a version mismatch) | from peer 1; cut to 120 chars. Client stores `refused_reason` (and `version_refused` when `v` is present), emits `refused`, closes its peer and ignores later packets |
| `welcome` | S→C | reliable, ch 0 | `aid`, `size`, `mode`, `v` (host's protocol version, #224), optional boolean `watch` | from peer 1; `P.host_version_refusal(v)` must be `""`, else the client refuses the host (see [Version handshake](#version-handshake-165)); `aid` is −1 for a matching spectator request, or must index an athlete (3 in a `duel`, `NetSession.DUEL_ATHLETES`; that count also sizes the snapshot check), `size` is 3, 5 or 7 (default 7), and `mode` is classic (default), chaosball or duel (1v1 Catching, #698). Invalid fields leave the current assignment intact |
| `snap` | S→seated and live viewer peers (if connected, #280) | unreliable-ordered, ch 1, 30 Hz | see Snapshots; binary, a keyframe or a delta ([Delta snapshots](#delta-snapshots-793)) | from peer 1; a delta only on a baseline frame the client kept, else dropped; tick `t` > last seen |
| `ev` | S→each admitted peer | reliable, ch 0 | `n` (event name), `d` | from peer 1; `d` forced to Dictionary |
| `lobby` | S→each admitted peer | reliable, ch 0 | `s` = `lobby.to_dict()`, with host settings including booleans `pass_marker` (#108) and `opponent_names` (#505), and `watchers` (viewer places taken, −1 in a queue lobby, #898); `v` (host's protocol version, #317) | from peer 1; `P.host_version_refusal(v)` must be `""`, else the client refuses the host as on `welcome`; `s` is a Dictionary; `watchers` clamped to −1–4 (not an int reads −1) |
| `tc` | C→S | reliable, ch 0 | `t` (text), `all` (bool: everyone, else the sender's team) | sender has an athlete; `t` cleaned by `TextChatNet.clean` (control and direction-override characters out, trimmed, 1–120 chars, else dropped); `all` a bool; ≤ 2/s per peer (own cap). A `by` in the packet is never read. See [Text chat](#text-chat-863) |
| `tc_line` | S→seated peers | reliable, ch 0 | `by` (sender athlete), `n` (sender's display name, from the host), `t`, `all` | from peer 1, while seated; `t` cleaned as for `tc`, `n` cleaned and cut to 16, `by` an int, `all` a bool |
| `hb` | S→each admitted peer | reliable, ch 0, every `LOBBY_BEAT` (1 s) while the lobby is in `Phase.LOBBY` | none | from peer 1; arms the client's host-silence watchdog in the lobby (#175). Added in protocol 27 |
| `nq` | S→seated and live viewer peers | unreliable-ordered, ch 1, once a second (`NetQuality.SAMPLE_EVERY`) | `q` = `{athlete id: [rtt ms, jitter ms, loss %]}` for every human, the host's own seat at `[0, 0, 0]` | from peer 1, client only; `q` a Dictionary of at most `host_athletes` entries, each key an athlete index, each value three numbers, else the whole packet is dropped; values clamped to 0–9999 ms and 0–100 % (`NetQuality.clean`). See [Connection quality](#connection-quality-885). Added in protocol 46 |

`snap` and `ev` are broadcast once at least one peer holds an athlete or is watching live.
`ev` and `lobby` go to each admitted peer, one send each (`NetSession._send_admitted`, #667, #675).
A peer still in `_awaiting_hello` or being refused hears neither.
`snap` goes to each seated peer with only its own `ack` entry (`NetSession.broadcast_snapshot`, #645),
as a delta on the snapshot its client last acked, and to live viewers with an empty `ack`, as keyframes
(they send no input, so they never ack; #793).
Live viewers receive the same match events through the admitted-peer path.
The host re-broadcasts every world event from `main.gd:_on_world_event`, plus match-level `looks`,
`ranked`, `awards`, `summary`, the rematch vote's `rematch_vote` / `rematch` (below) and the seat table `seats`
([Seat names](#seat-names-916)).
A sack is a `tackle` event with `sack: true` (#911, protocol 49): clients read the host's flag for the HUD line,
the cues and the replay tag instead of judging it themselves.

**1v1 Catching (#698, protocol 34).** Lobby mode `duel` (2 seats): the host and every client build
`src/sim/catch_duel.gd` (`configure()` turns mode `duel` into the duel drill, so both get its open-catch
rule), and the host seats the joiner on the rival. The race runs on the host only; a client's world runs
no drill. `components/duel_result.gd` sends the host's `CatchDuel.state()` as the event `duel`
`{s: [host catches, rival catches], w: winner -1/0/1, o: rep over, th: thrown, t: race clock}` whenever
anything but `t` changes (about three per rep). The client checks `s` (two ints, else the whole event is
dropped), clamps the rest (`CatchDuel.apply_state`) and shows it from the rival's side.
The joiner's REMATCH (#735, protocol 36) sends the existing action `{"a": "rematch"}`; in a duel
`Rematch.vote_from` restarts the race (`CatchDuel.restart`, seats kept) only while a result is up, so a late
repeat can't wipe a fresh race, and the next `duel` event clears the joiner's card. Older hosts ignored it.

**Rematch (#26, protocol 30; Shuffle #695, protocol 33).** At `final` (not ranked) the host opens a vote to its own player and every
seated peer (`components/rematch.gd`, tally `src/net/rematch_vote.gd`) and sends `rematch_vote`
`{yes, of, shuffle}` on every change (open, vote, leave); a client opens its panel on the first one and checks
`yes` and `of` are ints (`shuffle`, the Shuffle votes among `yes`, reads as 0 unless it's an int). A client
votes with the action `{"a": "rematch", "s": bool}` (`s`: Shuffle), which, like `look`, `_step_authoritative`
intercepts before the whitelist (the `act` gate already limits it to seated peers; `s` counts only as a
real `true`); a non-voter's vote and a repeat are ignored. A strict majority of the voters still connected
passes it; `peer_left` removes a voter. It re-drafts only when Shuffle votes outnumber Rematch ones; then
the host computes the moves (`RematchVote.shuffle_moves`: old athlete -> new, by the host's ranked
ratings) and `NetSession.move_athletes` re-points each moved peer, carrying its input ack. The host
broadcasts `rematch` `{moves}` (`{}` for same teams) and runs `main.start_rematch` (deferred out of the sim
step): `configure()` with the same size and mode, the quarter length kept, every human claiming their
old athlete or the one `moves` gives them. A client takes its own entry (`moves[my_id]`, an int naming an
athlete it has) and ignores the rest. `rematch` goes out before `configure()` so the new match's `looks` land after the client has
rebuilt. The client rebuilds synchronously on `rematch` (deferring would let that `looks` hit the old match)
and keeps its predictor `seq`: no `welcome` is re-sent, so the host's acks stay valid. Re-sending `welcome`
(which resets the client's `seq`) would make the host drop every new input as older than ones still in
flight from the old match.

A custom playbook call reaches clients once, as the world event `custom_call` (`{"o": play}` with the routes
in effect, Flip play included, or `{"d": call}`), which `components/playbook_caller.gd` hands to
`Protocol.receive_custom_call` (sanitized into `World.wire_calls`). Snapshots then only mark it (below).
A peer seated mid-match missed those events: `NetSession._admit` sends that peer alone one
`custom_call` with every call in effect (`World.custom_calls()`, `NetSession._send_initial_calls`; #513). Old clients
already take both keys in one event, so this needed no `Protocol.VERSION` bump.
Why not in the snapshot: snapshots must fit one ENet packet (see [Snapshot size](#snapshot-size-645)), and the calls are up to ~940 bytes.

At the final whistle, `awards` carries `{xp, ctx}` keyed by each recipient's athlete ID (#156).
Each client reads its own assignment from `welcome` to select the award. Match stats behind the
award use the player ID at the time of each event, so a new occupant earns their own totals.
Only athlete-ID keys travel (#257): the display-name aliases kept for mixed builds went once the
`Protocol.VERSION` handshake refused older builds.

The `summary` event carries `lines` (the name-keyed `name POS: …` summary), `potg`, `teams`
and, since #200 (protocol v2), `mine`: `{athlete id: ["POS: …", …]}`, each occupied seat's own
lines by player id. A client shows `mine[my_id]` under "Your game", so a same-named player's lines
never show up there.

## Validation

- `protocol.gd:sanitize_input`: non-finite `dir` → zero, length clamped to 1; `seq` must be a
  non-negative int (else 0); `spr`/`block`/`low`/`reach` must be exactly `true` (`_flag` type-checks first), so a
  missing or junk `reach` is a released one.
- `protocol.gd:is_action` is the **queue shape gate** (#77): only a Dictionary whose `a` is a String
  enters `NetSession.actions`. Anything else is dropped on receipt. Why it exists: in Godot 4, `==`
  between a String and an int/Array/Vector2/bool raises a script error, and passing a non-Dictionary
  to a typed parameter aborts the caller. Either one inside `main.gd:_step_authoritative` killed the
  host's whole tick, so every valid action queued behind the junk that tick was lost.
  `sanitize_action` re-checks the shape and `apply_action` takes an untyped `action`, so the
  dispatcher returns `false` rather than erroring even if a caller skips the gate. Wire booleans
  (`lob`, `spr`, `block`) go through `_flag` and never use `== true` on a peer value.
  Tests: `tests/test_action_validation.gd` (unit) and `tests/visual/invalid_actions_test.gd`
  (real host scene: junk plus a same-tick play call, then a valid snap).
- `protocol.gd:sanitize_action` is the **action whitelist**: `snap`, `tackle`, `recall_call`,
  `flip_play`, `handoff`, `pitch` (#556, protocol v18), `timeout` (no args); `dash`/`spin` (finite `dir`, clamped); `throw` (finite
  target `t`, finite power `p` clamped 0–1, `lob` bool); `try` (`n` ∈ {1,2}); `play` (name in
  `Routes.PLAYBOOK`/`RUN_PLAYS`); `defense` (in `DefensivePlaybook.CALLS`); `route` (in `Routes.ROUTES`);
  `cplay` / `cdefense` (`d` = a whole play from the caller's custom playbook, rebuilt field by field by
  `Playbook.sanitize_play`: name cut to 18 printable chars, known kinds/jobs/routes only, at most 6 finite route
  points clamped to ±40 yd, receiver and line slots only, custom formation `spots` clamped and never moving the
  center; anything else drops the action), plus `h` (bool: the playbook's automatic call keeps the huddle).
  `play`, `cplay` (without `h`), `recall_call` (offense) and `kick_call` break the offense's huddle. Protocol v17.
  The `formation` action takes the formation index `f` (Balanced 0, Twins Right 1, #345). The host allows it
  for the offensive QB before a Classic scrimmage snap and sends the new wideout positions in its ordinary snapshots.
  The `hot` action (#347) takes an int receiver id `t` and a route `r` in `Routes.ROUTES`. Like `formation` it
  has no separate client path: `apply_action` calls `World.hot_route`, which is the only rule (offensive QB,
  pre-snap, Classic pass play, target already in `route_of`), so the host step and a local game agree.
  The `motion` action (#348, protocol v32) takes an int receiver id `t` (-1 = the left WR; the client sends the
  receiver it picked with H). `apply_action` calls `Motion.send`, the only rule (offensive QB, pre-snap, Classic,
  huddle broken, nobody moving yet, no drawn motion on the play). Nothing new goes on the wire after it: the host
  moves him, his position travels in the ordinary snapshot arrays and `pf` bit 2 (`MOTION_FLAG`) says he's moving
  (call locks, status pill). The host's `motion_pts` and `motion_id` stay host-only; the next down's
  `setup_formation` clears the flag.
  The client sends it with H (pick a receiver, kept locally) then F. The result travels with the receiver's
  route (the `rt` array then, the role int's route field since #645), and bit 8 names the hot receiver. A new
  snapshot key was rejected for its bytes. While a receiver is hot-routed, the host refuses their own `route`
  action, so the tag never misdescribes the route. The receiver's previous route (`_hot_base`) is host-only. Clients never
  predict the action and only read the result. Adding the action and the bit bumped `Protocol.VERSION` to 19
  (merged after the v18 custom-playbook and pitch changes).
  The kicking actions are `kick` (finite target `t` and power `p` clamped to 0–1),
  `kick_call` (`k` is `""`, `"punt"` or `"fg"`), and `toss` (`c` is `"receive"` or `"kick"`).
  Other actions return `{}`, including legacy `team` and `pick` requests.
- `protocol.gd:apply_action` then checks side and phase (e.g. `play`/`flip_play`/`try` offense only,
  `defense` defense only, `play`/`route` PRESNAP only) and delegates to `World`/`Match`. Client throws
  always use `T.PLAYER_PASS_POWER`; the client's `p` is sanitized but not used.
- `look` and `rematch` are the actions outside the whitelist: `main.gd:_step_authoritative` intercepts
  them. `look` runs `Cosmetics.sanitize_look` before rebroadcasting `looks`; `rematch` is a vote that
  counts only for a voter, once (#26), and is a Shuffle only when `s` is the bool `true` (#695).
- Lobby: names stripped and cut to 16 chars (`lobby.gd:set_name`); settings change only via
  `set_setting(by == host_id, phase LOBBY)` with whitelisted values, called from the host's own keys.
- `Roster.claim` rejects occupied slots before releasing the requester's current slot. Unit tests check
  both the protocol rejection and the roster rule. The network flow checks that the legacy requests
  leave the connected client's assignment intact.
- Message rate: capped per peer, see "Rate limits (#55)" below.

## Rate limits (#55)

The host's `actions` and `lobby_actions` queues are drained once per tick, so before #55 a client could
grow them without bound. Now:

- **`act` + `lact`: `NetSession.ACTION_RATE_MAX` = 30 per peer per second**, counted together by
  `src/net/rate_limit.gd` (one-second windows, the clock is `NetSession._now()`). Only a message that
  passed the other checks counts, so junk never uses up the budget. Over the cap the message is dropped,
  the first drop per peer per window prints `NET action cap: peer N over 30 messages/s`, and the peer stays
  connected. `in` (movement, every tick) is not counted: its queue is already bounded by `INPUT_BUFFER_LIMIT`.
- **`lact` only while the lobby is open** (`lobby.phase == LOBBY`). `main._step_lobby` drains the queue
  only then, so a lobby action sent after the start used to sit in `lobby_actions` for the rest of the match.
- Why 30: a real client sends one `act` per key press (echoes are ignored) or play-call click, and
  `lact` four at once on joining (`name`, `id`, `seat`, `ready`) and then one per Enter press. Even a
  button masher stays under about 15 a second; 30 leaves room for that and still bounds a flooder to
  30 queued actions per second per peer.
- **`tc` (text chat, #863): 2 lines per peer per second**, its own `rate_limit.gd`, counted only for a line
  that passed cleaning. A typist sends one line per Enter, so 2 a second only bites a flood.
- The matchmaker has its own cap (20 packets per peer per second) and only relays a well-formed invite
  code: [matchmaking.md](matchmaking.md) "Rate limit" and "The rule".
- Tests: `tests/test_net_rate_limits.gd` floods `CAP + 50` actions and lobby actions in one instant and
  asserts `CAP` are queued, another peer is unaffected, the next second has a fresh budget, and no `lact`
  is queued once the match started.

## Version handshake (#165)

Client, host and matchmaker must run compatible builds. Before #165 nothing checked: a mismatched
build connected and then failed in confusing ways (snapshots silently dropped by `valid_snapshot`,
new actions rejected as unknown, a different lobby shape).

- **`Protocol.VERSION`** (`src/net/protocol.gd`, int) is the wire/sim compatibility number.
  `Protocol.local_version()` returns it, or the `--protocol-version=N` debug override (tests only).
  `Protocol.build()` is the `VERSION` file (`0.1.0`): a human label that is sent and logged but never
  compared, because two different releases can be wire-compatible.
- **Game session.** `NetSession.join` hooks `connected_to_server` and sends `hello {v, build, n}` first.
  The host holds every new peer in `_awaiting_hello`: no lobby seat, no athlete, no welcome, and no
  `lobby` state or events (#667, #675). A matching hello goes on to `_admit` (lobby or seat, as
  before). A mismatch is refused through the existing `refuse()` path with `why` from `Protocol.version_refusal` and the extra field `v`, and the
  client shows it on its join screen (without the "bigger match" hint, which is only for capacity).
  A peer that sends no hello within `HELLO_TIMEOUT` (5 s) is a build from before the handshake and
  is refused with "you have an older build". Those builds already understand `refused` (#54).
- **Client side (#224).** A host from before #165 never reads `hello` and welcomes everyone, so the
  host also puts its `v` on `welcome` and the client checks it with `Protocol.host_version_refusal`.
  A `welcome` with no int `v` or a different one is handled like a `refused` packet carrying `v`:
  `refused_reason` set, `version_refused` true, `refused` emitted, the client hangs up and shows the
  reason on its join screen, never seated. Adding `v` to `welcome` needed no `VERSION` bump: older
  clients ignore the extra key and nothing else changed, so a v3 client from before #224 still
  plays a v3 host from after it, and the reverse.
- **Lobby hosts (#317).** A pre-#165 lobby host seats a joiner in its lobby on connect and only
  sends `welcome` at kickoff, so the client sat (and could ready up) in its lobby until then. The
  host now also puts `v` on `lobby` state, and the client runs the same check on it
  (`NetSession._host_version_ok`, shared with `welcome`): refused before the lobby is ever shown.
  Unlike #224 this did bump `VERSION` (24 → 25): a v24 host built before #317 sends `lobby` with no
  `v`, which a new client would take for a pre-#165 host. With the bump that host refuses the new
  client's hello first.
- **Matchmaker.** `mm_client` puts `v` on `enq`. `mm_server` answers a version it doesn't accept (or a
  missing `v`) with `{"k":"refused","why":…,"v":…}` and doesn't queue the player. `mm_client` emits
  `refused` and hangs up, and `main.gd:_queue_up` sends the player back to the menu with the reason as
  the status.
- **Rollouts: several versions on one matchmaker (#222).** `mm_server` always accepts its own
  `protocol_version` and also every version in `--accept-versions=31,32` (`accept_flag`, ints only;
  the startup log prints `MM accepts protocol vN [..]`). So a hosted matchmaker can be deployed on
  the new build with the old version still accepted, and keep it there until players have updated.
  Each queue entry carries its `v` and `matchmaker.gd` groups by it like it groups by game, mode
  and size: a match, and so its elected host, only ever holds one version (`match.v`, logged on
  `MM formed … v32`). Refusals still name the matchmaker's own version. A party whose members run
  different versions never completes, so it waits. The server browser is version-aware too:
  `mm_client` puts `v` on `list` and `register`, the registry stores the host's `v`, and
  `listing(now, v)` hides lobbies of another version. A `list` or lobby with no `v` (a build from
  before #222) hides nothing, as before, so no `VERSION` bump was needed: older matchmakers ignore
  the extra keys. Test: `tests/test_mm_versions.gd`.
- **Reasons** (`Protocol.version_refusal`, ≤ 120 chars): older client → `Update Crater Bowl to play
  online (server is vX, you have vY)`; newer client → `This server runs an older Crater Bowl (server
  is vX, you have vY)`; no version → `…(server is vX, you have an older build)`. The client-side
  `Protocol.host_version_refusal` says the same from the client's side (`server is an older build`
  when the welcome has no `v`).

### Lobby position preferences (#855)

A connected lobby member sends the reliable `lact` action with `a = "role_next"`. The host cycles the
sender's preference through the roles in the current football roster and broadcasts each
`players[id]["role_preference"]` value in the lobby state. Any is the initial and fallback value.
The action is available only before kickoff in a football lobby, and does not affect ready or seat
assignment. The new lobby action and field advance `Protocol.VERSION` to 39.

### Private seat picks (#856)

In a private football lobby a member sends `lact` with `a = "slot"` and `s` = the seat it wants: `team * 7 +
slot` in `Roster.PAIRS` order (7 = `LobbySeats.STRIDE`, so a seat keeps its number across size changes), or -1
for Auto. The client computes `s` from its own copy of the lobby (`LobbySeats.next_open`: the next seat nobody
holds, wrapping through Auto). The host's `LobbySeats.request` accepts only an int seat of the current size,
before kickoff, when the lobby is private (`expected == 0`) and not 1v1 Catching. A seat another player holds
is refused: the requester keeps their seat and gets `players[id]["seat_note"]`, a short reason only their HUD
shows. A grant sets `players[id]["seat"]` and clears the note. Either way the host re-broadcasts `lobby`.
`main._step_lobby` drains `lobby_actions` in arrival order, so of two requests for the same seat the first one
the host processes wins, whatever tick they were sent on. At kickoff `LobbySeats.claim` puts every picker on
their roster slot before anyone is auto-assigned; the host was auto-seated by `configure()`, so a picker takes
that slot and the host then takes a free one. Wire-sourced seats and notes are type-checked in `from_dict`
(junk reads as Auto). The new action and the two lobby fields advance `Protocol.VERSION` to 44.

### Quick chat (#861)

A seated client sends a reliable `qc` packet with a preset choice. The host resolves its athlete and
current role, applies a 1.5-second per-athlete cooldown, then sends `qc_line` with the sender athlete
and approved preset ID to that team's peers. This uses a separate packet path from replay events.
Only the host can deliver `qc_line`, and each recipient uses the built-in phrase table to display it.
The two packet types advance `Protocol.VERSION` to 41.

### Team pings (#862)

Same path as quick chat (`src/net/ping_net.gd`). A seated client sends a reliable `ping` with `t`
(an athlete id, or -1 for a spot) and `p` (a `Vector2` field spot). It names no sender: the host
uses the peer's seat. The host drops a ping whose athlete doesn't exist, whose spot isn't finite or is
off the playable field (`Field.clamp_playable`), or that comes within a second of the sender's last
accepted one. It then sends `ping_at` (`by`, `t`, `p`) to that team's peers, the sender included. An
athlete ping carries the host's position for that athlete. Clients take `ping_at` only from the host.
The two packet types advance `Protocol.VERSION` to 43.

### Text chat (#863)

A seated client sends a reliable `tc` with the text and the channel (`all`). `src/net/text_chat_net.gd`
cleans it at the trust boundary (`clean`: C0/C1 control characters and the invisible and direction-override
marks removed, trimmed, dropped when empty or over 120 characters) and caps each peer at 2 lines a second
(its own `rate_limit.gd`, separate from the action cap), then hands the host the sender's athlete from
`peer_athlete`. `src/game/components/text_chat.gd` routes it: a host-muted sender's line is dropped; otherwise
`tc_line` goes to every seated peer on the sender's team (team line) or to every seated peer (all line), the
sender included as the echo, and to the host's own log when the host qualifies. The host's own lines skip the
packet and take the same route. `tc_line` carries the display name the host resolved (`n`), so a line names its sender even before the
client's seat table ([Seat names](#seat-names-916)) arrives. Clients clean `t` and `n` again. Mutes key on that lower-cased name: the host
mute lives on the host, a local mute only filters the receiving client's log. The two packet types advance
`Protocol.VERSION` to 45.

### Connection quality (#885)

`src/net/net_quality.gd` (`NetSession.quality`) samples ENet's own peer statistics once a second:
`PEER_ROUND_TRIP_TIME` (a smoothed mean), `PEER_ROUND_TRIP_TIME_VARIANCE` as the jitter, and
`PEER_PACKET_LOSS / PACKET_LOSS_SCALE` as the loss (ENet measures it on reliable packets over 10 s epochs).
The host samples every seated peer and sends the table as `nq`; a client samples its own link to the host
(`peer.get_peer(1)`) for its HUD pill. `components/net_quality_hud.gd` drives `step()` from `on_frame`, so
nothing in `NetSession._process` changed. Each value gets a flag with hysteresis (`NetQuality.grade`):
on above 150 ms / 40 ms / 2 %, off again at 120 ms / 30 ms / 1 %, so a link sitting on a line doesn't blink.
Why its own packet: snapshots must fit one ENet packet ([Snapshot size](#snapshot-size-645)) and the table is
about 610 bytes for a full 7v7 (14 rows of 40 bytes in `var_to_bytes`); as an `ev` event it would be reliable (stale numbers retransmitted under the very loss it
reports) and every client would record it into its replay. Unreliable on channel 1: a lost table is replaced a
second later. Measured 2026-12-23 on WSL localhost (one process, frame-polled): the first ENet ack sets the
RTT directly (7–14 ms), so a fresh connection doesn't start with a false warning from ENet's 500 ms default. The `nq` packet advances `Protocol.VERSION` to 46.

### Public QB election (#857)

Host-run, in queue matches only (`GameContext.queue_match`: `lobby.expected > 0`), classic mode, per team with
two or more humans; `components/qb_election.gd` opens round 1 once `series.state` leaves `TOSS` and round 2
when `clock.half` reaches 2. The rules for one round are in `src/net/qb_vote.gd`, keyed by athlete id. The host
broadcasts the event `qb_vote` `{team, r, t, c}` on open, on every counted vote and when a candidate's peer
leaves (`peer_left`): `r` the round (1 or 2), `t` seconds left (the client counts down locally), `c` one
`[athlete id, name, career QBR, votes]` per candidate, QBR `-1.0` for none. A client shows it only for its own
team and drops malformed entries. A seated client votes with the action `{"a": "qb_vote", "c": athlete id}`,
which `main._step_authoritative` hands (through `GameContext.take_vote`, as `rematch`) to `vote_from(sender's athlete, c)` before the whitelist;
`QbVote.vote` ignores a non-int `c`, a non-candidate, a repeat and anything after the timeout. When the round
closes and `world.phase` isn't LIVE, the host swaps the two slots' owners in the roster, re-points peers with
`NetSession.move_athletes({winner: qb, qb: winner})` (input acks follow, no `welcome`, as for Shuffle), re-sends
`looks`, and broadcasts `qb_elect` `{team, r, qb, n, votes, of, moves}`. A client applies `moves[my_id]` when it
is an int naming an athlete it has: `net.my_athlete`, `my_id` and the controlled athlete follow, and its predictor
keeps its `seq`. The new event pair and the action took `Protocol.VERSION` to 47: an older client would miss
`qb_elect` and keep driving the athlete the host moved it off.

### Held reach (#822)

The client's `in` packet carries `reach`, the held left click / Throw / RT (`MatchInput.read`, off in practice, the
play-call menu, the taunt wheel and while the text chat box has the keyboard, #863). The host passes the sanitized
input to `World.step`, which applies the same gate as offline (`BallFlight.should_reach`: a live Classic forward pass
in flight, an eligible receiver or defender who isn't the passer, not grabbing, engaged, in a move or down) and the
same +0.5 yd catch reach and 80 % run. Catches, touches and interceptions stay host-only. The snapshot returns each
athlete's `reaching` as `REACH_FLAG` (bit 14 of the team int): the flags int is full, and bits 14-15 were free there.
It costs no bytes: the bits above it are usually set, so the varint is no longer (worst case still 457 bytes). Remote
views take the pose from it (`apply_athlete_state`). The client predicts its own athlete with the same gate and run
cost (`World.predict_step` takes `reach`, and `client_predictor.gd` stores it with each pending input, so a reconcile
replays the held reach). Snapshots don't say who threw, so `main.gd` sets the client's `World.last_thrower_id` from
the host's `throw` event (and clears it on `snap`): the passer's own held click predicts nothing, as on the host. The
input field, the flag and the rule a client now predicts advance `Protocol.VERSION` to 48.

### Seat names (#916)

Only the host's roster knows who sits where: a client's roster seats nobody but the client, on the first free slot
(`main._spawn_teams` auto-assigns it before any `welcome`), so a client that named athletes from it put its own
name, or the host's, on athlete 0 and `Bot` on every other human. `src/game/components/seat_names.gd` replaces that
guess with the host's answer. Each frame the host compares every roster slot's owner, and the live viewer count,
with what it last sent (a loop over at most 14 ints, no allocation); on any change it broadcasts the event `seats`
`{s: {athlete id: display name}}`, one entry per human seat with the host's `owner_name`, its own included. Every
reseat path changes an owner, so none calls in: the match start, a join or a leave mid-match, the QB election's
swap (#857), Shuffle (#695), and a rematch (`configure()` resets the record, so the new match gets a table even
with the same seats). A viewer gets it when it arrives. Being an `ev`, it reaches seated peers, live viewers and
lobby players, after the `welcome` it follows on the reliable channel. A client cleans the table at the trust
boundary (`SeatNames.clean`: keys must be ints naming an athlete of its world, names go through
`TextChatNet.clean` and are cut to 16, junk entries drop), keeps the last one and clears it on `configure()`;
`main.owner_name` on a client reads only that table, so name tags, quick chat, pings, the Tab ping table and the
spectator HUD show what the host shows. A seat missing from it is a bot. Why not in the snapshot: a full 7v7 table
is about 450 bytes and changes a few times a match ([Snapshot size](#snapshot-size-645)). Why not in `welcome`:
the others need it too, and a QB swap or Shuffle moves seats without one. The new event advances
`Protocol.VERSION` to 54: an older client would keep its own guess.

### Display names (#973)

A player seated at kickoff is named from the lobby; one seated after kickoff (or by a `--no-lobby` host) never
enters `lobby.players`, and the `{"a":"name"}` lobby action is only accepted while the lobby is open, so the host
named it `P<peer id>` everywhere it calls `main.owner_name` (name tags, chat, pings, the Tab table, stats and the
leaderboard keys), and since #916 every client showed the same. Now the name rides in `hello.n`
(`main._join_game` sets `net.names.mine`, the menu's name or `--name`). At the trust boundary the host cleans it
with `Lobby.clean_name`: `TextChatNet.clean` (control, invisible and direction marks; over 120 characters is junk),
then the menu's own rules, `Settings.clean_name` (no `|`, the leaderboard's separator; 2-16 characters; not You,
Bot or Host, so "You", the unset default, drops out). `src/net/peer_names.gd` (`net.names`) keeps peer id -> name
from `_on_hello` until `_on_peer_disconnected`. `_admit` seeds a lobby joiner's entry with it, so the game no
longer sends the lobby `name` action (the host still accepts it, through the same `clean_name`, as does
`Lobby.set_name`); `owner_name` falls back to it for a peer outside the lobby, and `P<peer id>` only when the
hello carried nothing usable. The seat table ([Seat names](#seat-names-916)) then carries the name to every client
unchanged. Why in `hello` and not a packet of its own: the name is there before `_admit` seats the peer, so the
first `seats` table after a join already has it (`seat_names.gd` re-sends only on an owner change, not a rename).
The new `hello` field advances `Protocol.VERSION` to 65 (after #793's 64; 62 is held by open work): an older
client would still be named `P<peer id>`.

### When to bump `Protocol.VERSION`

Bump it by one, in the same PR, whenever a host and a client built from different commits could
disagree:

- **Wire format:** any message key, field, type or meaning added, removed or changed: snapshot
  layout (`encode_snapshot`/`valid_snapshot`/`apply_snapshot`), `welcome`, `lobby` state, events,
  lobby actions, the action whitelist (`sanitize_action`) or input fields.
- **Sim rules a client predicts or presents:** changes in `src/sim` (or `tuning.gd`) that change what
  the client predicts, validates or shows from host state: athlete movement, roles, phases, routes
  and playbooks indexed by number, new match states.
- **Matchmaker protocol:** `enq`/`match` fields the other side depends on.

Don't bump for presentation-only, AI-only (host-side bots), docs, test or tooling changes.
Why a single integer rather than semver or the build string: the check must be exact and cheap, and
"compatible" is a property of the wire and the sim, not of the release number. Bumping when unsure
costs one forced update; not bumping costs broken online play for everyone mixed. Two PRs that bump
to **different** numbers conflict on the constant. Two that pick the **same** number merge cleanly,
because git takes an identical edit on both sides without a conflict, so main would ship two wire
changes under one number (#886). The check below catches that: whichever lands second must merge main
and bump again.
CI enforces it (#223): the `Protocol version` workflow (`.github/workflows/protocol-check.yml`) runs
`scripts/protocol_check.sh origin/main HEAD`, which fails the PR when anything under `src/sim`, or
`src/net/protocol.gd`, `wire_check.gd`, `net_session.gd` or `mm_*.gd`, changed since the merge base and
`const VERSION` isn't above both the merge base's and main's current tip's. Every push to main also
re-runs the check on open PRs that edit `protocol.gd`, so a green result goes red as soon as another PR
takes its number (#886). That re-run was picked over the two other fixes: "require branches to be up to
date" needs branch protection, which main doesn't have (2026-12-23), and would force every PR to re-sync
and re-run the full suite before merging. Bumping at release time instead would let dev builds with
different wire formats play each other. Run it locally with `./scripts/protocol_check.sh origin/main`. The paths
are whole files, so a change there that provably never reaches a client (host-side bot AI, a tuning
value only the host reads) opts out with a `[no-protocol-bump]` line in the PR body or the
`protocol-unchanged` label, plus a sentence in the PR saying why. Editing the body or labels re-runs
only that workflow. When unsure, bump.

## Snapshots (`protocol.gd:encode_snapshot` / `apply_snapshot`)

| Key | Content |
|---|---|
| `t` | server tick (`main.gd:net_tick`) |
| `a` | `PackedFloat32Array`, 7 per athlete: pos x/y, vel x/y, facing x/y, stamina |
| `r` | `PackedInt32Array`, 3 per athlete: role (bits 0-3; bits 4-7: called route index + 1, 0 = none or a drawn route; bit 8: `HOT_ROUTE_FLAG`, the QB's hot-routed receiver, #347; bits 9-18: dash/spin time left in ms (`move_t`); bits 19-29: `move_charge` in thousandths. The route, hot tag and moves were the `rt` and `moves` keys until protocol 24, #645), flags (DIVE 1, GROUND 2, LOCK 4, BLOCK 8 (Grab held; also a defender's jam windup, #35, protocol 37), SPIN 16, SPIN_LEFT 32; bits 6-7: stumble tier, #389; bits 8-17: jump time left in ms, #379; bits 18-23: ground time left in ticks, at most 63; bits 24-28: dive time left in ticks, at most 31, #397; bits 29-31: `LinePlay.Outcome` of the last contact read, #518), team (bits 0-7; bits 8-13: stumble ticks left, exact so the client's prediction slows the way the host's does, #389; bit 14: `REACH_FLAG`, the held catch reach, protocol 48, #822; bits 16-19: block partner id + 1, 0 = unengaged, #432; bits 20-24: leverage bar, `LinePlay.quantize_leverage` (0..30 over [-1, 1]), #519; bits 25-29: `SHED_BURST` ticks left, at most 31, #518). `trip_immune_t` stays host-only: trips are decided by the host, the client only predicts the slowdown. Adding the stumble rule and bits bumped `Protocol.VERSION` 13 to 14. The block-partner field is in version 16 (#432); the `low` input field is 17 (#517); the read outcome, the shed burst and the contact-read rule are 18 (#518); the leverage bar (team int bits 20-24) is 19 (#519) |
| `b` | ball: state, holder, pos xyz, vel xyz |
| `d`, `s`, `c`, `to` | downs (offense, down, los, first-down y), score, clock (half, remaining, play clock, final, quarter, quarter length in seconds), timeouts |
| `ph`, `off`, `los`, `pt`, `ms`, `tp` | world phase, offense team, LOS, last possession, match state, try points |
| `pf` | Pass flags. Bit 0 tracks whether a forward pass has been thrown. Bit 1 tracks whether a runner has carried the ball across the LOS this down (#312). Bit 2 (4): a man is in pre-snap motion (#555, protocol v22; the host moves him, clients use it for route art and the call lock; `valid_snapshot` accepts it only since v24, #660: v22-23 clients dropped every snapshot during motion). Bit 3 (8): the offense is in its huddle; bit 4 (16): and will line up in Twins Right (the ring hides the formation); bit 5 (32): the defense is in its huddle. Protocol v38 adds bit 6 (64) for the enabled mercy rule and bit 7 (128) for a match that ended by mercy (#90). Both use the existing int. The private lobby carries the boolean `mercy` setting. |
| `pl`, `dc`, `rf`, `hc`, `cs` | play name, defensive call, run flipped, handoff cooldown, Chaosball streak/hold (`hold_t`, which also times the throw clock for the HUD: 3v3 since protocol 50, #956; 5v5/7v7 since 63, #963). `pl`/`dc` are `"*"` while a custom playbook call is in effect: the client uses the call from its last `custom_call` event (protocol v17) |
| `ack` | athlete id → last input `seq` the server consumed, only the receiving peer's own athlete (`NetSession.broadcast_snapshot`, #645; it held every client's until protocol 24) |

On the wire most snapshots are deltas ([Delta snapshots](#delta-snapshots-793)), but the client always
rebuilds the full snapshot before anything reads it. Before advancing its last accepted tick, the client validates
the payload types, array lengths for the advertised match size, finite numeric fields and input
acknowledgments. A rejected snapshot leaves the previous game state and tick intact.
`apply_snapshot` writes accepted state into the client's `World` and `Match`. Dive and ground
timers decode from their tick fields (at least 1 tick while the flag is set), so remote views time the
dive's lie-then-rise like the host (#397; they were 0.01 s token timers, so `LayToIdle` played on landing).
Optional fields retain their compatibility defaults.
When adding wire fields, update the encoder, validator, decoder and protocol tests together.
The quarter fields extend the clock array after its four original entries. If they are absent (a pre-quarters host),
the client maps the half to Q1/Q3; a zero quarter length (the old halves marker) falls back to the default 2:30
quarter, so no client ever shows H1/H2 (#130). Overtime rides the same field: quarter 5 is the
sudden-death OT period (#16), which clients label `OT`/`FINAL/OT`. That new match state bumped `Protocol.VERSION` to 20.

### Snapshot size (#645)

A snapshot must go out as one ENet packet. Godot 4.3's ENet (`thirdparty/enet/peer.c`, `enet_peer_send`)
splits any packet longer than the MTU (`ENET_HOST_DEFAULT_MTU` = 1392) less its protocol header (4 bytes)
and a fragment command (24): **1364 bytes**. `SceneMultiplayer.send_bytes` puts 1 byte
(`NETWORK_COMMAND_RAW`) in front of `var_to_bytes`, so `var_to_bytes(snapshot)` may be at most 1363. A
fragmented unreliable snapshot is lost when any one fragment is. Godot's own `Sending N bytes unreliably
which is above the MTU (1392)` warning only fires past the MTU itself, 28 bytes later.

`test_protocol.gd::test_worst_case_snapshot_fits_one_enet_packet` asserts the worst case: 7v7, the longest
built-in names in `pl`/`dc`/`kp`, `fc` present, 8-byte floats, every bit field full, one ack. Sizes
(`var_to_bytes` + 1, Windows 11, 2026-12-02):

| 7v7 snapshot | protocol 23 | protocol 24 |
|---|---|---|
| pre-snap, default call (Mesh / cover_2), 1 client | 1409 | 1197 |
| worst case, 1 client | 1461 | 1249 |
| worst case, 13 clients (full lobby) | 1653 | 1249 |

Protocol 24 freed the bytes by folding the per-athlete `rt` (76 bytes) and `moves` (136) arrays into
spare bits of the role int and by sending each peer only its own ack (it was 16 bytes per client in
everyone's snapshot). That leaves 115 bytes of headroom on the worst case. Each 1-4 letter key costs
12 bytes plus its value (an int or a float that fits in 32 bits: 8), so add fields as bits of an existing
int where they fit. Since protocol 35 the wire carries the binary format below instead of
`var_to_bytes`, so the limit now applies to `SnapshotCodec.encode(snapshot).size() + 1`: the same worst
case is 457 bytes. The Dictionary stays the in-memory shape that `valid_snapshot` and `apply_snapshot` read.

### Snapshot wire format (#164)

`src/net/snapshot_codec.gd` turns the Dictionary from `Protocol.encode_snapshot` into a frame
(`quantize`: every field as a quantized int in wire order, floats as their float32 bits, plus the three
call names), writes it into a `StreamPeerBuffer` (little-endian) in a fixed order, and `read` + `to_dict`
rebuild the same Dictionary, which then goes through `valid_snapshot` as before. `NetSession._send` encodes
every `k == "snap"` message through `SnapshotDelta.encode`; `_on_packet` hands a packet whose first byte is
`SnapshotCodec.FORMAT` (0xB2, a keyframe) or `SnapshotCodec.DELTA` (0xB3) to `SnapshotDelta.decode` and
everything else to `bytes_to_var`. `var_to_bytes` output starts with a Variant type id (a Dictionary is 27),
so they can't be confused. A layout change takes a new format byte and a `Protocol.VERSION` bump. Protocol
64 (#793) moved to 0xB2: the keyframe always carries the timeouts and the fair-catch byte (0 when absent;
the bits byte still says which are present) and the names moved to the end, so every snapshot has the same
fields in the same order and a delta can address them by index.

| Field | Encoding | Error on the client |
|---|---|---|
| format, tick `t` | u8 0xB1, u32 | exact |
| athlete count | u8 (decode rejects > 32) | exact |
| `ph` `off` `ms` `pt` `rf` `kk` | one byte of bits | exact |
| `tw`+1, clock final, has `fc`, has `to` | one byte of bits | exact |
| `pf`, `tp` | u8 each | exact |
| `los` | float32 | float32 (the dict held a double) |
| per athlete: position, velocity | 4 × int16 cm, cm/s (±327.67) | ≤ 0.5 cm, ≤ 0.5 cm/s |
| per athlete: facing | u8 angle, 256 steps | ≤ 0.7° |
| per athlete: stamina | u16, 0..1 (a sliver above 0 never rounds to 0) | ≤ 1/131070 |
| per athlete: role, flags, team ints | 3 × unsigned LEB128 varint of the 32-bit value | exact (bit 31 comes back negative, as in the `PackedInt32Array`) |
| ball state, holder+1 | u8, u8 | exact |
| ball position, velocity | 6 × int16 cm, cm/s | ≤ 0.5 cm |
| downs team, down, los, first-down y | u8, u8, float32, float32 | exact |
| clock half, remaining, play clock, quarter, quarter length | u8, float32, float32, u8, float32 | exact |
| timeouts | 2 × u8 (0 when absent) | exact |
| score, score, Chaosball streak | 3 × varint | exact |
| `hc`, hold time | float32 each | float32 |
| `fc` | u8 (0 when absent) | exact |
| `pl` `dc` `kp` | u8 length + printable ASCII (decode rejects anything else) | exact |
| acks | u8 count, then (u8 athlete id, varint seq) | exact |

`read` returns `[]` (and `decode` `{}`) for a wrong first byte, a buffer that ends early (every read is length-checked
first, so a short buffer never reaches StreamPeer's own error path), trailing bytes, a varint longer than
32 bits, more than 32 athletes, or a name byte outside printable ASCII. Ranges (phase, holder, down…)
stay `valid_snapshot`'s job. Tests: `tests/test_snapshot_codec.gd` (round trip per field, applied
positions within 1 cm, every truncation, fuzz, byte budgets `LIVE_7V7_BUDGET` = 420,
`WORST_7V7_BUDGET` = 480 and `LIVE_DELTA_7V7_BUDGET` = 120).

Sizes (`tools/snapshot_bench.gd`: AI vs AI, classic rules, seed 1234, 2 simulated minutes per size,
one ack, + 1 raw byte; Windows 11, Godot 4.3 headless, 2026-12-10):

| Size | protocol 34 (`var_to_bytes`) | protocol 35 (binary), all phases | protocol 35, LIVE only | egress per client: 34 (30 Hz) → 35 (phase rate) |
|---|---|---|---|---|
| 7v7 | 1202 B | 395 B | 397 B | 36.1 → 8.8 KB/s |
| 5v5 | 1043 B | 307 B | 311 B | 31.3 → 6.8 KB/s |
| 3v3 | 881 B | 212 B | 212 B | 26.4 → 4.4 KB/s |

That bench's phase split is PRESNAP 31% / LIVE 46% / DEAD 21% for 7v7 (it runs without huddles; a real
match with huddles spends longer pre-snap, so the 15 Hz rate saves more there). A 7v7 listen host with
13 clients goes from about 3.8 Mbps up to under 1 Mbps. Deltas (below) cut that to about a quarter again.

### Delta snapshots (#793)

`src/net/snapshot_delta.gd` (`NetSession.deltas`) sends each seated peer only what changed since the newest
snapshot its client applied (#164 phase 2, protocol 64).

- **Ack:** the client puts its last applied tick on its input packet as `sa` (`stamp`), only when it changed
  (the input goes out every tick, the tick changes at the snapshot rate). The host keeps the newest per
  peer (`ack`). Nothing else changes on the client: it still validates and applies a full Dictionary.
- **Rings:** both sides keep the frames of their last `RING` (32) snapshots by tick, first in first out. The
  host's ring is one for all peers: every peer gets the same frame for a tick (only the `ack` differs, and it
  isn't part of the frame). A tick's frame is fixed at its first send, so a keyframe and a delta for the same
  tick always agree. The client's ring holds the frames it applied. The client can always find the host's
  baseline: it is one of the host's last `RING` sends, and the client applied at most `RING - 1` of those since.
- **Delta (0xB3):** `u8 0xB3, u32 t, u8 athlete count, u8 back` (baseline tick = t − back), then one bit per
  field and name, set when it differs from the baseline, then each changed one: a float's bits raw (u32),
  the role/flags/team ints XORed with the baseline (varint), every other number as a zigzag varint of the
  difference, a name in full. The acks follow as in a keyframe. The client decodes only against the frame of
  exactly that tick from its own ring and rebuilds the host's frame bit for bit; a delta whose baseline it
  doesn't have is dropped. `read` also rejects a baseline of another athlete count and a rebuilt value
  outside its field's width (a junk delta can't put 300 in a byte).
- **Keyframe (0xB2)** instead of a delta when the peer hasn't acked anything (a new peer; spectators, who send
  no input), when its acked tick left the ring, when it lies more than 255 ticks back, every `KEYFRAME_EVERY`
  (120) ticks whatever the acks say, when the client asks (`sa` = −1: it got a delta on a baseline it doesn't
  have, e.g. a reused peer id's stale ack), and when the athlete count changed.
- **Lost and reordered packets:** a lost delta costs only its own tick; the next one still names a baseline
  the client acked. A late one meets the `t > last_snapshot_tick` rule as before. Neither can meet the wrong
  baseline, because a delta names its baseline tick and a tick has one frame.
- **Spectators (#891):** they get keyframes at the same rate as today. To give them deltas, a spectator needs
  only an ack channel (e.g. a small unreliable `sa` packet at the snapshot rate calling `SnapshotDelta.ack`);
  the host's ring, `encode` and the client's `decode`/`keep` already cover them.
- Gone peers keep their ack entry (a few bytes each); a reused id self-heals through the keyframe request.

Sizes (`tools/snapshot_bench.gd`, seed 1234, 2 simulated minutes per size, one seated client acking each
snapshot `--rtt_ms` after it went out, + 1 raw byte; WSL2 on a Ryzen 9 5950X, Godot 4.3 headless,
2027-01-01). Keyframes are phase 1's layout + 1 byte:

| Size | LIVE snapshot: protocol 61 → 64 (RTT 50 / 100 / 200 ms) | all phases, 64 @ 100 ms | egress per client: 61 → 64 @ 100 ms |
|---|---|---|---|
| 7v7 | 407 B → 121 / 134 / 149 B | 108 B | 9.0 → 2.4 KB/s |
| 5v5 | 312 B → 94 / 103 / 114 B | 84 B | 6.9 → 1.9 KB/s |
| 3v3 | 212 B → 55 / 59 / 64 B | 49 B | 4.4 → 1.0 KB/s |

A 7v7 listen host with 13 clients goes from about 0.9 Mbps to about 0.25 Mbps up. What stays in a 7v7 LIVE
delta: the 21-byte change mask, positions (1-2 bytes a coordinate, more the older the baseline), velocity,
facing and stamina (~1 byte each when they change), the running clock floats (8) and the ball. Call names
cost nothing while they don't change, so call names as small ints (#164's other leftover) would now save
only their bytes in the keyframe every 2 s (#1016). Not tried: predicting positions from the baseline's
velocity (would shrink the position deltas at long RTTs).

## Client prediction (`client_predictor.gd`)

Predict our own athlete, interpolate everyone else. Interpolating ourselves too makes controls lag by the round trip,
and full rollback of the whole sim is overkill when the host owns every contact.

1. `main.gd:_physics_process` (client): `predictor.record(dir, sprint, dt, block, reach)` → `seq`;
   `net.send_input(..., seq)`; `world.predict_step(me, ...)` moves only the local athlete (stance lock,
   neutral zone and the held reach's run cost apply, `world.gd:predict_step`, #822). A held ball is pinned to the
   predicted carrier.
2. `main.gd:_on_snapshot`: `apply_snapshot` overwrites everything (including our athlete), then
   `predictor.reconcile(me, ack[my_id], world)` drops acked inputs and replays the rest. `pending` is
   capped at `MAX_PENDING = 240` (4 s).
3. The host buffers up to six commands per remote athlete and applies one per sim tick in sequence
   order. It uses neutral human controls when the queue is empty. Overflow evicts the oldest command
   to cap the delay, and disconnect or reassignment clears the queue and acknowledgement. Snapshots
   acknowledge the last consumed sequence, so the client replays only newer commands.
4. Prediction ignores collisions, blocks, tackles and other athletes; those corrections show up as
   snaps on reconcile (#45).

## Interpolation (`interpolator.gd`)

- `push(tick, xy, ball, snap)` stores `tick / TICK_RATE` (hard-coded 60) and the snapshot, drops
  out-of-order, keeps 32 entries.
- `main.gd:_apply_interpolation` samples at `interp.draw_time(...)`: `latest_snap_tick/60 + (now - latest_snap_at) - 0.1`,
  never earlier than the last draw (a hitch runs the wall clock ahead, and the next snapshot used to pull it back,
  replaying flags: a landed diver standing up again, #421). It
  writes positions for every athlete except ours, and the ball unless we hold it (a spectator, #868, has no "ours": all of them and the ball). Position is
  interpolated; every other athlete field (velocity, facing, role, flags, dive/ground/jump/move
  timers) comes from the buffered snapshot **nearest** the sample time
  (`Protocol.apply_athlete_state`), so a remote dive clip starts with the drawn lunge and the diver
  lies where it landed (#421; they used to come from the latest snapshot, 0.1 s ahead of the body).
  `_on_snapshot` re-applies interpolation right after `apply_snapshot`, so no frame draws a remote
  athlete with the latest state. Views then do per-frame render interpolation as offline
  (architecture.md → Tick model).

## Lobby flow (`lobby.gd`, `main.gd`)

1. Host: `_host_game` makes a `Lobby` (`host_id = 1`), sets `code` (invite code), `expected` (queue
   matches), and `NetSession.lobby_mode = true`. Host keys (`main.gd:lobby_key`): Enter ready, 3/5/7 size,
   M classic/chaosball (forces size 3), H quarter length (1/2/2.5/3 min; every match plays quarters, #130).
   Any setting change clears the guests' ready state. A size or mode change whose capacity is below
   `players.size()` is refused and sets `lobby.notice` (shown in the host lobby HUD) rather than kicking
   anyone; an accepted change clears it. Chosen over disconnecting extras because it never throws a
   player out and the host can see why.
2. Client: `_join_game` decodes the code, connects; on the first `lobby` state it sends `name`, its `seat` token (queue joins),
   and, for queue joins (`auto_ready`), `ready`. Clients mirror via `lobby.from_dict`.
3. `main.gd:_step_lobby` (host, each tick): apply `lact`s, broadcast on change, and when
   `lobby.all_ready()` (≥ max(2, `expected`) players, all ready) → `_start_from_lobby`: `configure`, set
   period format and duration, seat everyone, `welcome` each peer. A client whose `welcome` size/mode differs re-runs `configure`.

## Matchmaker (`mm_server.gd`, `mm_client.gd`, `matchmaker.gd`)

A separate headless process (`--matchmaker --port=N`, default `MMServer.DEFAULT_PORT = 24600`, up to 64
peers). It never relays game traffic: it elects a host and forwards that host's invite code. All
messages are reliable on channel 0. Handlers read every peer field typed (`wire_check.gd`
`get_str`/`get_int`/`get_num`/`get_flag`, #696), because `==` or `int()` on a mistyped value raises a
script error that drops the packet. A mistyped optional field gets its default (`enq`: `size` 7,
`rating` 1000, `game` classic, no party; `register`: `players` 1, `in_game` false, `name` "Match");
a mistyped `enq.mode` or lobby `code`/`size` is refused. Test: `tests/test_mm_wire_types.gd`.

| `k` | Direction | Payload / effect |
|---|---|---|
| `enq` | C→MM | `mode` (casual/competitive/coop, #263), `size`, `rating`, `name`, `party`, `party_size`, `game`, `seat`, `v` (protocol version, #165), `games` and `level` (finished matches and level from the profile, #29; `Protocol.VERSION` 59) → `mm.enqueue` (queued with same-`v` players only, #222), or `refused` on a version the matchmaker doesn't accept or a `competitive` enqueue below the ranked gate |
| `refused` | MM→C | `why`, `v`: the client's version isn't accepted (#165, #222), or ranked is still locked for it (#29, `why` = `NewPlayer.lock_reason`); the client hangs up and shows `why` on the menu |
| `queued` | MM→C | `ok`, `n` (queue length) |
| `match` | MM→C | `role:"host"` + `mode`, `size`, `expected`, `seats` (seat token → team), `teams` (name → team, legacy), `game`; `role:"join"` + `code`; or `role:"cancel"` to an elected host whose order expired (#308) |
| `hosting` | C→MM | `code` from the elected host → MM sends `match/join` to the others when the code arrives before the order deadline; an empty or malformed `code` (not exactly `InviteCode.encode`'s `XXXXX-XXXXX`, #55) means the host failed |
| `list` / `lobbies` | C↔MM | server browser: `list` carries `v` (#222) → `registry.listing(now, v)` (same-version and unversioned lobbies) + `queued` count |
| `register` / `registered`, `unregister` | C↔MM | public lobby advertising; `register` carries the host's `v` (#222) |

- `matchmaker.gd:tick` (called from `mm_server._process` every frame) forms matches per (protocol
  version, game, mode, size). Parties are one unit once all `party_size` members queued and must fit one team. Competitive
  filters by rating window `min(100 + 25·waited, 600)`; casual has no window but fills a match closest
  `casual_skill` first (rating + games played, #29; [matchmaking.md](matchmaking.md#new-player-protection-29)). A match forms when full, or after `CASUAL_WAIT`
  8 s / `COMP_WAIT` 15 s with ≥ 2 players. Host = oldest unit's first member. Teams: `unit_teams`.
- **Seat tokens (#59).** Display names aren't unique, so queue seating is keyed by a per-queue token:
  `main.gd:_queue_up` makes 8 random bytes (`seat_token`, hex) and sends it as `enq.seat`. The host's
  `match` order carries `seats` (token → team). A joiner sends its token as the `seat` lobby action next
  to `name`; the host keeps it in `peer_seats` (not in the broadcast lobby state) and seats each player
  with `Matchmaker.drafted_team(token, name, seats, teams)`. Backward compatible both ways: an older
  host ignores `seats` and the `seat` action and still reads `teams`; an older client sends no token and
  is matched by name. `teams` leaves out any name two queued players share, so an old host
  auto-balances them instead of stacking both on one team. Test: `MODE=dupname ./scripts/mm_test.sh`
  (two competitive clients both named Ann) and `test_matchmaker.gd`.
- **Install ids (#102).** Ranked records are keyed by a per-install id (`Cosmetics.install_id`, 8 random
  bytes hex, minted by `main.gd:install_id()`). A joiner sends it as the `id` lobby action next to `name`.
  The host validates it (`Cosmetics.valid_install_id`), keeps it in `peer_installs` (not in the broadcast
  lobby state), and `components/match_awards.gd` `_record_ranked` keys each human by `ranked_key(owner, aid)`. The broadcast `ranked`
  event is keyed by athlete id, so ids never leave the host. An older client sends no id and is keyed by
  name. Test: `net_test.sh` checks that the id the client minted is the one the host received.
- Disconnect from the MM dequeues the peer and drops its registry entry. An elected host that fails
  before relaying its code (disconnects, sends no `hosting` within 10 s, or sends an empty `code`) drops
  the pending match and re-queues the other players with their wait time kept; a joiner that leaves is
  removed from its pending match. Rule and why: [matchmaking.md](matchmaking.md) (#303).
- Server browser: `lobby_advertiser.gd` (attached by `Launch._advertise` when `options.public`)
  re-registers `{code, name, size, mode, players, in_game}` every 5 s; `lobby_registry.gd` expires
  entries after `TTL = 20` s, lists ≤ 50, open lobbies first, then not-full, then fullest.
  `server_browser.gd` polls `list`.

## Invite codes and UPnP

- `invite_code.gd`: IPv4 (32 bits) + port (16) → 10 Crockford base32 chars `XXXXX-XXXXX`. Decode is
  case/dash/space tolerant, maps O→0, I/L→1, rejects port 0 and > 48 bits. IPv4 only; the code is the
  address, not a secret.
- The advertised address is the UPnP public IP when mapping succeeded, else `--advertise`, else
  `main.gd:_local_ipv4()` (LAN; works on LAN or with a manual forward).
- `port_mapper.gd:open_port` (on a `Thread` via `open_port_async`, from `main_menu.gd:_with_port` for host
  and queue): UPnP discover 2 s, map UDP `port→port` for 4 h, query the external IP, reject non-public
  (CGNAT, private) addresses. The launch options carry any failure notice into the host lobby (#47).
  Each accepted mapping is kept in `_mapped` with the `UPNP` object that found the gateway, so removal
  needs no second discovery. `Launch.go_to_menu` calls `release_all_async()` (forget now, delete on a
  `WorkerThreadPool` task; a port re-mapped before the task runs is skipped), and a `QuitGuard` node under
  `/root`, installed by the first `open_port_async`, calls `release_all()` on `NOTIFICATION_WM_CLOSE_REQUEST`
  or `NOTIFICATION_EXIT_TREE`. Release is idempotent; a refused delete is dropped and the 4 h lease is the
  fallback (#57). `upnp_factory` lets tests inject a fake router. Relay support is tracked in #32.

## Trust model and known limits

- Server-authoritative for movement and actions; clients can't teleport or call plays for the other side.
- Clients validate snapshot shape and accept integer match XP from 0 through 10,000. Malformed
  achievement context or XP leaves the local profile untouched. The host remains the authority on
  match outcomes and awards. Ratings and leaderboards live only on the host's disk (#28).
- No reconnect, leaver handling or forfeit (#17). Losing the host ends the session for a client: ENet's
  `server_disconnected` or, in the lobby or the match, the host-silence watchdog (#86, #175: banner after
  `STALL_AFTER` 2 s, drop after `DROP_AFTER` 4 s) emits `host_lost`, and the client returns to the menu
  with "Host disconnected" (#56). A client that leaves
  is replaced by a bot. See [Peer / athlete assignment](#peer--athlete-assignment).
- Prediction covers the local athlete's free movement only (#45). Snapshots are deltas against the client's
  last ack (#793); spectators still get keyframes (#891).
- Message rates are capped per peer on both the game and matchmaker sockets (see [Rate limits](#rate-limits-55)).

## Open issues

- #17 C11 Reconnect, leavers, forfeit
- #45 C30 Netcode feel II
- #28 C22 Trustworthy progression
- #32 B07 NAT relay for CGNAT/strict routers + hosted public matchmaker
- #21 C15 Find a game without port-forwarding: dedicated server + browser
- #48 Decide: host the public matchmaker (VPS/AWS + DNS)?
- #31 Team voice chat (team-only, host-relayed)
- #18 C12 Position assignment: QB vote, role preferences
- #20 C14 Spectators
- #26 C20 Rematch and keep-the-lobby
- #55 No rate limits on client actions or matchmaker messages
- #223 CI enforces the `Protocol.VERSION` bump
