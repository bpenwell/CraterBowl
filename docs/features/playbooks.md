# Playbooks

Feature-level doc: how this works for players **today** on `main`. Design/implementation detail:
[architecture](../design/architecture.md), wire format: [netcode](../design/netcode.md). Open work: GitHub
issues labelled `area:offense` / `area:defense` that mention playbooks (listed below).

## Summary
Players draw their own offensive and defensive playbooks for 3v3, 5v5 or 7v7 in the main menu
(**PLAYBOOKS**), pick one per side before a match (or keep **Default**), and call plays in a match from the
play-call menu while the offense huddles. Playbooks have their own formations, placed player by player. The menu
shows the formation, play-type tabs and a chalkboard diagram of every play, and owns the mouse while it is up. The
default playbook is the built-in plays ([offense](offense.md#play-calling-pre-snap), [defense](defense.md#calling-a-defense)).

## How it plays

### The editor (menu → PLAYBOOKS)
- **New playbook:** pick a size (3v3, 5v5, 7v7), then **OFFENSE** or **DEFENSE**. A new playbook starts as an
  editable copy of the default plays: the six passes (plus the two runs when the size has a back), or the nine
  defensive calls, converted to explicit per-player jobs that behave like the built-in calls
  (`tests/test_playbook.gd test_new_defense_book_matches_the_built_in_calls`).
- Up to `Playbook.MAX_PLAYS` (16) plays per playbook. Each has a name (up to 18 characters). **+ PASS / + RUN**
  (defense: **+ CALL**) add a play, **COPY** duplicates it, **DEL** removes it. **Delete** removes the playbook.
- The board shows the playbook's size lined up, offense at the bottom attacking up, the other side ghosted.
  Click a player to select him (he turns green and the row below the board shows his job).
- **Offense, per play:** pass or run, and the formation.
  - **Receivers** (WR L, WR R, and the RB on a pass): pick a library route (GO, SLANT, OUT, IN, CURL, POST,
    CORNER, FLAT, WHEEL), or click the board to draw one: each click adds a point (up to 10), right-click removes
    the last. Clicking on a library route turns it into points you can extend. **Clear** leaves him without a route
    (he runs straight downfield).
  - **The carrier on a run** (#555): the RB, or a WR given the ball (**GIVE HIM THE BALL**: an end around or
    jet sweep). Click to draw his path after the exchange, point by point, exactly where you click (up to 10;
    right-click removes the last). **RESET PATH** clears it completely, and **GIVE HIM THE BALL** starts a WR with
    none, so nothing is forced up the middle. With no path drawn he runs free: a bot carrier picks his own way, and
    blocking aims at the line in front of where he lined up. Under the formation row pick the
    exchange: **Handoff**, **Pitch** or **Option**, and for a handoff where it meets the QB: **at QB** (straight at
    him), **QB's left** or **QB's right** (`MESH_SIDE`, 0.9 yd beside him).
  - **Motion** (#555, both kinds): select a receiver, toggle **MOTION**, and click the board to draw his pre-snap
    motion (up to 10 points from his spot, never toward the line: any forward part is flattened onto it). One man in
    motion per play; drawing another receiver's replaces it, right-clicking every point away removes it. The
    **Snap** dropdown sets when the ball is snapped: when the motion ends, or at 3/4, 1/2 or 1/4 of it. The board
    draws it dashed and starts his route or run where the snap catches him. His drawn route is measured from there
    too, so each route point lands where you click, back across the formation included.
  - **C / LG / RG (5v5 and 7v7):** Pass protect, Drive block (the man over him), Drive left, Drive right,
    Pull left, Pull right.
- **Defense, per player:** Rush, Man (on WR L, WR R or RB), Zone (click the board to place the spot) or QB spy.
- **Formations (both sides).** Each play picks one from the formation dropdown: the built-in ones (offense
  Balanced and Twins Right, defense Base) or the playbook's own, up to `Playbook.MAX_FORMATIONS` (8).
  **+ New formation** copies the play's current alignment into a new one ("Formation N"); **MOVE** turns on
  formation mode (on a built-in formation it makes that copy first): click a player, then click where he lines
  up, 0.6 to 20 yd off the ball (`Playbook.SPOT_DEPTH`). The center always stays on the ball. In MOVE mode the
  row under the board renames the formation or deletes it (its plays fall back to the first formation). Every play
  that uses a formation follows its edits; routes, run paths and zones keep their shape around the players.
- Every change saves at once to `user://playbooks.cfg`.

### Picking playbooks before a match
- **VS BOTS** and **ONLINE** show **Offense playbook** and **Defense playbook** pickers for the selected size:
  **Default** plus your playbooks of that size. The pick is saved per side and size (`settings.cfg`
  `playbooks/pick`, e.g. `offense7`), so the home screen's PLAY button uses it too. Chaosball has no play calls
  and hides the pickers.

### The huddle and the play-call menu (in a match)
- **Both teams huddle before every scrimmage down** (not kickoffs, kicks or Chaosball): after the whistle each
  gathers in a ring `HUDDLE_DEPTH` (7 yd) off the ball on its own side, the ball waiting on its spot, while the
  calls are picked. Your team's route art already shows the call from the line. **Picking a call breaks your
  team's huddle**: everyone jogs to his spot at `HUDDLE_JOG_SPEED` (8 yd/s; a 7v7 wideout takes about 2.4 s).
  - Offense: a card, Repeat last or a kick call. The QB's formation pick keeps them in and moves their spots.
  - Defense with a human on it: only its own call (#542). The offense breaking doesn't break it: once the
    offense is out the defense has `DEF_HUDDLE_TIME` (6 s) to pick, then breaks on the call in effect and an
    open menu closes. A bot defense breaks with the offense (it lines up as the offense comes out), or after
    `AI_HUDDLE_TIME` (1.2 s). A bot offense also huddles 1.2 s, then calls and breaks.
  - **A defensive call lines the defense up in that call's formation**: its custom spots, Base for built-in
    calls and Base plays. In the huddle that moves their spots; on the line it moves them (#542).
  - A defender can't roam (Space ×2) in the huddle; once his team breaks he may roam from where he is instead of
    jogging out.
  - **Space snaps at any time, except on a human defense still picking**: once the offense is out, a snap waits
    for the defense's huddle to break (at most 6 s), and a bot offense also waits for it to be set. Otherwise,
    from a huddle or mid-jog, everyone is placed on the line first, so the snapped play is the same as one from
    a set line (`tests/test_huddle.gd`).
- **Picking a call closes the menu**; **Q** brings it back to audible (Flip play keeps it open). While it is up
  **the mouse belongs to the menu**: it isn't captured, moving it doesn't aim the QB's pre-snap view or turn the
  camera, and a click on the field never starts a throw (middle-drag still orbits and the wheel still zooms).
- The menu (top right; **Q** toggles it): title, your playbook's name, then
  - **Offense:** the formation picker and **ALL / PASS / RUN** tabs.
  - **Defense:** **ALL / MAN / ZONE / BLITZ** tabs (a custom call with a rusher off the line counts as blitz,
    any man job as man, else zone), and the formation picker when your playbook has its own formations.
  - A tab with no plays behind it is hidden, so a list without runs (Chaosball, a 3v3 without a back, a
    pass-only playbook) shows ALL / PASS only (#643). In Chaosball the defense gets no menu: it has no calls.
  - The tab and page stay put between downs; switching sides or starting a new match goes back to ALL, page 1 (#551).
- Cards, five across and two rows a page (◀ ▶ when there are more): each shows a diagram of the play drawn
  from the alignment (routes, run path, block and pull lines; zones, man lines, rush arrows) and its name. Click
  a card to call it; the called card is cyan. **Repeat last** and **Flip play** (offense) are always on the page.
- **The formation picker lists the built-in formations and your playbook's own** and shows the plays drawn for
  the one selected (default plays fit every formation). It follows the formation in effect when that changes.
  Only the QB's pick of a built-in formation moves the team; calling a custom play lines its side up in the play's
  formation (an audible at the line moves them at once).
- With a custom playbook picked, the team's play caller (roster slot 0: the QB on offense, the LB on defense)
  opens each down on that playbook's first play, so it runs even if nobody opens the menu. Without one, the
  situational default call stays (Mesh / Slants / Deep Shot, `DefensivePlaybook.suggest()`).
- Flip play mirrors drawn routes point by point and swaps left/right block jobs; library routes swap sides as
  before. A receiver's route dropdown still overrides his route with a library route.

### Practice (#544)
- **PLAYBOOKS → PRACTICE** practices the offense playbook open in the editor (a defense one practices the
  default plays at its size; none, at 7v7) in an offline session: a full roster of its size, you at QB, a bot
  defense making its normal calls (`DefensivePlaybook.suggest()`). CLI: `-- --practice=plays --size=N --book=ID`.
- **The line:** while the play-call menu is up, a bar at the top left (LINE OF SCRIMMAGE, -10 / -1 / +1 / +10,
  "OWN 30" / "MIDFIELD" / "OPP 20") moves the ball, own 1 to opponent 1. A session starts on the own 30.
- **Every rep resets** to the chosen line `NEXT_PLAY_DELAY` (2 s) after the whistle (Enter skips the wait), whatever
  ended it: 1st and 10, no clock, score, downs or flags carried over, and the play-call menu opens again.
  The rep lines up on the play called (the one just run or picked since; its current version, found by name),
  else the playbook's first play, so Space re-runs it. **Repeat last** still works.
- **EDIT PLAYBOOK** (on the bar) opens the editor on the practiced playbook and the called play over the paused
  field (practicing Default makes a new offense playbook of that size first, as **NEW OFFENSE** does). Edits save
  as in the menu.
  **BACK TO PRACTICE** (or Esc) reloads it and lines the rep up again on the same line, so the edited play is in the
  menu at once; an offense playbook of this size left open in the editor becomes the one practiced.
- No "no defense" toggle yet (owner question on #544; default: the bot defense is on).

### What custom jobs do on the field
- **Drawn routes:** bot receivers run the points in order, then keep the last direction (a route that ends
  coming back settles, like CURL). The bot QB reads and leads them like any route.
- **Drive blocks:** at the snap each driving lineman takes the defender nearest a landmark over him (or 3 yd to
  that side), within `PROTECTION_RANGE` (8 yd), one defender per blocker. Drive left/right only take a man on
  that side, never one across the formation.
- **Pulls:** the lineman steps back, runs behind the line to the hole (the called lane on a run toward his pull
  side, else 6 yd over), turns up into it (`Playbook.pull_points`), then lead-blocks the nearest defender.
- **Pitch:** the QB (G or H, or the bot QB as soon as he has the ball) tosses it to the carrier within
  `PITCH_REACH` (10 yd, #555) if he is level with or behind him: a pitch never goes forward, but it may come from
  past the line. It flies like the snap for `PITCH_TIME` (0.3 s), leading the carrier (at where he'll be when it
  lands, #556), and counts as a handoff for stats. H also pitches on calls that aren't drawn pitches
  ([offense.md](offense.md#run-game)). A bot carrier runs his drawn path from the snap but stays `PITCH_TRAIL`
  (1.5 yd) behind the QB's depth while the QB has the ball (`src/sim/ai_run.gd`), so he can run away from the QB
  and still take the pitch; once the toss is up he runs his path. A handoff keeps `HANDOFF_REACH` (1.6 yd).
- **Option** (#555): the QB keeps the ball and attacks the edge; the carrier is the pitch man, trailing a pitch
  behind and outside him. A human QB runs where he likes and pitches with H (or G) or keeps it. A bot QB runs the
  pitch man's path `OPTION_WIDTH` (4 yd) inside it (`World.option_path`) and pitches when a free defender (not
  engaged in a block) gets within `AI_OPTION_READ` (3.5 yd), else keeps it.
- **Handoff side and carrier** (#555): the carrier (RB, or a WR on an end around) meets the QB at
  `World.mesh_point`: at him, or 0.9 yd to the called side. A bot QB on a side-called handoff hands off once the
  carrier reaches that mesh, not as soon as he's in reach, so it happens on that side. On a custom run a bot QB
  waits for the carrier however long he takes (an end around from the far side), where a built-in run gives up
  after `AI_HANDOFF_WINDOW` (1.5 s). Flip play mirrors the side
  and moves a WR carrier (and a WR in motion) to the other WR.
- **Motion** (#555, `src/sim/motion.gd`): the first snap (Space, or the bot offense's snap) starts the motion
  instead of snapping. The man in motion jogs his path at `MOTION_SPEED` (6 yd/s) and the ball is snapped
  when he has run the play's cue, so he takes his speed into the play: his route starts where he is, and a jet sweep
  carrier comes into the handoff at full speed. Space again while he moves snaps at once. No play call, audible or
  Flip play once he moves. Kickoffs, kick plays and Chaosball have no motion. Online the host moves him; a
  snapshot bit (`MOTION_FLAG`) tells clients he's moving, for route art and the call lock.
  A play with no drawn motion lets the QB send a man himself (Z, #348, [offense.md](offense.md)); a drawn one
  keeps the QB's key locked out.
- **Defense:** rush and QB spy (shadow the QB 6 yd off, attack when he runs or holds it 3.5 s) work for any
  player, DL included; zone players drop to the spot (deep from 14 yd past the line); man defenders trail the
  receiver drawn for them. A defender with no job in the call gets a default (CB: man on his side's WR; S: deep
  zone; DL: rush; LB: spy).
- Bots always use the default playbook. The menu lists a run only when its carrier is on the field, so a WR
  end around also shows in 3v3, which has no RB.

## Design decisions
- **A play is per roster slot** (`Roster.PAIRS` index): one playbook works at its own size, and a 7v7 playbook's
  OL jobs are simply ignored in 5v5. The pick is per size so the menu never offers plays drawn for players that
  aren't on the field.
- **Built-in plays keep their name-based actions** (`play`, `defense`), so recordings, tests and older code paths
  are untouched. Custom plays go over the wire whole (`cplay` / `cdefense`), validated field by field
  (`Playbook.sanitize_play`); the host never needs anyone's playbook file.
- **Custom calls don't ride snapshots.** The first version put the call in every pre-snap snapshot; a 7v7 pre-snap
  snapshot was already 1392 of its then 1400-byte budget (the real limit is 1364, #645) and the calls added up to 940 bytes. Now the host sends a call
  once, as a reliable `custom_call` event, and the snapshot's `pl`/`dc` say `"*"` (smaller than any built-in
  name). A peer seated mid-match missed those events, so the host sends it the calls in effect (`World.custom_calls`)
  right after its welcome (#513); before that it showed "Custom play" and no drawn-route art until the next call.
- **The pitch reuses the snap's flight** (`ball_flight.gd` `step_snap`) instead of a lateral pass: a thrown ball would be
  catchable by defenders, droppable, and counted as a pass. A pitch can't be intercepted or fumbled in the air.
- **The menu stays top right and two rows tall** so it never covers the line (the HUD test pins it to the top 45%
  of the screen); tabs and pages handle long playbooks. Diagrams draw from alignments, not live positions, so
  cards only redraw when the plays, the tab or the formation change.
- **Pre-selecting the playbook's first play is done by one player per team** (slot 0) so two teammates' clients
  never race. Not done for bots or when no custom playbook is picked. It keeps the huddle (`cplay` with `"h"`):
  only a player's own pick breaks it.
- **Formations are playbook data, plays point at them.** A play stores a formation index; `Playbook.resolve`
  copies the formation's spots into the play when it is drawn or called, so one MOVE edit updates every play using
  it, and a call over the wire carries its own alignment (the host needs no playbook file). The center never moves:
  he holds the ball on its spot, and the snap flies from wherever he stands.
- **The huddle never blocks a snap.** Rejected: Space only breaking the huddle, which would make every snap path (the
  play clock, the bots, Space, tests) wait out the jog. Instead a snap from the huddle places the offense
  on the line first: the snapped state is identical to a down without a huddle (a 10-minute bots-vs-bots match
  samples the same live positions every 0.5 s with and without it, at every size, 2026-11-30). The huddle is a
  `Match.huddles` switch that `main.gd` turns on in real matches; bare
  `Match` (unit tests, simulations) lines up as before. The one exception (#542) is a defense still in its
  huddle after the offense broke: that snap waits. Otherwise a bot offense snapping on its 5 s clock left a human
  defense about 4 s, and a human QB could snap before the defense had picked.
- **The defense first broke with the offense** (#530: "they line up as the offense comes out"). That left a
  human defense no huddle against a bot offense, which breaks at 1.2 s (#542). Now a defense a human calls
  (`World.defense_picks`, set each pre-snap tick by `AI.presnap_tick` from the human list) breaks on its own
  call, and the 6 s cap keeps it from stalling the game. A bot defense still breaks inside `break_huddle`.
  Tried first: every defense keeps its huddle and a bot defense breaks on the AI's next tick. That
  refused a QB's Space in the same tick as his pick (`tests/flow/segments/playbook_call.gd`), and online a
  play and a snap arriving in one batch.
- **A down set up while still huddled first hands every facing back.** Without it the ring's inward facing leaked
  into the next lineup (a QB facing his own end zone, and a tackle that became a fumble in
  `tests/flow/segments/tackle_getup.gd`). Likewise an athlete view takes the sim's facing on the snap's tick
  (`player.gd sync`): a snap from the huddle lines up and snaps in one tick, and a view standing still kept its
  last wanted facing (#422), so the QB stayed turned into the huddle (`tests/flow/segments/huddle_snap_facing.gd`,
  and `tests/visual/dive_reach_test.gd` caught it on a receiver).
- **The menu owns the mouse only while it is up**, rather than for the whole pre-snap: Q gives the QB his
  pre-snap look and aim back, and the snap closes the menu anyway.
- **Practice is a drill kind (`plays`), not a match option**, so it inherits everything a practice skips (clock, toss,
  huddles, replays, leaderboard, XP). A rep re-runs `Match.start` on the chosen line instead of `Match.next_play`, so no
  scoring or down logic needs a practice exception. The editor pauses the tree instead of blocking keys one by one:
  the play name field takes letters the match would read as moves.

## Code and tests
- `src/sim/playbook.gd` — the data model, validation, formations (`resolve`, `spots_of`), defaults as data, pull geometry.
- `src/sim/huddle.gd` — gather, break, jog, line up. `Match.huddles` (on in a real match, `main.gd configure`).
- `src/sim/world.gd` — `call_custom_play`, `call_custom_defense`, `slot_of`, `block_of`, `pull_path`,
  `is_pitch`, `alignment`, `spot`, `set_spot`, `_apply_spots`, `current_formation`, custom-aware
  `run_block_assignments`, `man_assignments`, `defense_assignment`, `flip_play`, `recall_call`, `handoff` (pitch),
  `emit_custom_call`, the huddle hooks in `setup_formation`, `snap`, `step` and `_sync_ball`.
- `src/sim/motion.gd` — pre-snap motion: start on the snap, move along the path, snap on the cue.
- `src/sim/ai.gd` — pulls (`_pull`), spies (`ai_steer.gd` `spy`), custom DL jobs, the bots' huddle.
  `src/sim/ai_run.gd` — the carrier before the exchange (mesh side, pitch man), a bot QB's exchange and option read.
  `src/sim/routes.gd` — routes and run paths as names or points.
- `src/net/protocol.gd` — `cplay`/`cdefense` actions (`"h"` keeps the huddle), calls break the huddle, the `"*"`
  marker, `receive_custom_call`, the huddle bits in `pf`.
- `src/ui/playbook_editor.gd` — the editor, formation mode. `src/ui/play_paths.gd` — board clicks on routes, the
  carrier's path and motion. `src/ui/editor_widgets.gd` — its row widgets. `src/ui/playbook_pickers.gd` — the pre-match pickers.
  `src/ui/playbook_store.gd` — save/load and picks. `src/ui/play_diagram.gd` — the chalkboard drawing.
- `src/game/play_call_menu.gd` — the in-match menu and formation picker. `src/game/components/playbook_caller.gd` —
  picked playbooks in a match, the first-play call, receiving custom calls online. `src/game/components/play_practice.gd`
  — practice: the line bar, reps (`respot`), the in-game editor. `src/game/components/route_art.gd`
  — pulls, pitch, spy art, routes drawn from the line during the huddle. `src/game/main.gd picking_play()` — the mouse.
- Tests: `tests/test_playbook.gd` (validation, formations, sim, AI, wire, storage), `tests/test_huddle.gd`,
  `tests/test_play_design.gd` (#555: carrier, mesh side, option, motion and its cue, editor clicks, diagram, wire),
  `tests/flow/segments/motion_jet_sweep.gd` (real Space starts the motion, the cue snaps, G to the motion man),
  `tests/flow/segments/option_pitch.gd` (the QB runs past the line, H pitches back),
  `tests/visual/play_design_editor_test.gd` (`playbook-editor-option`, `playbook-editor-jet-sweep`),
  `tests/flow/segments/playbook_call.gd` (real keys: the first-play call, RUN tab, a card, Space, G pitches),
  `tests/flow/segments/huddle_play_call.gd` (the huddle, the mouse on the menu, a card breaks it, Q, Space),
  `tests/flow/segments/practice_plays.gd` (PLAYBOOKS → PRACTICE, the line bar, a rep and its reset, edit, save, re-run),
  `tests/visual/play_call_menu_test.gd` (`play-menu-*`), `tests/visual/chaos_play_call_test.gd`
  (`chaos-play-menu-offense`, `chaos-presnap-defense`), `tests/visual/playbook_editor_test.gd` (`playbook-editor-*`,
  `bots-playbook-pickers`), `tests/visual/practice_plays_test.gd` (`playbooks-practice-button`, `practice-plays-hud`, `practice-plays-editor`),
  `tests/visual/huddle_test.gd` (`huddle-play-call`, `huddle-break`, `huddle-lined-up`,
  `huddle-defense-picking`).

## Open issues
- #10 C09 Offense depth: formations, audibles, hot routes, pre-snap motion
