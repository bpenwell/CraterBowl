# Social and communication

Feature-level doc: how this works for players **today** on `main`. Design/implementation detail: [../design/voice-chat.md](../design/voice-chat.md) (planned). Open work: GitHub issues labelled `area:social` (listed below).

## Summary
**Team quick chat** sends short preset callouts during a match (#861). Hold U, or LB + Back on a pad,
select a slice and release. **Team pings** mark a spot or an athlete for your team (#862): press B, or RB + Back
on a pad. **Text chat** (#863): Y opens a box for typed lines to your team or to everyone, with a host
mute and a local mute. **Taunts** use their own mode on the wheel. Hold X for eight cosmetic
taunts with an animation and speech bubble. A taunt or touchdown celebration ends when the next play lines up (#426).
The social features that do ship sit around a match: names, invite codes, parties and private lobbies. They're documented in [online.md](online.md); this page indexes them and tracks the communication work.

## How it plays

### What exists
| Feature | Where it lives |
|---|---|
| Display name (2–16 chars, not You/Bot/Host), shown in lobby, stats, leaderboards, ratings | Welcome screen, Settings → Player ([out-of-game.md](out-of-game.md)) |
| Invite friends: share an invite code `XXXXX-XXXXX` (out of band, e.g. a chat app) | [online.md](online.md#invite-codes) |
| Queue together as a party (same code + size) | [online.md](online.md#parties) |
| Private lobby with ready-up and host settings | [online.md](online.md#private-lobby-in-the-match-scene-text-hud) |
| Watch a friend's private match from its invite code: **WATCH** next to JOIN, no seat taken (#868) | [Watching a match](#watching-a-match-868) |
| Public match browser | [online.md](online.md#match-browser-srcuiserver_browsergd-srcnetlobby_registrygd) |
| Taunts: hold X, drag toward one of 8 on a radial wheel, release (everyone sees the animation and bubble) | [CONTROLS.md](../CONTROLS.md#taunt-wheel-139) |
| Self-expression: jersey number, trim, helmet, TD celebration | [progression.md](progression.md#cosmetics-locker-room) |
| Players of the Game presentation after each match | [presentation.md](presentation.md) |

### Team quick chat (#861)

- Use the mouse or right stick while holding the Quick chat binding. Release in the center to cancel.
- On a pad, LB + Back lets go of LB's Low, so a carrier who chats into contact doesn't chop (#892).
- The top slice is a position callout. Quarterbacks have **Hot route!**, receivers have **I'm open!**,
  and defenders have **Blitz!**. The other slices are **Nice catch!**, **Good stop!**, and **My bad.**
- Teammates see the sender's name and message for three seconds. The host allows one callout per sender
  every 1.5 seconds and derives position-specific messages from the athlete's actual role.

### Team pings (#862)

- Press **B** (RB + Back on a pad) and the spot at the center of your screen is marked: the passer's
  crosshair, otherwise where the camera looks. An athlete within 2 yd of that spot is marked instead,
  teammate or opponent, and the marker follows him.
- The marker is a ring on the turf with a cone above it and the sender's name. Only the sender's
  team sees it, the sender included, for three seconds. Each player has one marker; a new ping moves it.
- The host checks that the sender is seated and that the marked athlete exists or the spot is on the
  playable field, and allows one ping per sender per second.
- Not in the lobby, replays or after the final whistle. Rebind it in Settings (bindings version 8).

### Text chat (#863)

- **Y** (rebindable; keyboard only) opens the box bottom left on the **team** channel. **Tab** switches
  TEAM / ALL, **Enter** sends, **Esc** closes. Lines are up to 120 characters.
- While the box is open it owns the keyboard: your athlete stands still (no move, sprint, Low or reach
  from the keys you type), a rebound key types its letter instead of its action, Tab doesn't show the
  scoreboard, and Esc closes the box instead of opening the pause menu.
- The log shows the last six lines as `TEAM · Name: text` (cyan) or `ALL · Name: text` (white). A line
  leaves the closed log after 10 seconds; opening the box shows all six again.
- The host routes every line: a team line reaches only the sender's team, an all line reaches every seated
  player. Your own line appears when the host echoes it back. The host names the sender, so a client
  can't speak as someone else.
- **Mutes** are chat commands, by display name, and they hold if that player rejoins:
  `/mute NAME` hides NAME's lines on your machine only; `/hostmute NAME` (host only) drops NAME's lines for
  everyone, NAME included; `/unmute NAME` undoes your mute (and, on the host, the host mute).
- Works offline too, where only you see your lines. Spectators don't see or send chat yet.

### Watching a match (#868)
- Online tab → Private match: type the invite code (or IP) and press **WATCH** instead of JOIN
  (`--join=CODE --watch` from the command line). Up to four spectators per direct-hosted lobby; a
  queue match or a full set of places turns the spectator away with the reason on the lobby screen.
- While the host waits, the spectator sees the lobby (settings, players, ready marks) with
  `SPECTATING. The broadcast starts when every player is ready.` instead of a ready key. Spectators
  never count toward the ready check or the seats. Someone can also start watching a match that's
  already running.
- Every lobby screen (host, players, spectators) shows the places taken after the seats, `Watching: 2/4`,
  and it updates as viewers join and leave (#898). Names aren't listed, only the count.
- In the match, the camera sits high on the near sideline and pans with the ball (the broadcast
  view; wider than the replay's Broadcast angle). The scorebug shows the game clock, score and down.
  A `SPECTATING · BROADCAST` tag sits top left over a line of camera keys, and the dead-ball line
  (`TACKLED · +3`) still shows.
  The view has no play-call menu, prompts, stamina panel, controlled ring, aim, or coin-toss cards.
- Keys: **V** replays the last play (with the replay keys inside it), **Tab** holds the scoreboard,
  **Esc** opens the match menu, and **Leave match** returns to the menu and frees the place. The
  camera keys below are the only others that act. Spectators get no stats, XP, rating, or rematch
  vote, and the game overview reads `FINAL` without a side.
- Camera controls (#869). Keyboard and pad are listed in [CONTROLS.md](../CONTROLS.md#spectator-camera-869).
  - **Q / E** (pad X / Y) follow the previous / next athlete, by athlete id (the first team, then the
    second), wrapping around. From the broadcast, E starts at the first athlete and Q at the last.
  - **F** (pad B) jumps to the quarterback; **Space** (pad A) goes back to the broadcast.
  - Following an athlete, the camera sits behind and above them, framed like a seated player's follow
    camera (6 m up, 9 m back): an offensive player's looks downfield, a defender's looks back at the
    offense, so the snap stays in front. A change of possession flips it to the other side.
  - The tag names who it follows (`SPECTATING · CB  BOT`, or `SPECTATING · QB CAM · QB  HOST`) over
    a line of camera keys (the bound keys, or the pad buttons after a pad press).
  - Switching to someone else cuts, like a TV camera change. The camera eases after the followed
    athlete (`1 - exp(-10·dt)`) and cuts when they jump more than 12 m (the next play's formation).
  - The picked athlete stays picked through new plays and changes of possession, on offense or
    defense. The QB view follows whoever lines up at QB for the offense, so a change of possession
    moves it to the other team's QB; with nobody at QB it shows the broadcast until one lines up.
    If the picked athlete is gone (the host's next match is smaller), the view drops back to the
    broadcast. The view a spectator picked carries into the next match otherwise.

### What doesn't exist
- In-match voice (#31). Text chat in the private lobby and for spectators, and a mute button on a
  player list (text chat mutes are typed commands today).
- Friends lists, presence, or invites sent from inside the game. The home-screen "invite" pads just open the Online tab.
- Moderation beyond the text chat mutes: no kick or report (#27).

### Planned: team voice chat (#31)
- Team-only voice in online matches: client → host → same-team clients over the existing ENet session, so the other team never receives your packets.
- No third-party service or account. Push-to-talk or open mic, per-player mute, and a talking indicator are planned; text chat and spectator voice are out of scope for v1.
- The codec and capture approach are still an open question on the issue. Full plan: [../design/voice-chat.md](../design/voice-chat.md).

## Design decisions
- Direct-hosted lobbies reserve four transport places for spectators (#867). Viewer connections
  are separate from the ready check and roster and follow the host's snapshots once play starts.
  The host only accepts move and play input from a seated athlete. [Protocol details](../design/netcode.md#peer--athlete-assignment).
- **Watch is a separate button, not a join that falls back to watching (#868).** A full lobby still
  says why a player can't join, and nobody ends up watching when they meant to play. The spectator's
  game keeps the athlete its own `configure()` seats locally, because the camera, HUD and post-game
  code read one, but `main.spectating()` turns off everything that athlete would do. It doesn't
  predict, send input or own the ring, and components read `ctx.my_id == -1`. Rejected: running a
  spectator without any local athlete, which crashes the post-game, overlay and coin-toss code that
  read `my_id`'s team. The coin-toss cutscene is skipped for spectators because its cards and
  "YOU WON THE TOSS" belong to a team.
- Coordinate through the game first: play art and the play picker carry intent without chat, which fits the 3v3–7v7 pick-up format.
- Voice before text: during a live play, typing isn't possible, and speaking is.
- Text chat (#863) is for the gaps between plays, so it's keyboard only: a pad has quick chat instead.
  Mute commands instead of a player list UI: smallest thing that works with every player visible by name;
  a mute button on the scoreboard is a follow-up. Mutes key on the display name rather than the athlete or
  the peer, so they survive a rejoin (#843) and a Shuffle rematch.
- Voice is host-relayed and team-filtered on the host, so a client can't subscribe to the other team. A modified host could still listen in, which is accepted for a friends game (see the design doc).

## Code and tests
- Taunts: `src/sim/emotes.gd` (list, rate limit), `src/game/taunt_wheel.gd`, tests `tests/test_taunt_wheel.gd` + `tests/game_flow.gd`; the next play ends a taunt and a celebration, and a down scorer gets up before he celebrates: `tests/test_view_celebrate.gd`, `tests/visual/celebrate_after_getup_test.gd` (a real dive touchdown; captures `celebrate-getting-up`, `celebrate-after-getup`; 91 frames of dancing while down before the fix).
- Quick chat: `src/game/components/quick_chat.gd`, `src/net/quick_chat_presets.gd`, and the packets in `src/net/quick_chat_net.gd` (`NetSession.quick_chat`).
- Team pings: `src/game/components/team_ping.gd` and the packets in `src/net/ping_net.gd` (`NetSession.team_ping`).
  Tests: `tests/test_team_ping.gd` (host checks and team routing), `tests/net_client.gd` (a real client's bad,
  spoofed and over-rate pings; the other team's ping never arrives), the `team_ping` game_flow segment (B and
  RB + Back through the input handler) and `tests/visual/team_ping_test.gd` (capture `team-ping-presnap`).
- Text chat: `src/game/components/text_chat.gd` (box, log, host routing, mutes), the packets and text cleaning in
  `src/net/text_chat_net.gd` (`NetSession.text_chat`); typing blocks held controls in `src/game/match_input.gd`
  and key translation in `src/ui/launch.gd` (`_menu_open`). Tests: `tests/net_text_chat.gd` (net_test.sh: routing,
  spoofing, oversize, rate cap, host and local mute), `tests/net_client.gd` (a real joiner's line round trip),
  `tests/flow/segments/text_chat.gd` (real input: typing doesn't move the athlete), `tests/visual/text_chat_test.gd`
  (captures `text-chat-open`, `text-chat-log`).
- Watching (#868): `src/game/components/spectator.gd` (broadcast camera, tag, lobby line), `main.spectating()`
  and `GameContext.spectating()`, the WATCH button in `src/ui/main_menu.gd` (`_screen_online`). Tests:
  `tests/menu_flow.gd` (WATCH launches `{"join": code, "watch": true}`), `tests/flow/segments/spectator_view.gd`
  (keys, prompts, menu, ring, aim and camera on a welcomed viewer), `net_test.sh` phase 1 (`net_client.gd --watch`:
  a real spectator waits in the lobby, follows the 5v5, leaves through the Esc menu),
  `tests/visual/spectator_watch_test.gd` (`watch-online-screen`, `spectator-waiting-lobby`,
  `spectator-broadcast-view`, `spectator-leave-menu`; the host frees the place). Camera controls (#869):
  `tests/flow/segments/spectator_cams.gd` (keys and pad through the real handlers; the view through a change of
  possession, a new play and a smaller match), `tests/visual/spectator_cams_test.gd` (`spectator-follow-athlete`,
  `spectator-qb-view`, keys pressed through Launch on a real spectator).
  Lobby count (#898): `Lobby.watchers` / `Lobby.watching()`, kept by `src/net/spectators.gd`. Tests:
  `tests/test_lobby.gd` (count, cap, join and leave, mirror, queue lobby), `net_test.sh` phase 1 (the player's
  lobby counts the `--watch` process, then its own viewer in and out; the viewer reads `Watching: 1/4`),
  `tests/visual/lobby_watchers_test.gd` (`lobby-host-watching`; back to 0/4 when the viewer leaves).
- Name handling: `src/ui/settings_store.gd` (`clean_name`), `src/net/lobby.gd` (`set_name`).
- Parties, lobby and browser code and tests: see [online.md](online.md#code-and-tests).

## Open issues
- #19 C13 Communication: quick-chat wheel, pings, text chat
- #20 C14 Spectators
- #31 Team voice chat (team-only, host-relayed)
