# Defense

Feature-level doc: how this works for players **today** on `main`. Design/implementation detail: [architecture](../design/architecture.md). Open work: GitHub issues labelled `area:defense` (listed below).

## Summary
The defense picks one of nine calls (man, zone or blitz in base, goal-line or prevent shells) before the snap. The call
drives bot defenders' assignments and is drawn on the turf for your team only. Defenders line up locked in stance;
non-linemen double-tap Space to break stance and roam up to a visible barrier at the line of scrimmage. The offense
can't move at all before the snap. Tackling is in
[movement.md](movement.md); the pass rush is in [line-play.md](line-play.md).

## How it plays

### Calling a defense
- The play-call menu opens each play (**Q** toggles it), with **ALL / MAN / ZONE / BLITZ** tabs and a diagram card per
  call. Default calls: the nine below plus **Repeat last** (your team's
  previous call). Any defender can change the call during pre-snap; the host validates it. No defensive calls in Chaosball.
  Custom defensive playbooks (rush / man / zone / QB spy per player, DL included) are in [playbooks.md](playbooks.md).
- Each formation pre-selects `DefensivePlaybook.suggest()`:

| Situation | Suggested call |
|---|---|
| Within `DEFENSE_GOAL_LINE_RANGE` (5 yd) of the goal | Goal Line Zone |
| 3rd/4th down, `DEFENSE_PREVENT_DISTANCE` (15+) to go, `DEFENSE_PREVENT_TIME` (60 s) or less left | Deep Zone |
| Otherwise | Cover 2 |

| Call | Family | Shell |
|---|---|---|
| Cover 1 | man | base |
| Cover 2 | zone | base |
| Cover 3 | zone | base |
| Edge Blitz | blitz | base |
| Goal Line Man / Zone / Blitz | man / zone / blitz | goal line |
| Deep Man / Deep Zone | man / zone | prevent |

### Assignments (what bots do; humans are free)
- **DL:** always rush. On blitz calls the LB rushes too. Rushers chase the ball carrier.
- **Blitz look (#674):** a blitz call walks its blitzers (rushers other than DL, so the LB) up to the call's `show` depth
  in `DefensivePlaybook.CALLS` (2 yd, from 5) as it lines the defense up; everyone else keeps the base spots. The
  pressure shows before the snap, to a human QB and to the bot QB's hot-route read (`ai_hot_route.gd`, #482) alike.
  Calling another built-in defense walks him back. Custom defenses line up on their own spots.
- **Man calls:** CBs and LBs play man; safeties take deep zones. At the snap each receiver (left WR, right WR, RB) gets
  the nearest free CB/S/LB; LBs only take backs. An LB without a back spies the QB `AI_SPY_DEPTH` (6 yd) off and
  attacks at `AI_SPY_BLITZ_TIME` (3.5 s) or when the QB crosses the LOS.
- Man technique: trail where the receiver was `AI_COVER_REACTION` (0.25 s) ago, `AI_COVER_TRAIL` (0.8 yd) behind; a
  defender lined up deeper holds level and inside until the receiver passes him.
- **Zone calls:** each defender drops to a landmark: x = 72% of the way from the field center to his alignment, depth
  `DEFENSE_UNDER_DEPTH` (8 yd) or `DEFENSE_DEEP_DEPTH` (18 yd) past the LOS.
  - Deep players: safeties. Cover 3 puts one safety (or the LB with no safety) deep middle plus both CBs deep.
    Cover 2 in 3v3/5v5 uses the safety plus the right-side CB (both CBs with no safety). Deep Zone also sends CBs deep.
  - Goal-line shell: every zone at `DEFENSE_GOAL_DEPTH` (4 yd). Prevent shell: deep at `DEFENSE_PREVENT_DEPTH` (25), others 18.
- **Ball in the air:** the two nearest defenders break to the landing point; other zone players hold their spots; man
  defenders play the receiver's hands without sprinting. At a longer contested catch, a defender who lines up
  squarely with the ball can intercept by winning the closest-contact margin. See [catching](offense.md#catching).
- In Classic, offline and online (#822), hold **left click**, the **Throw** key, or **RT** during a pass to reach as a
  defender (#821). The extra 0.5 yd applies to touches and clean interception reach. Reaching slows your run to 80%,
  and short defensive tips still rule the pass incomplete. Bot defenders reach too, facing the throw, when a
  receiver contests the ball and their automatic reach falls short (#823, [bots](bots.md#defense)).

### Pre-snap stance and roam
- The defense first huddles past the ball while its call is picked; a defender roams only once his team's huddle
  has broken (its call; a bot defense with the offense or after 1.2 s; a human defense 6 s after the offense broke, #542). A
  call from another formation moves them to it. See [playbooks.md](playbooks.md#the-huddle-and-the-play-call-menu-in-a-match).
- Everyone lines up set (`set_lock`), both teams. A locked athlete can turn to face but not move.
- **Offense:** every offensive athlete, human or bot, stays set until the snap (or the kickoff kick). Space on
  offense snaps on one press, as before (#142).
- **Defense:** a **double-tap of Space** (gamepad A), two presses within `STANCE_DOUBLE_TAP` (0.35 s), breaks stance
  for LB, CB and S. One press does nothing. It is one-way for the play. DL can never break stance (#142).
- The double-tap is resolved on the pressing machine (`src/sim/double_tap.gd`, used by `main.gd`'s Space handler)
  into the same single `snap` action as before, which the host routes to `World.break_stance`. The protocol is
  unchanged. `World.can_break_stance` is the one predicate for both.
- A set LB/CB/S crouches in a ready stance (`Crouch_Idle`; the `u2/Idle_Shield` arm until #517, #427); once roaming he stands in a plain idle, so roamers read differently from set teammates.
- **Roam hint (#183):** until you have roamed once this session, a set LB/CB/S sees `PRE-SNAP: SET  ·  SPACE ×2 TO ROAM`
  in the status pill (the key is your bound snap key, `Controls.hint`, so a rebind shows). After your first double-tap
  roam later plays read plain `PRE-SNAP: SET`. The flag is a `static var` in `main.gd`: per session, it survives the
  scene reload between matches and resets on relaunch. Not saved in settings: one reminder per launch is cheap, and a
  settings key would add schema and save paths for a one-line hint. After a pad press it names the pad button (`A ×2 TO ROAM`, #309).
- **Stance pill (#307):** once your defense's huddle has broken, the status pill (`overlay.gd _status_text`, text from
  `main.gd presnap_defense_prompt`) shows your stance every play: `PRE-SNAP: SET` (plus the hint above), then
  `PRE-SNAP: ROAMING` after the double-tap; DL see `PRE-SNAP: HOLD YOUR STANCE`. Nothing while the huddle is in (the
  play-call menu owns that moment). It used to live in the debug text HUD, which is hidden in a match.
- Neutral zone: offense stops `NEUTRAL_ZONE_HALF` (0.5 yd) short of the LOS, defense 0.5 yd past it. The same clamp
  runs in client prediction, so there is no rubber-banding.
- A translucent hex barrier (`BARRIER_HEIGHT` 2.4 m) stands at the LOS. It brightens near athletes within
  `BARRIER_REVEAL_DIST` (3 yd), ripples where someone is stopped, and dissolves over `BARRIER_DROP_TIME` (0.3 s) at the snap.

### Press and jam (#35)
The DB's skill game at the line (pillar 2): a timed jam that costs a receiver a step, and a release the receiver can
time against it. Rules in `src/sim/press.gd`, numbers in `tuning.gd` (`JAM_*`).
- **Press Grab** (right mouse / LT; it did nothing on defense before) as an LB, CB or S in live play, before a forward
  pass and before the ball is run past the LOS (no kicks, no Chaosball). It starts on the press, not the hold: Grab
  held through the snap does nothing. **One try a play.** DL and the offense can't jam.
- **Windup:** for `JAM_WINDUP` (0.25 s) the defender shows his hands (the Grab pose; it rides the snapshot's existing
  `blocking` flag, so the receiver sees it coming online too). He keeps his normal speed.
- **The hit** lands as the windup ends on the nearest eligible receiver (not the QB or the carrier, not in the air)
  within `JAM_REACH` (1.4 yd) and no deeper than `JAM_DEPTH` (5 yd) past the LOS:

| Outcome | When | Effect |
|---|---|---|
| **JAM** | a receiver in reach, not in a move | he takes a STUMBLE ([movement](movement.md#stumbles-389): 0.45x speed easing back over 0.6 s, no sprint, no move for 0.2 s) and his velocity drops to `JAM_KNOCK` (40 %) |
| **RELEASE** | the receiver is dashing (R) or spinning (Q / E) at the hit; reach doubles for him, since his move carried him past the hands | the defender STUMBLEs instead |
| **WHIFF** | nobody in reach (or only receivers past 5 yd) | the defender BOBBLEs (0.75x, 0.25 s) |

- **Timing is the skill.** A sprinting receiver covers about 2.4 yd during the windup, so the defender presses as the
  receiver is still that far off. The receiver reads the hands and releases through them; a dash that ends before the
  hit (`DASH_TIME` 0.22 s is shorter than the windup) only burns a charge. A landed jam costs a straight release about
  1 to 2 yd (`test_cost_is_bounded`): the route still runs.
- **Feedback:** the line HUD pops **JAM** (the defender's colour), **RELEASE** (the receiver's) or **WHIFF** over the
  pair, from the world's `jam` event (`{by, id, outcome}`), which the host broadcasts to every client.
- **Bots** ([bots](bots.md#defense)): Hard CBs jam on 15 % of plays; Normal and Easy never jam, so an all-Normal bot game
  is unchanged. Why 15 %: at 35 / 30 / 25 / 20 % a Normal QB's 7v7 Deep Shot against Hard Cover 1
  (`test_7v7_deep_shot_man`, #772) threw 4 / 4 / 4 / 3 picks in 20 (ceiling 2): a receiver who releases through the jam
  looks open early and the bot QB throws before the deep safety is beaten. At 15 %: 2. It also keeps
  `test_bot_difficulty.test_win_rate_ordering` strict (2026-12-17: Hard beats Easy by +21, Normal beats Easy by +12). Bot receivers dash through a windup on them 0.1 s in: Normal 50 %, Hard 75 %, Easy never.
- **All-bot check** (`tools/bot_stats.gd`, 3v3 + 5v5 + 7v7, both kickoffs, 12 min each = 6 games per row; Windows
  desktop, headless; 2026-12-17 for the first three rows, after #803 was folded in; the worst cases are from 2026-12-10).
  No stalemate: yards/play holds within 8 % even with every CB jamming every snap.

| Run | Plays | Comp % | INT | Yd/play | Points | Jam / release / whiff |
|---|---|---|---|---|---|---|
| Normal (no bot jams: same as before) | 409 | 70.6 | 42 | 11.03 | 491 | 0 / 0 / 0 |
| Hard, before (`--jam=0`) | 375 | 83.7 | 15 | 11.28 | 686 | 0 / 0 / 0 |
| Hard, after (15 % jams, with the #803 QB reads) | 396 | 78.9 | 32 | 10.62 | 605 | 29 / 65 / 7 |
| Worst case: every CB jams every snap, Normal | 440 | 59.1 | 93 | 10.63 | 422 | 477 / 424 / 61 |
| Every CB jams, receivers never release | 400 | 69.4 | 62 | 10.98 | 556 | 830 / 0 / 42 |

  What moves is interceptions: a jammed receiver is behind the bot QB's timing (and a pressing CB sits in his hip
  pocket), so forced throws get picked (#803). Yards per play barely move.
  The bot QB's answer (#803, `ai_passing.gd`): he skips a receiver a jam landed on this play (`Athlete.jammed`) while
  that receiver is stumbling and until `AI_QB_JAM_DELAY` (0.3 s) past the read, as long as he can still wait. A press
  that whiffed or was released doesn't change his read. At the old 35 % jam rate it left Hard at 35 INT (34 without
  it; noise is about +-7), so the 15 of the no-jam run is not reached: the picked throws had 3 to 7 yd of separation,
  so tight coverage is not the whole story (#803 stays open). Released jams feed picks too: the receiver looks open
  early, and the QB throws before the deep safety is beaten.
  What didn't work (at 35 % jams): delaying the whole read 0.3 s once any defender pressed (`jam_used`, whiffs included: 5v5 Hard
  Slants v Cover 2 fell to 10 of 20 catches; keyed on a landed jam, 14, under the test's 15), a lane check on every
  read (45 INT, and it broke the 7v7 Hard Slants sample), skipping receivers within 1 yd of a defender (no change),
  a 0.8 s delay (43 INT, 68.8 % comp), a 0.4 s delay (32 to 34 INT, but 5 of 20 Hard Slants catches).

### Assignment art (pre-snap, your team only)
- Gold tether = man matchup; teal disc = underneath zone; blue disc = deep zone; red line = rush. Your own is thicker.

## Design decisions
- Curated nine-call list with stable ids, families and shells over a flat list (hard to group) or a generator
  (too many combinations to balance).
- The call lives in the sim and rides match snapshots so late joiners see it; the server pre-selects the
  suggestion so the defense can just accept it.
- Cover 2 cut deep completions from 8 to 1 across 24 matched bot snaps versus legacy coverage.
- Calls ride the normal pre-snap action channel, not a separate timed match phase (extra state to sync, slower practice snaps).
  Assignments are drawn on the field so they read from the normal camera.
- Stance-lock plus Space (C08d) over always-free or auto-unlock on push (accidental breaks). One key routed by side:
  offense snaps, defense breaks stance.
- Whole offense frozen pre-snap, defense double-tap (#142, owner's call): "The entire offense should not be able to
  move before the play starts." Before this the offense lined up free (`set_lock` only on defense), so any human
  could walk a receiver anywhere behind the line. Locking by `set_lock = true` for everyone (not a separate offense
  check in `is_stance_locked`) keeps one rule for host step, client prediction and snapshots, and leaves a clean hook
  for pre-snap motion (#10): motion would clear one athlete's lock. That motion needs an explicit exception later.
- Double-tap over a single press: a stray Space (e.g. mashing to snap after switching sides) no longer pulls a
  defender out of stance. Resolving it client-side keeps the wire at one action; a host-side "two snap actions
  within N ticks" rule was rejected because latency jitter would stretch or shrink the window per player.
- The in-game hint is the settings label for now; a HUD "Space ×2 to roam" hint is #183.
- The barrier is one vertical wall. A recolored ground line is flat and doesn't read as "can't pass"; a two-wall
  neutral-zone box doubles the visual noise, and the camera sits behind one wall anyway. The proximity reveal keeps it
  near-invisible from the backfield, and the ripple gives feedback instead of an invisible stop.
- The barrier shader is unshaded with `depth_draw_never`, so it never hides athletes behind it, and uses plain
  uniform arrays because GL-compat has no instance uniforms.
- An earlier five-second call view with L/X/Y keys is gone; the picker stays open until Q or the snap.
- `AI_RUSH_DELAY` (2.5 s hold before pursuit) is defined in `tuning.gd` but no longer used.
- Built-in blitzes show pressure (#674, owner question in the issue): they used to line up exactly like Cover 2, so
  nothing at the line could read them, human or bot. A 2 yd walk-up is a tell, but a modest one (the DL sits at 1 yd,
  CBs at 2), and the call can still be changed after the look. No disguise roll: a seeded "sometimes stay deep" would
  be a hidden rule bots could not read either. The look lives in `World._align_defense`, not `alignment()`, so play
  diagrams keep drawing every built-in call from the same base spots.

- Press / jam (#35) is a **windup** jam on the existing Grab: an instant jam on the press left the receiver nothing to
  read (his counter would be a blind guess), and a hold-to-press aura that slows anyone near had no timing and piles
  up into a stalemate. The windup's tell is the `blocking` flag the snapshot already carries, and the jam is the #389
  stumble, so the feature adds no snapshot bytes; `Protocol.VERSION` still moved (37) because the sim rules did.
- A countered or whiffed jam costs the defender (stumble / bobble): pressing is a risk, not a free roll.
- Bot jams are Hard-only and CB-only. LB and S bots that jammed left their zones: Hard all-bot interceptions went
  from 15 to 83 at 70 % CB/LB/S jams with sprinting presses; at 35 %, CBs only and no sprint, 42.
- What didn't work: a bot press that waited for the receiver to come to it (`JAM_REACH * 0.8` ahead of the windup)
  never pressed, because bot defenders get no input until the QB has the snap (about 0.4 s) and receivers release on
  an angle. The bot now steps to the receiver's spot and presses inside `JAM_REACH + JAM_BOT_LEAD`.

## Code and tests
- `src/sim/press.gd` — press / jam rules and the bot jam / release (#35); `World.step` calls `Press.step`.
- `src/sim/defensive_playbook.gd` — call catalog and `suggest()`.
- `src/sim/world.gd` — `call_defense`, `defense_assignment`, `man_assignments`, `can_break_stance`, `break_stance`,
  `enforce_neutral_zone`. `src/sim/double_tap.gd` — Space double-tap window.
- `src/sim/ai.gd` — coverage, spy, zone drops, breaking on the ball, pursuit.
- `src/game/main.gd` — `_draw_defense_routes`, pre-snap prompt, Space double-tap. `src/game/overlay.gd` — picker, stance pill.
  `src/game/components/line_hud.gd` — the JAM / RELEASE / WHIFF cue.
- `src/game/art/los_barrier.gd` + `los_barrier.gdshader` — barrier view. `src/net/protocol.gd` — `defense`, `recall_call`, `snap` routing.
- Tests: `tests/test_press.gd` (windup, jam, release, whiff, one try, who and when, bounded cost, bots),
  `tests/flow/segments/press_jam.gd` (Grab jams, R releases, through the real input),
  `tests/visual/press_jam_test.gd` (real Grab input on separate snaps for JAM, RELEASE, and WHIFF, #809),
  `tests/test_defensive_playbook.gd` (incl. the blitz look), `tests/visual/blitz_look_test.gd` (`blitz-look-edge`),
  `tests/test_presnap_roam.gd` (offense lock, double-tap),
  `tests/visual/presnap_locks_test.gd`, `tests/visual/presnap_roam_hint_test.gd` (roam hint, stance pill), `tests/test_bots.gd` (man coverage, break on
  ball, press), `tests/test_turnovers.gd`, `tests/game_flow.gd` (Space on defense), `tests/net_client.gd`.

## Open issues
- #803 Bot QB throws into press coverage (interceptions under jams)
