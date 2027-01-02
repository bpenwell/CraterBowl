# Line play

Feature-level doc: how this works for players **today** on `main`. Design/implementation detail: [architecture](../design/architecture.md). Open work: GitHub issues labelled `area:line-play` (listed below).

## Summary
Blocking is a sim of body circles plus engagement pairs. A blocker who meets a defender face-on holds him for up to
1.2 s on a run call or 1.8 s on a pass call (#520), dragging most of his movement along. Bot linemen pass-protect or run-block automatically. Humans block by
holding **Grab** (right mouse; it was called the shield until #517). Rushers beat blocks by waiting out the hold or
with a spin or dash. Line Play 2.0 (umbrella #15, design `docs/design/line-play-v2.md` from #516) is replacing the
timed hold with a contact read and a leverage bar; this page says which parts have shipped.

## How it plays

### Bodies
- Every standing athlete is a circle of `BODY_RADIUS` (0.45 yd); overlaps push both apart equally, one pass a tick.
  Athletes down on the turf (`is_grounded`: after a dive, a pancake or a fumble) don't collide; a diver in the air does.
  Nothing collides after the whistle.
- One pass leaves a crowd overlapping: a rusher a backer drives into his blocker, or a scrum on a loose ball, sits up
  to ~0.35 yd inside each other in the sim. **The drawn bodies are spread a body apart**
  (`src/game/components/body_spacing.gd`, #458): each frame it spreads the drawn spots of standing bodies (and,
  separately, of bodies on the turf) to `BODY_RADIUS * 2` and eases each body there (`EASE_K`, ~0.15 s), so one who
  gets up inside another steps out. A falling body and one jogging back to his sim spot are left alone. Display
  only, live and in replays.
- Why not in the sim: a strict sim (4 passes, bodies on the turf and dead-ball collisions, branch
  `exp/458-sim-body-collisions`) moved balance in all-bot 7v7: about 30% fewer trips, tackles on a stumbling carrier
  down from 114 to 23, and roughly twice the fumbles in the first 4 minutes of a game. Trips, strips and pursuit are
  tuned on the loose collisions, so that change is an owner call (#744).

### Engagement rules
- Only the team in possession blocks, only during live play, and never the ball carrier.
- A block forms when the blocker faces the defender (`ENGAGE_FACING_DOT` 0.3) within `ENGAGE_DIST` (1.0 yd), and the
  defender isn't grounded, spinning, already engaged or immune.
- **Face to face (no blocks from behind).** A defender moving faster than 1 yd/s (`ENGAGE_FOE_MOVING`) is blocked
  only if the blocker is ahead of his path: his velocity . the direction to the blocker >= `ENGAGE_FOE_HEADING_DOT`
  (0.2, about 78 deg either side). A standing defender can be blocked from any side. It used his velocity, not his
  `facing`: facing defaults to (0, 1) and a defender who hasn't moved yet faced away from the line. Before this,
  a blocker chasing a defender or running beside him the same way locked on, and the pair slid downfield together
  with the block clip's arms out. In a 108 000-tick all-AI match (63 vs 57 plays): blocks 154 to 135, same-direction
  pairs 12 to 1, from behind 5 to 0; sacks 25 to 29, yards/play -0.69 to -2.01 (single sample, noisy). At 0.0 (beside
  allowed): same-direction pairs 14, yards/play -0.08. The owner play-tested 0.2 and kept it (2026-11-27). `tests/test_blocking.gd`
  `test_no_block_from_behind_or_running_alongside`.
- When those rules say a block forms, the **contact read** (below) decides the hit; only a won or tied read engages.
- While engaged the defender's movement each step is 70% the blocker's and 30% his own (`BLOCK_DRIVE`; 80/20 on a
  run call, see [Run / pass block modes](#run--pass-block-modes-520)).
- The block ends after the mode's hold (1.2 s run, 1.8 s pass), when the blocker can't act or gets the ball, or when either player
  dashes or spins. The defender is then immune for `BLOCK_IMMUNITY` (0.75 s) and the blocker can't re-engage for
  `BLOCKER_BEATEN` (1.5 s).
- All active blocks end when the ball goes dead. Both players leave the push animation during the dead-ball interval.
- Online, each snapshot carries every athlete's block partner, so joiners see engaged pairs push like the host does
  (#432, `tests/visual/remote_block_push_test.gd`).
- Who may block: C and OL any time; skill players only downfield (after a catch or once the carrier is past the LOS);
  after a takeaway anyone on the returning team. A human holding Grab can block from any position.

### Contact read (#518)
The opening hit is a read of both athletes at the engage tick (`LinePlay.read_pair`, `src/sim/line_play.gd`).
- **Height**: in the air (`is_jumping()`) is HIGH, holding **Low** is LOW, else MID. LOW beats MID, MID beats HIGH,
  HIGH beats LOW. Airborne wins over Low held: you can't chop mid-jump.
- **Side**: the athlete's move input across the blocker->rusher axis, in the blocker's frame; under
  `READ_SIDE_DEADZONE` (0.35) it is MIDDLE. A rusher slower than `ENGAGE_FOE_MOVING` (1 yd/s) is always MIDDLE.
- On equal height the rusher wins only by going to a side the blocker isn't on (a set blocker, MIDDLE, loses to a
  rusher who commits to a side); MIDDLE or a mirrored side is a tie.

| Read | Result |
|---|---|
| Blocker wins, rusher HIGH | **Flip**: rusher down `FLIP_DOWN` (1.5 s), no block |
| Blocker wins with LOW | **Chop**: rusher down `CHOP_DOWN` (1.0 s), no block |
| Blocker wins otherwise (HIGH vs a dip) | **Grab**, leverage starts at `READ_WIN_LEVERAGE` (+0.4) |
| Tie | **Grab**, leverage 0 |
| Rusher HIGH over a LOW blocker | **Hurdle**: rusher free with `SHED_BURST` (1.25x speed for 0.5 s) and immunity; blocker down `CHOP_MISS_DOWN` (0.75 s) |
| Rusher wins otherwise | **Slip** (cue "BEAT"): rusher free with the burst and `BLOCK_IMMUNITY`; blocker can't re-block for `BLOCKER_BEATEN` |

- Bots and humans use the same read (`LinePlay.read`). A human brings what his inputs give. A **bot lineman**
  (a C/OL on the team with the ball, a DL on the other team; `src/sim/ai_line_reads.gd`, #840) picks the height
  and side he brings with a weighted draw keyed by a hash of the play (`jam_serial`), the athlete and his rep
  (`read_reps`), so a repeated match repeats every read:
  - His natural read (MID, and the side his steering moves him to, as his input would read for a human) weighs
    `AI_READ_NATURAL_W` (12). Each of the opponent's last `read_memory` reads adds `AI_READ_COUNTER_W` (1) to every
    option that beats it: HIGH over a dip, LOW (a chop) under a MID grab, MID against a jumper; a bot blocker leans to the
    side a rusher keeps taking, a bot rusher away from the side a blocker keeps cheating to. A MIDDLE read teaches
    no side.
  - `read_memory` comes from the bot's difficulty (#902; `AI_READ_MEMORIES`, the profile rides the read tag): Easy
    weighs your last 2 reads, Normal and Hard your last 4 (the #840 value). So a bot that has seen nothing plays
    straight at every level, as bots did before #840, and one that has seen you dip four times goes HIGH over the
    next dip 1 time in 7 on Easy (2 of 14) and a quarter of the time on Normal (4 of 16). Mixing your reads
    keeps him guessing.
  - A **Hard** bot also answers a habit (#952): a LOW, a HIGH or a side that makes up more than half of your last
    `read_memory` reads (3 of 4) adds the profile's `read_lean` (`AI_READ_LEANS`: Easy 0, Normal 0, Hard 12, as
    much as his natural read) to every option that beats it. After four dips he goes HIGH over the next one more
    often than not (16 of 28); after three of four to his left he sets on that side. MID is no habit: it is what
    no input gives and a bot's natural read, and leaning LOW on a run of MIDs is the lean that lost bot-vs-bot.
    Reads that are mixed, straight or at a coin flip (2 of 4) get Normal's weights, so Hard stops leaning the
    moment you vary your reads. Why this rule: [Design decisions](#design-decisions).
  - Only legal picks: a pass blocker never goes LOW (the anchor rule below), a bot in the air stays HIGH and a
    rusher slower than `ENGAGE_FOE_MOVING` reads MIDDLE, as a human would. A bot's HIGH is abstract: he doesn't
    leave the ground or pay jump stamina; the result clip comes from the outcome.
  - Every athlete's last `AI_READ_MEMORY` (4, the longest level memory) reads are kept (`Athlete.read_hist`,
    host-only, across plays), humans' included. A
    pass-pro LOW is kept as the MID it counted as, so holding Low in pass pro can't bait a bot rusher into a jump.
  - All-bot effect: see [Bot reads, all-bot numbers](#bot-reads-all-bot-numbers-840) and
    [by difficulty](#bot-reads-by-difficulty-all-bot-numbers-902) and [Hard's habit lean](#hard-habit-lean-all-bot-numbers-952) below.
- The read takes the play call's block mode (#520): on everything but a run call (`ANCHOR`) a LOW blocker reads as
  MID, so chops only happen on run calls.
- The world emits a `read` event (`blocker`, `defender`, `outcome`) and both athletes keep `last_read`
  (`LinePlay.Outcome`), which rides the snapshot in 3 spare athlete-flag bits; the burst timer rides 5 spare bits of
  the team int, so prediction keeps the burst. Neither adds snapshot bytes (#193); `Protocol.VERSION` 18.
- The read sets where the leverage bar starts; the bar is below.

### Leverage bar (#519)
An engaged pair carries `leverage` in [-1, +1] on the defender (`LinePlay.struggle`, every tick of the engagement):
-1 = the rusher sheds, +1 = the blocker pancakes him.
- **Juke**: the rusher's move stick reaches a side of the blocker axis it wasn't on last tick (from the other side or
  from neutral), pushing at least `JUKE_MIN` (0.6) across it. Each juke opens a `MIRROR_WINDOW` (0.2 s).
- **Mirror**: the blocker's stick on the same side (his frame, at least `JUKE_MIN` across) inside the window:
  `+MIRROR_GAIN` (0.25). The window running out unmatched: `-JUKE_GAIN` (0.3). A new juke while a window is still open
  settles the old one as missed first, so flicking faster than the blocker can follow pays.
- **-1, shed**: the usual release (`BLOCK_IMMUNITY` for him, `BLOCKER_BEATEN` for the blocker) plus `SHED_BURST`
  (1.25x speed for 0.5 s). Events `shed` and `leverage_shed`.
- **+1, pancake**: the rusher goes down for `PANCAKE_DOWN_MAX` (2.25 s) if the bar filled within `PANCAKE_FAST_FILL`
  (0.5 s) of the grab, easing to `PANCAKE_DOWN_MIN` (0.75 s) for one that took the mode's whole hold (1.2 s run, 1.8 s
  pass; #531). The block ends and the blocker pays no `BLOCKER_BEATEN`: he can pick up the next man. Event `pancake`.
- **Hold timeout** (the mode's hold: 1.2 s run, 1.8 s pass) with neither: a neutral release, as before (no burst). Spin and dash still
  shed at once for a move charge.
- A rusher who never jukes can't be pancaked or shed by the bar; he waits out the hold. Jukes are his risk to take.
  On a run call the bar also drifts +0.15/s toward the pancake (#520), so a run block that just holds on ends at
  +0.18 when the 1.2 s hold runs out; it never pancakes by drift alone.
- Online the host judges the window on its own tick from the inputs it has (host-authoritative). `MIRROR_WINDOW` is
  to be tuned in playtest for ~100 ms RTT. The bar rides the snapshot quantised to 5 bits of the team int
  (`LinePlay.quantize_leverage`, 30 even steps so 0 and +0.4 are exact) for the HUD (#523); the juke and window state
  stay on the host. `Protocol.VERSION` 19.
- **Bot mirrors (#838).** On scrimmage plays a bot C or OL can mirror a pending juke after its reaction delay.
  Easy waits 0.18 s and misses 40% of jukes, Normal waits 0.12 s and misses 25%, and Hard waits 0.08 s and
  misses 10%. The juke can still beat the bot if the rusher switches sides before it reacts.
  - While a forward pass is in the air (#938) an engaged bot C/OL keeps holding his block (stick on the rusher),
    so his mirror still applies. Before, he got no input once the ball left the QB's hand, and every juke in
    the flight landed (`-JUKE_GAIN`), a bot rusher's or a human's. The snap's flight and unengaged linemen are unchanged.
    All-bot effect: see [Bot linemen in the pass's flight](#bot-linemen-in-the-passs-flight-all-bot-numbers-938) below.
- **Bot rusher jukes (#839).** An engaged bot rusher (the team without the ball; `src/sim/ai_line_jukes.gd`) works
  a rhythm: a beat every `AI_JUKE_EVERY` (0.3 s) of the grab, the first beat square. On a hashed share of beats,
  his level's `juke_rate` (`AI_JUKE_RATE`: Easy 35%, Normal 55%, Hard 75%), he commits: his stick goes to a side
  of the blocker axis (0.8 across, past `JUKE_MIN`) and stays there for the beat. Back-to-back jukes change sides;
  one after a square beat takes a hashed side. On the other beats his stick is his usual rush. The bar reads his
  stick as it reads a human's, so every juke opens the same `MIRROR_WINDOW`: a human blocker sees him step to a
  side and has 0.2 s to put his own stick there (a bot blocker answers with its #838 mirror).
  - Hashed from the play (`jam_serial`), the athlete, his rep (`read_reps`) and the beat: no RNG, a replayed match
    repeats every juke, and a human can't learn one fixed rhythm.
  - His first contact of the match is straight (no jukes), as a bot read with no memory plays straight (#840).
  - Human rushers keep their own stick. The blocking station turns bot jukes off (`AI.jukes_enabled`): its coach
    scripts the rush and its linemates are calibrated (#534).
  - All-bot effect: see [Bot rusher jukes, all-bot numbers](#bot-rusher-jukes-all-bot-numbers-839) below.

### Run / pass block modes (#520)
`World.block_mode()` reads the play call: `DRIVE` on a run call (`is_run_play()`), `ANCHOR` on a pass call and on
kicks, returns (the defense has the ball) and Chaosball. `World._step_blocks` passes it to the read, the hold, the bar
and the pair's movement; the numbers live in `LinePlay` (`hold`, `drive`, `bar_bias`, `slide`) and `tuning.gd`.

| | DRIVE (run call) | ANCHOR (everything else) |
|---|---|---|
| Hold | `DRIVE_HOLD` 1.2 s | `ANCHOR_HOLD` 1.8 s |
| Rusher's step taken from the blocker | `DRIVE_BLOCK_DRIVE` 0.8 | `BLOCK_DRIVE` 0.7 |
| Pair slide along the blocker->rusher axis | rusher driven back `DRIVE_PUSH` 0.6 yd/s | blocker gives ground `ANCHOR_GIVE` 0.3 yd/s to a rusher pushing into him |
| Chop (LOW) | allowed | reads as MID |
| Bar drift | `DRIVE_BAR_BIAS` +0.15/s toward the pancake | none |

- The slide moves both athletes the same amount, so the pair keeps its spacing (a human blocker standing still on a
  run call stays inside the `ENGAGE_DIST` + 0.12 leash). In 0.5 s a run block moves the pair 0.3 yd into the
  defense; a pass block gives up 0.15 yd to a full rush.
- ANCHOR gives ground in proportion to the rusher's stick pushing into the blocker (`-axis . dir`, clamped to
  [0, 1]); a rusher standing still or working sideways moves nobody. Giving ground unconditionally walked passive
  defenders into the passing lane (the scripted lead pass in `tests/game_flow.gd` got broken up). DRIVE always pushes:
  that is the blocker's effort, not the rusher's.
- No wire change: the client already has the play call (`pl`) and `kick_play` (`kp`) in the snapshot, so it derives
  the same mode.
- Bots block the same way; they get the mode's numbers, and their opening reads (#840) chop only on run calls.
### Feedback: leverage bar and contact cue (#523)
`src/game/components/line_hud.gd` (a main-scene component) draws world-space HUD over the line; the cue logic is
`src/game/line_cues.gd`.
- **Leverage bar**: a billboard pill over every engaged pair. Your own pair (you are the blocker or the rusher) gets
  the full bar (1.5 yd wide, 2.75 yd up); every other pair gets a thin one. It fills from a centre notch toward whoever
  leads the pair's `leverage`, in that side's team colour, and each end carries a dim cap in its team's colour.
  **Your team's end is always on the right**, so "filling right" means your side is winning; a spectator sees the
  blocker's end on the right. Shader `src/game/art/leverage_bar.gdshader`; uniforms are pushed only when the
  (quantised) value or colours change.
- **Contact cue**: a pop label over the pair (Teko, overshoot to 1.3x in 0.12 s, drifts up and fades over 0.9 s):
  `WIN`, `TIE`, `BEAT` (a slip), `CHOP`, `FLIP`, `HURDLE`, `PANCAKE`, `SHED`. It takes the winner's team colour
  (TIE is white). If two labels would overlap from the current camera, the following cue moves up
  until both are readable (#620). Athlete name tags also move clear of active cues in matches (#828).
  `tests/visual/contact_cue_overlap_test.gd` captures a grab read
  beside a pancake. A hold timeout and the dead-ball release show nothing; a spin or dash out of
  a block shows `SHED`.
- **Sound hook**: `main.line_hud.cue(text, at, mine, blocker_won)` fires once per cue. Nothing plays yet; audio
  (#22) binds it and picks a sting per text (`mine` lets it play your own block louder).
- **Online**: both the bar and the cue are read from synced state, never the host's `read` / `pancake` events, so a
  joiner sees what the host sees. `LineCues.observe` compares each defender's `engaged_with`, `last_read`,
  `burst_t`, `recover_t`, `leverage` and `move_t` with the last tick: a new partner is WIN/TIE (his `last_read`), a
  partner lost with the bar at +1 and the rusher down is PANCAKE, at -1 (or mid spin/dash) SHED; a changed
  `last_read`, or a fresh jump of the burst / knockdown timer with a partner holding the same read nearby, is
  CHOP/FLIP/HURDLE/BEAT (so the same outcome twice in a row still cues). The first look after a configure or a
  replay only records. `tests/test_line_hud.gd` runs every outcome on a host World and on a joiner World fed only
  snapshots (every 2 ticks, `SnapshotRate.EVERY_LIVE`, through the binary codec) and asserts the same cues.
- Hidden during replays and the lobby. Captures: `tests/visual/line_hud_test.gd` (`line-hud-bar`, `line-hud-cue`).
- Training: the blocking station drills the read and the mirror with the outcome shown ([training.md](training.md)).

### Playtest numbers (#523, scripted reps, 2026-11-29)
No human playtest was possible for #523, so `tools/line_play_reps.gd` (`godot --headless --path . -s
res://tools/line_play_reps.gd`) stands in: the "blocker" follows each juke a fixed delay later, standing in for
reaction time plus latency. Constants are unchanged from the design.

**Read mix** (all 81 height x side combinations, both sides random): DRIVE 30 SLIP, 15 TIE, 9 each of WIN, CHOP,
FLIP, HURDLE; ANCHOR 39 SLIP, 18 FLIP, 15 TIE, 9 WIN. A blocker who always plays MID / middle against a random
rusher: 5 SLIP, 3 FLIP, 1 TIE of 9. The rusher wins a blind read about 48% of the time (39 / 81) in DRIVE, so the
read rewards the blocker who reads, not the one who waits.

**Mirror delay sweep** (an engaged tie, the rusher flips sides every J s, the blocker mirrors D ms later):

| Juke every | D 0-150 ms | D 200 ms | D 250-300 ms | D 400 ms |
|---|---|---|---|---|
| 0.3 s | pancake at 0.92-1.07 s (4/4 mirrored) | pancake 1.12 s | shed 1.12 s (0/4) | timeout, bar +0.15 (the delay lines up with the next juke) |
| 0.4 s | pancake 1.27-1.37 s | timeout, bar +0.75 | timeout, bar -0.90 | timeout, bar -0.90 |
| 0.5 s | timeout, bar +0.75 (3/3) | timeout, +0.75 | timeout, bar -0.35 | ends at 0.42 s (out of range) |

- The window is a hard cliff at `MIRROR_WINDOW` (0.2 s): every mirror up to 200 ms lands, everything later misses.
- A rusher juking every 0.5 s or slower can't be pancaked from a tie inside the hold (pass: 3 x 0.25 = +0.75 by
  `ANCHOR_HOLD` 1.8 s; run: 2 x 0.25 + 0.18 drift = +0.68 by `DRIVE_HOLD` 1.2 s); he
  only risks a pancake by juking faster, which is what he must do to shed. That is the intended trade.
- Fixed blocker strategies vs 0.3 s jukes: standing square sheds at 1.18 s (0/4); holding one side ties out (2/3,
  timeout); a blocker on his own 0.25 s rhythm happened to phase-lock and pancaked (4/4), so guessing a rhythm
  can pay as well as reacting.
- A blocker who stands still while the rusher jukes loses the pair by distance (`ENGAGE_DIST` + 0.12) before the
  bar settles anything (0.42 s at 0.5 s jukes): the juke's lateral step drags the rusher out of range.

**Blocking station** (12 reps per row, a Grab center protecting like the bot, scripted rusher from `blocking_coach.gd`;
rerun 2026-11-30 after #520 landed: the station is pass pro, so ANCHOR mode, no chops, 1.8 s hold):
level 1 square 3/12 clean (12 sheds); level 1 mirroring at 0 / 100 / 200 ms 12/12 clean, 12 pancakes, every juke
mirrored. Levels 2-3 stay at 0-2/12 clean even with perfect mirrors: the second and third rushers beat the bot
linemate or come free (#534). Without the scripted rusher a Grab center was clean 0-1/12 at every level, because a
held block times out and `BLOCKER_BEATEN` keeps him from re-engaging.

**Open tuning questions** (for a human playtest; see #535):
- `MIRROR_WINDOW` at ~100 ms RTT. The window is judged on the host's tick. For a joiner blocker against a host
  rusher the chain is roughly: snapshot wait (up to 33 ms at 30 Hz) + one-way trip (~50 ms) + `INTERP_DELAY`
  (100 ms) + human choice reaction (~250 ms) + input trip back (~50 ms) = ~480 ms, more than twice the 0.2 s
  window. Even offline, a visual left/right choice reaction (~250-350 ms) is past the 200 ms cliff in the sweep, so
  pure reaction mirroring mostly misses and mirroring becomes anticipation of the rusher's rhythm. Options: widen
  the window to ~0.35-0.45 s, judge it from the blocker's own view (lag compensation: compare against the juke as
  the blocker saw it), or keep it as a guessing game and say so.
- The 0.5 s-juke rusher who never risks a pancake (above), and the still blocker who loses the pair by distance.
- The bars are world-space and shrink with distance; at the default follow camera the thin bars of far pairs are
  a few pixels tall. Fine for "something is happening there", not for reading the value.

### Bot reads, all-bot numbers (#840)
`tools/bot_stats.gd`, 12-minute all-bot games at Easy, Normal and Hard, both kickoffs: 6 games per size, summed.
`origin/main` `201b2039` against this change with `AI_READ_NATURAL_W` 12 (2026-12-23, WSL headless):

| | 5v5 main | 5v5 #840 | 7v7 main | 7v7 #840 |
|---|---|---|---|---|
| Plays | 384 | 401 | 434 | 491 |
| Blocks (won or tied reads) | 1171 | 1049 | 1880 | 1599 |
| Sacks | 0 | 0 | 0 | 0 |
| Yards/play | 12.37 | 11.20 | 11.24 | 9.91 |
| Interceptions | 17 | 19 | 45 | 48 |
| Points | 649 | 600 | 326 | 277 |
| Read mix | TIE 95%, BEAT 5% | TIE 79%, BEAT 18%, CHOP 3%, FLIP and WIN under 1% | TIE 94%, BEAT 6% | TIE 71%, BEAT 23%, CHOP 5%, FLIP 1%, WIN under 1% |

- Bots that remember each other lean to the counters, and in pass pro the rusher's counter (a dip under a MID
  grab) slips free while the blocker's only answer (HIGH) loses to a straight rush. So more rushers get free early:
  7v7 offense loses about 12% of its yards per play; 5v5 moves within run-to-run noise. Bot QBs still throw before
  the rush arrives (no sacks either way).
- Other weights tried (same games, 7v7): `AI_READ_NATURAL_W` 8 gave BEAT 25%, CHOP 7% and 9.25 yards/play;
  16 gave BEAT 19% and 9.89 yards/play. 12 keeps the 7v7 offense near the 16 result while a bot still answers a read
  you repeat four times one rep in four.

### Bot reads by difficulty, all-bot numbers (#902)
`tools/bot_stats.gd`, 12-minute all-bot games, both kickoffs summed per level and size (both teams at the level).
`origin/main` `793b1283` against this change (2026-12-30, WSL headless). Normal and Hard games are the same games,
line for line (the whole `bot_stats` output matches), so only Easy moves:

| Easy | Plays | Blocks | Sacks | Yards/play | Points | Read mix |
|---|---|---|---|---|---|---|
| 5v5 main | 131 | 326 | 0 | 11.94 | 183 | TIE 78%, BEAT 19%, CHOP 2%, FLIP 1% |
| 5v5 #902 | 143 | 354 | 0 | 10.95 | 156 | TIE 86%, BEAT 13%, CHOP 1% |
| 7v7 main | 141 | 525 | 0 | 10.93 | 118 | TIE 73%, BEAT 22%, CHOP 5%, FLIP 1% |
| 7v7 #902 | 147 | 548 | 0 | 11.70 | 75 | TIE 79%, BEAT 20%, CHOP 1% |

- Easy linemen lean less on the counters, so more contacts are square ties (TIE 73-78% up to 79-86%) and more
  become grabs; chops (a counter to a MID grab) fall to 1%. Sacks stay at 0. Yards/play move both ways within the spread of two games per row; the read mix is
  the stable signal.
- In `tests/test_bot_difficulty.gd`'s 7v7 series (32 shootouts per matchup), Easy got harder to beat for bots:
  Normal v Easy went from 15-4 (+42) on main to 13-9 (+21), Hard v Easy from 17-5 (+54) to 18-5 (+69); Hard v Normal
  stays 10-8 (+3) (#951). A bot that leans less on counters is harder for another bot to exploit; against a player
  who repeats a read, Easy is the forgiving one.

### Hard habit lean, all-bot numbers (#952)
`tools/bot_stats.gd`, 12-minute all-bot games at Hard (both teams), both kickoffs summed per size.
`origin/main` `90eb60ea` against this change (2026-12-30, WSL headless). Easy and Normal games are the same games:
the whole `bot_stats` output matches main byte for byte at both sizes and kickoffs.

| Hard | Plays | Blocks | Sacks | Yards/play | Interceptions | Points | Read mix |
|---|---|---|---|---|---|---|---|
| 5v5 main | 113 | 384 | 0 | 13.69 | 3 | 279 | TIE 83%, BEAT 12%, CHOP 3%, FLIP 1%, WIN under 1% |
| 5v5 #952 | 126 | 364 | 0 | 11.02 | 3 | 253 | TIE 77%, BEAT 18%, CHOP 3%, FLIP 1%, WIN under 1% |
| 7v7 main | 165 | 576 | 0 | 9.35 | 25 | 92 | TIE 73%, BEAT 21%, CHOP 5%, FLIP 1%, WIN under 1% |
| 7v7 #952 | 171 | 559 | 0 | 7.68 | 23 | 113 | TIE 71%, BEAT 24%, CHOP 4%, FLIP 1%, WIN under 1% |

- Bots rarely bring a LOW or HIGH habit (their natural read is MID), so between bots the lean fires on sides: about
  one Hard read in eight in the 7v7 difficulty series. Two Hard teams answer each other's side habits, so slips
  (BEAT) rise from 12-21% to 18-24% and yards/play fall; sacks stay at 0 and points move both ways within the spread
  of two games per row.
- In `tests/test_bot_difficulty.gd`'s 7v7 series (32 shootouts per matchup) Hard got better against both levels:
  Hard v Normal 10-8 (+3) on main to 11-8 (+9), Hard v Easy 18-5 (+69) to 18-5 (+72); Normal v Easy stays 13-9 (+21).
  The rest of the gap to the 2026-12-13 edge came from #839's jukes and is closed through the QB (#951,
  [bots.md](bots.md#difficulty-264)): Hard v Normal 17-5 (+54) on 2026-12-30.

### Bot rusher jukes, all-bot numbers (#839)
`tools/bot_stats.gd`, 12-minute all-bot games at Easy, Normal and Hard, both kickoffs: 6 games per size, summed.
`origin/main` `8e101616` against this change (2026-12-24, WSL headless):

| | 5v5 main | 5v5 #839 | 7v7 main | 7v7 #839 |
|---|---|---|---|---|
| Plays | 363 | 415 | 491 | 474 |
| Blocks (won or tied reads) | 1100 | 1061 | 1580 | 1657 |
| Sacks | 0 | 0 | 0 | 0 |
| Yards/play | 12.13 | 11.85 | 10.12 | 9.95 |
| Interceptions | 24 | 24 | 67 | 59 |
| Points | 663 | 583 | 314 | 322 |
| Pancakes | 58 | 77 | 68 | 104 |
| Leverage sheds | 5 | 14 | 3 | 32 |
| Read mix | TIE 81%, BEAT 16%, CHOP 3% | TIE 79%, BEAT 17%, CHOP 3% | TIE 72%, BEAT 23%, CHOP 4%, FLIP 1% | TIE 75%, BEAT 21%, CHOP 3%, FLIP 1% |

- The bar now settles more blocks both ways: bot blockers mirror most jukes (pancakes up a third to a half) and
  miss some (leverage sheds from a handful to 14 and 32). Yards/play move under 3%, sacks stay at 0 and blocks
  still form; the opening read mix doesn't move (jukes come after the grab).
- Tried first, both dropped: (1) the square beats also took over his stick (pushing straight into the blocker), and
  (2) no straight first contact. The single-snap bot QB tests run one fresh world per rep, so a rusher's hashed
  rhythm and his changed rush repeat in every rep: 7v7 Deep Shot vs Cover 1 went from 2 to 17 picks (Normal v
  Hard), 7v7 Slants vs Cover 2 kept 6 of 9 catches with 8 picks, and the full bot game failed `fumbles rare`.
  Leaving his rush alone between jukes cut that to 7 failing tests; the straight first contact to none. In the
  12-minute games, (1) alone gave 10.98 and 9.32 yards/play and only 19 and 59 pancakes.
- Found later (#951): the jukes took most of Hard's edge over Normal in `tests/test_bot_difficulty.gd`'s 7v7 series
  (14-4 +48 to 10-8 +3 at this merge). A juking rusher works across his blocker instead of at the QB, so bot QBs
  are pressured less (on `7800dc3e`, Hard's throws under a rusher inside 3 yd fell from 16 to 5 in 32 drives against Normal) and
  throw at the read time, which picks off 7v7 Curls against Cover 2. The fix is a Hard QB read, not a juke change:
  [bots.md](bots.md#design-decisions).

### Bot linemen in the pass's flight, all-bot numbers (#938)
`tools/bot_stats.gd`, 12-minute all-bot games at Easy, Normal and Hard, both kickoffs: 6 games per size, summed.
`origin/main` `fcf751ea` against this change (2026-12-30, WSL headless; `d2906d41` gave the same numbers). "In flight" counts the events while a
forward pass is in the air (a scratch copy of the tool with one extra counter):

| | 5v5 main | 5v5 #938 | 7v7 main | 7v7 #938 |
|---|---|---|---|---|
| Plays | 405 | 376 | 483 | 479 |
| Completions | 250/299 (84%) | 243/295 (82%) | 210/385 (55%) | 234/380 (62%) |
| Interceptions | 25 | 18 | 65 | 67 |
| Yards/play | 11.97 | 11.43 | 9.53 | 9.77 |
| Sacks | 0 | 0 | 0 | 0 |
| Pancakes (in flight) | 67 (1) | 89 (16) | 104 (1) | 135 (35) |
| Leverage sheds (in flight) | 14 (1) | 13 (0) | 26 (14) | 19 (1) |

- The direct effect is the flight window: the jukes there used to land (7v7: 14 leverage sheds in flight), and
  now bot blockers mirror most of them, so pancakes in flight go from 1 to 16 and 35. Nearly all of the pancake
  rise comes from there.
- The rest moves the way any change to a deterministic all-bot game does: once one play differs, the rest
  of the game differs too. In 24-minute games 7v7 completions were 55% → 62% again and 5v5 84% → 80%;
  yards/play 9.48 → 9.47 and 11.82 → 11.13. Every existing test, including the tuned single-snap QB-read
  samples, passes without a new baseline.

### Animations (#522)
Each result has its own clip on both athletes (`src/game/line_pose.gd`, called from `player.gd`). Clips are
Quaternius UAL ones already in the project, with procedural body tweaks on top; nothing waits on the retarget
pipeline (#388).

| Result | Blocker | Rusher |
|---|---|---|
| Grab (win / tie) | push layer (`Push` upper body), leaning in by the bar | same; the side the bar favours leans in further (up to ~21 deg), the other is stood up |
| Chop | head-first dive at the knees (`Roll` launch held, 0.55 m lower), up through `Crouch_Idle` | upended over him (`Roll` somersault), then prone and up (`Swim_Fwd` hold, `Crouch_Idle`) |
| Hurdle | the same dive, then face down on the turf (prone) for `CHOP_MISS_DOWN` | knees tucked over him (`u2/NinjaJump_Start` / `NinjaJump_Idle`, leaning forward) |
| Flip | scoop and heave (`u2/Sword_Regular_A`) | backflip about the hips, up to 0.8 m high, landing on his back (`u2/Hit_Knockback`), then `u2/LayToIdle` |
| Pancake | drives through him (`u2/Sword_Dash`, pitched forward) | slammed flat on his back (`u2/Hit_Knockback` at 1.7x, a squash on impact), `u2/LayToIdle` up |
| Shed / slip | knocked back on his heels (`u2/Idle_Shield_Break`) | bursts out low (`u2/Shield_Dash`, pitched forward) for the `SHED_BURST` |

- The clip comes from synced state only (`LinePose.kind_of`: `last_read`, `engaged_with`, the knockdown timer,
  `burst_t`, `leverage`, `jump_t`), never from world events, so the host, a joiner (also one who joins mid-play) and
  a replay pick the same clip. A blocker's clip (chop, flip, pancake, beaten) shows while a rusher within 3 yd with
  the same `last_read` shows the matching result. A pancake is a downed rusher whose `last_read` is a grab and whose
  bar is full (+0.9 or more); a shed is a bursting one whose bar is empty.
- Replays record the clip as 4 flag bits (`Replay.F_LINE_SHIFT`, see `replays.md`), so an instant replay or a saved
  replay plays the same clips. The grab lean is live only: the bar isn't recorded, so a replayed grab leans evenly.
- Slip (the read's "BEAT") and the bar's shed use the same pair of clips: both are the rusher bursting free.
- Clips the UAL packs don't have (a real cut block, a rip/swim past the blocker, a body slam) are #537.

### Human blocking (Grab)
- Hold **right mouse** while your team has the ball and you aren't the carrier. You move at `BLOCK_SPEED`
  (2.8 yd/s), can't sprint, and keep your facing (so you can backpedal while squared up).
- Without Grab a human never starts a block. "Human" means the athlete's input carries the explicit
  `World.HUMAN` flag that `main.gd` sets for the local player and every joined peer (#62); bots auto-engage. Releasing it drops the block, and so does drifting more than
  about 1.12 yd (`ENGAGE_DIST` + 0.12) from the defender.
- Gamepad: hold **LT** to grab (#517). The sim input key is still `block`.
- **Low** (hold **C**, gamepad **LB**, rebindable) is carried from the local player and every joined peer into the
  World inputs as `low` (#517). It is the LOW height in the contact read (#518): chop as a blocker, dip as a rusher.
- Look: a lineman (or set LB/CB/S before the snap) holding Grab or set in his stance crouches (`Crouch_Idle`);
  holding Grab, his hands are up and out (the push layer), and engaged he keeps pushing. The `u2/Idle_Shield`
  stop-sign arm (#427, #517) and the translucent blue shield disc (#526) are gone.

### Pass protection (bots)
- Each bot C/OL targets the nearest standing defender within `PROTECTION_RANGE` (8 yd), moves to a spot 0.9 yd in
  front of him toward the ball carrier, and faces him. Pre-snap art draws a grey line from each blocker to that target.

### Run blocking (bots)
- On a run call each C/OL is assigned, at the snap, the defender closest to a landmark shaded `RUN_BLOCK_LANE_WEIGHT`
  (55%) from the blocker toward the called lane, within 8 yd, one defender per blocker. Pre-snap art shows these pairs.
- Custom plays give each C/OL his own job instead: pass protect, drive (straight, left, right) or pull left/right
  (step back, run behind the line to the hole, lead-block through it). See [playbooks.md](playbooks.md#what-custom-jobs-do-on-the-field).

### Blocking zone (#253)
- C and OL may not be more than 5 yd (`BLOCK_ZONE_DEPTH`) past the line when a pass is thrown, or it's
  illegal man downfield: 10 yd and the down is replayed ([rules.md](rules.md#penalties-srcsimpenaltiesgd)).
  A human lineman can go anywhere, but going too deep before the throw draws the flag.
- Bot C/OL respect the zone while it's active (`World.blocking_zone_active()`: until a pass or until the ball is
  carried past the line). Within `AI_BLOCK_ZONE_MARGIN` (1 yd) of its edge they stop moving downfield, even to
  follow a defender they were blocking, and they step back if a collision shoves them past it.

### Pass rush
- DL bots (and the LB on blitz calls) sprint at the ball carrier, leading him by up to 0.6 s, and dive within
  `AI_DIVE_RANGE` (2.0 yd).
- A human rusher can wait out the hold (1.2 s on a run, 1.8 s on a pass), or spend a move charge: **Q/E** spin or **R** dash both break the block,
  and a spinning player can't be engaged. See [movement.md](movement.md).
- A bot QB drifts away from any rusher within 4 yd (never past the LOS) and throws early under `AI_QB_PRESSURE` (3 yd).

## Design decisions
- Sim circles plus engagement pairs over Godot physics (non-deterministic).
- **Decision reversed (#518):** this page used to pick engagement pairs "over a rock-paper-scissors minigame". Line
  Play 2.0 keeps the pairs and adds the contact read on top. The read is resolved from live inputs at contact
  (height from Low / jumping, side from the move stick), not a blind pre-snap pick, which was the worry; a rusher
  standing still reads MIDDLE, so the side game needs commitment. A pre-snap 3x3 call was rejected as a blind guess.
- The read outcome is stored on both athletes (`last_read`) rather than on the pair, because chop, flip, hurdle and
  slip never form a pair; the cue (#523) can pop over either athlete.
- A timed shed plus immunity makes a block buy a fixed, readable amount of time.
- The world clears engagement pairs as it enters DEAD, so every play-ending path releases them before
  the ruling reaches the view. This cleanup does not award a shed.
- The beaten-blocker cooldown is longer than the defender's immunity because a lone C could re-block one LB forever.
- Receivers don't auto-block during a pass play, so they run routes instead of locking onto the nearest defender.
- Bot linemen hold the zone edge in `AI.think` after every other decision (`_respect_blocking_zone`) rather than inside
  `protect`/`approach_block`, so one clamp covers pass protection, run blocking and holding a block.
- Bot C/OL mirroring uses a reaction policy on the existing leverage window (#838). Keeping the response in
  the bar calculation allows the bot to contest a juke while it continues to protect the pocket or drive its
  assigned run lane. The snap spot, athlete pair and opening tick supply one repeatable miss roll per juke.
- Bot rusher jukes (#839) ride the rusher's stick rather than a separate juke flag, so the bar, the mirror window,
  a bot blocker's #838 mirror and the human blocker's view all see one thing: the rusher stepping to a side. The
  beat is fixed and the commit roll hashed, so the cadence is tuneable and repeatable without an RNG.
- Hard bot linemen read with Normal's memory (#902). Leaning harder made Hard lose ground to Normal in
  `tests/test_bot_difficulty.gd`'s 7v7 series (Hard v Normal is 10-8, +3, on main; Easy weighing 2 reads in all
  rows): counter weight 2 went 8-11 (−21) and failed the ordering test; memory 6 or 8 went 9-9 (−3) and failed it;
  weight 2 for Hard rushers only went 9-13 (−24), for Hard blockers only 10-9 (+6), rushers at 3 went 10-8 (0).
  Against another bot who mostly plays straight, a counter is usually the wrong guess, so a bigger lean costs the
  leaner.
- Hard's lean answers only a habit (#952): a committed read in more than half the memory, the point past which its
  counter wins more reads than it loses (a pass blocker's HIGH beats a dip and loses to a straight rush). Same
  series, Hard v Normal / Hard v Easy (main 10-8 +3 / 18-5 +69), each with the lean on both blockers and rushers
  unless noted:

  | Hard lean | Hard v Normal | Hard v Easy |
  |---|---|---|
  | 4 on any read in 3 of 4, MID included | 9-13 (−15) | 15-7 (+48) |
  | 4 on heights only (no sides), MID included | 9-13 (−12) | 14-7 (+42) |
  | 4, MID included, blockers only | 8-10 (−9) | 18-5 (+69) |
  | 4, MID included, only the last 3 in a row | 10-8 (+3) | 15-7 (+45) |
  | 8 on any read in all 4, MID included | 9-8 (−3) | 15-7 (+45) |
  | 4 on a committed read (MID excluded) in 3 of 4 | 10-8 (0) | 18-5 (+69) |
  | 8, same | 10-8 (+3) | 18-5 (+69) |
  | 10, same | 11-8 (+12) | 18-5 (+69) |
  | **12, same (shipped)** | **11-8 (+9)** | **18-5 (+72)** |
  | 16, same | 11-8 (+6) | 15-7 (+45) |
  | 12, in all 4 | 11-8 (+6) | 18-5 (+69) |
  | 12, only the last 3 in a row | 10-8 (+6) | 18-5 (+72) |
  | 12, blockers only / rushers only | 11-8 (+6) / 10-8 (+6) | 18-5 (+69) / 18-5 (+72) |
  | 2 × the count (6 or 8) | 10-9 (0) | 18-5 (+72) |
  | 4 on a committed read in 2 of 4 | 9-7 (0) | 18-5 (+69) |

  A run of MIDs is what every bot brings, so a lean that answers it is the #902 lean again and loses. Excluding
  MID, every lean of 8 to 12 at least holds main against both levels; 12 (the natural read's weight: past
  break-even he answers more often than not) did best against Normal without costing against Easy, and 16 started
  to cost against Easy.
- Bot opening reads (#840) start from the bot's natural read and add counters to what the opponent did, rather
  than drawing from fixed weights. Tried first: every bot drew from MID 8 / LOW 1 / HIGH 1 and MIDDLE 6 / 1 / 1.
  All-bot 7v7 slips went from 6% to 30% of reads, and the single-snap bot tests moved: each runs identical
  fresh-world reps, so one hashed pick repeated in every rep (7v7 Deep Shot vs Cover 1 lost every deep target,
  Hard v Normal went 5-5, `test_protection_delays_sack` failed). With natural + counters a bot with no memory plays
  exactly as before #840 and varies only on what it has seen, which is also what a player can read and play
  against. The read stays in `LinePlay.read_pair` so humans and bots share one resolver; the chooser is its own
  file because `ai.gd` and `world.gd` are at their size budgets.
- Human Grab (then "shield") and spin/dash shedding came with the live-controls rework (commit `ec09b1e`); before that blocking was
  automatic for everyone.

## Code and tests
- `src/sim/world.gd` — `_can_block`, `_can_be_blocked`, `_step_blocks`, `_release_block`, `block_mode` (#520),
  `protection_target`, `run_block_assignments`, `evade`. `src/sim/tackling.gd` — `resolve_collisions` (body contact).
- `src/sim/player_motion.gd` — Grab speed and frozen facing. `src/sim/athlete.gd` — `blocking`, engagement fields.
- `src/sim/line_play.gd` — contact read (`height`, `side`, `read`, `read_pair`, `apply`; #518) and leverage bar (`stick_side`, `struggle`, `finish`, `pancake_down`, `quantize_leverage`; #519), block modes (`mode_for`, `hold`, `drive`, `bar_bias`, `slide`; #520). Constants in `src/sim/tuning.gd`.
- `src/sim/ai.gd` — `_respect_blocking_zone` (#253). `src/sim/ai_steer.gd` — `protect`, `approach_block`, `pursue`, `qb_pocket`.
- `src/sim/ai_line.gd` — bot C/OL juke mirrors (#838). `src/sim/ai_line_reads.gd` — bot opening reads (#840: `tag`,
  `weights`, `choose`, `remember`; per-level memory from `bot_difficulty.gd`, #902; Hard's habit lean `_lean`, #952). `src/sim/ai_line_jukes.gd` — bot rusher jukes (#839: `apply`, `side`,
  `beat_side`). `tools/bot_stats.gd` prints the all-bot read mix, blocks and sacks.
- `src/game/line_pose.gd` — the result clips (#522): `kind_of` from synced state, `play`, `apply_body`; `player.gd` calls in.
- `src/game/main.gd` — Grab (right mouse / LT) and Low (C / LB) input, `World.HUMAN` flag on local and peer inputs, protection/run-block art.
- `src/game/components/body_spacing.gd` — drawn bodies a body apart (#458); tests `tests/test_body_spacing.gd`,
  capture `tests/visual/body_spacing_test.gd` (`body-spacing-block`, `body-spacing-pile`).
- `src/game/components/line_hud.gd` (leverage bars, cue labels, `cue` signal), `src/game/line_cues.gd` (cues from synced state),
  `src/game/art/leverage_bar.gdshader` (#523). `tools/line_play_reps.gd` — scripted tuning reps.
- Tests: `tests/test_blocking.gd`, `tests/test_live_controls.gd` (Grab, spin shed), `tests/test_line_play.gd` (contact read table + each outcome, leverage bar: pancake, pancake down-time per mode's hold, shed, timeout, spin/dash; block modes: `block_mode` per call, the mode table, hold, push/give, drive, chop, bar drift), `tests/test_line_pose.gd` (each result's clip kind on both sides, joiner and replay copies, distinct clips), `tests/visual/line_play_clips_test.gd` (a capture per result), `tests/test_low_input.gd` (`low` on the wire), `tests/test_controls.gd` (keys, pad map), `tests/test_line_hud.gd` (cues on host and joiner, bars),
  `tests/visual/line_hud_test.gd` (bar and cue captures), `tests/test_bot_line_mirror.gd`, `tests/flow/segments/bot_blocker_mirror.gd`
  and `tests/visual/bot_blocker_mirror_test.gd` (bot mirrors, #838; with the pass in the air, #938:
  `test_mirrors_while_the_pass_is_in_the_air`, `tests/flow/segments/bot_blocker_mirror_in_flight.gd`,
  `tests/visual/bot_blocker_mirror_flight_test.gd` `bot-mirror-in-flight`), `tests/test_bot_line_reads.gd` (bot read weights,
  counters, the pass-pro rule, repeatable picks, the AI tag, outcomes through `LinePlay.read` in a World (#1008: their mix over 8 runs of 48 bot pair reps), a repeated
  match repeats every read; #940: the outcome mix over 40 bot snaps, run and pass calls in turn; #902: per-level memory; #952: Hard counters a habit more often than Normal and Normal than Easy, also in a
  World (#1014: by a margin over 8 runs of 60 dips per level), Hard weighs mixed and straight reads as Normal, Easy and Normal weigh every 4-read memory as #840 did), `tests/flow/segments/bot_line_read.gd` and `tests/visual/bot_line_read_test.gd` (`bot-read-win`: a bot center
  that has seen you dip goes HIGH over a real dip; #840), `tests/test_bot_line_jukes.gd` (beat cadence, difficulty
  rates, side changes, repeatable rhythms, the straight first contact, a real rep's juke on the bar),
  `tests/flow/segments/bot_rusher_juke.gd` and `tests/visual/bot_rusher_juke_test.gd` (`bot-juke-open`,
  `bot-juke-landed`: you block a juking bot rusher; #839), `tests/test_run_game.gd`
  (run-block targets), `tests/test_training.gd` (blocking station), `tests/visual/peer_human_block_test.gd`
  (host flags a joined peer's lineman as human), `tests/test_penalties.gd` (bot linemen stay inside the blocking zone).

## Open issues
- #15 Line Play 2.0 umbrella: #521 bots
- #951 Hard barely beats Normal in the 7v7 difficulty series
- #535 `MIRROR_WINDOW` vs reaction time and latency (owner decision after a human playtest)
- #534 blocking station levels 2-3 near-unwinnable for a Grab blocker
