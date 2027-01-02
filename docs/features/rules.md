# Rules (classic)

Feature-level doc: how this works for players **today** on `main`. Open work: GitHub issues labelled `area:rules` (listed below).

## Summary
Classic Crater Bowl is two-way football with four downs to gain 10 yards, a PAT kick or 2-point scrimmage try,
and four timed quarters (2:30 each by default; #130). Kickoffs, punts and field goals are live kicking plays ([kicking.md](kicking.md)). Fields shrink with match size so 3v3 and 5v5 use the same rules engine as 7v7.
Chaosball changes most of this: see [chaosball.md](chaosball.md).

## How it plays

### Match sizes and field scaling (`src/sim/match_config.gd`, `src/sim/roster.gd`)
| Size | Slots per team (offense/defense) | Field (length × width) | End zones | Kickoff touchback | Timeouts per half |
|---|---|---|---|---|---|
| 3v3 | QB/LB, WR/CB, WR/CB | 60 × 30 | 8 yd | own 15 | 2 (`SMALL_MATCH_TIMEOUTS`) |
| 5v5 | + RB/S, C/DL | 80 × 40 | 10 yd | own 20 | 3 (`TIMEOUTS_PER_HALF`) |
| 7v7 | + OL/DL, OL/S | 100 × 53.33 | 10 yd | own 25 | 3 |

- Every athlete plays both ways; roles swap on change of possession. Formation x offsets scale with field width.
- 3v3 has no center: the QB holds the ball pre-snap and Space goes straight to a live play.
- **Throw clock** (#956, #963): when nothing rushes, an idle QB would hold a live play (and the match) forever. 3v3
  has no linemen, so against a zone nobody rushes; in 5v5/7v7 a custom defense with no rush job or an AFK human DL
  sends nobody. A QB who has held the ball behind the line for `THROW_CLOCK` (3v3, 6 s) or `THROW_CLOCK_RUSH`
  (5v5/7v7, 12 s, counted from when the snap reaches him) is sacked where he stands: a tackle with no tackler, spotted,
  timed and scored like any sack (the down is spent; in his own end zone it's a safety). In its last 3 s the
  status pill counts it down (`THROW CLOCK 2.4`); a throw, a handoff or carrying it past the line stops it. 5v5/7v7's
  limit sits well past any all-bot dropback (a bot QB throws by about 3.7 s and the rush gets there long before),
  so all-bot play never sees it. Kick plays, Chaosball (its own pass clock) and free practice have none.
- The first down (10 yd) and the try distances (3 and 10 yd) do **not** scale with field size.
- Unknown sizes fall back to 7v7. Host picks 3/5/7 in the private lobby; offline via "Play vs bots".

### Downs and spotting (`src/sim/downs.gd`, `src/sim/match.gd`)
- 1st & 10 from the spot; "& Goal" when the line to gain would reach the goal line.
- The ball is spotted where the carrier is at the whistle (tackle or stepping out of bounds), clamped to
  the 1 and the opponent's 1. An incompletion returns to the line of scrimmage.
- **Forward progress** (#98): a tackle is spotted at the furthest point the carrier reached
  while in contact with an opponent (within 1.0 yd, window held 0.3 s after contact breaks), but only
  as far as opposing bodies actually pushed him back. Driven back = credited; retreating on your own
  (a QB drifting back with a rusher on him) = spotted where you are. The dead carrier is moved to the
  spot, and the overlay shows "FORWARD PROGRESS +N YD" when it gives back 0.5 yd or more. Touchdowns
  are unchanged. Numbers: `CONTACT_REACH`, `FORWARD_PROGRESS_GRACE`, `FORWARD_PROGRESS_BANNER` in
  `src/sim/tuning.gd`.
- **Driven out of bounds** (#103): the same forward-progress rule applies when the carrier goes out of
  bounds while the contact window is open. The spot moves forward to his forward progress, x stays where he
  crossed the sideline, and the same banner shows. Stepping out untouched, or after the window has closed
  (contact broke more than 0.3 s before), is spotted where he crossed. A carrier met in the field of play and
  driven back through his own end zone and out is spotted at his forward progress, so it's not a safety.
- Four downs; failing on 4th is a turnover on downs, new offense at the mirrored spot (`goal − spot`).
- **Deep QB dropbacks** (#252): the ball-carrying offense QB has full movement speed up to 14 yards behind the
  line of scrimmage. Speed tapers to 65% at 20 yards and stays there at greater depths. Climbing back toward the line
  restores speed. The limit covers normal movement, dashes, spins and dives before a forward pass. It applies on live
  Classic scrimmage plays and excludes kick plays, Chaosball and free practice.
- Snap: Space by any offensive human. If nobody snaps, the play clock auto-snaps. It defaults to 20 s (`Clock.PLAY_CLOCK`), and a hosted debug match can set every countdown with `--playclock=N` (#167).
- **One play clock** (#136): the scorebug's `PLAY :NN` is the countdown the snap obeys. A bot-run offense's play clock
  is its huddle (`HUDDLE_SECONDS` 5 s, kickoffs `AI_SNAP_DELAY` 2.5 s) and the bots snap or kick when it reads 0;
  a human offense gets the full 20 s and may snap any time before. An unattended kickoff gets the default kick
  (`KICKOFF_DEFAULT_POWER`) at 0. The play clock is hidden and doesn't run while it governs no snap: live and dead
  balls, the coin toss (its own `TOSS_WINDOW`) and its cutscene's fade back (`TOSS_OUTRO`, #129), FINAL. A timeout or the one-minute warning restarts it (a fresh huddle
  for bots). Clients show the same value: it is computed by `Match.play_clock_shown()` from snapshot state only.
- Next play starts `NEXT_PLAY_DELAY` (2.0 s) after the whistle; Enter skips the wait (offline or host only; it was R before #138).
- **Hurry-up preset** (#152, `src/sim/hurry_up.gd`): a private Classic host can press **U** in the lobby
  ([online](online.md#private-lobby-in-the-match-scene-text-hud)). Off by default. With it on, an **ordinary
  in-bounds dead ball** lines the next down up after `HURRY_UP_NEXT_PLAY_DELAY` (1.0 s) with a
  `HURRY_UP_PLAY_CLOCK` (12 s) play clock, so the scorebug reads `PLAY :12`. An ordinary dead ball is the offense's
  own runner tackled in bounds on a scrimmage down (a kneel counts). Everything else keeps the 2.0 s wait and the
  full play clock: an incompletion, out of bounds, a score or try, a change of possession (takeaway, turnover on downs,
  kick), an accepted flag, a period end, and a timeout or the one-minute warning at the dead ball. A timeout on a
  hurried down restarts the full 20 s as usual. The huddle and the play-call menu are unchanged: the new down,
  the menu and the 12 s come up together, and a pick plus the jog to the line takes about 4 s.
  A bot offense keeps its 5 s huddle (`HUDDLE_SECONDS`), so only the wait shrinks for it. The clock still auto-snaps at 0.
  The preset carries into a rematch.

### Penalties (`src/sim/penalties.gd`)
- **Flag pipeline** (#253): a foul is recorded during the down as one record (`Penalties.make`: type, team, side,
  spot, yards, replay or loss of down, player). `World.throw_flag` stores it in `World.flags` and emits `"flag"`;
  the HUD shows **FLAG** at once and the play goes on. At the dead ball `Match.next_play` sends the first flag
  through `Penalties.enforce`, the one enforcement path, and emits `"penalty"` with the ruling line.
- **The defense keeps a better result** (`Penalties.defense_declines`): an interception or lost fumble (including a
  return touchdown), a safety, a failed try or a turnover on downs stands, and the flag is declined. Otherwise the
  penalty is enforced and the play's result is wiped, touchdowns included.
- **Distance penalties:** yardage is measured from the previous spot (the line of scrimmage). An offensive foul moves the
  ball back, a defensive one forward. When the yardage is more than half the distance to the goal line it's walking
  toward, the ball goes **half the distance** instead. Spots clamp to the 1 like every other spot. The down is replayed
  (or spent, for loss-of-down fouls) with the line to gain unchanged; a 2-point try is replayed from further back. The
  clock stops.
- **HUD:** a yellow line above the scorebug shows the flag (`FLAG · ILLEGAL MAN DOWNFIELD · OFFENSE`) and then the
  ruling (`… · 10 YD · REPLAY 2ND DOWN`, `… · 6 YD, HALF THE DISTANCE · …`, or `… · DECLINED`) until the next snap.
- **Illegal man downfield** (blocking zone, #253): at a forward pass, an offensive **C or OL** more than
  `BLOCK_ZONE_DEPTH` (5 yd) past the line costs `BLOCK_ZONE_PENALTY_YARDS` (10 yd), replay the down. Exactly 5 yd is
  legal. QB, RB and WR are eligible and may be anywhere. These are the same roles the catch resolver excludes
  (`World.is_eligible_receiver`), so 3v3, which has no linemen, never draws the flag.
  - Only the throw moment counts. A lineman who releases downfield after the ball is out is legal; one who crossed
    before it is not.
  - A pass landing at or behind the line (a screen) is exempt.
  - The zone lifts once the ball has been carried past the line (a run). This also ends
    [passing eligibility](offense.md#passing) for the down (#312). A handoff behind the line keeps the zone active,
    so a halfback pass with a lineman downfield is still a foul. Kick plays, Chaosball and free practice have no zone.
  - Bot linemen respect the zone ([line-play.md](line-play.md#blocking-zone-253)).
- **Intentional grounding (#254):** on a Classic scrimmage throw, an active, unengaged defender within 2.5 yd of
  the passer forces a throw toward an eligible teammate. The teammate's current position or its projection to the
  catch point must be within 5 yd of that point. Grounding spends the down at the release spot, clamped to the 1.
  On fourth down the defense gets the better turnover spot. Chaosball, free practice and called kick plays use their
  existing rules. Bot QBs run the same check (`World.would_ground`) before they throw and hold the ball instead (#967).
- Offsides and false starts stay impossible by construction (the pre-snap neutral-zone clamp); that's the documented
  default on #7.

### Scoring and tries
| Event | Points | Then |
|---|---|---|
| Touchdown (carrier in bounds in the scoring end zone) | 6 (`TD_POINTS`) | scoring team attempts a try |
| Try for 1 (PAT kick from the 15, see [kicking.md](kicking.md)) | 1 | kickoff to the other team |
| Try for 2 (scrimmage snap from the 10) | 2 | kickoff to the other team |
| Field goal (see [kicking.md](kicking.md)) | 3 | kickoff to the other team |
| Safety (offense's own carrier downed or out behind its goal line) | 2 to the defense (`SAFETY_POINTS`) | the defense receives |

- During try pre-snap the offense presses **1** for the PAT kick or **2** for the scrimmage try (gamepad D-pad left/right).
  The PAT is the default. The two-point try scores when the trying team reaches the end zone, and both tries are untimed.
- A defensive touchdown (return of an INT or fumble) scores 6 for the defense, which then attempts the try.
  The returner is credited with INT or fumble return yards from the takeaway spot ([progression.md](progression.md#stats-srcsimstatsgd)).

### Turnovers
- **Interception:** a defender squarely at the ball (`INT_RADIUS` 0.6 yd) with no offensive receiver in reach.
  Within normal reach (`CATCH_RADIUS` 1.2 yd) he only breaks it up; a contested ball (defender within
  `CONTEST_MARGIN` 0.35 yd of the receiver's distance) is a breakup. The play stays live for the return.
- **Fumbles:** a dive tackle can strip the carrier. The chance is a hit-quality outcome
  (`tackling.gd` `fumble_risk`, numbers in `tuning.gd`): a base `FUMBLE_HIT_RISK` (8%) times force² (closing speed along the
  contact normal over `DIVE_SPEED + SPRINT_SPEED`), so even a fresh carrier can lose it on a big hit; plus a rear term
  that scales from 0 at `FUMBLE_BEHIND_DOT` to `FUMBLE_REAR` (25%) for a hit squarely from behind, or
  `FUMBLE_REAR_SPRINT` (97%) if the carrier was sprinting. "From behind" means the diver faces the same way as
  the carrier and also as a backpedaling carrier would (eyes upfield, `tackling.gd` `_is_strip`). For a carrier moving
  upfield or across the two agree; one moving back toward his own goal could be backpedaling or turned and
  running, so he gets no rear term: a QB retreating from the rusher in front of him is hit head on, not from
  behind (#119; his travel facing alone made it a rear strip; `Protocol.VERSION` 27 → 28). Fatigue below 84% stamina multiplies the whole chance, up to
  ×(1 + `FUMBLE_FATIGUE_GAIN`) when exhausted; capped at `FUMBLE_MAX_RISK`. The roll is a deterministic hash of the athletes, play tick and impact counter. The ball bounces and rolls
  (`LOOSE_FRICTION`, `LOOSE_BOUNCE`); the nearest standing player within `RECOVER_RADIUS` (0.8 yd) of a low ball recovers.
  A loose ball out of bounds is dead where it crossed and stays with the team that last had it.
- After a takeaway the new offense starts at the mirrored spot; downed in its own end zone = touchback at the kickoff spot.

### Clock (`src/sim/clock.gd`)
- Every match plays four quarters, **Q1-Q4** (#130). Quarters are 2:30 by default (`QUARTER_LENGTH`), so a game
  runs the same 10 minutes the old two 5:00 halves did. In a private lobby the host presses **H** to cycle the
  quarter length: 1, 2, 2.5 or 3 minutes. There is no halves format. Everyone sees the length in the lobby and the
  quarter and time remaining on the scorebug, the Tab scoreboard, the stadium screens and replay labels.
- The game clock runs during live plays. It **keeps running between plays** only after an in-bounds tackle by the
  original offense short of the line to gain, before 4th down, with no change of possession. Incompletions,
  sideline stops, first downs, scores, turnovers and tries stop it.
- **One-minute warning** once per half, in Q2 and Q4. A live play finishes first. A crossing
  between plays stops the clock at 1:00.
- **Timeouts:** T, outside live play, by either team; the scorebug shows a lit (available) or hollow (used) bar per timeout (#133). Resets the play clock if pre-snap. A bot team trailing in the last minute of a half calls its own when the clock runs (#208, [bots.md](bots.md#pre-snap-and-play-calling)).
  Counts reset at halftime. Gamepad: RB + D-pad up (#207).
- **Spike and kneel** (#91, `src/sim/clock_plays.gd`): pre-snap clock plays for the offense's QB on a scrimmage
  down (never a try, a punt / field-goal call, a kickoff or Chaosball). **L spikes**: the ball is snapped and thrown
  into the turf at the line, an incomplete pass, so the down is used, the spot stays and the clock stops.
  **N kneels**: the QB takes the snap and goes down 1 yd behind the line, an in-bounds tackle, so the clock keeps
  running between plays under the rule above (a 4th-down kneel short of the line is a turnover on downs). Both
  snap from the huddle like Space and skip a motion man's jog. The dead-ball line reads `SPIKE` / `KNEEL` (not
  `INCOMPLETE` / `SACK`), and in the last minute of a half (`Clock.half_remaining() <= 60`) the QB's status line
  shows `L SPIKE · N KNEEL` with his bound keys. Both keys are rebindable (Settings; listed under Pause → Controls →
  More → Clock plays). On a pad they are LB + D-pad left / right, and the prompt names them (#697,
  `docs/CONTROLS.md`). Matches only, not practice.
- A period can end between snaps when the running clock hits 0:00. A play in progress at 0:00 finishes, and a touchdown on it still gets its try.
- At the end of Q1 and Q3, the next period starts with the same possession, down, spot and remaining timeouts.
- The coin toss winner chooses to receive or kick the opening kickoff. At halftime after Q2, the other team receives.
- After Q4 the higher score wins. A tie goes to overtime (below).
- **Mercy rule (#90):** press **R** in a private Classic or Chaosball lobby to turn it on. With the
  rule on, a lead of 28 or more ends the match after a score resolves. A Classic touchdown still
  gets its conversion attempt, and the next kickoff is skipped if the lead is still 28 or more.
  The scorebug and final summary show `MERCY RULE`. The rule defaults to off and carries into a
  rematch.
- **Switching ends** (#89): teams switch the goal they attack every period, after Q1, Q2 and Q3 (Q2 -> Q3 is
  halftime). Possession, spot, down and line to gain carry over unchanged. Because the view is
  offense-relative, the switch shows on the field: the end zone behind the offense is painted and named for the end
  it defends this period (HELIOS defends the HELIOS end in odd periods), and a **SWITCH ENDS** banner shows at each
  period change. The paint also follows possession within a period (#93).

### Overtime (#16)
- A game tied at the end of Q4 plays **one sudden-death overtime period** (`Clock.OVERTIME_QUARTER`, quarter 5),
  the same length as a quarter. Teams switch ends for it (it is played in the Q1 orientation) and each gets a fresh
  set of timeouts (the per-half count). There is no one-minute warning in OT.
- OT opens with a kickoff to the team that **kicked the opening kickoff** (normally the coin-toss loser). There is
  no second coin toss. In Chaosball that team just gets the ball at its own 25% line.
- **The first score of any kind ends the game**: touchdown (no try), field goal, safety, or a defensive or return
  touchdown. In Chaosball, the first touchdown.
- If OT runs out with no score, the tie stands. There is only one OT period.
- The scorebug, Tab board, stadium screens and replay labels read `OT m:ss`; an **OVERTIME / SUDDEN DEATH** banner
  marks the start, and a game decided in OT reads `FINAL/OT`.
- Every match size (3v3, 5v5, 7v7) and both rulesets use the same rule.

## Design decisions
- Offense-frame yards (0 = own goal line, `goal` = field length) keep every rule direction-free; the view mirrors the field.
- Switching ends is derived (`Match.defended_end(team)` from `Clock.period()`), not stored, so it needs no snapshot field
  and replays/clients agree automatically. Rotating the stadium 180° was rejected: the turf shader paints by world
  position and the stadium is symmetric, so re-tinting the end zones and swapping their names (`FieldArt.orient_ends`,
  change-driven from `presentation.gd`) is the whole cue.
- The scrimmage try reuses the regular downs engine. The PAT uses the field goal kick.
- Play-clock expiry auto-snaps, so an AFK player can't stall a lobby.
- The authoritative clock stores the configured countdown length so it carries through lobby start, each down and each period.
- One clock, not two (#136). Bots used to snap on a private timer (`AI._presnap_t`) while the scorebug counted a
  20 s clock they ignored, so you'd see `PLAY :16` (`:18` on a bot kickoff) as the ball went, and a bot kickoff after
  the coin toss went the instant the toss was chosen because that timer had run through the toss. Now the bots' huddle
  *is* the play clock (`Match.huddle` caps it, `Match.tick`'s snapper does the bots' snap, so kickoff depth still varies).
  Rejected: keeping both timers and only lining up their starts (still two sources that drift on timeouts, the warning
  and the toss); hiding the clock whenever bots have the ball (the defense loses the one cue for when the ball goes);
  a delay-of-game penalty at 0 (a later rules decision; auto-snap stays).
- The shown value is `ceil(play_clock - 1 ms)`: snapshots carry the clock as float32, and a plain `ceil` put the client
  one second behind the host at every whole-second boundary.
- Forward progress is the furthest point in contact, capped by how far opponents pushed the carrier. Whistling on
  first contact was rejected because it kills the contact game (spins, breaking a lean, the dive). The uncapped
  furthest point was rejected because a QB drifting back with a rusher on him would get the yards back on a sack.
- Out of bounds uses the tackle's forward-progress rule as is (#103): same contact window, same push cap, same
  numbers. Otherwise the defense gets a free shove-out: a carrier driven back three yards and out loses those yards,
  and the same hit followed by a dive keeps them. Rejected: spotting at the furthest in-bounds point whether or not
  he was touched (credits a carrier who backpedals out on his own), and a separate out-of-bounds window (a second
  rule to tune that could disagree with tackles).
- The dropback taper follows depth in offense-frame yards so both offenses have the same window to move in the pocket.
  A smooth ramp avoids a sudden speed change when crossing a yard line. The 65% floor gives the rush a closing advantage
  while keeping enough control to move sideways and climb back toward the line. Host and client derive the scale from
  the same movement step and existing snapshot fields.
- Fields scale with match size so 3v3 isn't played on a lonely 100-yard field.
- **Hurry-up is a playtest preset, not a new clock (#152).** It is one host switch over the two timings that set
  whistle-to-snap time: the dead-ball wait and the play clock. It only applies after an ordinary in-bounds dead ball
  because that is the down where the offense is already set to go again. Scores, possession changes, timeouts and
  the warning are the natural pauses, so they keep the normal timing. Incompletions and out of bounds also stop the
  game clock, so they read as stoppages and keep it too. The rule is judged on the host at the whistle from state it already has
  (last result, flags, kick, possession, timeouts). Clients get the clock in snapshots (#136), so the setting needs
  no snapshot field, only the lobby key (`Protocol.VERSION` 67). Rejected: shortening `HUDDLE_SECONDS` or the
  defense's `DEF_HUDDLE_TIME` (it would squeeze the play call, which the issue says to protect) and a separate
  hurry-up clock state (one more state for every client). Whether it stays depends on the playtest in #152.
- **The throw clock is a rule, not a bot blitz (#956).** An idle or griefing 3v3 QB held the first snap forever
  (the game clock sat at 0:00 and a period can't end during a live play), so no 3v3 match with an AFK QB finished.
  A rule ends the play whoever plays defense, idle humans included; having the bot LB blitz after a count would not,
  and would change every bot 3v3 play. 6 s is almost twice the bot QB's longest hold (`AI_QB_MAX_HOLD` 3.2 s plus
  the easy bot's 0.5 s), so all-bot 3v3 games are unchanged, and a 3v3 route is run out by then. It reuses
  Chaosball's `hold_t`, already in every snapshot, so the HUD count needs no new wire field. A throw-clock sack is
  credited to no defender.
- The clock once ran only during live plays, for predictable pacing. It now also runs after short in-bounds tackles
  so reaching the sideline matters. Timeouts reuse existing dead-ball phases instead of a separate timeout state,
  which would be one more state for every client.
- Quarters are a counter inside the halves, which stay the unit for rules. Reusing halftime at Q1 and Q3 would reset
  the drive and hand out extra timeouts, so those boundaries only reset the clock.
- **Quarters only** (#130, owner: "I don't like H1 is showing… we should have Q1/2/3/4"). `Clock.quarter` is the one
  source of truth and `half` is derived from it, so `label()` can only build `Q1`-`Q4`. Rejected: keeping halves as a
  hidden rules path that only *displays* quarters, because the shown time would not match the period (a 5:00 "Q1")
  and two rule sets would stay alive for one used format. Legacy inputs are normalized instead: a zero quarter
  length (the old halves marker) falls back to 2:30, a pre-quarters snapshot's half maps to Q1/Q3, and an old
  lobby's `"quarters": false` reads as quarters. 2.5 min was added to the quarter lengths so the default game keeps
  its 10 minutes; 2 (8 min) or 3 (12 min) would have changed pacing.
- **Grounding is judged at release (#254).** Use the actual throw trajectory in both aim modes and give moving
  receivers credit for their projected run. The passer learns about the foul immediately even if receivers later
  change direction. Grounding takes priority if the same throw also has an ineligible lineman downfield.
- **Pre-snap movement (#7).** Holding the offense in formation and stopping roaming defenders at the neutral zone
  gives immediate movement feedback and keeps the next snap moving without a penalty stoppage.
- **Penalties (#253).** The flag is thrown at the release and the play goes on; the penalty is enforced at the dead ball.
  Rejected: blowing the play dead at the throw (the defense loses its interception, and a ball dying in the air reads
  as a bug), and checking the zone every frame (it would flag legal run plays, where blocking downfield is the point).
  The defense's choice is automatic (it keeps a takeaway, safety, failed try or turnover on downs) because an
  accept/decline prompt would stall an arcade game. The HUD says DECLINED so nobody wonders where the flag went.
- A "blocker" is a C/OL by **position**, whether or not he's engaged. The issue says "a blocker more than 5 yards
  downfield", and position is what a player can see and control; whether he's engaged in a block flickers frame to
  frame. Eligibility matches the catch resolver (owner, #253).
- Flags and rulings travel on the existing reliable event channel (`"flag"` world event, `"penalty"` match event), so the
  snapshot (about 2 bytes under its MTU budget, #193) didn't grow. New event names changed the wire, so
  `Protocol.VERSION` went 3 → 4.
- Half the distance follows the real rule. Spots still clamp to the 1 (the downs engine never spots inside it), so a foul
  on the 2 walks back to the 1 and one on the 1 doesn't move.
- **Overtime is sudden death, one period (#16).** It is the one rule that works unchanged in every mode: Chaosball's
  "first touchdown wins" is the same rule, and all sizes already share the clock. It adds no snapshot field (OT is
  quarter 5 in the existing clock array), and one bounded period keeps the arcade 8-12 minute length. Rejected:
  college-style alternating possessions (fairest, but it needs a series-from-a-spot state, a possession counter, a
  different shape in Chaosball where a possession is one play, and the game length is unbounded) and NFL-style
  modified sudden death (an opening field goal gives the other team a possession: one more state and one more rule
  to learn). The OT kickoff goes to the opening kicker instead of a second coin toss, so there is no second toss
  cutscene and host and clients agree from state they already have. A tie after OT stands rather than playing more
  periods, so a lobby always finishes. The new match state bumped `Protocol.VERSION` to 20.
- The bots' end-of-half prevent defense (Deep Zone) keys off the time left in the **half**
  (`Clock.half_remaining()`), so it still comes at the end of Q2/Q4, not at the end of every quarter.
- The rear strip is near-certain so fumbles stay readable: don't sprint with a defender closing from behind.
- Fumbles are a hit-quality outcome rather than a fatigue special case (#99): fresh carriers have a small base chance
  that grows with hit speed, and a hit from behind raises it in proportion to the angle (sprinting or not), so a
  carrier jogging away from a pursuer is at risk too. Fatigue stays a multiplier, so tired carriers still fumble most.

## Code and tests
- `src/sim/match.gd` — series flow: scoring, tries, kickoffs, turnovers, safeties, halves, overtime, timeouts.
- `src/sim/downs.gd` — downs, line to gain, spot clamping, down & distance label.
- `src/sim/clock.gd` — game/play clock, quarters (Q1-Q4, then OT), one-minute warning, timeout counts.
- `src/sim/clock_plays.gd` — spike and kneel (#91): who may call them, the snap that ends at once, the HUD prompt.
- `src/sim/hurry_up.gd` — the hurry-up preset (#152): which dead balls hurry the next down, and its wait.
- `src/sim/world.gd` — whistles (`_whistle`), `_end_incomplete`; `tackling.gd` — tackles, fumbles, forward progress; `ball_flight.gd` — catches/interceptions and loose balls;
  the blocking zone (`blocking_zone_active`, `_check_blocking_zone`, `throw_flag`).
- `src/sim/penalties.gd` — flag records, `enforce` (the one enforcement path), the defense's option, ruling text.
- `src/sim/match_config.gd`, `src/sim/roster.gd`, `src/sim/field.gd` — sizes, slots, field geometry.
- `src/net/lobby.gd` (size and quarter-length settings), `src/net/protocol.gd` (period snapshots and host-validated `try`/`timeout` actions).
- Tests: `tests/test_downs.gd`, `tests/test_scoring.gd`, `tests/test_match.gd`, `tests/test_clock.gd`,
  `tests/test_turnovers.gd`, `tests/test_tackling.gd`, `tests/test_match_sizes.gd`, `tests/test_field.gd`, `tests/test_switch_ends.gd`, `tests/game_flow.gd`,
  `tests/test_lobby.gd`, `tests/test_protocol.gd`, `tests/test_play_clock.gd`, `tests/visual/switch_ends_test.gd`,
  `tests/visual/play_clock_test.gd`, `tests/visual/quarter_clock_test.gd` (scorebug, Tab board and stadium screens at Q1 2:30).
- `tests/test_penalties.gd` (flag, boundaries, eligibility, run/screen exemptions, enforcement, half the distance,
  declines, bot zone discipline), the `tests/game_flow.gd` blocking-zone step (frames 16400-16620) and
  `tests/visual/penalty_flag_test.gd` (the HUD ruling) cover penalties (#253).
- `tests/test_qb_dropback.gd`, `tests/visual/qb_dropback_test.gd` cover authoritative and predicted speed plus keyboard-driven dropbacks.
- Grounding (#254) is covered in `tests/test_penalties.gd`, the `intentional_grounding` flow segment,
  `tests/net_client.gd` and `tests/visual/intentional_grounding_test.gd`. These exercise pressure and
  receiver eligibility, enforcement at the release spot, the host's flag and the HUD ruling.
- Overtime (#16): `tests/test_overtime.gd` (tie -> OT at every size and ruleset, sudden-death TD/FG/safety/defensive
  TD, scoreless OT ends tied, no OT when not tied, snapshot), the `overtime` flow segment and
  `tests/visual/overtime_test.gd` (OVERTIME banner, `OT 2:00` and `FINAL/OT` scorebug).
- Hurry-up (#152): `tests/test_hurry_up.gd` (12 s and the short wait after an in-bounds tackle; normal after out of
  bounds, incompletions, scores, takeaways, turnover on downs, timeouts, the warning, flags and period ends; the lobby
  setting), the `hurry_up` flow segment (Space, F dive, pick a card, Space with time left), the `net_hurry_up_*`
  two-process case in `scripts/net_test.sh` and `tests/visual/hurry_up_test.gd` (`hurry-up-host-lobby`, `hurry-up-play-clock`).
- Spike and kneel (#91): `tests/test_clock_plays.gd` (down, spot, clock and who may call them, over the wire), the
  `spike_kneel` flow segment (L / N through the key handler) and `tests/visual/spike_kneel_test.gd` (the late-half
  prompt and the `SPIKE` dead-ball line).
- 3v3 throw clock (#956, `ball_flight.gd` `step_pass_clock`): `tests/test_throw_clock.gd` (the sack at 6 s, none in
  5v5/7v7 or past the line or after a throw, an idle-QB 3v3 match reaching FINAL), the `throw_clock` flow segment
  (Space, then the human QB holds) and `tests/visual/throw_clock_test.gd` (the count and the `SACK` line).
- `tests/test_ball_snap.gd` and `tests/test_presnap_roam.gd` cover the neutral-zone clamp and the
  offense holding its stance until the snap.

## Open issues
- #39 B08 Tuning data file editable without code
- #40 C25 Momentum / "on fire"
- #42 C27 Backyard rules / trick plays
- #192 Replays saved before #130 still label plays H1/H2
