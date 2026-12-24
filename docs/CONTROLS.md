# Controls (Gridiron-style layout)

| Key | Before the snap | During the play |
|---|---|---|
| WASD | Move | Move (relative to the camera; for the passer, relative to the aim) |
| Shift | Sprint | Sprint |
| Space | Snap (offense). Defense: **double-tap** to break stance (LB, CB, S). The offense can't move before the snap. | **Jump** (stamina; more when chained). Returner while a kick is in the air: fair catch |
| **Q** | Open / close the play picker | **Spin left** |
| **E** | | **Spin right** |
| **H** | QB: pick a receiver to hot-route (left WR, right WR, RB, none) | |
| **F** | Cycle your route. QB: change the picked receiver's route (hot route, #347) | **Dive**: tackle attempt on D; with the ball, dive for yards, down where you land (score if you cross the goal line) |
| **R** | | **Dash** forward, only with a move charge (no charge: nothing happens) |
| Hold RMB | | **Grab**: block the rusher in front of you (was "shield" before #517) |
| **Hold C** | | **Low**: chop (blocker) or dip (rusher) at contact (#517; the contact read that uses it is #518) |
| LMB / J | | Throw. Passer: **hold to charge distance, release to throw** |
| **Hold X** | Taunt wheel: drag toward a taunt, release to perform | Taunt wheel |
| **Hold U** | [Team quick chat](features/social.md#team-quick-chat-861) | Drag toward a preset and release. The center cancels |
| **B** | [Team ping](features/social.md#team-pings-862): mark the spot or athlete at the screen center for your team | Same |
| **Y** | [Text chat](features/social.md#text-chat-863): opens the box on the team channel. Tab switches team / all, Enter sends, Esc closes. While the box is open every key types, so your athlete stands still | Same |
| Mouse wheel | **Camera zoom**: up = closer, down = further (clamped, saved). Middle click resets. Does nothing in QB POV aim | Camera zoom (same) |
| **T** | Team timeout (outside live play) | |
| **K** | Kicking team: cycle the kick call (punt, field goal, none). Rebindable since #207 | |
| G | | Handoff |
| Hold Tab | Scoreboard | Scoreboard |
| Enter / V | Next play (after the whistle) / instant replay | In the football lobby: ready / [preferred position](features/online.md#team-and-position-online) |

Spins and dashes spend **move charges** (2 max, refilled as you run, about 20 yards per charge). The two
circles by the stamina bar are the meter: R dashes when a circle is full. A spin is angled 35° left (Q) or
right (E) of the way you're facing. A dive tackle that lands mid-spin misses, and a spin sheds a block.

Taunts are cosmetic. There are 8, rate-limited to one per second, and everyone in the match sees the animation and speech bubble.

### Taunt wheel (#139)
- **Hold X** (C before #517) and a radial wheel opens at screen centre, one slice per taunt (slice 0 straight up, then
  clockwise in `src/sim/emotes.gd` order). The mouse cursor is captured while it's open.
- **Drag** the mouse: a knob moves out from the hub and the slice it points at lights up gold, with its
  speech bubble in the hub. The camera, the passer's aim and the orbit hold still while the wheel is open.
- **Release X** to perform the highlighted taunt. Release with the knob back in the hub (24 px dead zone)
  to cancel.
- **Tap X** (under 0.25 s, never leaving the dead zone) repeats your last taunt (the first time: Bring It).
  Picked over "tap cancels" so the one-key quick taunt from before #139 keeps working; cancelling is still
  one drag back to the centre.
- The mouse wheel no longer touches taunts (it used to scroll a list at the right edge). It zooms the
  camera (#140), but not while the taunt wheel is open.
- Opening the menu (Esc), a replay starting or the window losing focus closes the wheel without a taunt.
  Online, only the chosen taunt id is sent (`emote` action), as before.
- The 1 s taunt cooldown also runs while you're stance-locked before the snap, so you can taunt more than
  once in a pre-snap (#240: since #142 it only ran for athletes who could move).
- Gamepad: hold **RB + D-pad down** (#207) to open the wheel; releasing D-pad down performs, and a tap repeats
  your last taunt. While it's open the right stick picks a slice like the mouse (#33).

### Why this layout (#138)
The defaults match Gridiron's: WASD, Q/E spin, F dive, R dash, T timeout, C taunt. Next play used to be R;
it moved to **Enter**, which already means "go on" elsewhere (lobby ready, skip a replay) and does nothing
during play. Space was the other candidate, but Space is the snap and break-stance key: one key that both
advances and snaps makes a double press after the whistle start the next play blind. The play also auto-advances `NEXT_PLAY_DELAY` after the whistle, so Enter only skips
the wait. Settings saved before this change are migrated (`Controls.migrate_bindings`): actions you never
rebound take the new keys and rebound actions keep theirs. If one of your keys already sits on a new default
(say you had moved dash to R), the moved actions keep their old keys so your layout stays exactly as it was.

### Grab and Low (#517, Line Play 2.0)
Design: `docs/design/line-play-v2.md`. The shield is now **Grab** (still right mouse; the sim input key stays
`block`). Line play gets one new button, **Low** (default **C**, rebindable in Settings), which the contact read
(#518) uses: a blocker holding Low chops, a rusher holding Low dips. C was the taunt wheel, and a held line
input can't share a key with a wheel that opens on press and taunts on release, so the **taunt wheel moved to X**
(free, next to C). Settings saved before this (bindings version 2) migrate the same way as #138: an untouched
taunt moves to X and Low takes C; if X or C is already one of your keys, taunt stays on C and Low starts unbound.

Gamepad: **LT is Grab** and **LB is Low**. LT used to be a second sprint (sprint stays on L3, #404), and LB was
the scoreboard, which moved to the RB + D-pad left chord (#207). The design asked
for Low on B, but B is dive / tackle, which a rusher needs at the same moment, so Low went to the free shoulder
next to Grab. Grab has no keyboard action of its own: the pad layer presses a key no keyboard has
(`Controls.PAD_ONLY_KEYS`) and `main.gd` reads it next to right mouse.

## QB POV aiming
While you're the passer (QB before the forward pass, including lining up pre-snap; any ball holder in
Chaosball) the mouse is captured and steers an over-the-shoulder camera:

- **Direction** is where you look.
- **Height** comes from looking up or down. Launch angle = view pitch + 10°, clamped −10°…70°. There is no number on screen (#131): the arc preview shows the height.
- **Distance** comes from holding the throw: charge sets the ball's speed. The bar under the crosshair fills to full power in 0.9 s.
- **Aim-zoom:** while you hold, the camera zooms in with the charge (FOV 65° → 45° at full power) and eases back on release.
- The landing reticle and arc preview show where it will come down.

Everyone else uses the orbit camera: mouse X orbits, mouse Y sets how far ahead it looks
(middle-drag before the snap). The ESC menu releases the mouse. On a gamepad the right stick does
what the mouse does (#33): the passer's look, otherwise the orbit and aim range.

## Camera zoom (#140)
- **Mouse wheel** dollies the follow camera in (wheel up) or out (wheel down), 10% of the default
  distance per notch, eased over about a quarter second. Limits: **0.6x** (3.6 m up, 5.4 m back) to
  **1.6x** (9.6 m up, 14.4 m back). Works pre-snap, live and after the whistle.
- **Middle click** (press and release without dragging) resets to 1.0x. A middle *drag* still orbits.
- The level is saved in `user://settings.cfg` (`[camera] zoom`) and comes back next match.
- **Ignored in QB POV aim**: the wheel and middle click do nothing while you're the passer, so they
  can never move a throw. The POV camera has its own fixed framing and aim-zoom (#109).
- Ignored while the taunt wheel is open, in menus, the lobby, replays and the coin-toss cutscene. Replays and cutscenes
  (POTG, coin toss) use their own cameras at the default framing.

## Gamepad
Xbox / SDL button names. The map is `PAD_BUTTONS` and `PAD_TRIGGERS` in `src/ui/controls.gd`. `src/ui/launch.gd`
turns each pad input into the **default** key in the second column, so a button does whatever that key does at
that moment. Keyboard rebinds don't move pad buttons, and the pad itself isn't rebindable.

| Pad | Acts as | What it does |
|---|---|---|
| Left stick | WASD | Move (digital, past a 0.4 deadzone) |
| Right stick | mouse look | Aim (#33). Passer: X turns the throw, Y lofts it. Otherwise (kicks, other carriers, the camera when not aiming): X orbits the camera, Y sets the aim range. Taunt wheel open: picks a slice. Eased, 0.2 deadzone; any pad |
| A | Space | Snap (offense). Defense: double-tap to break stance. Live: jump. Fair catch while a kick is in the air. Coin toss: skip once the result shows. Replay: pause |
| B | F | Live: dive / tackle. Before the snap: cycle your route |
| X | Q | Live: spin left. Before the snap: open / close the play picker |
| Y | E (H outside live play) | Live: spin right. Outside live play it does H's jobs, since the pad has no pitch button (#662): before the snap the QB picks the hot-route receiver, the instant replay jumps to the next highlight, and the lobby host cycles the quarter length |
| L3 | Shift | Sprint (LT was a second sprint until #517) |
| LT (hold) | right mouse | **Grab** (#517) |
| RT | J | Throw (QB: hold to charge, release to throw) |
| RB (hold) | Ctrl | Lob modifier |
| LB (hold) | C | **Low** (#517). The scoreboard (LB until #517) is now RB + D-pad left (#207) |
| R3 | G | Handoff |
| D-pad up | Enter | Next play (dead ball; offline or host). Lobby: ready. Coin toss: skip. Instant replay: exit |
| D-pad down | R | Dash (live play, needs a charge) |
| D-pad left | 1 | Try, before the snap: extra point kick. Coin toss winner: receive |
| D-pad right | 2 | Try, before the snap: two-point try. Coin toss winner: kick |
| Back | V | Football lobby: [preferred position](features/online.md#team-and-position-online). Instant replay outside a live play. At FINAL: highlight reel. Again: exit |
| LB + Back | U | Team quick chat. Hold, aim with the right stick, release |
| RB + Back | B | [Team ping](features/social.md#team-pings-862) (#862) |
| Start | Esc | Pause / match menu |
| RB + D-pad up | T | Team timeout, outside live play (#207) |
| RB + D-pad right | K | Kick call: cycle punt / field goal / none on a scrimmage down (#207) |
| RB + D-pad down (hold) | X | Taunt wheel; release to taunt, tap repeats the last one (#207) |
| RB + D-pad left (hold) | Tab | Scoreboard (#207) |
| LB + D-pad left | L | QB before the snap: spike (#697) |
| LB + D-pad right | N | QB before the snap: kneel (#697) |

**RB chords (#207).** Every pad input already had a job, so the four actions the pad lacked ride on RB held
with the d-pad (`Controls.PAD_CHORDS`). RB is the Lob modifier, which only matters while a pass is released,
so holding it does nothing else. `Launch` decides when the d-pad button goes down: with RB held it presses the
chord's key instead of the button's own, and the d-pad release lets go of that same key even if RB came up
first. Plain d-pad is unchanged. Rejected: overloading plain buttons by game phase (like #662's Y→H) because a
stray D-pad press calling a timeout is worse than a two-button chord, and the Guide / Share buttons, which not
every pad has and the OS or Steam often takes. Known overlap: a QB holding RB for a lob who presses D-pad down
gets the taunt wheel, not a dash.

**LB chords (#697).** The QB's clock plays (#91) ride on LB, which is Low: it only matters at contact, so a
QB holding it before the snap does nothing else. Only D-pad left / right, whose own jobs (the tries, the coin
toss) never come up in live play, so the chord can't take an input a player needs mid-play; LB + D-pad down is
still a dash for a rusher dipping into a block. Left spikes, right kneels, in the order the prompt reads
(`LB+D-LEFT SPIKE · LB+D-RIGHT KNEEL`). With both shoulders held, RB's chord wins. A chord press lets go of
the shoulder's own action (Low for LB, Lob for RB) until the shoulder is pressed again (#892): LB + Back opens
quick chat during live play, and a carrier who chats into contact must not chop. Rejected: RB + a face
button (a scrambling QB holding Lob who spins or dives would get a spike instead), and a pre-snap overload of
a plain button (a stray press would spend a down).

The live-play pitch (H) has no pad input; R3 pitches on a pitch or option call. Text chat (Y, #863) has none
either: typing needs a keyboard, and the pad's chat is quick chat (LB + Back).

On-screen hints follow the device you last pressed (#309): after a pad press they name the pad input
(`A ×2 TO ROAM`, `PRESS A FOR A FAIR CATCH`, `PRESS RT TO KICK`, `Y picks a receiver`, post-game
`L-STICK DOWN TO SKIP`); a key press or mouse click switches them back. Actions with no pad input above
still show their key.

In game, Pause (Esc / Start) → **Controls** shows the sticks, Start and every gamepad button and trigger.
The reference is generated from the same gamepad bindings the game uses (#298).

## Spectator camera (#869)
A spectator (WATCH, [social.md](features/social.md#watching-a-match-868)) has no athlete, so the keys
that steer one move the camera instead. The pad presses the same keys through `Launch`, as everywhere.

| Key | Pad | Camera |
|---|---|---|
| **Q** | X | Follow the previous athlete (from the broadcast: the last one) |
| **E** | Y | Follow the next athlete (from the broadcast: the first one) |
| **F** | B | Jump to the offense's quarterback, whoever has the ball |
| **Space** | A | Back to the broadcast view |

These are the bound keys of spin left, spin right, dive and snap, so a rebind moves them too, and the
tag over the view names whatever is bound (or the pad buttons after a pad press). Pad Y reaches the
match as H outside live play (#662), which the spectator camera also reads as "next". V (replay), Tab
(scoreboard) and Esc (menu) work as for a player. Team ping (B), the taunt wheel and quick chat do
nothing: a spectator has no team. Behavior and fallbacks: [social.md](features/social.md#watching-a-match-868).

## Where it lives
- Sim: `src/sim/athlete.gd` (move charges, spin/dash, block), `src/sim/world.gd` (`spin(side)`, `evade`,
  `throw_dir`, `emote`, carrier-dive whistle), `src/sim/passing.gd` (`velocity_for`), `src/sim/emotes.gd`.
- Wire: `src/net/protocol.gd` (`spin {s}` / `spin|dash {dir}` / `emote` / POV `throw {d, ang, p}`; flags BLOCK 8, SPIN 16, SPIN_LEFT 32).
- View: `src/game/main.gd` (POV + orbit camera, wheel zoom, mouse capture, keys), `src/game/camera_zoom.gd` (zoom step/clamp/ease), `src/game/taunt_wheel.gd` (wheel UI + release rules), `src/game/radial_select.gd` (direction → slice math), `src/game/player.gd`, `src/game/components/spectator.gd` (spectator camera keys, #869).
- Tests: `tests/test_moves.gd`, `tests/test_live_controls.gd`, `tests/test_taunt_wheel.gd`, `tests/test_camera_zoom.gd`; real-input steps in `tests/game_flow.gd`
  (camera zoom: frames 12300-12390; taunt wheel: frames 12730-12800); captures `tests/visual/taunt_wheel_test.gd`, `tests/visual/camera_zoom_test.gd`.
  Spectator camera: `tests/flow/segments/spectator_cams.gd`, `tests/visual/spectator_cams_test.gd`.
