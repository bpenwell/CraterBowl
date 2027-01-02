# Offense

Feature-level doc: how this works for players **today** on `main`. Design/implementation detail: [architecture](../design/architecture.md). Open work: GitHub issues labelled `area:offense` (listed below).

## Summary
The offense calls one of six pass plays (plus two runs when a running back is on the field) from a pre-snap
picker, snaps with Space, and either throws to a mouse-aimed spot on the turf or hands off to the back.
Passes fly on a solved ballistic arc. Catches are automatic within a reach volume and are contested by
defenders. Line play is in [line-play.md](line-play.md); scoring, tries and turnovers are in [rules.md](rules.md).

## How it plays

### Play calling (pre-snap)
- Both teams huddle while their calls are picked; picking a play breaks the offense's huddle (the menu closes, Q
  reopens it) and they jog to the line. Space snaps from anywhere (the huddle lines up first), except while the
  human defense, after the offense has broken, is still picking its call (at most 6 s, #542). See
  [playbooks.md](playbooks.md#the-huddle-and-the-play-call-menu-in-a-match).
- The play-call menu opens at the start of every play (top right). **Q** toggles it; while it is up the mouse is
  free (no aim or camera turn), so you click a call. It shows the formation, **ALL / PASS / RUN** tabs and a card with a diagram for every play; the
  menu, custom playbooks and their drawn routes, blocks, pulls and pitches are in [playbooks.md](playbooks.md).
- Default plays: Verticals, Slants, Mesh, Curls, Flood, Deep Shot, plus Inside Zone and Outside Sweep when the
  formation has an RB and the mode is classic (5v5 and 7v7). Also **Repeat last** (recall your team's previous call)
  and **Flip play** (swap the two WRs' routes; on a run, mirror the lane).
- The offense's QB can choose **Balanced** or **Twins Right** before a Classic scrimmage snap in 3v3, 5v5 and
  7v7. Twins Right puts both wideouts on the right and updates team route art while the called routes stay with
  their players. Each down begins Balanced. The formation picker is hidden on kick plays and in Chaosball.
- To audible, select another play before the snap. The highlighted card and the offense's route art
  follow the new call. Teammates see the same assignments, and the call locks when the ball is
  snapped (#346).
- An eligible receiver (WR or RB, not QB) gets a route dropdown (or **F**) to override their own route on a pass play.
- **Hot route (#347).** On a Classic pass play the QB presses **H** to point at a receiver (left WR, right WR, RB,
  then none) and **F** to move that receiver to the next route. On a pad it's **Y** then **B** (#662, #481): the pad
  has no pitch button, so `main.gd` reads Y (spin right, which only acts live) as H outside live play, and the
  pill names the pad buttons (`L WR: IN · B route · Y next`). A pill at the top of the screen reads
  `HOT L WR: CURL` for the QB and `QB HOT ROUTE: CURL` for the receiver (other teammates see the slot too).
  With the play picker open, the prompt sits beside it or below it if the side space is too narrow (#731). The side
  space starts right of the link warning pill when one shows ([online.md](online.md), #885), and the prompt is laid
  out every display frame, not just on sim ticks, because the picker lays itself out on display frames (#983).
  The team's route art draws the hot route in red and wider. At FINAL the pill and all route art are hidden and H
  picks nobody (#788). There is one hot route per play: hot-routing
  another receiver puts the first back on their previous route. While hot-routed, a receiver can't override
  their own route. Flip play moves the hot tag with its route, a formation change keeps it, and calling or
  recalling a play clears it, as does the next down (and the H pick itself, #743). It locks at the snap. Not on runs, kicks, Chaosball or custom playbook plays (their routes are drawn by hand).
  A bot QB hot-routes a WR to a SLANT when a linebacker or DB walks up into the box (#482, [bots.md](bots.md)).
- **Pre-snap motion (#348).** The QB presses **Z** (rebindable; pad **LB+D-Up**) to send one receiver in motion: the
  one **H** picked for a hot route, else the left WR (the RB can go too). He steps straight back to 2.5 yd off the ball
  (`MOTION_DEPTH`: behind the line, in front of the QB), then jogs along the line at `MOTION_SPEED` (6 yd/s) to the
  mirror of his spot across the ball (a man within 3 yd of the ball goes `MOTION_OUT`, 6 yd, to the outside). Legal by
  construction: one man, never toward the line, the neutral zone still enforced on him every tick, everyone else set.
  There is no snap cue: when his path ends he stops and sets facing upfield, and the QB snaps (Space, or the play
  clock) whenever he likes, with the man still moving or not. His route starts from wherever the snap catches him, and
  the team's route art follows him live. Once he moves, audibles, Flip play, the formation and a second motion are
  locked (hot routes still work). The status pill reads `Z MOTION` for the set QB and `IN MOTION · SPACE SNAP` while he
  moves (`IN MOTION` for teammates); the clock-play hint wins late in a half. Pressed while the offense still jogs out
  of the huddle, it sets the offense first (as a snap does). Not from the huddle, on kicks, in Chaosball or on a custom
  play that draws its own motion ([playbooks.md](playbooks.md), #555). A new down resets it. Online the host moves
  him; clients see his position in snapshots and the motion bit for the call lock.
- Each new formation pre-selects a default: Slants on 3 or fewer yards to go, Deep Shot on 15+ to go with 25+ yards to
  the goal, otherwise Mesh (`match.gd _setup_formation`).
- **Space** (gamepad A) snaps. The 20 s play clock (`Clock.PLAY_CLOCK`) auto-snaps if nobody does.
- Bot-only offenses pick their own call (`ai.choose_play`, about one run in three on early downs when an RB exists) and
  snap after `AI_SNAP_DELAY` (2.5 s), or `HUDDLE_SECONDS` (5.0 s) when any human is in a classic match. The scorebug's
  play clock counts that huddle down and the snap comes at 0 (#136).
- Your team's pre-snap turf art shows every route, the RB's run path and each lineman's target; yours is highlighted.
  The defense never sees it.

| Play | Left WR | Right WR | RB |
|---|---|---|---|
| Verticals | GO | GO | WHEEL |
| Slants | SLANT | SLANT | FLAT |
| Mesh | IN | IN | CURL |
| Curls | CURL | CURL | FLAT |
| Flood | CORNER | OUT | FLAT |
| Deep Shot | POST | GO | CURL |

Routes are waypoint offsets mirrored toward the field center (`routes.gd ROUTES`). Bot receivers follow them, then keep
the last segment's direction; comeback routes (CURL) settle instead of backpedaling.

### Snap
- With a center, the ball flies C to QB in `SNAP_TIME` (0.35 s). In 3v3 there is no center: the QB starts with the
  ball and the snap is instant.

### Passing
- **QB (POV aim):** while you're the passer the camera goes over your shoulder and the mouse (gamepad right stick)
  aims. Where you look is the direction, looking up or down sets the launch angle, and holding the throw
  (left click / **J**, gamepad RT) charges the speed from `THROW_SPEED_MIN` to `THROW_SPEED_MAX` (12 to 30 yd/s) over
  `THROW_CHARGE_TIME` (0.9 s). Release throws. Keys and numbers: [CONTROLS.md "QB POV aiming"](../CONTROLS.md#qb-pov-aiming).
- **Aim-zoom (#109):** while you hold the throw the camera FOV narrows with the charge, from 65° to 45° at full power,
  so the longest throws zoom in furthest. It eases (`1 - exp(-8·dt)`) and returns to 65° on release
  (`main.gd aim_zoom_fov`, `AIM_ZOOM_FOV`). A Settings FOV (#25) scales both ends by the same ratio.
- A ground reticle marks the spot under the descending catch-height crossing (#107). The 24-dot arc shows
  the pass path. An out-of-range target puts the ring short of the requested spot, where the pass can reach.
  In Chaosball, the preview uses the lighter gravity and shows the unobstructed flight before a wall rebound.
- Once a pass is in flight, eligible receivers and defenders see a ground marker at the predicted landing point
  (#108). The thrower sees the pre-throw preview. A private-lobby host can toggle the in-flight pass marker.
- **Other carriers** (an RB behind the line after a handoff) use the orbit camera: mouse X orbits, mouse Y sets the aim
  distance (2 to 65 yd). Kicks aim the same way. Left click / **J** throws on press at a fixed `PLAYER_PASS_POWER` (0.68, about 24 yd/s); the
  solver picks the flattest angle that crosses the aim point at `CATCH_HEIGHT` (1.1 yd). Hold **Ctrl** (gamepad RB) for
  a lob: a fixed `LOB_ANGLE` (65°) arc with the speed solved to land on the target.
- **Right-stick aim (#33):** the gamepad's right stick moves the same aim as the mouse, so a pad-only player
  aims, kicks and passes with no mouse. Passer POV: X turns the throw, Y lofts it (900 mouse-pixels/s at full
  tilt). Everyone else: X orbits the camera (2.4 rad/s), Y sets the aim distance (about 31 yd/s). It also turns
  the camera when you're not aiming. The tilt has a 0.2 radial deadzone and eases in and out (`1 - exp(-15 dt)`),
  and does nothing while the stick rests. Stick and mouse feed one aim, so whichever moved last wins. It's off
  while the Esc menu, a replay, the lobby or the play-call menu has the input. `src/game/components/stick_aim.gd`
  (math unit-tested in `tests/test_stick_aim.gd`); Launch tracks the stick from any pad (`Controls.right_stick`).
  The pad-only pass is `tests/flow/segments/right_stick_aim.gd`; `tests/visual/stick_aim_test.gd` captures
  `stick-aim-kickoff` and `stick-aim-pov`.
- In Classic, you can throw while you hold the ball in live play, at or behind the line of scrimmage, before the ball
  has been carried across the line or a forward pass has been thrown. Diving, being grounded, jumping, or a dash or
  spin in progress also prevents the throw. An RB can throw after a handoff while those conditions hold.
- A ball that hits the ground is incomplete.

### Catching
- Automatic. Candidates are eligible players within `CATCH_RADIUS` (1.2 yd) while the ball is between
  `CATCH_MIN_HEIGHT` and `CATCH_MAX_HEIGHT` (0.3 to 2.6 yd). C and OL are ineligible; the thrower can't catch his own pass.
- In Classic matches, offline and online (#822), hold **left click**, the **Throw** key, or **RT** during a released
  pass to reach (#821). It adds 0.5 yd of catch reach while you run at 80% of your normal speed. Your athlete extends
  their hands toward the ball. Release to run at full speed with the automatic catch radius. The passer's throw
  control works as usual. Online, the host decides the catch and your own slower run is predicted at once
  ([online](online.md#catch-reach-online-822)). Replays show the held reach at full extension ([replays](replays.md#what-is-recorded)).
- Bots hold the same reach on contested passes in Classic (#823): a bot receiver reaches when a defender
  can also get a hand on the ball and his automatic 1.2 yd won't get there. Rules: [bots](bots.md#defense).
  A bot QB reads every human defender as reaching, so he keeps his passes 0.5 yd further from you (#899,
  [bots](bots.md#offense)).
- The ball can't be caught or touched for its first `MIN_PASS_TRAVEL` (2.5 yd).
- Defenders can contest from `CONTEST_MARGIN` (0.35 yd) further away. Beyond the short-tip window, a contested
  ball keeps flying while it closes on the nearer athlete. A receiver who beats the
  defender by more than the margin completes the catch. A defender who wins by that margin and gets inside
  `INT_RADIUS` can intercept. A tight contest or a defensive touch outside interception reach is a breakup (#339).
- In Classic, when a defender wins the contact within `BATTED_PASS_MAX_TRAVEL` (5 yd horizontally from release),
  the pass is batted incomplete. The offense spends the down at the original line of scrimmage.
- Beyond that window, a lone defender intercepts only within `INT_RADIUS` (0.6 yd) at the ball's closest approach;
  otherwise it is a breakup.
- Sideline catches use the receiver's ground position at contact (#338). The ball can be beyond the line
  while an in-bounds receiver completes the catch. A receiver standing outside the boundary is incomplete.
  A defender standing outside cannot complete an interception.
- During an active Classic dive, an athlete reaching for a nearby pass keeps the dive clip's legs.
  The chest rolls about the spine to face the ball (up to 50°) and the spine bends toward it (up to
  30°), and the near arm reaches for the ball where it is, measured from the athlete's heading (a
  lying chest faces anywhere). The arms use the standing reach's shoulder and elbow limits. A
  standing reach that becomes a dive blends between the two, and the arms blend into the carry
  after the catch (#360). Replays use the recorded dive and catch flags, so they show the same.
- A receiver can catch at the top of a jump (#361): the sim's catch height rises with
  `jump_height()` (up to `CATCH_MAX_HEIGHT + JUMP_HEIGHT`). The drawn body rides the jump, and the
  reach (and the replay's catch bit) measures from the lifted chest, so a pass beside a jumper
  is fully reached for, not part way as from a standing chest. Capture `jump-catch`
  (`tests/visual/jump_catch_test.gd`).
- Control stays on your own athlete after a catch or handoff. Bots run with the ball when they have it.

### Run game
- **G** (gamepad R3) hands off. Requires: live play, you are the QB holding the ball at or behind the LOS, no forward
  pass yet, and the RB is standing within `HANDOFF_REACH` (1.6 yd) and behind the LOS. `HANDOFF_COOLDOWN` is 0.8 s.
  The handoff itself works on any call, not only run plays.
- On a custom run drawn as a **pitch** or an **option**, G tosses it instead: up to `PITCH_REACH` (10 yd), never
  forward ([playbooks.md](playbooks.md#what-custom-jobs-do-on-the-field)).
- **H** pitches on any call (#556; keyboard only, the pad's R3 pitches on a pitch or option call). The QB must hold the
  ball live before a forward pass, but unlike a handoff he may be past the line (#555: the option). It goes to the
  run's carrier (the RB, or a custom play's WR) if he is within `PITCH_REACH` (10 yd) and level with or behind the
  QB, else to the nearest back or WR who is. The toss flies for `PITCH_TIME` (0.3 s) at where the runner will be when it
  lands, so it leads a running back in a straight line. Like a pitch call, it can't be intercepted and counts as
  the carry's handoff for stats. Listed on Pause → Controls.
- **What you see** (#556, `src/game/art/ball_exchange.gd`, view-only): on a handoff, for 0.3 s the QB's and
  the back's hands meet between them (the catch pose aimed at one point at belly height) and the ball slides
  from the QB's palm into the back's, then he tucks it. On a pitch the runner reaches for the toss in flight and
  the QB's hands follow it out for the first half. Capture `handoff-exchange` (`tests/visual/handoff_exchange_test.gd`).
- On a run call the status line shows **MEET THE BACK** while you hold the ball and the RB is out of reach.
- A bot QB hands off within `AI_HANDOFF_WINDOW` (1.5 s); a bot RB comes to the QB, then follows the called lane.
- Inside Zone hits an interior gap; Outside Sweep goes wide. Bots flip the sweep automatically.

## Design decisions
- **The QB's hot route beats the receiver's own pick until the next call (#347).** Options were last-writer-wins
  (the HOT tag would drop, or worse, lie, whenever a receiver pressed F), receiver-wins (the QB can't direct
  a human), and QB-wins. QB-wins keeps the tag honest and the QB in charge. The receiver gets their old route
  and their F back as soon as the QB moves the hot route or calls a new play. Keys H/F instead of a picker
  row: F already means "change the route" for a receiver, H is otherwise pitch (#556), which only acts in live play, and `overlay.gd` is over its
  size budget. The pill and red route art tell a human receiver about the change without voice chat. The
  target selection stays on the QB's client. Only the resulting route goes to the host.
- The formation picker changes receiver alignment independently of the play call (#345). Balanced reuses the
  original home spots. Twins Right scales both receiver marks to field width and keeps their depth and role.
  Online players see the host's alignment through the existing athlete positions.

- **The QB's motion is one key with a fixed path, not a drawn one (#348).** A pre-snap motion editor in the match
  would need the mouse while the play-call menu owns it; the playbook editor already draws motions for those who
  want them (#555). Across-the-formation is the motion most offenses use, and the fixed path makes the legal bounds
  hold by construction. No snap cue, because the point of the QB's own motion is reading the defense before he snaps.
  Z was the free key nearest WASD; the pad had no free button, so it rides LB (Low, which only acts at contact) with
  D-Up (next play, which never acts pre-snap).
- **Crossing the line commits to the run (#312).** The same down-level flag lifts the blocking zone and closes the
  first-person passing view and aim preview. Retreating behind the line keeps the play live as a run. Disabling the
  throw at the input and sim gates gives the runner immediate feedback and avoids a separate penalty ruling.
- **The center hikes from his drawn palm (#470).** The short flight blends from that
  socket onto the existing snap path as both arms swing back toward the quarterback.
  The center's feet can move into the blocking assignment as the arms return to the
  normal pose. Keeping the hand offset in presentation lets online viewers follow the
  interpolated ball while preserving the existing possession tick. The 3v3 snap is instant.
- Aim point plus solved arc over homing passes or golf-style angle/power. The preview uses the release velocity
  from `passing.gd`, including motion for POV. The solver receives the requested target and the ring follows
  its calculated trajectory. The in-flight marker uses the same ballistic time-to-height helper
  with the live ball's position and velocity.
- Charged power was removed in the live-controls rework, then came back for the QB with Gridiron-style POV aiming:
  look sets direction and height, the hold sets distance. Non-QB carriers still throw on press at fixed power.
  POV throws add `THROW_INHERIT` (30%) of the QB's velocity (`world.gd throw_dir`); target-aimed player and bot
  throws pass `inherit_motion = false`, so they don't drift.
- Aim-zoom follows the charge rather than a separate zoom button (Gridiron zooms on right click; right click is
  block here). Charge is distance, so the zoom is tightest exactly when the target is far away. A fixed zoom on any
  hold would have hidden the near field on short, quick throws.
- Reach-volume catching keeps the outcome deterministic. Holding reach in Classic trades foot speed
  for a wider catch window (#821), so you can choose when to commit without needing a single-frame tap.
- The contest waits for the nearest athlete's best contact sample. That gives a receiver or defender who lined
  up with the pass a chance to beat the contest margin before an ordinary-reach breakup is called (#339).
- The first 2.5 yd give the passer room to release in traffic. From there through 5 yd a reachable defensive
  touch can end the down as a breakup (#337). A clean defensive catch farther downfield can still be picked off.
- Linear receiver lead threw curls and outs to empty grass; bots lead along the route path.
- Route art is shown to your own team only, so the QB can read a human receiver's route override without voice chat.
- Proximity handoff key over an automatic exchange (takes the timing choice away from a human QB) or a timing meter
  (a second timing task on a quick snap).
- Older key bindings (Q cycles plays, L/X/Y for recall/flip/default) were replaced by the clickable picker.
  Q/E spin in live play. F dives in live play, and pre-snap it cycles your own route (or the QB's hot route) (#478).

## Code and tests
- `src/sim/routes.gd` — route library, playbook, run lanes (by name or as custom points). Custom playbooks: [playbooks.md](playbooks.md#code-and-tests).
- `src/sim/passing.gd` — ballistic solver, lob solver, lead prediction.
- `src/sim/world.gd` — `call_play`, `set_route`, `hot_route`, `flip_play`, `recall_call`, `snap`, `throw`, `handoff`, `pitch`, `pitch_receiver`. `src/sim/ball_flight.gd` — `try_catch`, `step_snap`.
- `src/sim/match.gd` — default call per formation. `src/sim/ai.gd` — bot QB reads, routes, play choice, handoffs.
- `src/game/main.gd` — aim, reticle and arc, key handling. `src/game/play_call_menu.gd` — the play-call menu and route dropdown. `src/game/overlay.gd` — status. `src/game/components/route_art.gd` — route art.
- `src/game/components/hot_route.gd` — the QB's H/F hot route and pill (#347). H picks the receiver pre-snap and pitches in live play. Pad Y / B (#662): `tests/flow/segments/pad_hot_route.gd`, capture `hot-route-qb-pad` in `tests/visual/qb_hot_route_test.gd`. Next down starts unpicked (#743): `tests/flow/segments/qb_hot_route.gd`, capture `hot-route-next-down`. Clear of the play picker with no sim tick after it opens (#983), also in the QB's POV view on the next down (#1006): `tests/visual/hot_route_prompt_test.gd` (captures `hot-route-prompt-default`, `hot-route-prompt-selected`, `hot-route-prompt-pov`).
- `src/sim/motion.gd` — pre-snap motion: the QB's `send` and `prompt` (#348) next to the playbook's drawn motion (#555).
- `src/net/protocol.gd` — host-validated `play`, `route`, `hot`, `motion`, `flip_play`, `recall_call`, `throw`, `handoff`, `pitch` actions.
- Tests: `tests/test_passing.gd`, `tests/test_catching.gd`, `tests/test_routes.gd`, `tests/test_hot_routes.gd`, `tests/test_run_game.gd`,
  `tests/test_turnovers.gd` (interceptions), `tests/test_bots.gd`, `tests/game_flow.gd` (real J/Q/G/Space keys),
  `tests/flow/segments/pitch_key.gd` (real H on Inside Zone), `tests/test_qb_motion.gd` (#348: bounds, refusals,
  wire, next down), `tests/flow/segments/qb_motion.gd` (real H, Z and Space), `tests/net_client.gd` (a remote QB's Z
  and snap), capture `qb-motion` in `tests/visual/qb_motion_test.gd`.

## Open issues
- #9 C07 Catch rules (the #247 reach slices #821, #822 and #823 have shipped)
- #10 C09 Offense depth: formations, audibles, hot routes, pre-snap motion
- #11 C10 Throw readability: landing marker, aim-zoom (aim-zoom shipped as #109)
