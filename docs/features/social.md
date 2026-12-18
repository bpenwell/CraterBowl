# Social and communication

Feature-level doc: how this works for players **today** on `main`. Design/implementation detail: [../design/voice-chat.md](../design/voice-chat.md) (planned). Open work: GitHub issues labelled `area:social` (listed below).

## Summary
**Team quick chat** sends short preset callouts during a match (#861). Hold U, or LB + Back on a pad,
select a slice and release. **Taunts** use their own mode on the wheel. Hold X for eight cosmetic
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
- The top slice is a position callout. Quarterbacks have **Hot route!**, receivers have **I'm open!**,
  and defenders have **Blitz!**. The other slices are **Nice catch!**, **Good stop!**, and **My bad.**
- Teammates see the sender's name and message for three seconds. The host allows one callout per sender
  every 1.5 seconds and derives position-specific messages from the athlete's actual role.

### What doesn't exist
<<<<<<< HEAD
- In-match voice (#31), pings (#862), and free-text chat (#863).
- Spectating: every connection is a player, and joiners take a slot or are refused when all slots are human (#20).
=======
- In-match voice, text, quick-chat or pings. Play calls are coordinated only by each player seeing their own team's play art.
- Watching by invite code and spectator camera controls are tracked in #868 and #869.
>>>>>>> origin/main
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
- Quick chat: `src/game/components/quick_chat.gd`, `src/net/quick_chat_presets.gd`, and the team relay in `src/net/net_session.gd`.
- Name handling: `src/ui/settings_store.gd` (`clean_name`), `src/net/lobby.gd` (`set_name`).
- Parties, lobby and browser code and tests: see [online.md](online.md#code-and-tests).

## Open issues
- #19 C13 Communication: quick-chat wheel, pings, text chat
- #20 C14 Spectators
- #31 Team voice chat (team-only, host-relayed)
