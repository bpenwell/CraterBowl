# Online play

Feature-level doc: how this works for players **today** on `main`. Design/implementation detail: [../design/netcode.md](../design/netcode.md), [../design/architecture.md](../design/architecture.md). Open work: GitHub issues labelled `area:online` (listed below).

## Summary
One player hosts (listen server, ENet/UDP). Everyone else joins with an invite code, an IP, the match browser, or by queueing on the matchmaker, which picks one queued player to host and sends the rest that host's code.
Bots fill every empty slot, so a 1v1 friend game or a two-player casual queue still plays a full match. Everything runs peer-hosted: there are no dedicated servers. Quick match, ranked and the browser all need a matchmaker, and the default address is `127.0.0.1:24600`, so they work only if someone runs one (#48).

## How it plays

### Ways in (menu: **Online** tab, or the home-screen PLAY selector)
| Path | What happens |
|---|---|
| Host a match | Opens a private lobby on UDP **24565** with the picked size/rules. "List publicly in the match browser" (on by default) advertises it. |
| Join | Type an invite code `XXXXX-XXXXX` or an IPv4 address. Anything else is rejected with a hint. |
| Watch | The same code or address, as a spectator with no seat (#868): the lobby while it waits, then the broadcast camera. See [social.md](social.md#watching-a-match-868). |
| Open matches (browser) | List from the matchmaker, refreshed every 3 s; JOIN launches with that lobby's code. |
| Quick match / Ranked | Queue `casual` / `competitive` on the matchmaker for the picked size and rules, solo or as a party. |
| Co-op vs bots | Queue `coop` (#263): everyone matched plays on one side, AI athletes on the other. Same size, rules and party pickers. |
| Home PLAY selector | Shortcuts: 3v3/5v5/7v7 quick match, 5v5 ranked (plus the offline modes). |

### Invite codes
- 10 Crockford base32 chars encoding IPv4 + port (`src/net/invite_code.gd`). Case-insensitive; `O`→0, `I`/`L`→1 are forgiven.
- The address inside is the router's public IP when UPnP succeeded, otherwise this PC's LAN address.

### Private lobby (in the match scene, text HUD)
- HUD: `PRIVATE MATCH LOBBY  Invite code: …`, settings, seats taken (`6/6 players`) and names (✓ = ready).
  The lobby text wraps within the viewport so full 7v7 rosters stay visible, with each ready mark
  attached to its name (#870).
- **Enter** toggles ready. The host can press **3/5/7** for team size, **M** to cycle classic / Chaosball / 1v1 Catching (#698, 2 seats: [training.md](training.md#1v1-catching-23)), and **H** for the quarter length. Every match plays four quarters (#130); defaults are 7v7 and 2.5-minute quarters. See [clock rules](rules.md#clock-srcsimclockgd) for the duration choices.
- Any settings change un-readies everyone except the host.
- Hosting from the menu with Chaosball selected opens the lobby in Chaosball 3v3, whatever size was picked (`--host --mode=chaosball` does the same). The host can still press **M** to switch back to classic (#74).
- The host can press **I** to toggle the in-flight pass landing marker for the match. The lobby shows its
  current value. The option defaults to on and follows the same ready rules as the other host settings (#108).
- The host can press **O** for "Show opponent names" (#505). On by default; off means the name tags over the other
  team's athletes show no name on every machine (teammates' names stay). It travels in the lobby state like the
  pass marker (`Lobby.settings["opponent_names"]`, `Protocol.VERSION` 28 → 29), and a host without it reads as on.
  The on-field tags (#504) read it through `GameContext.shows_name(id)`. Streamer mode (#25) will hide
  opponents' names locally in the same function.
- Starts automatically when **every player is ready and at least 2 are present**. A host alone can't start a private match.
- **Seats are capped at the match size** (both teams' slots: 3v3 = 6, 5v5 = 10, 7v7 = 14 players, host included; #54). A joiner beyond that is turned away and their screen shows `COULDN'T JOIN THE MATCH` with the reason (`Lobby full: 3v3 seats 6 players`). Nobody waits in a lobby they can never play from. Spectators (**WATCH**, #868) take no seat: up to four watch a direct-hosted lobby on top of the full match size.
  The lobby screen (host, players and spectators) shows the places taken after the seats, `Watching: 1/4`,
  and updates when a viewer joins or leaves (#898). A queue match's lobby takes no viewers and shows no count.
- **The host can't shrink the match below the players already present.** Pressing 3/5 or M (Chaosball is 3v3) with too many players is refused, and the host lobby shows why (`Can't switch to 3v3: 7 players here, 6 seats. Someone has to leave first.`). Nobody is kicked. Growing the match is always allowed.
- **Mismatched builds are turned away (#165).** Every client says which protocol version it speaks before the host seats it. If the host runs a different version, the joiner's screen shows `COULDN'T JOIN THE MATCH` and `Update Crater Bowl to play online (server is v2, you have v1)` (or, when the joiner is the newer one, `This server runs an older Crater Bowl …`). A build from before this check is turned away after 5 s with `… you have an older build`. The other way round, a host from before this check is turned away by the joiner: `This server runs an older Crater Bowl (server is an older build, you have v3)` (#224), as soon as its lobby state arrives rather than at kickoff (#317). Queueing at a matchmaker on another version returns to the menu with the same reason (the footer clips it today: #221). During a rollout the matchmaker can accept the old and new versions at once (#222): each player is matched only with players on their own version, and the server browser lists only lobbies on yours. How it works and when the version is bumped: [netcode](../design/netcode.md#version-handshake-165).
- Players who join after kickoff go straight into a free slot, under the display name they picked, the same on
  every machine (#973; before, everyone saw them as `P<number>`). With every seat taken they're turned away with `Match full: every seat is taken`. ENet allows at most 13 clients (14 humans, a full 7v7).

### Team and position online
- Humans who didn't pick a seat (below) are seated automatically at kickoff: each joins the team with fewer humans and takes the first free slot in priority order (QB/LB, WR/CB, WR/CB, RB/S, C/DL, OL/DL, OL/S).
- Queue matches seat players on the matchmaker's team split, matched by a random per-queue seat token, so two players with the same name each get their own seat on their drafted team (#59). Older clients without a token are matched by name.
- In the football lobby, press **V** on a keyboard or **Back** on a controller (the Replay binding) to cycle your preferred position (#855).
  The lobby shows each player's selection and ready mark. The choices come from the current roster, and a size change
  clears a position that no longer fits. Everyone starts at **Any**. 1v1 Catching has its own roles.
- **Pick a seat in a private lobby (#856).** Press **F** (the Dive / tackle binding, **B** on a controller) to move
  to the next open seat; after the last one comes **Auto**, the automatic seating above. Under the names the lobby
  lists both teams' seats with who holds them (`HOME seats | QB/LB: Coach · WR/CB 1: open · …`), so everyone sees
  which seats are taken. The host decides: asking for a seat someone already holds is refused, and that player
  keeps the seat they had and reads why under the seat list (`AWAY WR/CB 2 is taken: Bo got it first. You keep Auto.`).
  When two players ask for the same last open seat at once, the first request the host processes wins.
  At kickoff every picker plays their seat, and a host whose default seat (HOME QB/LB) was picked takes a free one.
  A size change keeps the seats that still exist and sends the rest back to Auto. Queue matches seat by the
  matchmaker's teams and 1v1 Catching has its own roles, so neither offers seats.
- Online players keep their host-assigned athlete during the match, except for the public QB election below.
- **Every machine names the seats the host's way (#916).** Name tags, quick chat and pings, the Tab ping table and
  the spectator HUD name whoever the host seated on each athlete, as the host names them (a joiner seated after
  kickoff by the name they picked, #973), and `Bot` where nobody is. The host sends its seat table to
  everyone whenever a seat changes hands: at kickoff, when someone joins or leaves mid-match, after a QB election
  swap or a Shuffle, and for a new match. Before this a joiner saw its own name, or the host's, over the home QB
  and `Bot` over every other human, itself included. How: [netcode](../design/netcode.md#seat-names-916).
  Confirmed huddle swaps (#858) build on the lobby preferences.

### Public QB election (#857)
- In a matchmade classic match (casual, ranked or co-op queue), every team with **two or more humans** votes
  for its quarterback: once the coin toss is over, and once more at halftime (the only re-vote). Private lobbies
  keep free choice, a lone human already plays QB (seating fills the QB slot first), and Chaosball and
  1v1 Catching have no vote.
- A panel on the left lists the team's humans with their **career QBR** from the host's leaderboard
  (`-` for someone with no passes on the host's records) and the votes so far, plus a countdown:
  `VOTE FOR YOUR QB  13`, at halftime `HALFTIME QB RE-VOTE`. The Extra-point / toss key (**1**, D-Left on a pad)
  moves the highlight, the Two-point key (**2**, D-Right) votes. Those keys stay with the coin toss and the try
  while either is up.
- One vote per human, for any teammate, yourself included. Bots neither stand nor vote. The round closes when
  everyone has voted or after **15 s**.
- **The winner** has the most votes. A tie goes to the current QB, then to the higher career QBR (no passes ranks
  below any rating), then to the lower athlete number. Nobody voting keeps the current QB; if a bot holds the
  QB slot (its human left), the best passer takes it. The same votes always elect the same QB.
- The new QB takes the QB athlete at the next dead ball (a round that closes mid-play waits for the whistle),
  and the old QB takes the winner's athlete. The panel shows `QB: <NAME>` and the vote count for 4 s.
  A teammate who leaves stops standing, and votes for them are void, so their voters can vote again.

### Queues (`src/net/matchmaker.gd`)
| Rule | Casual | Competitive (Ranked) |
|---|---|---|
| Match formed when | both teams full, or ≥ 2 players after **8 s** | same, after **15 s**, within the rating window |
| Who can queue | everyone | level 5 or 10 finished matches; the matchmaker refuses anyone below both (#29, [progression](progression.md#ranked-srcsimrankedgd)) |
| Rating window | none, but the closest skill (rating + 5 per game played, up to 100 games) to the longest-waiting unit fills the match first (#29) | ±(100 + 25 × seconds waited), max ±600, around the longest-waiting unit |
| Sizes | 3v3 / 5v5 / 7v7, never mixed | same |
| Rules | classic or Chaosball (Chaosball always 3v3), never mixed | same; a competitive Chaosball queue exists and uses the same rating |

- The host is the first member of the longest-waiting unit. They open a lobby with the default 2.5-min quarters (`Lobby.DEFAULT_QUARTER_MINUTES`) and auto-ready, and the match starts only when **all** matched players have joined. Joiners auto-ready.
- Team split for every queue match: biggest units first, each onto the team with fewer players (tie: lower rating total; in casual the skill total, so two regulars are split, #29).
- **New players (#29):** casual never makes anyone wait longer, but when more than one match's worth is queued a newcomer (1000, 0 games) plays other newcomers before a casual regular (1000 rating, 100+ games). The weight, cap and the ranked gate live in `src/sim/new_player.gd`; how they're applied: [matchmaking](../design/matchmaking.md#new-player-protection-29).
- Your queue rating is the one in your own `user://ranked.json` (see [progression.md](progression.md)).
- While you wait you free-roam the training ground, with the title `SEARCHING FOR A CASUAL MATCH m:ss` ([training.md](training.md)).
- If the elected host misses the invite-code deadline, the other players return to the queue with their wait time preserved. The timed-out host closes the empty lobby and resumes searching solo with the same queue, size and rules (#308).
- **Co-op vs bots (`coop`, #263).** Humans fill one team, bots the other. A match forms at once when a full side (`size` humans) is queued, otherwise once the longest waiter has waited `COOP_WAIT` = **5 s**, with **1 or more** humans: a lone player gets a match. Rating is ignored (no window), sizes and rules never mix, parties stay together (party size ≤ team size), and more than `size` humans split into separate coop matches, oldest first. Every human is drafted to team 0 (`Matchmaker.coop_teams`); the host seats them by seat token as usual and leaves team 1 to AI athletes. A solo coop host starts its lobby alone (`Lobby.expected` = 1). Never rated: `Matchmaker.is_ranked(mode)` is true only for `competitive`, and it is what the host uses to set `ranked_match`.

### Parties
- Online tab → Party: Solo or 2–7, plus a 5-char code (**New code** generates one). Every member picks the same size, rules and code, then queues.
- A party waits until all members have queued, is never split across teams, and must fit on one team (party size ≤ team size). Otherwise the matchmaker refuses the enqueue.

### Match browser (`src/ui/server_browser.gd`, `src/net/lobby_registry.gd`)
- A row shows the host, matchup and occupied seats, such as `<name>'s match · 5v5 CLASSIC · 3/10 · IN PROGRESS`.
  A public 1v1 Catching lobby (#698) is listed as `1V1 CATCHING` and seats two players (#734). JOIN is disabled
  when full. The matchmaker derives capacity from the advertised mode and team size.
- Order: open lobbies before in-progress ones, then not-full before full, then by player count. At most 50 rows.
- A public host re-registers every 5 s, and an entry disappears 20 s after its last refresh.
- No connection within 4 s shows "Matchmaker … is offline", and hosting/joining by code still work.

### UPnP (`src/net/port_mapper.gd`)
- Settings → Online → "Open my router port automatically when hosting (UPnP)", on by default.
- Before hosting (24565) or queueing (24566, so any queuer can be elected host), the game asks the router to forward the UDP port. The lease is 4 h. The game removes the mapping when hosting ends: on any return to the menu (Leave match, match end, queue leave) and when the app closes (window close or Quit to desktop). Removal runs off the main thread on menu return and is best effort; if the router refuses or the game crashes, the lease expires on its own (#57).
- A private or carrier-grade NAT external IP (100.64/10) counts as a mapping failure. The code uses the LAN address, and the host lobby shows the failure and the UDP port to forward (#47).

### Rematch (#26)
- At the final whistle of an online match (private lobby or casual/co-op queue; not ranked) a **REMATCH?** panel opens in the bottom-left corner, over the FINAL hold and Players of the Game, with two choices: `R: same teams · F: shuffle teams by rating`, then the tally `1 of 3 in (1 shuffle), 2 needed`. During the FINAL hold, the panel lifts above the scorebug if they would overlap (#815). **Rematch** is whatever Dash is bound to (R by default, D-pad Down on a pad); **Shuffle** (#695) is whatever Dive / tackle is bound to (F by default, B on a pad). Neither does anything after the whistle.
- Every human in the session at the whistle has one vote, Rematch or Shuffle. A **strict majority of those still here** voting either way starts the rematch at once (2 of 2, 2 of 3, 3 of 4; a tie doesn't). Someone who leaves drops out of both counts (and takes their vote along), so the rest can still go again; a lone voter left behind gets a rematch against bots (and Esc → Leave match still works).
- **Rematch or Shuffle:** when the vote passes, the teams are re-drafted only if **Shuffle votes outnumber Rematch votes** among the votes in; a tie (1 to 1, 2 to 2) keeps the teams. So with 3 humans, R + F passes with the same teams, F + F shuffles.
- **Shuffle** re-drafts every human by rating the way the matchmaker splits a queue match: highest rated first, each onto the team with fewer humans, a tie to the team with the lower rating total, so the humans end up split as evenly as possible (1 v 1, 2 v 2, 3 v 2 ...). Ratings are the host's ranked records (a player the host has no record for counts as 1000); equal ratings draft in a random order, so voting Shuffle again can mix the same group again. Whoever's team stays the same keeps their athlete; whoever changes team takes a free athlete on the new team, their own offensive position when it's free. Parties aren't kept together, and in a co-op match vs bots a Shuffle splits the humans into two teams: vote Rematch to keep them.
- The rematch is a new match in the same session: the names, cosmetics and the lobby's settings (quarter length, pass marker) carry over, and with Rematch everyone keeps their athlete, so the teams and parties do too. Measured 2026-12-04 on Windows 11 localhost (`net_test.sh`): the client's vote to the host's go took 0.12 s.
- **A voter waits:** once you've voted, the end of Players of the Game no longer sends you to the menu; the stage stays up with `REMATCH: YOU'RE IN` (or `SHUFFLE: YOU'RE IN`) `· Waiting for 1 more vote` until the vote passes or the others leave. Players who haven't voted leave for the menu as before, which is how a vote resolves. If the host leaves, everyone gets the game overview as usual.
- Not yet: rematch in ranked matches, waiting on an owner decision (rated, unrated, or back to the queue: #736).

### Disconnects
- **A client leaves (host side):** in the lobby they're removed. In a match the host clears their queued input
  and releases the seat to a bot. If that athlete holds the ball, the bot keeps possession and continues the
  same down. The network and rendered carrier-disconnect tests cover a live takeover through a touchdown (#842).
- **Host leaves or crashes (#56):** the client goes back to the menu, and the footer status reads **Host disconnected**. This works in the lobby or mid-match. If the match already ended (FINAL hold or Players of the Game), the game overview is kept. A host that quits cleanly is noticed right away. In the match or the lobby, a crashed or unreachable host is noticed by silence (#86, #175): after **2 s** with nothing from the host a **Connection to host lost…** banner shows at the top with a countdown, it clears if the host is heard again, and after **4 s** the client goes to the menu. Measured 2026-11-26 on WSL localhost with a SIGKILLed host: host_lost 4.0 s after the last snapshot, menu up at 4.2 s (was 5.8-9.7 s at ENet's peer timeout). In the lobby the host sends a heartbeat every second, so a quiet lobby never trips it; measured 2026-12-03 on Windows 11 localhost with the host SIGKILLed in a lobby: host_lost 4.0 s after its last packet. There is no reconnect or host migration (#17).
- **Esc menu online:** the match keeps running (no pause). Leave match closes the connection, for a spectator too (#868); the host frees the seat or viewer place. Leaving no longer logs an engine error when the closed connection reports the host gone (#895).
- **Unreachable host or matchmaker:** an initial connection failure returns the player to the menu. The footer says **Couldn't reach the host** or **Couldn't reach the matchmaker**. This covers both connection setup errors and ENet timeouts.
- **Matchmaker rejects the queue (#494):** if the matchmaker answers the enqueue with `queued ok=false` (a mode or size it doesn't accept, e.g. a matchmaker older than a new queue mode on the same `Protocol.VERSION`), the player goes back to the menu and the footer says **The matchmaker couldn't queue you**, instead of searching forever. `MMClient` turns the reply into its `refused` signal, which `main._queue_up` already sends to the menu. Tests: `tests/test_queue_rejected.gd` runs `tests/queue_rejected_flow.gd` (menu queue path against an in-process matchmaker), `tests/visual/queue_rejected_test.gd` (`queue-rejected-menu-status`).

- **Host can't open its port (#299):** if another program (or a second Crater Bowl) already holds the UDP port, hosting stops there. No lobby opens and no invite code is issued, since that code would send friends to whatever holds the port. A menu host goes back to the menu and the footer reads **Couldn't host on port N. Is another game using it?**; a CLI/headless `--host` exits with code 1. A matchmade host that hits this leaves its joiners waiting (#303). Tests: `tests/test_host_port_in_use.gd` (CLI exit code), `tests/visual/host_port_in_use_test.gd` (menu).

### Connection quality (#885)
- **Your link:** while your own connection to the host is bad, a small amber pill shows in the top-left corner
  with what is wrong, e.g. `PING 176 ms · LOSS 4%`: `PING` (round trip over 150 ms), `JITTER` (round-trip
  variance over 40 ms), `LOSS` (over 2 % of packets lost). It stays small so all three fit beside the centered
  hot-route pill; with the play picker open that pill sits right of this one (#983). Each part clears once its value is back at 120 ms, 30 ms or 1 %, so a
  link sitting on a line doesn't make it blink. It never shows offline, in the lobby or during a replay, and the
  host never sees one (the host has no link of its own); nor does a spectator (#868), whose lag hurts no play.
- **Everyone's ping:** holding **Tab** online hangs a **PING** column under the scoreboard: one row per human,
  the host first (`HOST`), then each team, the name in its team color and the round trip in ms (green, or amber
  while that player's link is over a threshold). Bots have no row. Everyone sees everyone's numbers; whether only
  the host should see exact numbers, and everyone else just the warnings, is the owner question on #885.
- **Teammates' name tags:** a teammate whose link is over a threshold gets its worst flag after the name
  (`Mia · LAG`; loss beats lag beats jitter). Opponents' tags never show it. Settings → Online → "Show connection
  warnings on teammates' name tags" turns it off (on by default).
- The host reads each player's numbers from ENet once a second and sends them in one small packet; your own pill
  uses your own ENet link to the host. Wire format and thresholds: [netcode](../design/netcode.md#connection-quality-885).

### Catch reach online (#822)
- The held reach plays as it does offline ([offense](offense.md#catching), [defense](defense.md)): hold **left click**,
  the **Throw** key or **RT** during a Classic pass for 0.5 yd more catch reach at 80% run speed. Your input carries
  the hold to the host, which applies the reach and decides every catch, touch and interception. Your own athlete's
  slower run shows at once, because your game predicts it with the host's rule. Everyone else's reaching pose
  arrives in the host's snapshots. The host's bots reach on contested passes online too (#823).
- Practice keeps the reach off, as offline, and so does typing in the text chat box (#863). Wire and prediction
  details: [netcode](../design/netcode.md#held-reach-822).

## Design decisions
- **A menu choice is a CLI launch** (`{"host": true}` == `--host`), so the menu runs the same paths `net_test.sh`/`mm_test.sh` cover ([out-of-game.md](out-of-game.md)).
- **Peer-hosted, matchmaker only brokers.** The matchmaker never carries game traffic. That keeps hosting free but leaves CGNAT players unable to host (#32, #21).
- **Refuse mismatched builds up front (#165)** instead of letting them connect and desync. One integer (`Protocol.VERSION`) decides compatibility, not the release number: two releases can be wire-compatible, and an exact integer check is cheap and obvious. A matchmaker started with `--accept-versions=` queues each accepted version separately during a rollout instead of refusing the old one (#222, part of #166).
- **Invite code = address.** No server is needed to resolve codes. The downside is that a code changes whenever the host's IP or port does.
- **Queue matches start only with the full matched group** (`Lobby.expected`), so no one is seated by a bot because they joined late.
- **The deadline ends the host order (#308).** The matchmaker re-queues the waiting players immediately. A recovered host searches again with its existing connection. Accepting a late invite code would keep the waiting players reserved longer or risk interrupting a new match. See [pending hosts](../design/matchmaking.md).
- **Public QBs are elected, after the toss and at halftime (#857).** Gridiron showed each candidate's QBR in its QB vote
  and re-voted at half-time; our first-come seating otherwise hands QB to whoever the host seated first. The vote
  runs during the kickoff, not in the lobby, because a queue lobby starts the moment the last player joins and the
  teams only exist from then on. Ties keep the current QB before QBR decides, the change nobody can be surprised by
  (as Rematch keeps the teams on a tie). The swap waits for a dead ball so nobody changes athlete mid-play. QBR is
  the host's leaderboard because that is the only career record (ratings and leaderboards live on the host's disk,
  #28): a client-reported QBR would be self-asserted. The vote borrows the try keys (1 / 2, D-Left / D-Right on a
  pad), the only pair free on keyboard and pad during a kickoff; rejected: digit-per-candidate (a pad has no digits,
  and 3 to 7 belong to the lobby). The host's leaderboard is keyed by display name, so two players with the same name
  share a QBR.
- **A lobby preference is shared before ready-up.** The roster derives the available roles from the match size.
  The Replay binding gives the text lobby a keyboard and controller control using its existing input path.
  Seat selection (#856, below) and votes have separate rules under #18.
- **A seat pick is a request for one seat, granted by the host (#856).** The client asks for the seat its own
  copy of the lobby shows as next open, and the host checks it against the real state. A stale copy (two players
  racing for the last seat) then ends in a visible refusal, and the loser keeps their seat. Rejected: letting the
  host pick "the next free seat" for the client, which would silently drop the loser back to Auto or onto
  another seat they never chose. The refusal travels in the lobby state the client already gets (`seat_note`),
  so no new message type was needed.
- Teams come from the party-aware `unit_teams`.
- **Co-op vs bots is a queue mode, not a fallback (#263).** It reuses the `enq` message (a new `mode` value), host election, seat tokens and the #303/#308 host-failure path, so the host needed no new seating code: drafting everyone to team 0 is enough, because every unowned slot is already a bot. Rejected: a client-only "start offline vs bots if nobody comes" (it can never pick up a second human), and letting casual fall back to bots after a long wait (players who queued for PvP would get bots, and casual's meaning would depend on the hour). 5 s, not casual's 8 s: nobody waits for opponents, so the wait only gathers friends and strangers who queued at nearly the same moment. Humans are capped at one side; a sixth 5v5 queuer starts the next coop match rather than taking a bot's seat on the other team. No `Protocol.VERSION` bump: the message shape is unchanged, and a matchmaker from before #263 answers `queued ok=false` for `coop` (the client ignoring that reply today is #494).
- **Host loss is a client-side silence watchdog, not a shorter ENet timeout (#86).** The host streams 30 snapshots/s in a match, so 2 s of silence already means trouble. `NetSession.watch_host` warns at `STALL_AFTER` (2 s) and gives up at `DROP_AFTER` (4 s); any packet from the host resets it, so a lag spike shorter than 4 s shows the banner and then carries on. Rejected: lowering `ENetPacketPeer.set_timeout` on the server peer. ENet's drop is final (no warning, no recovery) and depends on retransmit backoff (it measured anywhere from 5.8 s to 9.7 s for the same kill), and the watchdog leaves a clean seam for #17: a "reconnecting…" grace window replaces the `DROP_AFTER` branch. The clock is wall time, but one frame counts at most `SILENCE_STEP_MAX` (0.25 s), so a hitch on the client's side (loading, a debugger) isn't blamed on the host. The cost: a client running below ~4 FPS detects more slowly (seen in the llvmpipe visual test). 4 s rather than 3 s because Wi-Fi roams and brief route flaps run 1-3 s; ENet keeps the link through those, so dropping a live match for one would be worse than waiting 1 s longer for a dead host.
- **The lobby feeds the same watchdog with a heartbeat (#175).** A lobby where nothing changes sends nothing, so the host sends a tiny `hb` to its lobby players every `LOBBY_BEAT` (1 s) until the match starts, and a client that has heard one counts silence with the match's thresholds; snapshots take over at the start. One watchdog, one banner, one bound for lobby and match. Rejected: a shorter ENet timeout in the lobby only, for the #86 reasons, plus ENet checks its timeouts before it reads the socket, so a long frame on the client (loading the match at the start) would drop a live host, which the watchdog's `SILENCE_STEP_MAX` cap avoids. Rejected: re-sending the `lobby` state every second (the client re-applies it and re-renders each time). Clients now depend on the beat, so it bumped `Protocol.VERSION` 26 → 27.
- **The host-loss smoke times the drop the way the watchdog counts it (#279).** `net_test.sh`'s second phase asserts detection within `DROP_AFTER` + 0.75 s, measured as wall time from the host's last *packet* (any packet resets the watchdog, not only snapshots) minus the client's own frame gaps beyond `SILENCE_STEP_MAX`. A pure wall-clock bound failed under CI load (4.99 s against 4.75 s on 2026-11-26) while the watchdog fired on time: the starved client process ran long frames, each of which the watchdog deliberately counts as only 0.25 s, so its clock trailed the wall. Rejected: widening the slack, which would also hide a genuinely late watchdog; asserting `host_silence` at the drop, which only restates `watch_host`'s threshold and misses a clock that runs slow. The log line reports wall time, the excluded hitch and the watchdog's clock, so a red run shows which one moved.
- **Rematch keeps the seats and the input sequence (#26).** The host rebuilds the match with `configure()` like a lobby start and re-claims every human's old athlete; no new `welcome` goes out, and the client keeps its prediction `seq` across its own rebuild, so the host's input acks stay valid. Re-sending `welcome` would reset the client's `seq` to 0 while old, higher-numbered inputs were still in flight; the host would then drop every new input as stale. Rejected: going back to the lobby's ready-up (it needs everyone, not a majority, and re-seats by "team with fewer humans", which can split a party). The vote lives on the host because only the host knows who is still connected.
- **Shuffle moves seats without a `welcome` too (#695).** The host computes the moves (old athlete -> new) from its roster before rebuilding, moves each peer in `NetSession.move_athletes` (the peer's input ack goes with it; every athlete involved drops its queue, so nobody inherits another peer's higher `seq`), and sends the moves in the `rematch` event, where each client finds its own. Rejected: `set_assignment` per mover, which sends a `welcome` and has the #26 stale-seq problem above. The draft reuses `Matchmaker.unit_teams` (one unit per human) so a Shuffle balances the same way a queue match does. Rejected: Shuffle as a plurality where the most votes wins outright, because a 1 to 1 split then needs a tie-break anyway; "Shuffle only when it outnumbers Rematch" keeps the teams by default, the change nobody can be surprised by.
- **Remote movement inputs are buffered.** The host preserves short bursts of commands so rapid cuts
  survive uneven packet delivery. The queue has a fixed limit to keep corrections responsive. See
  [client prediction](../design/netcode.md#client-prediction-client_predictorgd).

## Code and tests
- `src/net/net_session.gd`: ENet host/join, seat assignment, lobby relay, disconnect → release, host-silence watchdog (#86). `src/game/link_banner.gd`: the "Connection to host lost…" banner.
- `src/net/lobby.gd`: lobby state, ready rules, host-only settings. `src/net/lobby_seats.gd`: private seat picks,
  the seat list text and the kickoff claim (#856).
- `src/net/invite_code.gd`: code ⇄ IP:port.
- `src/net/matchmaker.gd`: queue rules, parties, team split. `src/net/mm_server.gd` / `src/net/mm_client.gd`: matchmaker process and client (the ranked gate is in `mm_server`'s `enq` handler, #29).
- `src/net/lobby_registry.gd`, `src/net/lobby_advertiser.gd`, `src/ui/server_browser.gd`: match browser.
- `src/net/port_mapper.gd`: UPnP. `src/sim/roster.gd`: slots, auto-assign.
- `src/game/main.gd` (`_host_game`, `_join_game`, `_queue_up`, `_step_lobby`, `_start_from_lobby`) and `src/ui/main_menu.gd` (`_screen_online`, `_queue`, `host_match`, `_with_port`).
- Watching (#868): `src/game/components/spectator.gd` and `main.spectating()`; its tests are listed in [social.md](social.md#code-and-tests).
- Tests: `tests/test_lobby.gd`, `tests/test_matchmaker.gd`, `tests/test_new_player.gd` (#29: the ranked gate on the real `mm_server`, casual weighting), `tests/test_protocol.gd`, `tests/test_roster.gd`, `tests/test_out_of_game.gd` (registry, advertiser, public-IP check), `tests/test_port_mapper.gd` (UPnP map/unmap lifetime with a fake router), `tests/net_host.gd` + `tests/net_client.gd` via `scripts/net_test.sh` (second phase: SIGKILLs the host and expects the client on the menu with "Host disconnected", #56, within `DROP_AFTER` + 0.75 s of the last host packet, own frame hitches excluded, after the banner, #86, #279; then the same with the client unready in a lobby that stayed quiet for `DROP_AFTER` + 1 s, #175), `tests/test_netcode.gd` (`test_watchdog_*`: warn/drop thresholds, lag spike recovers, only seated clients, own-hitch cap; `test_lobby_heartbeat_arms_the_watchdog`, #175), `tests/visual/host_lost_test.gd` (rendered menu after the host quits), `tests/visual/host_stall_test.gd` (rendered "Connection to host lost…" banner; it clears on a packet, then drops at 4 s with ENet still connected), `tests/visual/lobby_host_stall_test.gd` (`lobby-host-stall-banner`: the same banner over the lobby once the heartbeat stops, then the menu at 4 s, #175), `scripts/mm_test.sh` (`MODE=casual|competitive|party|chaos`), `tests/test_coop_queue.gd` + `scripts/mm_coop_test.sh` (two independently queued clients, real invite relay, both on team 0, `ranked=false`) + `tests/coop_queue_flow.gd` (menu button -> solo coop match with bots, through the real menu and an in-process matchmaker) + `tests/visual/coop_queue_test.gd` (`coop-queue-entry`), all run by smoke.sh or visual_test.sh (#263), `tests/menu_flow.gd` (classic and Chaosball private hosts), `tests/visual/private_lobby_chaosball_test.gd` (rendered Chaosball lobby), `tests/visual/size_picker_chaosball_test.gd` (Size row locked to 3v3 under Chaosball, #83), `tests/test_protocol_version.gd` + `tests/visual/version_mismatch_test.gd` + `net_test.sh` phase 3 (version handshake, #165), `tests/test_mm_versions.gd` (several versions on one matchmaker, #222), `tests/test_lobby.gd` `test_duel_mode_seats_two` + `tests/net_duel_host.gd`/`tests/net_duel_client.gd` in `net_test.sh` (1v1 Catching lobby, #698), `tests/test_lobby_seats.gd` + `tests/net_lobby_seats.gd` in `net_test.sh` (host and five clients in one process; two ask for the last open seat in the same lobby step) + `net_test.sh`'s client presses F and sees its seat in the list + `tests/visual/lobby_seat_pick_test.gd` (`lobby-seat-open`, `lobby-seat-picked`) for private seat picks (#856), `tests/test_lobby.gd` `test_opponent_names_*` + `net_test.sh` ("host O hides opponents' names on the client") + `tests/visual/opponent_names_lobby_test.gd` (`lobby-opponent-names-on`/`-off`) for the opponent-names setting (#505).
- Connection quality (#885): `src/net/net_quality.gd` (ENet sampling, the `nq` table, thresholds and hysteresis),
  `src/game/components/net_quality_hud.gd` (pill, Tab column, name-tag badge), `settings_store.gd` `net_tag_icons`.
  Tests: `tests/test_net_quality.gd` (thresholds, hysteresis, clamping and rejecting a bad table, the host's send),
  `net_test.sh` ("the host's connection table: a non-zero rtt for us and the host's own row"), and
  `tests/visual/net_quality_test.gd` (`net-quality-warning`, `net-quality-tab-board`, fixed injected numbers),
  `tests/visual/net_settings_test.gd` (`settings-online`: the switch, default on, saved off), `tests/test_out_of_game.gd` (settings round trip).
- Public QB election (#857): `src/net/qb_vote.gd` (one round's rules: votes, tie-break, timeout), `src/game/components/qb_election.gd`
  (rounds, QBR from the host's leaderboard, the dead-ball swap, the panel and keys), `game_context.gd:qb_election`/`queue_match`/`reseat`.
  Tests: `tests/test_qb_vote.gd` (tally, ties, timeout, leavers, career QBR; the component on a fake context: after the toss,
  the halftime re-vote and no third, the dead-ball swap and its moves, no vote in private, lone-human or Chaosball teams),
  `scripts/mm_coop_test.sh` with `tests/qb_vote_client.gd` (two queued players share team 0: both vote Ben, whose QBR
  the host reads from its leaderboard and both panels show; Ben's machine takes the QB athlete; the halftime re-vote
  puts Ann back), `tests/visual/qb_vote_test.gd` (`qb-vote-open`, `qb-vote-voted`, `qb-vote-elected`, `qb-revote-halftime`).
- Seat names (#916): `src/game/components/seat_names.gd` (the host's change check and `seats` event, the client's
  cleaned table) and `main.owner_name`. Tests: `tests/test_seat_names.gd` (cleaning junk ids and names, a send on
  every owner change and only then, a client naming from the table alone), `scripts/mm_coop_test.sh` (both
  machines print `SEATS: …` from `owner_name`: the joiner names itself and the host from kickoff and follows both
  QB swaps), `tests/net_late_join.gd` in `net_test.sh` (a second joiner mid-match appears in the first one's table
  and drops out when it disconnects), `tests/visual/joiner_nameplates_test.gd` (`joiner-nameplates`,
  `joiner-nameplates-reseated`).
- Display names in `hello` (#973): `Protocol.hello` (`n`), `src/net/peer_names.gd` (the host's peer -> name map),
  `Lobby.clean_name` (the host's clean for `hello.n` and the lobby `name` action) and `main.owner_name`. Tests:
  `tests/test_peer_names.gd` (clean: cut to 16, control and direction marks and `|` removed; empty, control-only,
  over 120 characters, reserved and non-string names fall back; the client's hello carries its name; the host names
  a mid-match peer and seeds a lobby entry by it and forgets it on leaving), `tests/net_late_join.gd` in
  `net_test.sh` (two joiners after kickoff, one with a junk-laden name: the host's `owner_name` and the first
  joiner's seat table show both real names, cleaned), `tests/visual/late_joiner_name_test.gd` (`late-joiner-names`:
  the host's tags over two joiners seated after kickoff through its real hello path, `Rookie` and the fallback `P9`).
- Catch reach online (#822): `Protocol.input_packet` / `sanitize_input` (`reach`), `REACH_FLAG` in the snapshot,
  `World.predict_step` and `client_predictor.gd`. Tests: `tests/test_reach_online.gd` (the wire flag, press and release
  through the host and back in its snapshots, prediction bit-identical to the host, reconcile, the passer) and
  `net_test.sh` phase 1 (`net_host.gd` hangs a pass beside the joiner: left click reaches and releases, as the host's
  snapshots show; without reach the pass hangs at 1.5 yd uncaught; with it the joiner catches). The `text_chat`
  flow segment checks a held Throw doesn't reach while typing.
- Rematch (#26) and Shuffle (#695): `src/game/components/rematch.gd` (vote panel, keys, host broadcast), `src/net/rematch_vote.gd` (tally, `shuffles()`, the rating draft `shuffle_moves`), `game_context.gd:ratings` (the host's ranked records), `NetSession.move_athletes`, `main.gd:start_rematch` (rebuild, re-seat) and the `finish_postgame` hold. Tests: `tests/test_rematch_vote.gd` (majority, ties, leavers, Shuffle vs Rematch, the rating draft, a stacked team split, role kept), `tests/test_netcode.gd` `test_move_athletes_carries_each_peer_own_ack`, `net_test.sh` phase 1 (both vote Shuffle with the joiner rated above the host; the client checks its new athlete on team 0, #88 look and input acks in the new match, the host prints `NET host rematch shuffled by rating: host team 0 -> 1, peer team 1 -> 0`), `tests/visual/rematch_vote_test.gd` (`rematch-vote-open`: both choices, `rematch-vote-waiting`: the voter holds on the stage, `rematch-vote-shuffle`), and `tests/visual/rematch_scorebug_test.gd` (both team scores stay clear during FINAL).

## Open issues
- #14 C32 Co-op vs bots playlist + bot difficulty
- #17 C11 Reconnect, leavers, forfeit
- #18 C12 Position assignment: QB vote, role preferences
- #20 C14 Spectators
- #21 C15 Find a game without port-forwarding: dedicated server + browser
- #27 C21 Host tools: mutators, ref console, kick/mute
- #28 C22 Trustworthy progression
- #32 B07 NAT relay for CGNAT/strict routers + hosted public matchmaker
- #44 C29 Events and variety: weather, time of day, rotating modes
- #48 Decide: host the public matchmaker (VPS/AWS + DNS)?
- #736 Rematch in ranked matches: rated, unrated, or back to the queue? (needs decision)
