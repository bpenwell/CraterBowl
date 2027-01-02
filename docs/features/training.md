# Training

Feature-level doc: how this works for players **today** on `main`. Open work: GitHub issues labelled `area:training` (listed below).

## Summary
Training is single-player practice against bots. A guided tutorial teaches the controls in five steps, and a
new player is offered it on first launch. The training ground is a free-roam field with three portals
to skill stations (blocking, practice field, catching), and the classic drills (passing, tackling, scrimmage)
are still available. The training ground also doubles as the waiting lobby while you're queued for an online
match. Practice never runs the game clock and personal bests are saved locally.

## How it plays

### Entry points
- **Main menu → Training** lists Tutorial, Training ground, the three stations, 1v1 Catching, then "Classic drills". CLI: `-- --practice=KIND`
  (`tutorial`, `hub`, `blocking`, `field`, `catching`, `duel`, `passing`, `tackling`, `scrimmage`; `tutorial:N` starts the tutorial at step N+1).
- **First launch:** after the welcome screen takes a name, the menu offers the tutorial (below).
- **Main menu → Playbooks → PRACTICE:** playbook practice (`--practice=plays`), your offense plays from a yard line you
  pick, reset after every rep, editable in place. Lives in [playbooks](playbooks.md#practice-544).
- **Queue waiting lobby:** see below.

### Guided tutorial (#24)
Five steps, in order. Each step waits until you've done it once with the real controls; a miss resets the rep
and never skips ahead. The card names every input with your bound key, or the pad input after a pad press
(`MOVE WITH W A S D` / `MOVE WITH L-STICK`, `HOLD SHIFT` / `HOLD L3`, `HOLD RIGHT MOUSE` / `HOLD LT`).

| Step | You | Success | A miss (the rep resets) |
|---|---|---|---|
| 1 Move and sprint | an RB with the ball, live, alone | 10 yd covered while actually sprinting (Shift held, moving, stamina left). Jogging counts nothing | any whistle (out of bounds, a throw or dive) |
| 2 Catch | a WR, 8 yd left of a bot passer | the catch. The passer lobs to a cyan ring 14 yd downfield once you're within 10 yd of it | the lob lands |
| 3 Throw | the QB, a WR straight ahead on a go route | Space snaps, then a completion to him (POV aim, hold J to charge) | an incompletion, or 8 s with no result |
| 4 Tackle | an LB, 10 yd off a runner who jogs a straight lane 4 yd to your right | your dive tackle (F) | a touchdown, out of bounds, or 8 s |
| 5 Block | the center; a bot QB, one rusher head-up on you | Space snaps, then your Grab (right mouse) wins the contact and locks him up (a `block` event) | a sack, or 8 s |

- Each win banners (`NICE CATCH` · `STEP 2 OF 5 DONE`), and 1.5 s later the next step loads; a miss banners
  what went wrong (`SACKED` · `HOLD GRAB AND MEET HIM HEAD-ON`). After step 5 the card reads TUTORIAL COMPLETE.
- **The bots are scripted** so every step plays the same way: the passer and QB stand, the runner can't spin or
  dash away from your dive, the rusher runs straight at the QB (a straight rush reads MIDDLE, so a held Grab
  ties him up, [line-play.md](line-play.md)).
- **First launch:** the welcome screen's Continue opens the offer in the same panel ("New to the crater?":
  Play the tutorial, focused, or Skip). Either answer saves `[player] tutorial_done` in `settings.cfg`, so it's
  asked once. Players who named themselves before #24 aren't asked. **Rerun** it any time from Training → Tutorial.
- **Skip** at the offer, or leave mid-tutorial like any drill: Backspace or the pause menu's TRAINING GROUND for the
  training ground, the pause menu's Leave match to leave. The TUTORIAL COMPLETE card names Backspace on keys and
  `THE PAUSE MENU (START)` on a pad (#989).
- Picked over one world with benched athletes (the blocking station's way): each step is its own practice kind
  (`tutorial`, `tutorial:1`…`tutorial:4`), so a won step sets `portal` and main rebuilds the field for the next one,
  the way a training-ground portal does. Your role changes every step (RB, WR, QB, LB, C, and a side switch for the
  tackle), which a single world can't do.

### Training ground (hub)
You free-roam an open field with a ball you can throw around (it comes back to you 0.7 s after it lands, `Drills.RESPAWN`).
Three portals stand across midfield:

| Portal | Station | What you do |
|---|---|---|
| orange | **Blocking** | You play center. The ball auto-snaps to a bot QB. Keep him clean for the pocket clock (3.0 s at level 1 and 2.5 s at levels 2 and 3). A sack fails the rep. The rusher on you drills Line Play 2.0 reads and mirrors (below). |
| green | **Practice field** | Throw at rings worth 1 / 2 / 3 points (+1 inside the `BULLSEYE` 1.2 yd), and run the timed 40-yard dash lane on the right side of the field. |
| cyan | **Catching** | Jugs drill. A bot QB throws a new route each rep (slant, curl, out, in, post, corner, go), and a live corner covers you. Race to 15 catches (`CATCH_RACE`). |

- Blocking and catching snap automatically after `SNAP_DELAY` (1.8 s); Space snaps sooner.
- Leave a station with **Backspace** (offline only), the pause menu's **TRAINING GROUND** (offline only; a pad has no
  button for Backspace, #989) or by walking into the small purple portal near the left sideline. All return to the hub.
  The hub card says so per device (`{hub}` in `Drills.card()`, filled by `Controls.fill`): `FROM ANY STATION, BACKSPACE
  BRINGS YOU BACK HERE` on keys, `... THE PAUSE MENU (START) ...` on a pad. Covered by `tests/test_training.gd`,
  `tests/test_tutorial.gd` and `tests/visual/pad_training_ground_test.gd` (captures `tutorial-complete-pad`,
  `pause-menu-training-ground`, `training-ground-card-pad`: a pad Start press, then TRAINING GROUND, lands on the hub).

### Blocking station: reads and mirrors (#523)
Levels 2 and 3 use a 2.5 s pocket clock (`Tuning.BLOCKING_POCKET_TIME`, #534). The extra rushers
and faster jukes supply the added difficulty. The shorter clock gives a player who mirrors the
coached rusher time to win the rep before a supporting bot lineman commonly loses his block.
Testing separate lanes for the supporting pairs still left level 3 difficult to win.

The rusher lined up on you is scripted by the drill (`src/sim/blocking_coach.gd` `BlockingCoach.steer`, over the bot AI's input):
- **At contact** (within `RUSH_READ_RANGE`, 2 yd) he commits to this rep's move from his level's list
  (`RUSH_MOVES`): level 1 **bull** (his natural rush); level 2 adds **rip left / rip right** (a hard cut to one side
  of you: mirror that side); level 3 adds the **dip** (Low, straight in: a MID grab loses to it, a
  jump (Space) beats it). The pick rotates per rep, so every level-3 move comes up within 8 reps.
- **Pass pro**: you protect a QB on a pass set, so the station blocks in `ANCHOR` mode (#520,
  [line-play.md](line-play.md#run--pass-block-modes-520)): your Low reads as MID, there is no chop, and the coaching
  never suggests one. Chops are a run-block move (DRIVE, run calls only).
- **Once you grab him** he jukes side to side every `JUKE_EVERY` (0.5 / 0.4 / 0.3 s by level). Mirror each juke
  with your move stick inside the 0.2 s window to fill the leverage bar and pancake him; let them through and he
  sheds.
- **Outcome shown**: the contact cue and the leverage bar pop over the pair as in a game
  ([line-play.md](line-play.md#feedback-leverage-bar-and-contact-cue-523)). The status line adds a coaching line
  after the read (`BEAT · HE RIPPED TO YOUR RIGHT · MIRROR HIS SIDE`), the rep's result banner ends with
  `READ TIE · MIRRORED 3/4`, PANCAKE and SHED get their own banners, and the coaching card keeps the session record
  (`READS 2 WON · 5 EVEN · 1 LOST · MIRRORED 9/12`). Mirrors are counted from the bar's steps (+`MIRROR_GAIN` /
  -`JUKE_GAIN`), so the drill needs no extra sim state.
- **The card names Grab per device** (#970): `HOLD RIGHT MOUSE, READ HIS MOVE AT CONTACT` on keyboard and mouse,
  `HOLD LT, ...` after a pad press (`{grab}` in `Drills.card()`, filled by `Controls.fill`). Covered by
  `tests/test_training.gd` and the `blocking-level-*-pocket-clock` captures (`tests/visual/blocking_station_clock_test.gd`).
- Scripted numbers per level are in [line-play.md](line-play.md) "Playtest numbers"; levels 2-3 are too hard for a
  Grab blocker today (#534).
- The station's bots don't make bot opening reads (#840): `Drills.override_inputs` strips their `bot_read` tag, so
  the scripted rush and the supporting pairs play as the levels were tuned. With reads on, the supporting rushers'
  slips left a square (non-mirroring) blocker 8 of 12 clean pockets at level 2, and the drill stopped rewarding
  the mirror.
- Nor bot rusher jukes (#839): `main.gd` sets `AI.jukes_enabled` off in drills, so the coach's scripted jukes are
  the only ones and the supporting rushers rush as the levels were tuned.

### 1v1 Catching (#23)
Gridiron's C17 mode: you and a bot rival race to 15 catches (`CatchDuel.WIN`) off a bot QB's contested throws.
- **Field:** the 3v3 field (30 × 60 yd). You start 3 yd left of the middle on the own 20, the rival 3 yd right
  (in the opponent's uniform), the QB 6 yd behind you both.
- **A rep** starts live with the ball in the QB's hands. 1.0 s in (`THROW_AT`) he throws a 38° arc (`THROW_ANGLE`,
  1.5-1.8 s of hang) to the next of 8 spots (`SPOTS`), measured from the midpoint of the two catchers, so a throw
  follows wherever you both drifted. Two spots go down the middle; the other six are mirrored pairs, so neither side
  gets the short end over a race.
- **The rival** mirrors you across the middle before the throw, then runs to where the ball comes down 0.3 s
  (`RIVAL_REACT`) after the release. Like any bot defender he jumps for a ball that would clear a standing catch.
- **Catches:** the nearest hands in reach take the ball, either player, with no breakups between you (the open-catch
  rule Chaosball uses, `ball_flight.gd` `_try_catch_chaos`, switched on with the `anyone_throws` rule). A jump (Space) catches it
  higher, so you can take a ball before it reaches him; a dive can't catch. A catch whistles the rep dead; the next
  starts `REP_PAUSE` (1.2 s) later. A ball nobody reaches scores nothing.
- **HUD:** the scorebug reads `YOU 9 – 7 BOT  FIRST TO 15  0:52.3` (the race clock), the status line counts down the
  throw (`THROW IN 0.6`) and then `BEAT HIM TO IT · SPACE JUMPS`; each catch banners `YOU CAUGHT IT` or `BOT CAUGHT IT`
  with the score.
- **Result screen:** at 15 a card in the middle of the screen names the winner (`YOU WIN` / `BOT WINS`) over the final
  score and race time, with REMATCH (focused: Enter, Space or pad A) and TRAINING GROUND. Backspace also leaves.
- **Tuning (2026-12-04, headless bot-vs-bot sim):** a catcher who reacts 0.15 s after the throw and jumps wins about
  15-14; at the bot's own 0.3 s he loses 11-15. Steeper arcs (45°) let both catchers arrive early, so the one who
  reached the ball second, from the QB's side, took nearly every contested ball; flatter ones (32°) left a deep spot
  out of reach every cycle.
- **Two humans, private lobby (#698):** the host presses **M** in the lobby until it reads `1v1 Catching`
  (or hosts with `--host --mode=duel`); the lobby then seats 2. The joiner plays the rival, the host's catcher is
  you, and the bot QB throws for both. The race runs on the host; both screens show the same score from their own
  side (`YOU 1 – 0 RIVAL` on the joiner, `YOU 0 – 1 RIVAL` on the host; banners and the result card say `RIVAL`
  instead of `BOT`). At 15 both get the result card with REMATCH focused: either player's press starts a new race
  for both at 0–0, both staying seated (#735: the joiner's press is a request the host carries out at once; no
  vote, since the host's own press already restarts without asking). No TRAINING GROUND online; Esc leaves. If the joiner drops, the bot
  takes the rival over. Wire and design: [netcode.md](../design/netcode.md) "1v1 Catching". Local two-player needs
  local multiplayer input, which doesn't exist yet.

### Classic drills
| Drill | Setup | Success |
|---|---|---|
| Passing | you are the QB with WR, WR, RB and no defense; each rep cycles the playbook | a catch |
| Tackling | you are the LB; a bot RB starts live 12 yd away | a tackle (or forced fumble); TD, out of bounds or 6 s (`TACKLE_TIMEOUT`) fails |
| Scrimmage | full 7v7 vs bots, normal downs | no scoring; no clock |

Reps pause `REP_PAUSE` (1.2 s) after the result, then reset at the drill line (`Drills.LOS`, own 30). Timeouts (T) are ignored in practice.

### Progression
- **Blocking / catching levels:** every 3-rep streak raises the level (`LEVEL_EVERY`), up to 3 (`MAX_LEVEL`). A failed rep drops one level.
  - Blocking adds a rusher per level, plus bot linemates (one at level 2, two at level 3). Benched players wait on the sideline.
  - Catching tightens the corner's cushion (`CB_CUSHION`) from 10 yd to 6 yd to press at 2 yd.
- **Personal bests** are saved to `user://training.json` (tests pass `--training-file`): best blocking and catching
  streaks, the 15-catch race time, the 40-yard dash and practice-field points.
- **Overlay:** the coaching card shows the objective, your current route and your bests (blocking: your read and mirror record). The status line shows the snap
  countdown, the pocket clock (blocking: plus the last read's coaching line) and the live dash timer. Banners call out clean pocket, sacks, level-ups, target hits and new bests.
- **No match scoreboard (#147):** the jumbotron shows the drill title (`TRAINING GROUND`, `BLOCKING`, `PRACTICE FIELD`…)
  and the scorebug drops the team score cells and game clock, so its row is the drill's own line (`FREE ROAM`, streak, race).
  Holding Tab shows the same two lines (title over the drill line), with no team names, score, possession or logos (#630).

### Queue waiting lobby
`--queue=...` (Quick match / Ranked / party / Chaosball) spawns you on the training ground instead of a frozen
"SEARCHING" screen. The overlay title reads `SEARCHING FOR A CASUAL MATCH  0:42  ·  <station>`. When the matchmaker
pairs you, `main._end_warmup()` rebuilds the queued match's world and the normal host/join → lobby flow continues.
`--no-warmup` restores the old behaviour.

## Design decisions
- Each drill builds only the athletes it needs into a fresh World, instead of threading "inactive athlete" flags through the sim.
- Practice-field targets score where the pass descends through catch height (the aim point), not where it bounces.
- Portal, target and dash-lane geometry lives in `drills.gd` so sim and art agree.
- Queue waiting reuses the training ground so players warm up instead of watching a timer.

## Code and tests
- `src/sim/drills.gd` — all drill rules (pure), station geometry, levels, bests persistence, HUD/card text.
- `src/sim/blocking_coach.gd` — the blocking station's scripted rusher, read and mirror counts, coaching text (#523).
- `src/sim/catch_duel.gd` — 1v1 Catching (#23): a Drills subclass with the duel's setup, throws, rival steering, score and win.
  `src/game/components/duel_result.gd` — its result screen, and online (#698) the host's `duel` events and the client's copy.
- `src/sim/tutorial.gd` — the guided tutorial (#24): a Drills subclass, one practice kind per step, its scripted bots,
  success and miss rules and prompts (`{sprint}`, `{move}`, `{grab}`… that `Controls.fill` turns into your keys).
  `src/ui/tutorial_offer.gd` — the first-launch offer in the welcome panel.
- `src/game/art/training_art.gd` — portal, target, lane and pocket visuals, and the tutorial's catch ring (view only).
- `src/game/main.gd` — `start_practice`, portal switching, Backspace, `override_inputs` hook (benched bots stand still,
  the blocking QB doesn't scramble), queue warm-up (`_end_warmup`).
- `src/game/overlay.gd` — training title, card, status, hints and banners. `src/ui/main_menu.gd` — Training screen.
- Tests: `tests/test_tutorial.gd` (#24: step kinds, every step won by a sim policy and missed without it, the last step
  finishing, prompts on keys / a rebind / a pad, the first-launch flag in `settings.cfg`), `tests/flow/segments/tutorial.gd`
  (#24: the first-launch offer and Training → Tutorial, then all five steps through real held keys and key events, a jog
  and a no-Grab snap that don't advance), `tests/menu_flow.gd` (the offer's Skip saves the flag and goes home),
  `tests/visual/tutorial_test.gd` (`tutorial-offer`, `tutorial-step-1-move` … `tutorial-step-5-block`,
  `tutorial-step-3-throw-pad`, `tutorial-complete`); `tests/test_catch_duel.gd` (1v1 Catching: setup, mirrored spots, scoring for both, first to 15, the open-catch contest, a full race;
  #698: host and client see the same race from their own sides, a malformed `duel` event is dropped), `tests/net_duel_host.gd` +
  `tests/net_duel_client.gd` via `scripts/net_test.sh` (#698: a private duel lobby, the joiner's catch scores on both, its win shows both result cards; #735: the joiner's Enter on REMATCH restarts the race on both at 0–0, seats kept),
  `tests/flow/segments/catch_duel.gd` (menu → 1v1 Catching, a catch through the real keys, the result screen and an Enter rematch),
  `tests/visual/catch_duel_test.gd` (`catch-duel`, `catch-duel-result`, `catch-duel-online-result`: the joiner's card with REMATCH, #698/#735, and its Enter sends the `rematch` action); `tests/test_training.gd` (incl. the #523 rush moves, reads, mirrors, pancake and shed) and `tests/test_drills.gd` (unit); `tests/game_flow.gd` steps 4700–5300 (classic drills)
  and 8600–9200 (training ground, real keys); `tests/visual/training_scoreboard_test.gd` (jumbotron and scorebug in drills, widest line per drill fits the bug, #147/#631); `scripts/mm_test.sh` asserts both queued clients warm up and leave the training ground when matched.

## Open issues
- #148 Playtest fixed football reps with instant retry and mirroring
