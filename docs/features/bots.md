# Bots

Feature-level doc: how this works for players **today** on `main`. Open work: GitHub issues labelled `area:bots` (listed below).

## Summary
Every athlete without a human owner is a bot, in every mode: offline vs bots, private matches, queues,
Chaosball and the scrimmage drill. Bots follow the same rules as humans (no extra speed, same fumble and
catch rules). The host picks Easy, Normal or Hard bots (#264, below). A player who disconnects frees their slot and a bot takes over.

## How it plays

### Who is a bot
- Slots are filled by humans first (`Roster.auto_assign`: the team with fewer humans, best free slot in
  priority order QB/LB, WR/CB, WR/CB, RB/S, C/DL, OL/DL, OL/S). Every unowned slot is driven by `src/sim/ai.gd`.
- Online, the host runs all bots. On disconnect the host releases the slot and the bot resumes control.
- **Players of the Game (#262):** bot standouts get original gamertags such as SiltRush and OrbitSweep.
  Each roster athlete ID maps to a distinct, repeatable name for a full 7v7 match. The display name
  appears on the spotlight card and in the match overview. A human standout keeps the name recorded
  with their stats, including when a bot takes over that seat.
- **Co-op vs bots queue (#263):** the Online tab's *Co-op vs bots* matchmaking puts every matched human (1 up to a
  full side) on one team and leaves the whole other team to bots. Completed matches count toward each player's
  [XP and levels](progression.md#xp-and-levels-srcsimcosmeticsgd). Queue rules: [online.md](online.md#queues-srcnetmatchmakergd).

### Pre-snap and play calling
- Bots don't move pre-snap; bot defenders stay set (they never break stance).
- When **no human is on offense**, the bot QB calls a play and snaps:
  - after `AI_SNAP_DELAY` (2.5 s), or `HUDDLE_SECONDS` (5.0 s) in a classic match that has a human, so humans can see the call.
  - In a match that huddle is the play clock the scorebug shows, and the bots snap when it reads 0 (#136,
    [rules.md](rules.md)); `AI.snaps_on_clock` turns off the bots' own timer. Drills and bare-`World` tests keep it.
  - The 20 s play clock still auto-snaps for a human offense that doesn't.
- `AI.choose_play(down, distance, variant, can_run)` rotates through fitting plays so drives don't repeat:

| Situation | Options |
|---|---|
| RB on the field, down ≤ 2, distance ≤ 10, every 3rd call | Inside Zone / Outside Sweep alternating (sweep is always flipped) |
| distance ≥ 12 | Deep Shot, Verticals, Flood |
| distance ≤ 3 | Slants, Curls, Mesh |
| 3rd/4th down | Flood, Mesh, Slants, Deep Shot |
| otherwise | Curls, Mesh, Slants, Verticals, Flood |

- With a human on offense, bots don't call; the play defaults to Slants (≤ 3 to go), Deep Shot (≥ 15 to go and ≥ 25 yd from goal) or Mesh.
- **Hot route against a blitz look (#482).** Once both teams are lined up, a bot QB on a named pass play reads the
  defense every presnap tick. A linebacker or DB standing within `SHOW_DEPTH` (3 yd) of the line and `BOX_HALF_WIDTH`
  (5 yd) of the ball shows a blitz: the QB hot-routes the WR nearest him to a SLANT (`World.hot_route`), unless that WR
  already runs one, then the other WR. One hot route per play; it holds through the snap. The read uses only defender
  positions, never the hidden call. The look comes from a built-in blitz call (its LB walks up to 2 yd, #674, see
  [defense.md](defense.md#assignments-what-bots-do-humans-are-free)), a human defender walking up or a custom
  defense's spots. Bot defenses never call a blitz (`DefensivePlaybook.suggest`), so all-bot games never show it.
- Defensive calls are suggested for every defense (bot or human) by `DefensivePlaybook.suggest`: Goal Line Zone within
  `DEFENSE_GOAL_LINE_RANGE` (5 yd) of the goal, Deep Zone on 3rd/4th with ≥ 15 to go and ≤ 60 s left in the half, else Cover 2.
- **Late timeouts (#208).** A bot team (no human on it) that trails in the last minute of a half
  (`Clock.WARNING_TIME`, 60 s, so after the one-minute warning; Q2 or Q4) calls a timeout whenever the clock runs
  after a play that ended in bounds, until it has none left. It uses the human's rule (`Match.call_timeout`), on
  offense or defense; a leading or tied bot team lets the clock run. Host-side: `AIMoves.timeout`, called from
  `main._step_authoritative` every host tick of a match. Bots pick the try from the 2-point chart (#190,
  [kicking.md](kicking.md)).

### Offense
- **QB (pass):** drifts away from the nearest rusher inside 4 yd, never past the line. Throws after a read time of
  about 1.6–2.6 s (`AI_QB_THROW_TIME` with per-play variation), or earlier when a defender is within `AI_QB_PRESSURE` (3 yd).
  On 3v3 Mesh and Slants against built-in Cover 2, Normal and Hard bots start reading 1.15 s earlier
  so the receiver can get the ball before the crossing window closes (#614).
  Picks the receiver past the line with the best separation + depth (`AI_QB_DEPTH_WEIGHT`), waits for
  `AI_QB_MIN_SEPARATION` (1.5 yd) unless pressured or past `AI_QB_MAX_HOLD` (3.2 s), and leads him along his route
  at `AI_QB_PASS_POWER` (0.65), never toward the sideline. In 3v3 Classic, the QB reads the early throwing lane
  as well as the receiver's separation (#615).
  A forced throw (pressured or out of time with no receiver at `AI_QB_MIN_SEPARATION`) checks the whole
  flight, not only the early lane. If a defender can reach the ball anywhere on the arc, the QB throws to the
  best-read receiver whose whole arc is clear, and keeps the original target when none is (#772).
  A human defender counts as reaching in every read (#899, `ai_passing.gd` `_reach`): wherever a human can reach
  (#821: matches, offline and online; not practice or Chaosball) the QB adds `CATCH_REACH_BONUS` (0.5 yd) to a
  human-controlled defender's pick radius on the arc (0.95 → 1.45 yd), takes it off his separation, and counts it
  toward beating a receiver to the landing spot. The QB can't see the reach input before the throw, so it goes by who
  controls the defender, never the live input. Bot defenders keep the automatic radii (they reach only on contested
  spots facing the throw, #823), so all-bot games are bit-identical; only reads against humans move
  (`tests/test_ai_passing.gd`).
  He never throws a pass the grounding rule would flag (`World.would_ground`, [rules.md](rules.md) #254): with a free
  rusher on him as he catches the snap, the led route spot is 5+ yd from every receiver still at the line, so he holds,
  drifts and reads again next tick, until a legal throw opens or he's sacked (#967; `tests/test_ai_passing.gd`).
  In 7v7 Classic against built-in Cover 1, the QB at every level starts his Deep Shot read 0.75 s earlier
  (#756, all levels since #785). He ranks first the receivers he reaches the landing spot ahead of: a
  receiver whose led spot is nearer some defender than him (a deep safety sitting on the post) is a worse
  read, and a forced throw's clear-arc fallback skips him too (#785).
  On 5v5 and 7v7 Classic Deep Shot against a built-in zone, he starts looking 0.2 s earlier and ranks
  receivers with a clear early lane first (#613). The read projects the led pass and the defenders' current velocity.
  In 5v5 Classic, Normal and Hard QBs start their Slants read 0.75 s sooner against the built-in
  Cover 2. The earlier throw reaches the crossing route before the underneath zone closes.
  In 5v5 and 7v7 Classic against built-in Cover 3, Normal and Hard QBs use that lane read on Slants,
  start it 0.75 s earlier and throw at 0.95 power (#755, #767).
  Against built-in Cover 1 in 3v3 Classic, Normal QBs throw Mesh at 0.95 power. On Slants they wait up
  to one more second to start the read, with the existing early release under pressure (#761).
  In 7v7 Classic Curls against the built-in Cover 2, every level starts the read early (`curls_read`) and hits the
  receiver on his stem, before the flat defender sits under the curl: Hard 1.25 s (#951), Normal 1.1 s and Easy
  1.5 s (#988). Net of `read_delay` that is 1.55 s, 1.1 s and 1.0 s earlier than Normal's usual read.
- **QB (run call):** hands off to the RB within `AI_HANDOFF_WINDOW` (1.5 s); linemen block toward the called lane.
- **Receivers:** run their route paths, steer around a defender in the lane, settle at the end of comeback routes.
- **Linemen:** pass-protect against the nearest free rusher within `PROTECTION_RANGE` (8 yd). One engaged in a
  grab holds it while the pass is in the air, so he still mirrors a rusher's juke (#938;
  [line-play.md](line-play.md#leverage-bar-519)).
- **Ball carrier:** runs for the end zone, jukes defenders in a 5-yd lane, stays 2 yd off the sideline, and doesn't
  sprint while any opponent is within `AI_PROTECT_BALL_RANGE` (4 yd) (fumble ball security).
- **Spin and dash (#208).** A tackler diving at a bot carrier within `REACT_RANGE` (3 yd) draws a move, the
  same `World.spin` / `World.evade` a human's Q/E and dash keys use, paid with a move charge (two a play, plus one
  per 20 yd run): a spin to the side away from the dive (a dive can't tackle a spinning carrier), or a dash square
  off the dive's line on the side he's drifting to, toward the field when that would leave it. Not every dive:
  `AIMoves.response` hashes the carrier, the diver and the dive's tick into a spin (`SPIN_PCT` 25 %), a dash
  (`DASH_PCT` 20 %) or no move, times the team's difficulty `moves` knob (Easy 0.5, Hard 1.5; below), so a dive
  always gets the same answer and all-bot games stay deterministic.
  Measured in `test_moves_gain_yards_over_the_old_carrier` (16 open-field pursuits from every side, 1.5 s each):
  123 yd and 6 tackles with moves against 83 yd and 10 tackles with empty meters. An all-bot 4-minute game shows
  about 11 spins and 7 dashes in 34 plays. A human carrier never gets bot moves. Pocket QBs don't move yet.
- **Teammates of the carrier** move between him and the nearest pursuer; blocks form on contact.

### Defense
- **DL** always rushes the carrier. Blitz calls add the LB. A bot rusher held in a grab jukes side to side on a
  0.3 s beat, more often at higher levels, from his second contact of the match (#839, `src/sim/ai_line_jukes.gd`;
  rules: [line-play.md](line-play.md#leverage-bar-519)).
- **Man (Cover 1, Goal Line Man, Deep Man):** at the snap each receiver gets the nearest free CB/S (LBs only take backs).
  Defenders trail with a reaction lag (`AI_COVER_REACTION` 0.25 s, `AI_COVER_TRAIL` 0.8 yd) and hold level/inside until the receiver passes them.
- **Zone calls:** defenders hold a landmark (`DEFENSE_UNDER_DEPTH` 8, `DEFENSE_DEEP_DEPTH` 18, `DEFENSE_PREVENT_DEPTH` 25, `DEFENSE_GOAL_DEPTH` 4 yd).
- With no call (Chaosball): man coverage where possible; an unassigned LB spies the QB 6 yd off (`AI_SPY_DEPTH`) and blitzes
  at `AI_SPY_BLITZ_TIME` (3.5 s) or when the QB crosses the line; others sit deep (`AI_DEEP_ZONE` 14 yd).
- **Ball in the air:** the 2 nearest players per side break to the predicted landing point; man defenders play the receiver's hands, not the ball.
- **Tackling:** pursuers lead the carrier and dive within `AI_DIVE_RANGE` (2 yd). Everyone chases a loose ball.
- **Kick blocks (#914, `src/sim/ai_kick_rush.gd`):** on punts and field goals the DL rush from the snap and pursue the
  kicker. On the defense's `kick_block` share of kicks (hashed from the kicker, the LOS and the play: Easy 1 %, Normal 2 %,
  Hard 3 %) they go for the block instead: each dashes out of his block (`World.evade`, one move charge), sprints at the
  spot just in front of the kicker and dives at it inside `AI_KICK_DIVE_RANGE` (3.5 yd). A bot punter holds the snap
  0.35 s first (`AI_KICK_HOLD`). Against bot protection a call blocks the kick, so Normal blocks about 2 % of punts and
  field goals. Why, numbers and what didn't work: [kicking.md](kicking.md) "Design decisions".
- **Press / jam (#35, `src/sim/press.gd`):** on Hard (`jam` knob), on 15 % of plays (hashed from the CB, his receiver
  and the LOS) a CB takes the nearest receiver within `JAM_ENGAGE` (4 yd) at the line for the first `JAM_BOT_WINDOW`
  (1 s): he steps to where the receiver is going and presses Grab within `JAM_REACH + JAM_BOT_LEAD` (2 yd), then plays
  his assignment. Only CBs: LB and S jams pulled them out of their zones for little gain. A bot receiver answers a
  windup on him `JAM_BOT_REACT` (0.1 s) in with a dash along his route, on the `release` share of windups. Rules and
  numbers: [defense](defense.md#press-and-jam-35).
  The bot QB (#803, `ai_passing.gd`) skips a receiver a jam landed on this play (`Athlete.jammed`) while he is
  stumbling and until `AI_QB_JAM_DELAY` (0.3 s) past the read, while the QB can still wait; clean receivers keep their timing.
- **Jumping a high pass (#435):** a bot defender jumps when a forward pass, `JUMP_TIME / 2` (0.3 s) from now, will be
  above a standing catch (`CATCH_MAX_HEIGHT` 2.6 yd) but under his jump's reach (+`JUMP_HEIGHT` 0.9 yd) and within
  `CATCH_RADIUS + CONTEST_MARGIN` of where his current velocity carries him, so he tops out as the ball arrives: a DL
  bats a throw over his head, an LB/CB picks a lob before turning to chase it. Bot receivers don't jump: a ball that high
  over a receiver is meant for someone deeper. No jumps for kicks (their catch ignores the jump), in Chaosball (walls
  bend the ball's path), or before the ball is catchable (`MIN_PASS_TRAVEL` from the throw).
- **Reaching on a contested pass (#823, `src/sim/ai_reach.gd`):** bots hold the human's reach input (#821), so
  `World` applies the same +`CATCH_REACH_BONUS` (0.5 yd) and 80 % run speed. A bot reaches when a spot on the
  ball's path in the next `LEAD` (0.3 s) is contested: a receiver and a defender can both get a reaching hand on it
  at that moment (1.7 yd; 2.05 yd for a defender, with `CONTEST_MARGIN`), projected from their full-speed run.
  Only the bots whose automatic 1.2 yd won't get to it reach: one already on track keeps his speed, since the QB's
  lead counts on it. A defender reaches only facing the throw; with his back to it he plays the receiver's hands.
  No reach for kicks, in Chaosball or in practice: `main.gd` sets `AI.reach_enabled` where a human can reach,
  which includes online matches since #822 (the host's bots). Impact on all-bot play (2026-12-23, WSL headless): the
  same snap with bot reach off and on, 3v3/5v5/7v7 x Easy/Normal/Hard, 60 snaps each: bots reached on 337 of 540 and
  2 outcomes moved (a 3v3 breakup became a catch, another an interception). Whole 12-min Normal games
  (`bot_stats.gd --reach=0|1`, 6 per row): 70.6 / 73.9 % completions, 43 / 39 INT, 10.56 / 10.61 yd/play, inside
  game-to-game noise. The reach matters most against a human, whose ball a bot now contests 0.5 yd further out.

### Difficulty (#264)
- **Where:** a **Bot level** row (Easy / Normal / Hard) on the menu's *Vs bots* screen and under *Private match*
  on the *Online* screen (`src/ui/difficulty_picker.gd`). The pick is saved (`bot_difficulty` in settings), the home
  PLAY button uses it for vs-bots modes, and it reaches the match as the `difficulty` launch option, also a CLI flag:
  `--difficulty=easy|normal|hard`. `main.configure` hands it to `AI.set_difficulty`. Queue (matchmade) matches stay Normal.
- **Host-side only.** Bots run on the host, so clients never see the level and the wire is unchanged (no `Protocol.VERSION` bump).
  Every bot in the match plays at the level, teammates of humans included.
- **Normal keeps the pre-#264 knob values** (every #264 knob reads the old constant; Normal never jams, #35, and its
  `release` only answers a human's jam). `AI.profiles` holds one profile per team,
  so tests can put two levels on the field. Profiles live in `src/sim/bot_difficulty.gd`:

| Knob | Easy | Normal | Hard | What it changes |
|---|---|---|---|---|
| `read_delay` (decision timing) | +0.5 s | 0 | −0.3 s | QB read time and `AI_QB_MAX_HOLD` |
| `throw_miss` (accuracy) | up to 2.5 yd | 0 | 0 | deterministic miss on the QB's lead spot (hashed from LOS + release time) |
| `pass_power` (accuracy) | 0.65 | 0.65 | 0.75 | bot pass velocity: less time for the defense to close |
| `curls_read` (zone read, #951, #988) | 1.5 s | 1.1 s | 1.25 s | how much earlier the QB starts his 7v7 Curls read against the built-in Cover 2 (Easy's +0.5 s `read_delay` takes half a second back) |
| `cover_reaction` / `cover_trail` (coverage) | 0.5 s / 1.8 yd | 0.25 / 0.8 | 0.1 / 0.3 | man coverage lag and cushion |
| `zone_squeeze` (coverage) | 0 | 0 | 0.2 | zone landmark shaded 20 % toward the nearest receiver within 8 yd |
| `chasers` (coverage) | 1 | 2 | 2 | defenders per side who break on a thrown ball |
| `moves` (carrier, #208) | 0.5 | 1 | 1.5 | scales how often a bot carrier spins or dashes away from a dive |
| `mirror_delay` / `mirror_miss` (linemen, #838) | 0.18 s / 40% | 0.12 s / 25% | 0.08 s / 10% | reaction time and miss chance when a rusher jukes in a grab |
| `juke_rate` (rushers, #839) | 35% | 55% | 75% | share of 0.3 s beats an engaged bot rusher jukes on (after his first contact) |
| `read_memory` (linemen's reads, #902) | 2 | 4 | 4 | how many of your last contact reads a bot lineman weighs toward their counters: after four dips in a row he goes HIGH over the next one 1 in 7 (Easy) or 1 in 4 (Normal) |
| `read_lean` (linemen's reads, #952) | 0 | 0 | 12 | extra weight toward the counters of a habit (a LOW, HIGH or side in 3 of your last 4 reads; MID never counts): after four dips Hard goes HIGH over the next one 16 times in 28 |
| `jam` (press, #35) | 0 | 0 | 0.15 | share of plays a bot CB jams a receiver at the line |
| `release` (press, #35) | 0 | 0.5 | 0.75 | share of jam windups a bot receiver dashes through |
| `kick_block` (kick blocks, #914) | 1 % | 2 % | 3 % | share of punts and field goals a bot defense goes for the block on (new: Normal blocked none before) |

- Bot linemen's opening contact reads (#840: straight until they have seen your reads, then leaning to the counters)
  scale with the level through `read_memory` above (#902): Easy barely adapts. Hard also answers a habit through
  `read_lean` (#952) and otherwise reads as Normal does: a lean on every read lost bot-vs-bot, since bots mostly play
  straight, while one on habits only took the 7v7 series' Hard v Normal from 10-8 (+3) to 11-8 (+9) and Hard v Easy
  from 18-5 (+69) to 18-5 (+72) (numbers and what was tried: [line-play.md](line-play.md#design-decisions)).
  Rules: [line-play.md](line-play.md#contact-read-518).
- **Measured** (`tests/test_bot_difficulty.gd`, 7v7 drive shootouts from 8 spots between midfield and the opponent 22,
  each side driving once per spot; 2026-11-29): Hard v Easy 6-1 (+18 pts), Hard v Normal 3-0 (+9), Normal v Easy 3-0 (+9).
  With #208's carrier moves, from 16 spots (midfield to the opponent 20, every 2 yd; 2026-12-04): Hard v Easy 6-2 (+21),
  Hard v Normal 8-3 (+27), Normal v Easy 6-2 (+15). Without moves the same 16 spots gave 8-3 (+21), 6-4 (+3), 5-4 (−6).
  A per-snap probe while tuning (60 pass snaps each, value = yards, TD 25, turnover −15) had Normal v Normal at 1.9,
  Easy offense v Normal about 0.7 (9 INTs), Normal offense v Easy defense about 5, Normal offense v Hard defense about 1.
- The 7v7 difficulty test now runs 32 paired shootouts per matchup (#720). Each of the 16 spots is played
  with the default opening and with another point in the bot play rotation. Both profiles get the same
  opening on offense. Varying the opening puts more of the playbook under test. On 2026-12-13 (Linux,
  Godot 4.3 headless), Hard v Easy went 17–3 (+72), Hard v Normal 14–5 (+48), and Normal v Easy 12–5 (+36).
  Every ordering still held when any one situation was dropped from all three matchups.
- **Where Hard's edge went and came back (#951).** The same series (WSL, Godot 4.3 headless) on every merge since
  that run that touched `src/sim`: Hard v Normal stayed 14-3 to 14-5 (+42 to +54) through #840's contact reads and fell
  at #839's rusher jukes (`00b4591f`): 14-4 (+48) to 10-8 (+3); #952's lean made it 11-8 (+9) and #938's OL in the
  pass's flight 13-7 (+24, `7800dc3e`). Jukes send a rusher across his blocker instead of at the QB, so bot QBs are
  pressured less: in the 32 Hard-offense drives against Normal, throws with a rusher inside 3 yd fell from 16 to 5 when
  Normal's rushers juke. Those quick throws had bailed the QB out of 7v7 Curls against Cover 2, where a throw at the
  read time lands on the flat defender (before #951 no level completed one there; Easy and Normal did not until #988): with the jukes, 9 of Hard's 13 picks
  were curls into Cover 2. Turning every level's jukes off gave back 14-5 (+42). Hard's `curls_read` throws the curl
  before that defender settles. On 2026-12-30 (`7800dc3e` against #951): Hard v Easy 17-6 (+63) to 19-6
  (+66), Hard v Normal 13-7 (+24) to 17-5 (+54); Normal v Easy stays 13-9 (+21), shootout for shootout.
- **Easy and Normal Curls reads (#988).** On 2027-01-02 (`57315746` against #988, WSL, Godot 4.3 headless): Hard v Easy
  19-6 (+66) to 18-6 (+60), Hard v Normal 17-5 (+54) to 15-6 (+42), Normal v Easy 13-9 (+21) to 18-6 (+48).
- Hard's edge comes mostly from offense at 5v5 and 3v3: `zone_squeeze` barely moves those fields (#490 notes a 3v3 bot INT problem).

### Chaosball
- A carrier passes to the most open teammate when an opponent is within `AI_CHAOS_PRESSURE` (3.5 yd) or the pass clock
  has less than `AI_PASS_CLOCK_MARGIN` (1.2 s) left. See [chaosball.md](chaosball.md).

## Design decisions
- **Hard's Curls read against Cover 2 (#951).** Hard's edge comes back through the QB, not the line. In
  the 7v7 series on `7800dc3e`, Normal's jukes cost Hard's offense 33 points (126 with them off, 93 on) while
  Hard's own juke rate barely moved Normal's offense, and the points went on curls picked at the read time.
  In 20 single Curls snaps against a Normal Cover 2, Hard went from 0 catches and 18 picks to 16 catches and
  1 pick at 1.25 s (1.0 s: 11 / 2; 1.5 s: 20 / 0); `tests/test_7v7_curls.gd` (Hard v Hard) goes from 0 / 0
  to 15 / 2. Series Hard v Normal by advance: 0.75 s 14-7 (+30), 1.0 s 15-6 (+39), 1.1 s 16-5 (+48),
  1.25 s 17-5 (+54), 1.4 s 17-5 (+54), 1.5 s 16-7 (+42); Hard v Easy stayed +63 to +72. 1.25 s sits in the
  middle of that plateau; Hard's offense scores 123 again. 12-minute all-bot games (`tools/bot_stats.gd`, both
  kickoffs, 2026-12-30) at Easy and Normal, and at Hard in 5v5, match `7800dc3e` byte for byte; Hard v Hard
  7v7 went from 74 catches, 27 picks and 104 points to 86, 25 and 127.
  What didn't work, on `a4a0c487` (Hard v Normal +9 there): Hard's `juke_rate` at 0 / 35 / 55 gave −3 / +15 / +6;
  Hard blocker mirrors at Normal's or Easy's values, never or always gave +9 to +15; Hard `read_delay` −0.2
  to −0.8 gave 0 to +18 and cost Hard v Easy up to 57 points; `pass_power` 0.85 gave +15. On `7800dc3e`
  (+24): ranking clear early lanes, or whole-arc lanes, on every Hard 7v7 read gave +21 to +30; the early-lane one left
  Hard's picks at 13, because the flat defender breaks on the ball after the release.
- **Easy and Normal Curls reads (#988).** At their usual read Normal threw 12 picks and no catch in the 20-spot
  `tests/test_7v7_curls.gd` sample, Easy 1 pick and no catch. The sample (both teams at the level; catches / picks)
  by `curls_read`, 2027-01-02 on `57315746`:

  | `curls_read` | 0 | 0.5 | 0.75 | 1.0 | **1.1** | 1.25 | 1.5 | 1.75 | 2.0 | 2.5 |
  |---|---|---|---|---|---|---|---|---|---|---|
  | Normal | 0 / 12 | 0 / 7 | 1 / 7 | 6 / 4 | **8 / 1** | 13 / 1 | 18 / 0 | 20 / 0 | | |
  | Easy | 0 / 1 | 0 / 4 | | 1 / 6 | | 0 / 7 | **6 / 2** | 11 / 2 | 15 / 2 | 19 / 1 |

  Series by Normal's value: Hard v Normal 0.75 s 16-5 (+51), 1.0 s 15-5 (+45), 1.1 s 15-6 (+42), 1.25 s 15-6 (+45);
  Normal v Easy 18-6 (+48) at 1.0 and 1.1 s, 18-4 (+60) at 1.25 s. Easy's value barely moves its own series (Hard v
  Easy +66 at 0, +63 at 1.0, +60 at 1.5, +51 at 1.75). Normal 1.1 s completes more curls than it throws picks and
  keeps Hard winning 2.5 times as often. Normal 1.25 s ties Normal v Easy with Hard v Easy (+60 each) and breaks the
  margin ordering. Easy needs a late read to stay forgiving: 1.0 to 1.25 s throws more picks than Easy's usual read
  (6 or 7, not 1), and 1.5 s, the same moment in the play as Normal's read net of `read_delay`, is the first value
  that completes curls without them (6 / 2; Easy's 2.5 yd miss and single chaser keep it behind Normal).
- **7v7 Slants against Cover 3 (#755).** A timing-only advance cut picks but still missed most crossing
  receivers. A faster throw reaches the other side of the wide formation sooner. At the same 0.75 s
  advance and 0.95 power, ranking clear lanes raised Normal completions from 8 to 11 and cut picks
  from 3 to 0. The original 20-spot sample had zero Normal completions and 16 picks. Hard went from
  0 completions and 8 picks to 9 completions and 1 pick. Cover 2 and Easy keep their existing read.
- **5v5 Slants against Cover 3 (#767).** Using the same timing, power and flight projection as in
  7v7 raised Normal from 0 to 14 wide-receiver catches and Hard from 6 to 16 across the same 20 starting
  spots. Picks fell from 11 and 6 to 2 each. Advancing the read at the original pass power found six
  Normal completions. The faster pass and lane ranking put more throws through the early window.
- **Deep Shot timing and underneath coverage (#613).** Receiver separation by itself misses defenders
  in the lane. The first two thirds of the predicted flight can rule out a covered target while
  preserving the ordinary depth and separation ranking among clear targets. Extending the read to
  every defender's full sprint reach turned every sampled Deep Shot into a checkdown. The lane check
  alone left the interception counts unchanged. A slightly earlier read gives the QB a chance to
  throw before the coverage settles. The lane ranking stays limited to built-in zones. Advancing
  the read against Cover 1 cost completions in 5v5. In a headless Normal-bot Classic sample
  (Godot 4.3 on Linux, 2026-12-05), 20 Cover 2 third downs per size yielded 4 to 0 interceptions in
  5v5 and 5 to 2 in 7v7. The bots still attempted all 20 passes in each size, with
  17 and 4 targets at least 10 yd past the line, respectively.
- **5v5 Slants timing (#754).** Start the existing read earlier against Cover 2, keeping the
  separation threshold, pressure response, and max hold. Across 20 distinct spots, Normal
  completions rose from 0 to 12 and Hard completions from 5 to 20. Interceptions fell from 12
  and 4 to zero. Advancing by a full second helped Normal but sent Hard's faster ball into
  coverage on six throws. Easy keeps its previous release window and accuracy.
- **7v7 Deep Shot against Cover 1 (#756).** Starting the Normal QB's read 0.75 s earlier raised
  catches at least 10 yd downfield from 1 to 10 in the 20-spot sample. All 20 targets were at least
  10 yd past the line, and there were zero interceptions in either sample. More velocity at the
  old release time found at most one catch. Advancing 0.85 s took three of the 20 throws underneath.
- **Forced throws against tight man coverage (#772).** Hard man coverage (`cover_trail` 0.3,
  `cover_reaction` 0.1) keeps the defender about 1 yd behind a go route. A rusher forces the throw
  at 2.5 s, and the descending ball passes through the trailer's jump reach before it reaches the
  receiver at the landing spot. On 7v7 Deep Shot against Cover 1, Hard v Hard and Normal v Hard
  each threw 20 interceptions in 20 third-down spots. Checking the whole arc on forced throws
  sends the ball to the clear curl instead: Hard v Hard went to 20 short completions and no picks,
  and Normal v Hard to 20 incompletions and no picks. 5v5 Cover 1 had the same bug: Hard v Hard and
  Normal v Hard each went from 20 picks to 20 catches. 3v3 kept every result. Open-receiver reads are unchanged, so
  Normal v Normal (10 deep catches), Hard v Normal and every Cover 2 and Cover 3 pairing kept
  their results (2026-12-09, Godot 4.3 headless on Windows). What didn't work: leading a trailed
  receiver 1.5 to 4.5 yd further downfield fixed Hard at 3 yd or more but gave Normal v Normal
  6 or 7 picks. Holding the ball until `AI_QB_MAX_HOLD` only delayed the same pick. Ranking
  whole-arc lanes on every read cut Hard v Normal from 5 catches to 2.
- **7v7 Deep Shot against Cover 1 at the other levels (#785).** Easy v Easy and Normal v Hard completed
  0 of 20: the deep safety sits on the post's landing spot, breaks on the ball and bats every pass down.
  The read ranked by separation at release, and the #772 clear-arc fallback modelled the safety at his
  current (zero) velocity, so both picked the post. Ranking receivers the safety beats to the spot last,
  and skipping them in the fallback, sent Normal v Hard to the clear curl (0 → 20 catches). Easy also
  needed the #756 early read: at 2.5 s both safeties and the man defenders have closed every route.
  Results (catch / INT / inc): Easy v Easy 0/0/20 → 10/1/9, Normal v Hard 0/0/20 → 20/0/0,
  Hard v Normal 5/0/15 → 15/0/5, Normal v Normal 10/0/10 → 11/0/9, Hard v Hard 20/0/0 unchanged;
  every 3v3, 5v5 and 7v7 Cover 2/3 pairing identical (2026-12-10, Godot 4.3 headless on Windows).
  What didn't work: the spot check alone gave Easy 4/1/15, the early read alone 4/3/13. Applying the
  spot check to every read (all sizes and coverages) sent every 5v5 and 7v7 zone Deep Shot underneath
  (0 deep catches) and raised 3v3 Easy Cover 1 picks from 0 to 11. Applying it to every forced fallback
  turned 5v5 Normal v Hard's 20 deep catches into 20 short ones.
- **3v3 crossings against Cover 1 (#761).** Mesh needs a faster pass while the shallow receiver
  has room. Higher power raised Normal Mesh from 0 to 9 completions and cut picks from 20 to 0.
  Slants needs longer to clear the man defender. The later read raised Normal Slants from 0 to 11
  completions, with picks down from 14 to 0. Each sample used 20 distinct starting spots. Advancing
  Slants by 0.35 s instead made all 20 throws interceptions.
- Bots obey the same skill rules as humans (no-sprint ball security), so they model good habits.
- The QB leads receivers along their route. A linear lead threw curls and outs to empty grass.
- **The 3v3 QB reads underneath coverage (#615).** `ai_passing.gd` predicts the closest point to
  each defender over the first two-thirds of the pass. A ball within jumping reach and intercept
  distance marks the lane as covered. The QB ranks open lanes first, then separation and depth.
  Extending the check across the whole arc treated the downfield defender and the underneath
  linebacker as equivalent reads. The early window lets the outside receiver contest the catch.
- **3v3 crossing timing (#614).** An early-flight lane check left Mesh and Slants outcomes unchanged.
  A quicker look against Cover 2 lets the pass reach the receiver before the underneath traffic.
  In a 2026-12-05 headless Normal-bot Classic sample on Linux, Mesh went from 0 completions and
  14 interceptions to 20 completions and zero interceptions. Slants went from 4 completions and
  16 interceptions to 11 completions and zero interceptions. Both kept 20 attempts. The same
  timing change hurt Cover 1 and Easy Slants, so the quicker read applies to Normal and Hard against Cover 2.
- Bot simulations found rule bugs: rushers batted every throw at release (fixed with `MIN_PASS_TRAVEL`), interceptions
  were too easy (now `INT_RADIUS` at closest approach), and man defenders walked through unreleased receivers.
- Play choice is deterministic (rotating `variant`), so bot games are reproducible.
- Difficulty (#264) changes how bots read and react, never their speed or the rules, and Normal uses the original difficulty values. Per-team profiles (not one global setting) let a test play Hard v Easy.
- Difficulty: what didn't work. A faster QB read alone barely helped the offense and −0.4 s hurt it in the
  per-snap probe: it throws before routes open, so Hard pairs a modest −0.3 s with more pass velocity. The man-coverage knobs do
  nothing against bot offenses on their own, because `DefensivePlaybook.suggest` only calls zones (they still matter on
  human-called man coverage), hence the zone knobs. `zone_squeeze` 0.3+ turned Hard into an interception machine
  (17 of 60 throws picked) and −0.3 for Easy made the defense better, not worse; `chasers` 3 and a shorter
  `AI_DIVE_RANGE` changed nothing measurable; a QB that weights depth less (0.1) or waits for more separation was noise.
  Whole timed games (150 s from the opening snap) were too noisy to order the levels in 8 games, so the test plays drive
  shootouts from fixed spots instead.
- Zone calls were added partly because deep passing was too easy against man-only bots.
- The bot hot route (#482) reads the alignment a human QB sees rather than `defense_call()`: peeking at the call would
  make bots read blitzes no human could. Built-in blitzes used to show no look at all; since #674 they walk the LB up.
- Bot reach (#823): what didn't work. Every bot within reach of a contested ball reaching (a receiver too, when
  his automatic catch would do) cost receivers the step the QB's lead counted on: 7v7 Hard Slants v Cover 3 went
  from 2 to 7 picks in 20. Calling any ball "contested" when a receiver and a defender could each touch it
  somewhere on its path, rather than at the same spot and moment, made underneath defenders bat passes flying past
  them to open receivers: 3v3 Cover 1 Mesh fell from 9 completions in 20 to 0. Letting a defender reach with his
  back to the throw put trailing man defenders' hands on balls over their shoulder: 7v7 Normal Deep Shot v Cover 1
  fell from 11 deep completions in 20 to 7, Normal v Hard Cover 1 threw 3 picks (ceiling 2). Projecting a reaching
  bot from his slowed run flipped the call every tick (reach, speed up, drop it, slow down), so the check
  projects his full-speed run.
- Bot offense jumps were tried in #435 and dropped: receivers under a deep ball jumped and caught throws meant for the
  deeper receiver, which turned `test_base_zone_reduces_deep_completions_per_snap` red (Cover 2 3 vs legacy 1).
  In 180 all-bot passing plays the defense-only rule jumped 17 times and left completions, interceptions and
  incompletions unchanged (88 / 25 / 67): it matters against throws over a defender who hasn't turned, mostly human ones.

## Code and tests
- `src/sim/ai.gd` — all bot inputs, play calling, QB reads, coverage.
  `src/sim/ai_steer.gd` — stateless steering it calls: arrive, pursue (and dive), spy, run the ball, escort, block (#410).
  `src/sim/ai_kick.gd` — punts, field goals and kickoffs: protection, the bot kick, coverage, returns, fair catch (#588).
  `src/sim/ai_kick_rush.gd` — bot rushers going for a blocked punt or field goal (#914).
  `src/sim/ai_hot_route.gd` — the bot QB's pre-snap blitz read and hot route (#482).
  `src/sim/ai_moves.gd` — the bot carrier's spin and dash, and a trailing bot team's late timeout (#208).
  `src/sim/ai_reach.gd` — the bot reach on a contested pass (#823).
  `src/sim/ai_line.gd`, `src/sim/ai_line_reads.gd`, `src/sim/ai_line_jukes.gd` — bot linemen's mirrors (#838), opening
  reads (#840) and rusher jukes (#839); tests `tests/test_bot_line_mirror.gd`, `tests/test_bot_line_reads.gd`,
  `tests/test_bot_line_jukes.gd`.
- `src/sim/defensive_playbook.gd` — call catalog and `suggest`.
- `src/sim/world.gd` — `man_assignments`, `defense_assignment`, `protection_target`, `run_block_assignments`.
- `src/sim/roster.gd` — slot ownership; `src/game/main.gd` — `_step_authoritative` (snap delay, AI tick).
- `src/sim/bot_difficulty.gd` — difficulty profiles; `src/ui/difficulty_picker.gd` — the menu's Bot level row.
- `tools/bot_stats.gd`, `tools/play_stats.gd` — all-bot outcome stats. `bot_stats.gd -- --minutes=12 --size=5 --level=hard
  --jam=1 --release=0` sets the field, the level and the press knobs (#35), `--reach=0` turns bot reach off (#823), and it prints a `RAW` line of counts to sum across runs
  (blocks, sacks and pancakes too; the `events` line has the contact-read mix as `read_TIE`, `read_BEAT`…, #840).
- Tests: `tests/test_bot_difficulty.gd` (profiles, Normal bit-identical, win-rate ordering; Hard wins at least twice as often as Normal, #951),
  `tests/test_7v7_curls.gd` (each level's `curls_read` against Cover 2: catches without the picks, Hard > Normal > Easy, #951, #988),
  `tests/flow/segments/bot_difficulty.gd` (menu pick → launch → Hard bots in a real match), `tests/visual/bot_difficulty_test.gd`
  (`bots-difficulty-hard`, `host-difficulty-hard`), `tests/test_bots.gd` (incl. a full all-bot game; `test_bot_jumps_to_contest_a_high_pass`,
  `test_bot_skips_jumps_it_does_not_need`), `tests/visual/bot_jump_contest_test.gd` (`bot-jump-contest`), `tests/test_bot_reach.gd` (when bots reach, reach on/off comparisons, an all-bot game), `tests/visual/bot_reach_contest_test.gd` (`bot-reach-contest`), `tests/test_defensive_playbook.gd`, `tests/test_run_game.gd`,
  `tests/test_bot_hot_routes.gd` (blitz look or built-in blitz call → one hot route, base look → none), `tests/visual/bot_hot_route_test.gd` (`bot-hot-route-receiver`),
  `tests/test_chaos_scoring.gd` (`test_ai_passes_before_clock`), `tests/test_match_sizes.gd` (3v3/5v5 bot games),
  `tests/test_bot_kick_block.gd` (the block call, dash, dive and sweep, #914), `tests/visual/bot_kick_block_test.gd` (`bot-kick-block`),
  `tests/test_bot_moves.gd` (each move rule, yards against empty meters, all-bot games that spin, dash and call a late
  timeout), `tests/visual/bot_moves_test.gd` (`bot-carrier-spin`, `bot-late-timeout`).

## Open issues
- #772 Hard Deep Shot against 7v7 Cover 1
- #14 C32 Co-op vs bots playlist + bot difficulty
