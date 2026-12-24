# Movement

Feature-level doc: how this works for players **today** on `main`. Design/implementation detail: [architecture](../design/architecture.md). Open work: GitHub issues labelled `area:movement` (listed below).

## Summary
You run at a fixed speed with instant starts and stops, sprint on a stamina bar, jump on Space (stamina, more when
chained), and have two special moves (dash and spin) that spend charges earned by running. Defenders tackle with a committed dive that costs a second on the ground
if it misses, and running into a diver who just missed, or over one lying on the turf, makes you stumble and slow down
for a moment. All movement is camera-relative.

## How it plays

### Controls
The table lists the defaults from `src/ui/controls.gd`. Rebind keyboard movement and Sprint in Settings. Held actions follow the selected keys (#824).

| Action | Keyboard / mouse | Gamepad |
|---|---|---|
| Move | W A S D (camera-relative) | left stick |
| Sprint | Shift | L3 |
| Dash (needs a charge) | R | D-pad down |
| Spin left / right | Q / E | X / Y |
| Dive tackle | F | B |
| Grab (block; "shield" before #517); on defense, press to jam a receiver at the line ([defense](defense.md#press-and-jam-35)) | hold right mouse | LT |
| Snap / break stance (defense: double-tap) / fair catch (returner, kick in the air: see [kicking](kicking.md)) / **jump** (live play) | Space | A |
| Look / aim | mouse (middle drag pre-snap) | none (#33) |

Passing, handoff and play-call keys are in [offense.md](offense.md).

### Run and sprint
- Nobody on offense moves before the snap; set defenders need a Space double-tap to roam. Pre-snap rules are in
  [defense.md](defense.md#pre-snap-stance-and-roam).
- `RUN_SPEED` 7.0 yd/s, `SPRINT_SPEED` 9.5 yd/s. Velocity is set directly from input each step: no acceleration
  ramp and no slide on stop. Diagonals are clamped to unit length.
- W is "up the screen". On defense the camera faces the offense, so W moves you toward the line of scrimmage.
- LT or L3 holds gamepad sprint. If both are held, sprint stays engaged until both are released (#404).
- Sprint needs movement input. Stamina drains `STAMINA_DRAIN` (0.25/s, so 4 s from full) and regenerates
  `STAMINA_REGEN` (0.15/s) whenever you aren't sprinting. Hitting 0 locks sprint until stamina is back to
  `STAMINA_LOCKOUT_RECOVER` (25%). The HUD bar turns red below 25% or while locked.
- Stamina also feeds fumble risk on hits; see [rules.md](rules.md#turnovers).
- Players are clamped `OOB_MARGIN` (2 yd) beyond the sidelines and end lines. A carrier who steps out is whistled dead.

### Dash and spin
- Only during live play, only with at least one charge, not while diving, grounded or already in a move.
  Pressing R or Q/E without a charge does nothing; the empty circles by the stamina bar are the cue.
- The move goes in your input direction (or your facing if no input) and locks steering for its duration.

| Move | Speed | Time | Distance | Extra effect |
|---|---|---|---|---|
| Dash (R) | `DASH_SPEED` 13.0 | `DASH_TIME` 0.22 s | about 2.9 yd | breaks your current block |
| Spin (Q / E) | `SPIN_SPEED` 7.5 | `SPIN_TIME` 0.32 s | about 2.4 yd | breaks your block; can't be tackled or blocked while spinning |

The dash shows as a lean: the body pitches forward up to `DASH_LEAN` (22°) and back up over the
`DASH_TIME`, from the sim's `move_t`, so clients see it too (#456; not in replays yet, the recording
has no move bit). `tests/visual/dash_test.gd` captures `dash-lean` mid-dash.

- Charges: up to 2 (two circles next to the stamina bar). Each move costs 1. You earn `MOVE_CHARGE_PER_YARD`
  (0.05) per yard moved during live play, so one charge per 20 yd. Standing still, being in a move, and pre-snap
  movement earn nothing. Charges carry over between plays.
- You can't throw or dive during a move. A move cancels Grab. A knockdown ends a move (#463): it doesn't
  resume at dash or spin speed after the get-up.

### Jump (#379)
- **Space** (gamepad A) during live play. It is the Snap key, routed by context: before the snap it hikes or breaks
  stance, and while a punt or kickoff is in the air a return-team player's press signals a fair catch instead. Rebinding
  Snap moves the jump too.
- A committed hop: `JUMP_TIME` (0.6 s) in the air, feet peaking at `JUMP_HEIGHT` (0.9 yd) mid-air. You keep your
  takeoff velocity (a sprinting jump covers about 5.7 yd) and can't steer, dive, dash, spin, throw, hand off or grab
  until you land. A ball carrier whose play is whistled dead mid-air lands on the spot. Landing goes straight back into running: no stumble, no lockout.
- **Stamina:** a jump costs `JUMP_STAMINA` (0.05). A jump within `JUMP_CHAIN_WINDOW` (0.5 s) of your last landing is
  chained and costs `JUMP_CHAIN_STAMINA` (0.25) instead, so four chained hops empty a full bar. Without the stamina
  for it, nothing happens. Stamina doesn't regenerate in the air.
- **High-pointing:** while you're in the air you can catch or deflect a pass up to `CATCH_MAX_HEIGHT` (2.6 yd) plus
  your current jump height (`World.catch_ceiling`). Standing players are unchanged. Kick catches ignore the jump.
  Contested-catch rules are #9.
- No immunity: you can still be dive-tackled in the air, and a blocker who reaches you mid-air engages you and drives you
  like any block (jumping into a blocker gets you blocked). You can't jump while engaged.
- Online, the client doesn't predict the takeoff yet: your jump starts when the host's snapshot arrives, one round trip
  after the press (client prediction of moves is #45).
- Bot defenders jump to contest a pass over their heads ([bots.md](bots.md), #435); bot offense doesn't jump.
  Replays show the jump, and a carrier's ball rides it ([replays.md](replays.md), #380).
- For code that blends into a jump (#361): `Athlete.is_jumping()`, `jump_progress()` (0 takeoff to 1 landing),
  `jump_height()` (yards) and `jump_t` (seconds left). The view plays the UAL `Jump_Start`, `Jump` (the looping tuck) and
  `Jump_Land` clips and lifts the body on its own display-rate clock.
  A landing above `LAND_SQUAT_MAX_SPEED` (2.5 yd/s) goes straight back into the run: `Jump_Land` is a
  standing squat, and at run speed it slid along the turf (#425).
  A ball carrier in the air secures the ball with both hands (`athlete_pose` `secure`, as in a tackle
  fall): the `Jump` loop held his free arm stiffly out (#425).

### Dive tackle
- **F** launches a dive in your facing direction at `DIVE_SPEED` (11 yd/s) for `DIVE_TIME` (0.35 s), about 3.9 yd.
- Any opponent of the carrier whose dive brings him within `TACKLE_REACH` (1.0 yd) tackles him, unless the carrier is
  spinning. A tackle can also strip the ball (rules link above).
- A rusher can dive at a punt or field goal: mid-dive he blocks it like a standing rusher, but once he is lying on
  the turf he can't (#887, [kicking.md](kicking.md) "Blocks").
- After the dive you are grounded for `DIVE_RECOVER` (1.0 s), sliding to a stop. Grounded players don't collide or block.
  Online clients get the remaining ground time in every snapshot, so they see the same lie-then-rise (#397,
  `tests/visual/remote_dive_lying_test.gd`), in step with the drawn body: the dive clip starts with the lunge
  and the diver goes down where it landed (#421).
- The dive is head-first (#387): a superman launch (`Roll` 0-0.31 s, airborne and belly-down,
  arms ahead), then he lies prone on the turf (`Swim_Fwd` held at 0.5 s), then pushes up to his
  hands and knees (`Crouch_Idle`) for the last 0.5 s of the recovery and stands. View only: no sim
  or wire change. Knockdowns that aren't dives (a fumble) still use the slide and `LayToIdle`.
  A carrier's own dive that ends the play goes down through the tackle fall (#362) instead, and rises
  through `LayToIdle`.
- Anyone can dive, including the carrier (a lunge; the play stays live while he lies there).
  The dead ball's holder is held at the spot, but a dive or knockdown still runs out, so he gets
  up there (#436): a carrier who dove across the goal line, one whose dive ended on the turf, or
  one knocked down when the pass clock exploded.
- Bots dive when within `AI_DIVE_RANGE` (2.0 yd) of the carrier.

### Stumbles (#389)
Running into a dive or slide trips you up: you lose speed for a moment, and you never fall (falls are #391).
- **What trips you:** only opponents who are diving or lying on the turf; never teammates.
  - **Ankle tap:** the carrier, when a diving opponent who missed passes between `TACKLE_REACH` (1.0 yd) and
    `ANKLE_REACH` (1.35 yd), no longer closing in. Inside 1.0 yd the dive tackles as before, and a dive still closing in
    gets its tackle next tick; the stumble only covers the near miss.
  - **Body trip:** anyone running within `TRIP_REACH` (0.75 yd) of a lying opponent (or a diving one, for a non-carrier).
- **Immune:** below `TRIP_MIN_SPEED` (4 yd/s, so walking round a pile and engaged blockers never trip), spinning,
  airborne (jump over a slider to hurdle him), or within `TRIP_IMMUNE` (0.5 s) of your last trip: one pile, one stumble.
- **Severity** = your speed / `SPRINT_SPEED` x square x balance. Square is 1.0 crossing a lying body square-on and 0.6
  running along it (and for every ankle tap). Balance is 0.9 at full stamina, rising to 1.15 at none: tired legs trip
  harder. When several bodies qualify in one tick, the worst one counts.

| Tier | Severity | Speed | Lasts | Also |
|---|---|---|---|---|
| none | < 0.25 | | | |
| Bobble | 0.25 to 0.6 | x 0.75, easing back to full | 0.25 s | |
| Stumble | 0.6 and up | x 0.45, easing back to full | 0.6 s | no sprint; a dash in progress stops; no spin, dash, dive or jump for the first 0.2 s (`STUMBLE_LOCK`) |

- Examples at full stamina: sprinting square over a lying body is 0.9 (stumble); running at 7 yd/s along one is 0.4
  (bobble); a sprint ankle tap is 0.54 (bobble); a dash into a body is 1.23 (a stumble now, a fall once #391 lands).
- The multiplier eases back with a smoothstep and multiplies the QB dropback slowdown. It applies to running and dashes,
  not to a dive you start after the lock.
- No stamina cost, and no fumbles: a dive that reaches a stumbling carrier tackles him, never strips him
  (off-balance strips are #391). The play goes on.
- You see it: the upper body pitches forward, the head lifts back toward the field and the free arms go out for
  balance, then it eases back into the run ([presentation](presentation.md)). On a full stumble the trailing foot
  throws a quick catch-step out ahead, and on high graphics quality the chest and free arms go loose (a partial
  ragdoll, #390). Replays show it from the recording.

## Design decisions
- The sim works in yards on a 2D plane: x across the field (0 to 53.33), y down it, goal lines at 0 and 100,
  10 yd end zones. One render unit is one yard (sim y maps to render -z).
- Committed dive over contact tackles (no skill) or a tackle meter (breaks flow). Whiffing costs a second.
- Exhaustion lockout makes sprint a decision, not a held button.
- The input translator combines the controller's sprint inputs so movement rules can use one held state
  for both keyboard and gamepad (#404).
- Instant velocity replaced the original accel/decel model in the live-controls rework; `DECEL` now only
  shapes the post-dive slide.
- Charges come from distance run, not time, so players can't bank moves standing in the huddle.
- Spin gives tackle and block immunity; dash is faster but gives neither. That is the trade-off between the two.
- Default keys match Gridiron (#138): Q/E spin, F dive, R dash. Dash used to be C; next play moved off R to
  Enter. Why, and how saved bindings migrate: [CONTROLS.md](../CONTROLS.md#why-this-layout-138).
- **Stumbles slow you, they don't knock you down (#389).** The ask was "it should slow you down, even if it doesn't make
  you fall over", and untouched trips that end plays feel cheap. A missed dive now has value, and spin and jump are the
  counters. Severity uses the runner's own speed, not the closing speed: with the diver's 11 yd/s added, nearly every
  ankle tap would be a full stumble. The rule is a pure function of positions, velocities and stamina (no RNG), so
  clients predict the slowdown exactly from the snapshot. Two rules came from bot games (6 starting spots x 30 min of
  bot 7v7 each, about 600 plays, 2026-11-28, Windows desktop, rule off vs on):
  - The first version tapped ankles on any dive inside 1.35 yd, including one still closing in, so the carrier
    stumbled one tick before the same dive tackled him (1.1 carrier stumbles per play). Now only a passing dive taps.
  - Slowed carriers get caught from behind, where strips are likeliest: fumbles went from 25 to 42-50. A stumbling
    carrier is now tackled, never stripped, which keeps phase 1 free of fumble changes.
  - Final: yards per play 9.55 off, 9.58 on; fumbles 25 off, 21 on (noise is about ±5); 2.5 stumbles per play, 0.38
    on the carrier. Most are offensive players crossing missed divers.
  Design note, phases and owner questions: #392.

## Code and tests
- `src/sim/player_motion.gd` — run/sprint speed, stamina, lockout, clamping.
- `src/sim/athlete.gd` — dive, recovery, dash/spin and jump state (`start_move`, `start_dive`, `start_jump`, `move_charge`).
- `src/sim/world.gd` — `step_athlete` (charge gain), `evade`, `tackle`, `jump`, `catch_ceiling`. `src/sim/tackling.gd` — `check_tackles`,
  `check_trips` / `trip_severity` / `trip_tier` (stumbles; the state and `stumble_mult` are in `athlete.gd`).
- `src/net/protocol.gd` — `apply_action` routes `snap` to `World.jump` in live play; the jump clock rides in the snapshot flags.
- `src/ui/controls.gd` — action table, rebinding, gamepad map. `src/ui/launch.gd` — gamepad to key translation.
- `src/game/main.gd` — `read_input` (camera-relative), key handling. `src/game/overlay.gd` — stamina bar, charge circles.
- Tests: `tests/test_player_motion.gd`, `tests/test_live_controls.gd`, `tests/test_tackling.gd`,
  `tests/test_turnovers.gd`, `tests/test_jump.gd`, `tests/test_controls.gd` (default keys, saved-binding migration),
  `tests/game_flow.gd` (R and E consume charges, R without a charge does nothing, F dives, Space jumps and a chained jump costs more),
  `tests/visual/jump_test.gd` (takeoff, peak and landing poses; a running landing has no `Jump_Land` frame and is back in the run clip, capture `jump_running_landing`), `tests/menu_flow.gd` (rebinding, gamepad).
  `tests/test_stumble.gd` (tiers, speed curve, ankle tap vs closing dive vs tackle, immunity, no downgrade, no strips,
  dash cancel and lock, replay bits, bots trip), `tests/flow/segments/stumble.gd` (the human QB sprints over a missed diver: event, speed dip, lean, recovery),
  `tests/visual/stumble_test.gd` (`stumble-onset`, `stumble-recover`, `stumble-replay`).

## Open issues
- #5 C03 Movement moveset: jump, dive, dash, spin, stiff-arm
