# Replays

Feature-level doc: how this works for players **today** on `main`. Open work: GitHub issues labelled `area:replays` (listed below).

## Summary
Every match is recorded, and every play gets a one-line description of what happened. Big plays replay
themselves offline with a slow-motion finish. At any dead ball you can press V to watch the last play again,
scrub it frame by frame, jump between plays and highlights, and switch between four cameras. At FINAL, V plays
a highlight reel. The whole match is saved to disk and opens in the same viewer from the main menu, the
post-game overview or the command line. Online skip votes, a free camera and clip export are still open (#36).

## How it plays

### Automatic highlight replays (offline)
- Highlights are plays tagged TOUCHDOWN, INTERCEPTION, FUMBLE LOST, TURNOVER, SACK, BLOCKED PUNT or BLOCKED KICK,
  plus any gain or loss of 20+ yards.
  A normal kick return is "kickoff return for 23 yd" (or "punt return"), not a TURNOVER. Its yards count from where
  it was fielded, and length alone doesn't make it a highlight. A touchdown or lost fumble does (#564).
- Every blocked kick is a highlight, on purpose: a block is rare and is the play's big moment wherever the ball ends
  up (#578). BLOCKED PUNT, or BLOCKED KICK for a field goal or extra point. The defense picking it up is a return
  ("BLOCKED PUNT: punt return for 8 yd", yards from where they picked it up), not a FUMBLE LOST or TURNOVER. The
  kicking team keeping it, or the ball rolling out of bounds, is "BLOCKED PUNT: punt for a loss of 12, out of
  bounds", not a run. A fumble after someone has picked the ball up is still FUMBLE LOST.
- 1.96 s after the whistle (`AUTO_REPLAY_DELAY`), a highlight replays once at 1×. By then a tackled carrier is back on his
  feet, so his whole fall is in the clip (#561; it was 1 s). The next play starts at 2 s.
  The clip runs at 0.35× from 1 s before the whistle to 0.5 s after it, which covers the contact.
  A touchdown celebration plays out first: the replay and the next play wait while any view still has one to play (`main.celebrating()`, #450). `tests/visual/td_celebration_test.gd` runs a TD in and checks no celebration frame is under the replay (capture `td-celebration-finishes`; on main the replay cut in at 61 of 89 frames).
  The match is paused while it shows. V or Enter skips it, and a skipped play never auto-replays again.
- Not online (the match keeps running there), not in practice drills, and not after FINAL. The final whistle
  ends an auto highlight that's still on screen, so the summary and Players of the Game take over.
- `--auto-replay=0` turns it off. There's no Settings toggle yet (#36).

### Instant replay and the replay controls

- The scorebug follows the recorded score and possession. On a Classic scrimmage down it also shows down,
  distance, field position and the line to gain. Seeking backward restores the values at that frame (#730).
  Live clocks and timeout meters are hidden during playback. Footage without scorebug samples hides the
  scorebug entirely. Closing the clip refreshes it with the live match's current values.

| Input | Effect |
|---|---|
| V (gamepad Back) | outside a live play: replay the last completed play at 0.5×; at FINAL: the highlight reel; again: exit |
| Enter | back to the game (skips an auto highlight or the reel) |
| Space | pause / resume |
| `,` / `.` | step one frame back / forward (pauses) |
| Home | back to the start of the clip |
| Left / Right | previous / next play (in a match: that play's clip at the current speed) |
| H | next highlight (wraps) |
| [ / ] | halve / double speed (0.25× to 2×) |
| C | camera: Broadcast → End zone → Sky → Player |

- A clip runs on past the whistle to show the fall and get-up, or the touchdown celebration (#561): up to 2 s
  (`Replay.TAIL`), or 3.5 s after a touchdown (`TD_TAIL`), where a scorer who is down gets up before he celebrates.
  It stops sooner when:
  - the next play lines up
  - a replay opens, because that cuts the live fall short. V pressed while he is down shows the fall so far, and the
    play's clip still ends there later (in the reel or the saved file).
  There's no tail after a kick that nobody runs back (#565), or when the play ends while you're watching a replay
  online, because nobody's fall is drawn then.
- Held movement, sprint and block controls on the host apply again when the host closes the replay.
- The recorded offense selects the two-way roster's offensive and defensive body builds (#625).
  The period in the recorded clock context also selects the team colors at each end. A pre-snap frame
  takes both from the play lining up, the next one (#991), not the play before it. When either
  field is missing, the current scene supplies the corresponding builds or colors.
- Cameras: **Broadcast** is a zoomed shot from high on the near sideline, panning with the ball. **End zone** is
  behind the offense. **Sky** looks down from above. **Player** is the normal follow camera. The view cuts into a
  replay and on every camera change, then tracks smoothly.
- The replay overlay (`src/game/replay_overlay.gd`) shows:
  - a REPLAY / HIGHLIGHT / HIGHLIGHT REEL badge with a blinking dot
  - the speed (or SLOW-MO / PAUSED) and the camera ("BROADCAST VIEW")
  - the play summary ("TOUCHDOWN: PASS FOR 31 YD")
  - the play number, game clock, down and distance, and highlight count
  - a progress bar, and the key hints as a backed bar of key + action pairs above the scorebug (#116)
  The scorebug stays up. Live-only widgets are hidden during the replay and restored afterwards, including the
  event banner and the hot-route pill over the next down (#729). An auto highlight starts 1 s after the whistle, while
  a TURNOVER or BLOCKED PUNT banner can still be up (#607).
- On the field, the blue line marks the recorded play's line of scrimmage when available (#624).
  The live first-down marker, routes, neutral-zone barrier and chains are hidden until you leave
  replay. A recording without a line of scrimmage leaves the field clear.
- Before a snap (the saved viewer plays those frames), the recorded scorebug draws the line of scrimmage,
  the line to gain (not on goal to go) and the neutral-zone wall where the live field had them on a Classic
  scrimmage down (#570, `field_markers.gd` `presnap_row`). The wall has no glow near athletes and no
  ripples, which follow the live ones. Kickoffs and files before v9 (no scorebug) show none.
- Offline, the match is paused while you watch. Online, the host's match keeps running underneath, and your own
  input isn't sent while the replay shows.
  Its rulings, score and network messages still happen, but its banners, camera shake, fireworks, crowd roar and
  sound cues don't show over the replay (#567). The carrier glow is under the replayed ball carrier, not the live one.
- A joiner can replay the downs their client received. New downs keep recording while a replay is on
  screen, so a play that finishes during the clip is available the next time they press V.
- Players of the Game waits while a replay or the reel is on screen.

### Saved replays and the viewer
- At FINAL the match host (or offline player) saves `user://replays/<timestamp>.replay` and prints `REPLAY saved: <path>`.
  The host records the ongoing match even while watching or pausing an instant replay.
  `--replay-dir=DIR` overrides the folder.
- Open one from **Main menu → Replays** (newest first; test files skipped), the **Watch replay** button in the
  post-game overview, or `-- --replay=FILE`.
- The viewer rebuilds the match size and mode from the file and plays the whole match from the start at 1×.
  It uses the same keys as above. Left/Right and H jump within the continuous recording, and V exits.
- Files saved before the quarters change (#130) carry `H1`/`H2` clock text. `Replay.load_file` rewrites a leading
  `H1 `/`H2 ` clock token to `1ST HALF `/`2ND HALF ` in each play's `context` and `label` (#192); new files are unchanged.

### What is recorded
- 30 frames per second (`Replay.FRAME_EVERY` = every 2nd 60 Hz tick): phase, ball x/y/z, and each athlete's
  x/y plus a flags value. Facing, score and HUD state are not recorded.
- Pre-snap frames pose the views as live did (#570): a still lineman crouches in his stance, and so does a
  still LB, CB or S, in the huddle and lined up. `Replay.sample()["stance"]` holds it on the snap's own
  frame too, so an instant replay opens on the stance and the linemen rise from it. It's read from the
  recorded phase, which every file version has, so older saves get it too. Who stood up to roam (`set_lock`)
  isn't recorded, since the flags float is full: bots never do, and a defender a human stood up crouches in
  the replay when he stops. Facing isn't recorded either (#209), so a replayed huddle doesn't face its middle.
- The phase value also holds the ball (#557), in higher bits: its state, its holder, and whether a passer has it in
  both hands (`Replay.ball_state`). A replayed carrier holds the ball in the same pose as live. A replayed pass points
  along its flight and spirals at the replay's speed. `Replay.flight_trail` (`replay_trail.gd`) reads its trail from the frames, so the
  trail is right after a pause, a seek or a step back. The landing marker is for live play only.
- Kickoff frames record a kickoff flag, and the kick records the kicker's spot (#559). Saved playback
  shows the ball on its tee before the kick. The empty tee stays where the ball left it, including
  in instant replays that start at the kick. Both states follow the playback position after a seek.
- Moves that no frame shows are stored beside the frames as `moves` (#558): the frame each starts on, the event name,
  the athlete and the direction. Throws, kicks and touchdown celebrations are recorded. `Replay.active_moves` gives the time since the move
  started, on the replay's clock. The passer plays the live release animation from that point and turns to face the
  throw. A pause holds the pose, slow motion slows it, and a seek shows the right part.
- A kick (`kick`, with its kind as a fifth entry, #477) is stamped on the tick the sim kicked, which can fall between two
  frames, for kickoffs, punts, field goals and PATs. The replayed kicker plays the live leg swing (#424) from it on the
  replay's clock (`replay_anim.gd` sets `kick_t`), so it meets the ball on the same tick as live, holds on pause and slows
  with slow motion. The run-up before a kickoff or field goal (`kicking.md`) is drawn from the same move (#995): from
  the lineup he waits behind his spot, runs in over the last `run_time` and is on it on the kick tick, and the kicked
  ball leaves the tee or his instep, easing onto the recorded flight over `LAUNCH_BLEND` of recorded time (#1018). Both
  follow the replay's clock. A kickoff's clip opens on the kick, so it skips the run-up (#1022).
- A celebration (`celebrate`, with its kind as a fifth entry, #561) is recorded when it starts, not on the touchdown: a
  scorer who is down gets up first. It starts on its exact tick, which can fall between two frames, and ends with its
  dead ball. `src/game/art/celebration_pose.gd` has the clips and body motion that live and replayed views share; a
  replayed view runs them on the replay's clock.
- That get-up is a move too (`get_up`, #561), recorded on the tick his live view starts it (`player.rising()`, read by
  `replay_motion.gd`). The replay plays `u2/LayToIdle` at `RISE_RATE` (1.6×) from it, ball in hand, until the
  celebration takes over, instead of the prone push-up the dive flags alone would show. Like a celebration, it is
  shown only while the ball is dead. Files without it show the old push-up.
- Tackle and fumble falls are stored as they were drawn, as `falls` (#561, `src/sim/fall_track.gd`): one sample per frame
  from contact until he is back on his spot. A sample has the pelvis in the world, the turn of each body bone (not the
  fingers), where the ragdoll's joints sit, and how tightly he hugs the ball. It takes 270 bytes. A fall took
  9 to 14 KB compressed (2026-11-30, Windows, `replay_fall_test.gd`). `src/game/art/replay_fall.gd` records it, then puts
  it back as the last skeleton modifier, on the replay's clock. A new replay or a new match mid-fall stops the recording
  into the old replay, so his next fall records (#889). It blends in over the 3 frames before contact, and out
  over the 3 frames after the fall if he is up. A play with no recorded fall looks as it did before v10. While it shows
  one, the view's `replay_falling` is set, so `components/body_spacing.gd` leaves that body alone as it does a live fall.
- Every fall is kept, because the saved viewer plays every frame of the match (#888). In a 3-minute-quarter all-bot
  7v7 match, 49 falls took 622 KB of a 1.46 MB file (42%), 44 to 60 frames each (2026-12-23, WSL2, headless).
  A fall stops recording after `FallTrack.LONGEST` (300 frames, 10 s), and `load_file` drops a longer one and sorts
  the rest by start. That lets `Replay.falls_at` binary-search the falls that start near the time instead of
  checking all of them.
- Flags (`Replay.F_*` bits) drive the replayed view's clips and poses (`src/game/replay_anim.gd` `choose`, called by `player.gd` `_choose_replay_anim`; `replay_anim.gd` `place` takes each recorded frame), never the live sim:
  - 1 diving, 2 grounded: the dive and lying clips
  - 4 pushing in a block (engaged, below `PUSH_MAX_SPEED` in the sim): the upper-body push, and a backpedal when driven back (#374)
  - 8 reaching for a pass: the catch pose, hands to the replayed ball (#374)
  - 16 signalling a fair catch: the raised arm and the FAIR CATCH label (#198)
  - bits 5-6 the stumble tier and bits 7-12 its ticks left (`Replay.stumble_bits` / `stumble_of`): the stumble lean (#389).
    The view rebuilds the moment from any frame, so seeks, pauses and slow motion show it right without events.
  - bits 13-16 the Line Play clip (`line_pose.gd` `Kind`: grab, chop, hurdle, flip, pancake, shed, and the losing
    side of each; `Replay.line_kind_of`), so a replay shows the same result clips as live (#522; `line-play.md`).
  - bits 17-22 the jump's ticks left (`Replay.jump_left_of`): the lift and the jump clips (#380). `sample()["jump"]`
    smooths it between frames, and `sample()["landed"]` finds the landing and its speed in the frames. The view shows
    both as they are (`jump_pose.show_replay`), so slow motion, a pause, frame steps and seeks stay on the arc and
    never add or miss a landing. A carrier hugs the ball in the air as live, and it rises with his hands.
  - bit 23 (`F_REACH`, v11) the held catch reach (#821, #822): the sim's `reaching`, recorded from the world (not the
    view), so a replay shows the catch pose at full extension, hands to the ball, as live, even outside the automatic
    catch window (8). Older files have no bit 23: nobody reaches. It is the last bit a float32 holds exactly, so the
    flags value is full.
- The recorder stores a sparse spin/dash timer beside the frames (#566). The view uses the recorded
  spin side and remaining time for the live turn easing and dash lean. Pauses and seeks keep or jump
  to that pose, and slow motion advances it on the replay clock.
- Replayed animation runs on the replay's clock, not in real time (#562):
  - `sample()["vel"]` is each athlete's recorded speed. It picks idle, jog or sprint, so slow motion doesn't turn a
    sprint into a jog. He also faces the way he ran, so stepping back doesn't turn him around.
  - `Replay.view_rate` sets the clip speed: the playback speed, or 0 while paused. A frame step while paused moves the
    clips by that step (looping clips go backward too). A new clip shows at once while paused, because a cross-fade
    can't run.
  - `sample()["down"]` finds when a dive or a fall began. The dive, lying and push-up timing come from it, so a pause
    can't get a player up early and a seek shows the right moment. During the tackler's landing (#586),
    the replay advances the same dive-to-prone blend by the recorded time since the tackler touched the turf.
    A direct seek reconstructs the blend, so a paused tackler can still be midway through the landing.
  - Arm and head poses still ease in real time, so they reach the right pose while paused.
- Opening or closing a replay hands each view over at once (`player.gd` `_hand_over`, #569): the next clip starts
  without a cross-fade, the view snaps to its new spot, and its run speed starts from the new side's. A live diver
  still lying prone when the replay closes lies prone again and pushes up (his live dive is kept aside while the
  replay plays). Live taunt bubbles are hidden while a replay drives the view.
- Plays: a snap opens a play, and tackle, out of bounds, touchdown, incomplete or explosion closes it. So does a kick
  that nobody runs back (#565): "kick good from 37 yd" (a field goal or extra point), or "punt, fair catch" and the
  like for a touchback, out of bounds, downed or fair catch. These have 0 yards and are never highlights. Each play stores:
  - the line of scrimmage, the offense and the QB at the snap
  - pass or run (a throw makes it a pass)
  - tags from interception, recovery-turnover and blocked-kick events and the `tackle` event's `sack` flag (#911) (the first pickup of a blocked
    kick isn't a recovery-turnover; the sim's loose-ball `recovery` event carries its spot, `at`)
  - `whistle`, the frame it ended on. Since v10, `end` (where its clip stops) can be later (#561)
  - yards (end spot minus LOS, clamped to the goal lines; the offense always attacks +y)
  - a summary, a highlight flag, and the clock/down context
  Label: `Play 7 (Q2 1:12, 3rd & 4 at OWN 30): TOUCHDOWN: pass for 31 yd`.
- File: zstd-compressed Godot `store_var` of `{version: Replay.VERSION (11), meta: {size, mode}, plays, moves, falls, frames, evasions, scoreboard}`.
  Loading never decodes objects.
  Version 3 only adds flag bits 4, 8 and 16 in the same float, version 4 the stumble bits, version 5 the ball bits
  in the phase value, version 6 the Line Play clip bits, version 7 `moves` and the jump bits, and version 8 the
  kickoff flag, the play's kick spot and the evasion timers. Version 9 adds the optional `scoreboard` timeline. Each
  row records the first frame where the scorebug state changed, and playback uses the most recent row at or before
  the current frame. Version 10 adds `falls`, the `celebrate` and `get_up` moves, and a play's `whistle`: its `end`
  can be past the whistle. `load_file` drops any fall it can't play (`FallTrack.is_valid`) and keeps the rest of the
  file. Version 11 adds the held reach bit (23, #822). `kick` moves (#477) came without a bump: a move is already
  `[frame, name, id, dir, kind]`, and a build that doesn't know a name skips it, so an older build plays those files
  without the swing. The athlete and ball frame layout stays the same. Older files default missing flags and timers
  to zero. Before v5 the ball is drawn at its recorded spot, before v7 throws and jumps have no pose, before v8
  kickoffs play without tee metadata and spin and dash poses are absent, and before v10 nobody falls or celebrates
  and clips end at the whistle. Version-1 files still load. Their plays have no tags, so they have no highlights.
  A file with no `version` key counts as version 1 and loads.
- A file stamped above `Replay.VERSION` came from a newer build and is refused (#382): `load_file` returns false, keeps
  what was loaded, and sets `load_error` ("This replay is from a newer version of Crater Bowl (replay v12, this build reads
  up to v11). Update the game to watch it."). Picking one in **Main menu → Replays** keeps you on the menu with that reason
  in the status tab.
- The Replays list shows each file's version (`2026-11-29T14-02-11 · v7`), and greys a newer build's file and tags it
  `(newer version)` before you pick it (#502). `src/ui/replay_list.gd` `peek_version` reads the stamp from the file's
  first 36 bytes, because `save()` has always written `version` as the first key, so it sits at a fixed spot in Godot's
  binary serialization. Opening a compressed file decompresses only its first 4 KB block: 30 peeks of a 720 KB replay
  took about 6 ms against about 190 ms for 30 full decodes (2026-12-02, Windows 11, headless). A file whose stamp
  can't be read that way (a hand-made one without `version` first, or not a replay) lists with no version, and picking
  it still goes through `load_file`. No format change and no `VERSION` bump: every saved file already leads with its stamp.
- A replay launch whose file won't load (newer build, not a replay, or gone) never starts a match instead (#501). A
  menu launch, such as the post-game **Watch replay** button (which skips the Replays screen's check), goes back to the
  menu with the reason in the status tab. The game overview stays: the menu reopens on it and the footer still offers
  **Last game** (#594). `-- --replay=FILE` prints `REPLAY load failed: <path>: <reason>` and exits 1.

## Design decisions
- Playback is view-only: views read interpolated replay frames, and the sim is never rewound, so replay can't desync a match.
  Capturing on the authoritative tick keeps the saved match continuous as the host's view shows an earlier play.
- The first replay sample releases any live tackle fall or get-up and snaps the athlete onto
  the recorded timeline, even on a short rewind. Live tackle and fumble events cannot start a
  fall in a replayed view (#376).
- Replayed falls use the recorded poses and don't run the ragdoll again (#561). It's live physics, so it couldn't be
  paused, slowed down or seeked, and it could land differently. Bone turns alone aren't enough: the ragdoll moves joints by a few
  cm, which turned the head up to 5° off. With the joint positions stored, every bone is within 0.6° of live.
  Network messages are unchanged: each player records the falls drawn on their own screen.
- Why the automatic replay waits 1.96 s: opening a replay earlier cuts off the get-up (a 1.0 s wait on the turf, then
  0.96 s to get up). Only offline play is affected, because automatic replays never run online.
- Plays are classified by the recorder from sim events, so the sim needs no replay-specific code and saved files carry their highlights.
  Joining clients use the host's snap and ruling events to bracket their locally interpolated frames.
- The push, catch and line-clip bits are view rules evaluated on the sim (`replay_bits.gd` `of`, with `player.gd` and `athlete_look.gd` constants, `line_pose.gd` `kind_of`). Push: engaged and slower than
  `PUSH_MAX_SPEED`, by the athlete's sim speed, so the replay's playback rate (half speed, slow-mo) can't turn it on or off.
  Catch: the live view's catch window (`watches_ball`, near where the ball comes down, the last `CATCH_LEAD` s of flight)
  without its camera gate. `main.gd` computes them on frame ticks only (`replay.frame_due()`) and passes them to
  `replay.capture`, so the recorder in `src/sim` stays free of `src/game`. The fair-catch bit comes straight from the sim
  (`fair_catch_id` while live).
- Spin and dash use sparse per-frame timers (#566). They leave room in the float32 flags and reflect moves
  interrupted before their full duration. The timers and spin direction already arrive in match snapshots.
- Facing isn't recorded (#209): a replayed view turns to its motion, except while the recording has it pushing, when it holds
  its facing (as live).
- The handoff exchange on screen (#556, `ball_exchange.gd`) is live-only. It is driven by live sim events that a
  replay doesn't record, and it reads the live ball's holder, so in playback the ball goes straight to the recorded
  holder's hand. Opening a replay mid-handoff ends the live exchange so it can't pose the replayed hands.
- Playback hides dust from live tackles and breakups. Live contacts can emit dust again as soon
  as you return to the match (#438).
- One gate keeps the live match's effects off a replay (#567): `presentation.gd` `on_event` only keeps its bookkeeping
  (the passer, the overlay's play summary and flag) while `main.replay_active`, `overlay.gd` `refresh` hides every
  banner (event ones and the FIRST DOWN / SWITCH ENDS ones it derives), and the Sfx component drops the live cues
  (and its huddle state, so a huddle that broke under the replay doesn't clap when it closes).
  A banner up when the replay opens is cut too. Fireworks already in the sky when V is pressed burn out on their own.
- Newer replay files are refused, not loaded with a warning (#382). Every version so far shares one frame layout, but a
  newer one may not, and a misread layout plays garbage with nothing to say why. Refusing is the one behaviour that can't
  mislead. Bump `Replay.VERSION` whenever the file layout or a field's meaning changes; additive flag bits that older
  builds can safely ignore (v3 to v11) still bumped it, which means an older build now refuses those files too.
- Only highlights auto-replay. Replaying every play would train players to skip.
- No director AI picking cuts per frame: it needs a lot of tuning and belongs with the free-cam theater (#36).
- The replay overlay is its own CanvasLayer (`process_priority` 100, after the match overlay). It finds match-overlay
  widgets by name, so a rework of `overlay.gd` can't break replays.
- Scripted flow tests turn auto replay off (their timings assume the offline sim never pauses) and turn it on only
  for the B04a steps.

## Code and tests
- `src/sim/replay.gd` contains:
  - the recorder and the play classifier (summaries, tags, highlights)
  - playback: time, speed, seek, clips, slow motion around the whistle, reel, frame-step, progress, interpolation
  - save/load entry points (the compressed container and version checks are in `src/sim/replay_file.gd`)
- `src/game/main.gd` contains:
  - `toggle_replay`, `maybe_auto_replay`, `replay_key`, `stop_replay`
  - `replay_camera_pose` / `_replay_camera`, `replay_hud_text`
  - `open_replay`, `_save_replay`, `_render_replay`
- `src/game/components/replay_motion.gd` records falls and celebrations, and shows the replayed falls.
- `src/game/replay_overlay.gd` is the broadcast replay overlay. `src/game/replay_scorebug.gd` reads the frame
  samples from `src/sim/replay_scoreboard.gd` and updates the match scorebug.
  `replay_scorebug_test.gd` captures the recorded scorebug on each side of a possession change, the restored
  live view and an older file with no scorebug. The `replay_scorebug` gameplay segment exercises replay keys,
  `test_replay.gd` covers save/load, and `net_client.gd` checks the joiner keeps recording the host scorebug.
- `src/ui/main_menu.gd` has the Replays screen and the post-game "Watch replay" button; `src/ui/replay_list.gd` lists
  its files and labels each row with its version (`list`, `peek_version`, `label`).
- `src/ui/controls.gd` has the V / gamepad Back binding and the viewer help line.
- Tests:
  - `tests/test_replay.gd`: capture rate, bracketing, interpolation/seek/speed, save/load size, summaries/yards/context,
    highlight tags, slow-mo + reel, frame-step/progress, old files, the block / catch / fair-catch flag bits, v2 files,
    the version check (newer refused with a reason, current / older / unstamped load, save stamps `VERSION`)
  - `tests/test_kick_runup.gd` (#477): kickoff, punt and field goal `kick` moves land on their tick (between frames
    too), survive save/load, are absent from a v10 file, and drive a replayed view's swing, the replayed run-up (where live
    drew it, seeks, pause, slow motion, #995) and the replayed launch from the instep (#1018). `tests/visual/kick_runup_test.gd`
    captures the V replay of a kickoff paused mid run-up (`kick-replay-runup`) and at contact (`kick-replay-contact`),
    `tests/visual/punt_launch_test.gd` a punt's at contact (`punt-replay-contact`); the `kick_runup` flow segment checks the
    replayed swing against live on each recorded tick after a real field goal
  - `tests/test_replay_sides.gd` checks play, period and missing-data handling, and pre-snap frames (#991).
    `tests/visual/replay_sides_test.gd` captures the recorded and live ends after a turnover.
  - `tests/visual/replay_newer_version_test.gd`: the list shows each file's version with the newer one greyed and tagged
    (capture `replay-list-versions`), and picking it stays on the menu with the reason (capture
    `replay-newer-version-refused`); `tests/test_out_of_game.gd` `test_replay_rows_show_file_version`: the version peek
    and row labels, including files with no readable stamp
  - `tests/visual/replay_load_failed_test.gd`: Watch replay on a newer file, and a menu launch of a missing one, return
    to the menu with the reason (capture `replay-load-failed-menu-status`); `tests/test_replay_launch.gd`: the CLI exits 1
  - `tests/test_stumble.gd` (stumble bits in recorded frames) and `tests/visual/stumble_test.gd` (`stumble-replay`: the
    lean from the V instant replay's flags alone)
  - `tests/visual/replay_poses_test.gd`: a staged block, catch, held reach and fair catch, recorded and replayed: captures
    `replay-block-push`, `replay-catch-reach`, `replay-held-reach` (#822: full extension from `F_REACH` alone, the ball
    2.4 yd out), `replay-fair-catch`
  - `tests/test_reach_online.gd`: the held reach survives record, save and load on exactly the frames it was held; a v10
    file loads with nobody reaching (#822)
  - `tests/test_replay.gd` also covers the recorded holder, two-hand hold, flight direction and trail, and v4 files;
    `tests/visual/replay_ball_test.gd` compares each hold with live and checks the pass: captures `replay-carry-live`,
    `replay-carry`, `replay-passer-live`, `replay-passer`, `replay-pass-flight`
  - `tests/test_replay.gd` (a throw is recorded, follows the replay clock, and survives saving) and
    `tests/visual/replay_throw_test.gd`: a real rollout throw, live and replayed (pause, step back, exit): captures
    `replay-throw-live`, `replay-throw`
  - `tests/test_replay.gd` covers spin direction, dash timing and older files. The `replay_evasion` flow segment
    exercises the replay controls, and `tests/visual/replay_evasion_test.gd` captures the spin and dash.
  - `tests/test_replay.gd::test_capture_records_the_jump` and `tests/visual/replay_jump_test.gd`: a real Space jump
    replayed with V and paused at the peak: captures `replay-jump-live`, `replay-jump-peak`
  - `tests/test_replay_dive_pose.gd` checks the timed landing blend and recovery stages.
    `tests/visual/replay_tackler_dive_test.gd` compares the same tackler live and in replay after a tackle and a strip.
  - `tests/test_replay.gd` (recorded speed and time down, `view_rate`) and `tests/visual/replay_clock_test.gd`: a
    sprint at half speed, paused and stepped both ways, and a dive paused and seeked: captures `replay-paused-sprint`,
    `replay-paused-prone`
  - `tests/test_kicking.gd` and `tests/test_fair_catch.gd` (kicks nobody runs back) and
    `tests/visual/replay_field_goal_test.gd` (a field goal, replayed with V): capture `replay-field-goal-label`
  - `tests/test_kicking.gd` (real kickoff and punt returns), `tests/test_replay.gd` and
    `tests/visual/replay_kick_return_label_test.gd` (a long kickoff return, replayed with V): capture `replay-kick-return-label`
  - `tests/test_kicking.gd` (real blocked kicks: returned by the defense, scoop and score, kept by the kicking team,
    rolled out of bounds), `tests/test_replay.gd` (a real fumble after the block) and
    `tests/visual/replay_blocked_punt_label_test.gd` (a blocked punt run back, replayed with V): capture
    `replay-blocked-punt-label`
  - `tests/test_replay_fall.gd` (clip length, slow motion, fall data and bad files, v7 files, celebrations, joiners) and
    `tests/visual/replay_fall_test.gd`: a tackle, a fumble and touchdowns by a runner and a diver, each measured live and
    replayed (pause, seek, blends, exit). Captures `replay-fall`, `replay-get-up`, `replay-fumble-fall` and
    `replay-celebration`, each with a `-live` one
  - flow segments `replay_tail` (an automatic replay shows him fall and get up; V mid-fall ends the clip there),
    `replay_tail_host` (no tail for a play that ends while the host watches a replay) and `replay_fall_reconfigure`
    (a reconfigure or a new replay mid-fall: his next fall records into the new replay, #889)
  - `tests/visual/replay_arms_test.gd`: replayed views run, not the live sim's clips
  - `tests/test_replay_presnap.gd` (a real down with huddles: the stance in the huddle, lined up and on the snap's
    frame, then standing; the recorded pre-snap lines) and `tests/visual/replay_presnap_test.gd`: captures
    `replay-snap-stance` (V paused at the snap), `replay-presnap-huddle` and `replay-presnap-lineup` (the saved viewer)
  - `tests/visual/replay_handoff_test.gd` and the `replay_pose_handoff` flow segment: a prone diver and a live taunt
    across V open and close (no blend, prone again, bubble hidden then back, no jog on the spot): captures
    `replay-handoff-open`, `replay-handoff-live`
  - `tests/visual/replay_live_touchdown_test.gd` and the `replay_live_touchdown` flow segment: the host scores a live
    touchdown under a paused replay (no banner, shake, fireworks, crowd or whistle; the glow under the replayed QB;
    no huddle clap on V; the next live event shows after V): capture `replay-live-touchdown`
  - `tests/game_flow.gd` (real keys): V replay, auto highlight after a TD, overlay, camera, frame-step, skip,
    no re-trigger, widgets restored, final whistle ends an auto highlight, the reel at FINAL with postgame waiting
  - `tests/test_out_of_game.gd`: replay listing

## Open issues
- #36 B04 Instant replay + highlight clips (remaining after B04a: online skip vote, free-cam theater, clip export, Settings toggle)
- #723 Headless replay scene reconfiguration can read a detached transform.
- #1022 Kickoff instant replays open on the kick, so they skip the kicker's run-up.
