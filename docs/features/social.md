# Social and communication

Feature-level doc: how this works for players **today** on `main`. Design/implementation detail: [../design/voice-chat.md](../design/voice-chat.md) (planned). Open work: GitHub issues labelled `area:social` (listed below).

## Summary
**Team quick chat** sends short preset callouts during a match (#861). Hold U, or LB + Back on a pad,
select a slice and release. **Team pings** mark a spot or an athlete for your team (#862): press B, or RB + Back
on a pad. **Taunts** use their own mode on the wheel. Hold X for eight cosmetic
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

### What doesn't exist
- In-match voice (#31) and free-text chat (#863).
- Watching by invite code and spectator camera controls are tracked in #868 and #869.
- Friends lists, presence, or invites sent from inside the game. The home-screen "invite" pads just open the Online tab.
- Moderation: no mute, kick or report (#27).

### Planned: team voice chat (#31)
- Team-only voice in online matches: client → host → same-team clients over the existing ENet session, so the other team never receives your packets.
- No third-party service or account. Push-to-talk or open mic, per-player mute, and a talking indicator are planned; text chat and spectator voice are out of scope for v1.
- The codec and capture approach are still an open question on the issue. Full plan: [../design/voice-chat.md](../design/voice-chat.md).

## Design decisions
- Direct-hosted lobbies reserve four transport places for spectators (#867). Viewer connections
  are separate from the ready check and roster and follow the host's snapshots once play starts.
  The host only accepts move and play input from a seated athlete. [Protocol details](../design/netcode.md#peer--athlete-assignment).
- Coordinate through the game first: play art and the play picker carry intent without chat, which fits the 3v3–7v7 pick-up format.
- Voice before text: during a live play, typing isn't possible, and speaking is.
- Voice is host-relayed and team-filtered on the host, so a client can't subscribe to the other team. A modified host could still listen in, which is accepted for a friends game (see the design doc).

## Code and tests
- Taunts: `src/sim/emotes.gd` (list, rate limit), `src/game/taunt_wheel.gd`, tests `tests/test_taunt_wheel.gd` + `tests/game_flow.gd`; the next play ends a taunt and a celebration, and a down scorer gets up before he celebrates: `tests/test_view_celebrate.gd`, `tests/visual/celebrate_after_getup_test.gd` (a real dive touchdown; captures `celebrate-getting-up`, `celebrate-after-getup`; 91 frames of dancing while down before the fix).
- Quick chat: `src/game/components/quick_chat.gd`, `src/net/quick_chat_presets.gd`, and the packets in `src/net/quick_chat_net.gd` (`NetSession.quick_chat`).
- Team pings: `src/game/components/team_ping.gd` and the packets in `src/net/ping_net.gd` (`NetSession.team_ping`).
  Tests: `tests/test_team_ping.gd` (host checks and team routing), `tests/net_client.gd` (a real client's bad,
  spoofed and over-rate pings; the other team's ping never arrives), the `team_ping` game_flow segment (B and
  RB + Back through the input handler) and `tests/visual/team_ping_test.gd` (capture `team-ping-presnap`).
- Name handling: `src/ui/settings_store.gd` (`clean_name`), `src/net/lobby.gd` (`set_name`).
- Parties, lobby and browser code and tests: see [online.md](online.md#code-and-tests).

## Open issues
- #19 C13 Communication: quick-chat wheel, pings, text chat
- #20 C14 Spectators
- #31 Team voice chat (team-only, host-relayed)
