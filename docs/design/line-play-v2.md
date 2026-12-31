# Line Play 2.0: grab, contact read, leverage bar

Status: approved design (2026-11-29), umbrella #15. Replaces the Gridiron-style shield plan that #15 originally carried.
Player-facing behaviour lives in [line-play.md](../features/line-play.md) once each part ships.

## Why
The shield (hold right mouse, auto 1.5 s hold, shed by waiting or a spin/dash) copies Gridiron and nobody wants to play
lineman. Playtester feedback (Discord, 2026-11-27):
- Grab the player in front of you instead of a shield, but then blocks need a way to break.
- Blocking should be skill-expressive and fun: low/mid/high + left/middle/right at the hit, win/lose/tie with grab,
  jump-over and flip outcomes.
- Multiple block types: chop block, a defender jumping over it; separate run and pass blocking.

## Goals
1. A lineman rep is a readable mind game you can win by reading or baiting the opponent, not a blind guess.
2. Every outcome has a visible, distinct result (grab, chop, hurdle, flip, pancake, shed).
3. No new mouse/keyboard buttons beyond one (Low). Everything else reuses grab, jump and the move stick.
4. Deterministic sim, host-authoritative online, within the snapshot budget (#193).

Non-goals: a stamina/shield energy resource, charged bashes, per-player block ratings.

## Phase 1: Engage (Grab replaces the shield)
- The `block` input is renamed **Grab** in UI, docs and bindings. Default: right mouse; gamepad: left trigger (#207).
- Holding Grab works like the shield did for movement (`BLOCK_SPEED`, frozen facing, can't sprint).
- A block still forms under the existing face-to-face rules (`ENGAGE_DIST`, `ENGAGE_FACING_DOT`,
  `ENGAGE_FOE_HEADING_DOT`). Bots still auto-engage.
- The defender's pre-snap/engaged stance stops using `u2/Idle_Shield` (#427).
- Forming a block no longer starts a plain timed hold. It runs the **contact read** below.

## Phase 2: Contact read (the opening hit)
Both athletes' states at the engage tick decide the hit.

**Height**, per athlete:
| State at contact | Height |
|---|---|
| Holding the new **Low** input (default `C`, gamepad B) | `LOW` (blocker: chop; rusher: dip) |
| Jumping (`is_jumping()`) | `HIGH` |
| Otherwise | `MID` (grab / bull) |

**Side**, per athlete: the athlete's move direction projected onto the axis perpendicular to the blocker→rusher line.
Below `READ_SIDE_DEADZONE` (0.35) it is `MIDDLE`; otherwise `LEFT` or `RIGHT`, in the blocker's frame.

**Resolution** (pure function `LinePlay.read(blocker_height, blocker_side, rusher_height, rusher_side, mode)`):
1. Height first: LOW beats MID, MID beats HIGH, HIGH beats LOW. Equal height falls through to step 2.
2. Side on equal height: if the rusher's side is not `MIDDLE` and differs from the blocker's, the rusher wins
   (he went where the blocker isn't). Otherwise it is a tie.

| Outcome | Result |
|---|---|
| Blocker wins, rusher HIGH (caught in the air) | **Flip**: rusher knocked down `FLIP_DOWN` (1.5 s). No engagement. |
| Blocker wins, blocker LOW (chop) | **Chop**: rusher knocked down `CHOP_DOWN` (1.0 s). No engagement. |
| Blocker wins otherwise | **Grab** with the leverage bar starting at `+READ_WIN_LEVERAGE` (+0.4) |
| Tie | **Grab** with the bar at 0 |
| Rusher wins by height, rusher HIGH vs blocker LOW | **Hurdle**: rusher free, `SHED_BURST` speed for 0.5 s; blocker grounded `CHOP_MISS_DOWN` (0.75 s) |
| Rusher wins otherwise | **Slip**: rusher free with the `SHED_BURST`, usual immunity; blocker `BLOCKER_BEATEN` |

In anchor mode (pass) a blocker's LOW counts as MID: no chop on pass plays.

A rusher who is not moving (speed < `ENGAGE_FOE_MOVING`) reads `MIDDLE`, so the side game needs commitment.
Bots and humans use exactly the same read; nothing is random in the sim.

## Phase 3: Leverage bar (breaking the block)
An engaged pair has `leverage` in [-1, +1]: -1 = rusher sheds, +1 = blocker pancakes. Stored on the defender.

- A **juke** is the rusher's move stick crossing from one side of the blocker axis to the other (or from neutral
  to a side) with magnitude ≥ `JUKE_MIN` (0.6). Each juke opens a mirror window of `MIRROR_WINDOW` (0.2 s).
- The blocker **mirrors** if within the window his own stick is on the same side (blocker frame) with
  magnitude ≥ `JUKE_MIN`. Mirror: `leverage += MIRROR_GAIN` (0.25). Window expires unmirrored:
  `leverage -= JUKE_GAIN` (0.3).
- Passive drift each second: `mode_bias` (see below).
- `leverage <= -1`: **shed**, the rusher is free with `SHED_BURST` (1.25x speed for 0.5 s) and the usual immunity.
- `leverage >= +1`: **pancake**, the rusher is knocked down `PANCAKE_DOWN` (scaled 0.75–2.25 s by how fast the bar
  filled), the block ends, and the blocker gets no `BLOCKER_BEATEN` penalty.
- Hold timeout (`mode` hold) with neither: neutral release, as today.
- Spin and dash still force a shed at their usual charge cost.
- Online: inputs are host-authoritative, so the window is judged on the host's tick. `MIRROR_WINDOW` is tuned in
  playtest for ~100 ms RTT.

## Phase 4: Run vs pass modes (from the play call)
`World.block_mode()` is `DRIVE` on a run call and `ANCHOR` on a pass call. Kicks, returns and Chaosball use `ANCHOR`.

| | DRIVE (run) | ANCHOR (pass) |
|---|---|---|
| Hold | `DRIVE_HOLD` 1.2 s | `ANCHOR_HOLD` 1.8 s |
| Drift | blocker drives: `BLOCK_DRIVE` 0.8, push 0.6 yd/s downfield | blocker gives ground 0.3 yd/s |
| Chop (LOW) | allowed | reads as MID |
| Bar bias | +0.15 /s (toward pancake) | 0 |

## Phase 5: Bots
- `ai_line.gd` attaches the team's mirror profile to bot C/OL input on scrimmage plays (#838). At each pending
  juke, `LinePlay.struggle` uses that profile to settle the same window that human blockers play through.
  The window's opening tick is derived from engagement time and time remaining. Together with the blocker,
  rusher and snap spot, it gives one deterministic miss roll across the full window. This input stays on the host.
- Opening reads (#840, `ai_line_reads.gd`): `AI.think` tags the inputs of bot C/OL (team with the ball) and DL
  with `bot_read`, whose value is the team's difficulty profile (#902, as `ai_line.gd`'s mirror profile). `LinePlay.read_pair` reads both athletes' natural height and side from their inputs as before
  (a pass blocker's LOW already counted as MID), then a tagged bot's `ReadAI.choose` pick replaces his: a draw
  over weights (the natural read `AI_READ_NATURAL_W`; `AI_READ_COUNTER_W` for each option that beats one of the
  opponent's last `read_memory` reads, the profile's from `AI_READ_MEMORIES`: Easy 2, Normal and Hard 4 as #840 had
  it; plus the profile's `read_lean` (`AI_READ_LEANS`, Hard 12, #952) for each option that beats a habit, a LOW,
  HIGH or side in more than half of that memory, never MID; 0 for illegal options) with
  `hash([id, jam_serial, read_reps, salt])`. Easy and Normal carry no lean, so their weights, picks and games are
  the #902 ones.
  Both reads are then remembered (`Athlete.read_hist`, the last `AI_READ_MEMORY` = the longest level memory, and
  `read_reps`; host-only, kept across plays) and
  `LinePlay.read` resolves the hit, so humans and bots share one resolver. The blocking station strips the tag
  from its bots (`drills.gd`): its scripted rush and calibrated linemates (#534) read as before. No wire change: the tag and the memory stay on the host and the
  outcome already rides `last_read`.
- Rusher jukes (#839, `ai_line_jukes.gd`): last in `AI.think`, every engaged bot rusher (team without the ball)
  in the bot inputs gets his beat's side: beat = engaged ticks / `AI_JUKE_EVERY` ticks, beat 0 square. A beat
  commits when `hash([id, jam_serial, read_reps, beat]) % 100 < juke_rate` (the difficulty profile's, from
  `AI_JUKE_RATE`), never on his first contact of the match (`read_reps` 1). A committed beat writes his stick 0.8
  across the blocker axis (the opposite side of the last beat if that one committed, else a hashed side) and
  0.6 into the blocker; a square beat leaves his rush steering alone. `LinePlay.struggle` is unchanged: the stick
  crossing to a side is the juke and opens `MIRROR_WINDOW`. `AI.jukes_enabled` (off in drills) gates it. No wire
  change: the stick is a host bot input and clients see only the synced bar and positions.

## Phase 6: Feedback
- Leverage bar above the engaged pair (team-coloured fill toward the winner) for the local player's engagement, and
  thin bars for others.
- A contact cue: a short pop label over the pair (`WIN`, `TIE`, `BEAT`, `CHOP`, `FLIP`, `HURDLE`, `PANCAKE`, `SHED`)
  plus a sound hook.
- Animations: grab, chop, hurdle, flip, pancake, shed, using the retarget pipeline (#388) where UAL clips are missing.
- Training: the blocking station drills reads and mirrors, with the outcome shown.

## Data and netcode
- `Athlete`: `leverage: float`, `block_height: int` (2 bits), `grab_down_t` reuses the existing knockdown/recover
  timer, `last_read: int` (outcome enum, 3 bits) for the cue.
- `World` inputs gain `low: bool`. Input packets already carry `block`; `low` takes one more flag bit.
- Snapshot: `leverage` quantised to 5 bits plus a 3-bit read outcome, packed into existing athlete flags, so the
  MTU budget (#193) is not exceeded. Bump `Protocol.VERSION`.
- New logic lives in `src/sim/line_play.gd` (pure functions + constants in `tuning.gd`). `world.gd` only calls in
  (`world.gd` is over its size budget).

## Decision reversed
`line-play.md` previously chose engagement pairs "over ... a rock-paper-scissors minigame". This design keeps the
engagement pairs and adds the read on top. The RPS is resolved from live inputs at contact rather than a blind
pre-snap pick, which is the concern that decision guarded against.

## Rejected alternatives
- Pre-snap 3x3 call (low/mid/high x L/M/R): readable, but a blind 1-in-3 guess with little skill.
- Rip/swim timing buttons: more readable, but adds buttons and gamepad bindings.
- Mash tug-of-war: low skill and bad with input lag.
- Mode toggled by the player or inferred from movement: extra input or hard to read. Play-action fakes can come later.

## Issues
Umbrella #15. #516 design (this doc), #517 Grab and Low inputs, #518 contact read, #519 leverage bar,
#520 run/pass modes, #521 bots, #522 animations, #523 HUD, cue and training.
Order: #516 → #517 → #518 → #519 → (#520, #521, #523); #522 after #518.
