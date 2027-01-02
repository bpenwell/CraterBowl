extends RefCounted
## Controls: action table, rebinding and gamepad support as a translation layer.
## The match code reads fixed default keys (main.gd); the Launch autoload turns the
## player's bound key / gamepad input into those default key events. Pure + testable,
## except bound(), which reads the player's bindings off Launch for on-screen hints.

## [action id, label, default key]. Gridiron layout (#138): WASD, Q/E spin, F dive,
## R dash, T timeout; next play moved off R to Enter. Line Play 2.0 (#517): C is Low
## (chop / dip at contact), so the taunt wheel moved from C to X.
const ACTIONS := [
	["move_up", "Move up", KEY_W], ["move_down", "Move down", KEY_S],
	["move_left", "Move left", KEY_A], ["move_right", "Move right", KEY_D],
	["sprint", "Sprint", KEY_SHIFT], ["snap", "Snap / break stance (defense: double-tap) / fair catch / jump (live)", KEY_SPACE],
	["throw", "Throw (QB: hold to charge)", KEY_J], ["lob", "Lob modifier", KEY_CTRL],
	["tackle", "Dive / tackle (pre-snap: cycle route)", KEY_F],
	["spin_left", "Spin left (pre-snap: play picker)", KEY_Q], ["spin_right", "Spin right", KEY_E],
	["dash", "Dash (when charged)", KEY_R], ["handoff", "Handoff", KEY_G], ["pitch", "Pitch (QB pre-snap: pick hot-route receiver)", KEY_H],
	["timeout", "Team timeout", KEY_T],
	["spike", "Spike (QB pre-snap: stop the clock, use a down)", KEY_L], ["kneel", "Kneel (QB pre-snap: keep the clock running)", KEY_N],
	["low", "Low: chop (blocker) / dip (rusher) at contact, hold", KEY_C],
	["taunt", "Taunt wheel (hold, drag, release)", KEY_X],
	["quick_chat", "Team quick chat (hold, drag, release)", KEY_U],
	["ping", "Team ping: mark the spot or athlete at the screen centre", KEY_B],   # #862
	["chat", "Text chat (team; Tab: all, Enter sends)", KEY_Y],   # #863: keyboard only, no pad input
	["scoreboard", "Show scoreboard (hold)", KEY_TAB],
	["next", "Next play", KEY_ENTER], ["replay", "Instant replay", KEY_V],
	["try1", "Extra point / toss: receive", KEY_1], ["try2", "Two-point try / toss: kick", KEY_2],
	["kick_call", "Kick call (kicking team pre-snap: punt / field goal)", KEY_K],   # #207: was a fixed K
	["motion", "Motion (QB pre-snap: send a receiver in motion; H picks him)", KEY_Z],   # #348
]
## Pause -> Controls page (#134): a few short sections per tab, each row [label, keys, tooltip].
## A key is an action id (shown as the player's bound key, or its pad input on the Gamepad tab),
## "@Text" (a fixed input: mouse buttons, sticks) or "+text" (plain text after
## the chips). Context that used to sit in parentheses lives in the tooltip.
const PAGE_KEYBOARD := [
	["Move", [
		["Move", ["move_up", "move_left", "move_down", "move_right"], "Relative to the camera; for the passer, to the aim"],
		["Sprint", ["sprint"], "Hold to run faster"],
		["Spin", ["spin_left", "spin_right"], "Live play: spin left / right, sheds a block"],
		["Dash", ["dash"], "Burst forward when a move charge is full"],
		["Dive / tackle", ["tackle"], "Tackle on defense; with the ball, dive for yards"],
		["Jump", ["snap"], "Live play: jump (uses stamina; more when chained)"],
	]],
	["Ball", [
		["Aim / look", ["@Mouse"], "Passer: look higher to throw higher"],
		["Snap", ["snap"], "Starts the play (offense)"],
		["Throw", ["@L-Click", "throw"], "Passer: hold to charge, release to throw. Classic: hold to reach for a pass"],
		["Handoff", ["handoff"], "QB: hand it to the back beside you. On a pitch call it pitches"],
		["Pitch", ["pitch"], "QB: toss it back to the runner, up to 7 yd, never forward"],
		["Zoom", ["@Wheel"], "Camera zoom: up = closer. Middle click resets. Not in QB aim"],
	]],
	["Line and team", [
		["Grab", ["@R-Click"], "Hold to grab the rusher in front of you. Defense: press to jam a receiver at the line"],
		["Low", ["low"], "Hold at contact: chop as a blocker, dip as a rusher"],
		["Ping", ["ping"], "Mark the spot or athlete at the screen centre for your team"],
	]],
	["Game", [
		["Timeout", ["timeout"], "Team timeout, outside live play"],
		["Taunt", ["taunt"], "Hold, drag to a taunt, release. Tap repeats your last one"],
		["Chat", ["quick_chat", "chat"], "Hold the first for a team callout. The second types to your team: Tab switches to all, Enter sends"],
		["Scoreboard", ["scoreboard"], "Hold to show"],
		["Replay", ["replay"], "Instant replay; its controls show on screen"],
		["Next play", ["next"], "After the whistle: skip the wait"],
	]],
]
const PAGE_MORE := [
	["Before the snap", [
		["Play picker", ["spin_left"], "Open / close the play picker"],
		["Cycle route", ["tackle"], "Pick your next route"],
		["Hot route", ["pitch", "tackle"], "QB: pick a receiver, then change their route"],
		["Motion", ["motion"], "QB: send one receiver in motion (the one hot route picked, else the left WR). Snap any time"],
		["Look around", ["@Middle drag"], "Orbit the camera before the snap"],
		["Break stance", ["snap", "+x2"], "Defense: double-tap to leave your stance early"],
	]],
	["Clock plays", [
		["Spike", ["spike"], "QB, before the snap: throw it into the turf. Stops the clock, uses a down"],
		["Kneel", ["kneel"], "QB, before the snap: take a knee 1 yd back. The clock keeps running"],
	]],
	["Kicks and tries", [
		["Fair catch", ["snap"], "Returner: signal before the ball lands"],
		["Kick call", ["kick_call"], "Kicking team: cycle the kick play"],
		["Extra point", ["try1"], "After a touchdown. Coin toss: receive"],
		["Two-point try", ["try2"], "After a touchdown. Coin toss: kick"],
	]],
	["Passing", [
		["Lob", ["lob"], "Hold while releasing a pass for a high arc"],
	]],
]
const PAGE_GAMEPAD := [
	["Move", [
		["Move", ["@L-Stick"], ""], ["Sprint", ["sprint"], ""], ["Spin", ["spin_left", "spin_right"], ""],
		["Dash", ["dash"], ""], ["Dive / tackle", ["tackle"], ""], ["Jump", ["snap"], "Live play"],
	]],
	["Ball", [
		["Aim", ["@R-Stick"], "Passer aim; otherwise camera and aim range (kicks, other carriers)"], ["Snap", ["snap"], ""], ["Throw", ["throw"], "Throw as the passer. Classic: hold to reach for a pass"],
		["Lob", ["lob"], ""], ["Handoff", ["handoff"], "On a pitch call it pitches"],
		["Hot route", ["pitch", "tackle"], "QB before the snap: pick a receiver, then change their route"],
	]],
	["Line and team", [
		["Grab", ["grab"], "Hold to grab; defense: press to jam"], ["Low", ["low"], "Hold at contact: chop / dip"],
		["Quick chat", ["quick_chat"], "Hold, pick a team callout, release"],
		["Ping", ["ping"], "Mark the spot or athlete at the screen centre for your team"],
	]],
	["Game", [
		["Timeout", ["timeout"], "Outside live play"], ["Taunt", ["taunt"], "Hold; tap repeats your last one"],
		["Scoreboard", ["scoreboard"], "Hold to show"], ["Replay", ["replay"], ""], ["Next play", ["next"], ""],
		["Menu", ["@Start"], ""],
	]],
	["Before the snap", [   # #697's clock plays, kicks and #348's motion share a column: a sixth would overflow 1280 px
		["Motion", ["motion"], "QB: send a receiver in motion (the one Y picked, else the left WR)"],
		["Spike", ["spike"], "QB, before the snap: stops the clock, uses a down"],
		["Kneel", ["kneel"], "QB, before the snap: 1 yd back, the clock keeps running"],
		["Kick call", ["kick_call"], "Kicking team: cycle the kick play"],
		["Extra point", ["try1"], "Coin toss: receive"], ["Two-point try", ["try2"], "Coin toss: kick"],
	]],
]
## Short pad names for the Gamepad tab (SDL/Xbox layout).
const PAD_NAMES := {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB", JOY_BUTTON_LEFT_STICK: "L3",
	JOY_BUTTON_RIGHT_STICK: "R3", JOY_BUTTON_BACK: "Back", JOY_BUTTON_DPAD_UP: "D-Up",
	JOY_BUTTON_DPAD_DOWN: "D-Down", JOY_BUTTON_DPAD_LEFT: "D-Left", JOY_BUTTON_DPAD_RIGHT: "D-Right",
}
const PAD_TRIGGER_NAMES := {JOY_AXIS_TRIGGER_RIGHT: "RT", JOY_AXIS_TRIGGER_LEFT: "LT"}
const SYNTH_DEVICE := -42     # marks events we injected (never re-translated)
const STICK_DEADZONE := 0.4
const TRIGGER_ON := 0.5
## Gamepad (SDL/Xbox layout) button -> action
const PAD_BUTTONS := {
	JOY_BUTTON_A: "snap", JOY_BUTTON_B: "tackle", JOY_BUTTON_X: "spin_left", JOY_BUTTON_Y: "spin_right",
	JOY_BUTTON_LEFT_SHOULDER: "low", JOY_BUTTON_RIGHT_SHOULDER: "lob",
	JOY_BUTTON_LEFT_STICK: "sprint", JOY_BUTTON_RIGHT_STICK: "handoff", JOY_BUTTON_BACK: "replay", JOY_BUTTON_DPAD_UP: "next",
	JOY_BUTTON_DPAD_LEFT: "try1", JOY_BUTTON_DPAD_RIGHT: "try2", JOY_BUTTON_DPAD_DOWN: "dash",
}
## Shoulder + d-pad chords, modifier -> {d-pad button: action} (#207): the pad has no free buttons
## left, so the actions it lacked ride on a shoulder held with the d-pad. Launch reads the chord
## when the d-pad button goes down, and its release lets go of the same action.
## RB is Lob, which does nothing until a pass is released (RB + Back pings, #862). LB is Low (#697, the QB's clock plays):
## D-Left / D-Right (the tries), D-Up (next play) and Back (replay) host LB chords.
## A rusher's LB + D-Down still dashes.
const PAD_CHORDS := {
	JOY_BUTTON_RIGHT_SHOULDER: {
		JOY_BUTTON_DPAD_UP: "timeout", JOY_BUTTON_DPAD_RIGHT: "kick_call",
		JOY_BUTTON_DPAD_DOWN: "taunt", JOY_BUTTON_DPAD_LEFT: "scoreboard", JOY_BUTTON_BACK: "ping",
	},
	JOY_BUTTON_LEFT_SHOULDER: {JOY_BUTTON_DPAD_LEFT: "spike", JOY_BUTTON_DPAD_RIGHT: "kneel", JOY_BUTTON_DPAD_UP: "motion",
		JOY_BUTTON_BACK: "quick_chat"},
}
## Gamepad trigger axis -> action (held while past TRIGGER_ON). LT was a second sprint (#404)
## until Grab took it (#517); sprint stays on L3.
const PAD_TRIGGERS := {JOY_AXIS_TRIGGER_RIGHT: "throw", JOY_AXIS_TRIGGER_LEFT: "grab"}
## Pad-only actions: no keyboard action of their own, so the pad synthesizes this key and the
## match reads it next to the mouse button (Grab is right mouse on keyboard, main.gd).
const PAD_ONLY_KEYS := {"grab": KEY_F13}
## Pad names for inputs PAD_BUTTONS can't list (#662): the left stick's moves, and Y for pitch.
## The pad has no pitch button. Outside live play main.gd reads its Y (spin right, which only
## acts live) as H, so a pad picks the hot-route receiver, replay highlights and quarter length.
const PAD_EXTRA := {"move_up": "L-Stick Up", "move_down": "L-Stick Down", "move_left": "L-Stick Left",
	"move_right": "L-Stick Right", "pitch": "Y"}
const PAD_PAUSE := JOY_BUTTON_START
## The main menu's pad inputs (#1007). A and B join Godot's ui_accept / ui_cancel (Launch adds them),
## so a pad presses the focused button and picks in or closes a list like Enter / Esc; MENU_PAD_UI lists them.
const MENU_PAD_UI := {"ui_accept": JOY_BUTTON_A, "ui_cancel": JOY_BUTTON_B}
## Menu hint placeholders for fill(): [keyboard name, pad name].
const MENU_HINTS := {"{menu_play}": ["ENTER", "A"], "{menu_mode}": ["TAB", "LB/RB"], "{menu_back}": ["ESC", "B"]}
## Keys the match reads literally, outside ACTIONS (#649): key -> what it does. Launch would
## translate a key bound to an action before main.gd saw it, so rebind() refuses these.
## test_controls keeps this in sync with the KEY_ literals under src/game.
const RESERVED_KEYS := {
	KEY_BACKSPACE: "back to the training ground", KEY_ESCAPE: "pause menu",
	KEY_3: "lobby size", KEY_5: "lobby size", KEY_7: "lobby size", KEY_M: "lobby mode", KEY_I: "lobby pass marker",
	KEY_O: "lobby opponent names",
	KEY_LEFT: "replay", KEY_RIGHT: "replay", KEY_HOME: "replay", KEY_COMMA: "replay", KEY_PERIOD: "replay",
	KEY_BRACKETLEFT: "replay", KEY_BRACKETRIGHT: "replay", KEY_KP_ENTER: "next play",
}

## Saved bindings are stored as overrides of the default keys, so a default change
## needs a migration. Version 1 = before #138 (C dash, U timeout, T taunt, R next).
## Version 2 = before #517 (C taunt, no Low). Version 3 = before #91 (no spike / kneel).
## Version 4 = before #207 (K a fixed key, no kick_call action: a pre-#649 save could still hold
## an action on K). Version 5 = before #348 (no motion). Version 6 = before #861 (no quick chat).
## Version 7 = before #862 (no ping). Version 8 = before #863 (no text chat).
## Each step is [old defaults, new defaults] of the actions it changed;
## KEY_NONE = the action didn't exist yet.
const BINDINGS_VERSION := 9
const V1_DEFAULTS := {"dash": KEY_C, "timeout": KEY_U, "taunt": KEY_T, "next": KEY_R}
const MIGRATIONS := [
	[V1_DEFAULTS, {"dash": KEY_R, "timeout": KEY_T, "taunt": KEY_C, "next": KEY_ENTER}],
	[{"taunt": KEY_C, "low": KEY_NONE}, {"taunt": KEY_X, "low": KEY_C}],
	[{"spike": KEY_NONE, "kneel": KEY_NONE}, {"spike": KEY_L, "kneel": KEY_N}],
	[{"kick_call": KEY_NONE}, {"kick_call": KEY_K}],
	[{"motion": KEY_NONE}, {"motion": KEY_Z}],
	[{"quick_chat": KEY_NONE}, {"quick_chat": KEY_U}],
	[{"ping": KEY_NONE}, {"ping": KEY_B}],
	[{"chat": KEY_NONE}, {"chat": KEY_Y}],
]

static func default_key(action: String) -> int:
	for a in ACTIONS:
		if a[0] == action:
			return a[2]
	return PAD_ONLY_KEYS.get(action, KEY_NONE)

static func label(action: String) -> String:
	for a in ACTIONS:
		if a[0] == action:
			return a[1]
	return action

static func key_for(action: String, bindings: Dictionary) -> int:
	return int(bindings.get(action, default_key(action)))

## Map of pressed key -> default key it should act as. Only rebound actions appear.
## A default key that was rebound away from its action and not reused maps to KEY_NONE
## (disabled), so rebinding moves an action instead of duplicating it.
static func translation(bindings: Dictionary) -> Dictionary:
	var out := {}
	for a in ACTIONS:
		var k := key_for(a[0], bindings)
		if k != a[2]:
			out[k] = a[2]
	for a in ACTIONS:
		var k := key_for(a[0], bindings)
		if k != a[2] and not out.has(a[2]):
			out[a[2]] = KEY_NONE
	return out

## Which action (if any) a key is bound to.
static func action_for_key(key: int, bindings: Dictionary) -> String:
	for a in ACTIONS:
		if key_for(a[0], bindings) == key:
			return a[0]
	return ""

## Rebind; if another action already uses the key, the two swap keys. A reserved key is
## refused: the bindings come back unchanged (refusal() says why).
static func rebind(bindings: Dictionary, action: String, key: int) -> Dictionary:
	var b := bindings.duplicate()
	if RESERVED_KEYS.has(key):
		return b
	var other := action_for_key(key, b)
	if other != "" and other != action:
		var mine := key_for(action, b)
		if mine == default_key(other):
			b.erase(other)
		else:
			b[other] = mine
	if key == default_key(action):
		b.erase(action)
	else:
		b[action] = key
	return b

## Why a key can't take an action ("" = it can), for the Settings status line.
static func refusal(key: int) -> String:
	return "%s is fixed in matches (%s). Pick another key." % [key_name(key), RESERVED_KEYS[key]] if RESERVED_KEYS.has(key) else ""

## Bring bindings saved under an older default layout up to BINDINGS_VERSION.
## Actions the player never rebound take the new defaults; rebound actions keep their key.
## If a rebound key sits on one of the new defaults (e.g. the player moved dash to R,
## which swapped next play onto C), the moved actions keep their old keys instead, so
## the player's layout stays exactly as it was and no two actions share a key.
static func migrate_bindings(bindings: Dictionary, from_version: int) -> Dictionary:
	if from_version >= BINDINGS_VERSION:
		return bindings
	var out := {}
	for a in bindings:
		out[a] = int(bindings[a])
	for v in range(maxi(from_version, 1), BINDINGS_VERSION):
		out = _migrate_step(out, MIGRATIONS[v - 1][0], MIGRATIONS[v - 1][1])
	return out

## One layout change. Untouched changed actions take their new keys unless one of those keys
## is already a player's override; then all of them keep their old keys (KEY_NONE: a new
## action stays unbound, the player can bind it in Settings), so nothing ends up shared.
static func _migrate_step(bindings: Dictionary, old: Dictionary, new: Dictionary) -> Dictionary:
	var out := bindings.duplicate()
	var taken := {}
	for a in out:
		taken[out[a]] = true
	var clash := false
	for a in old:
		if not out.has(a) and taken.has(new[a]):
			clash = true
	if clash:
		for a in old:
			if not out.has(a):
				out[a] = old[a]
	for a in out.keys():
		if out[a] == new.get(a, default_key(a)):
			out.erase(a)
	return out

## Movement keys the left stick holds down for a given stick vector.
static func stick_keys(v: Vector2) -> Dictionary:
	return {KEY_W: v.y < -STICK_DEADZONE, KEY_S: v.y > STICK_DEADZONE,
		KEY_A: v.x < -STICK_DEADZONE, KEY_D: v.x > STICK_DEADZONE}

static func key_name(k: int) -> String:
	return "None" if k == KEY_NONE else OS.get_keycode_string(k)

## The local player's bindings: the Launch autoload's settings ({} = the defaults without it).
static func bound() -> Dictionary:
	var launch := _launch()
	return launch.settings.bindings if launch != null else {}

## True while the local player's last press came from a gamepad (Launch tracks it, #309).
static func using_pad() -> bool:
	var launch := _launch()
	return launch != null and launch.pad_last

## For a node that handles an input in its own _input (the menu's Tab, #1007): Launch's _input runs
## after it and won't see the event, so tell Launch which device it came from.
static func note_device(e: InputEvent) -> void:
	var launch := _launch()
	if launch != null:
		launch.track_device(e)

## The right stick, raw (#33): Launch tracks it from any pad like the left stick. main.gd aims
## with it (src/game/stick_aim.gd). ZERO without Launch.
static func right_stick() -> Vector2:
	var launch := _launch()
	return launch.right_stick if launch != null else Vector2.ZERO

static func _launch() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("Launch") if tree != null else null

## The key a hint names for an action (#215): the player's bound key, never a literal default.
## Every in-match hint goes through here. On a pad (#309) it names the pad input instead (A, RT,
## L-Stick Down, RB+D-Right / LB+D-Left for a chord, #207 #697); an action with no pad input keeps its key name.
## Fixed keys that aren't actions (RESERVED_KEYS: replay , . [ ] arrows) stay literal; Backspace is {hub} in fill().
static func hint(action: String, bindings: Dictionary = bound(), pad: bool = using_pad()) -> String:
	if pad:
		var inputs := pad_inputs(action)
		if not inputs.is_empty():
			return inputs[0]
	return key_name(key_for(action, bindings))

## Sim text can't see bindings (src/sim is pure), so it writes "{snap}" and the HUD fills in
## the bound key (or pad input), upper case like the HUD. Inputs that aren't one key (#24):
## {move} (the four bound move keys, or the left stick), {aim} and {grab} (mouse, or the pad's).
## {hub}: back to the training ground (#989), Backspace on keys; no pad button does it, so on a pad
## it names the pause menu (Start), whose TRAINING GROUND button does (Launch.open_overlay).
## {menu_play} / {menu_mode} / {menu_back}: the main menu's fixed keys or their pad buttons (MENU_HINTS, #1007).
static func fill(text: String, bindings: Dictionary = bound(), pad: bool = using_pad()) -> String:
	if text.contains("{"):
		for p in MENU_HINTS:
			text = text.replace(p, MENU_HINTS[p][int(pad)])
		for a in ACTIONS:
			text = text.replace("{%s}" % a[0], hint(a[0], bindings, pad).to_upper())
		var keys := " ".join(["move_up", "move_left", "move_down", "move_right"].map(func(a): return hint(a, bindings, false)))
		text = text.replace("{move}", ("L-Stick" if pad else keys).to_upper()).replace("{aim}", "R-STICK" if pad else "MOUSE")
		text = text.replace("{grab}", hint("grab", bindings, true) if pad else "RIGHT MOUSE")
		text = text.replace("{hub}", "THE PAUSE MENU (START)" if pad else "BACKSPACE")
	return text

## The main menu's shortcut in a key or pad press (#1007): "play" (Enter / A), "back" (Esc / B),
## "next" / "prev" home mode (Tab / Shift+Tab, RB / LB), else "". Releases and key repeats are "".
static func menu_action(e: InputEvent) -> String:
	if not e.is_pressed() or e.is_echo():
		return ""
	if e is InputEventKey:
		match e.keycode:
			KEY_ENTER, KEY_KP_ENTER: return "play"
			KEY_ESCAPE: return "back"
			KEY_TAB: return "prev" if e.shift_pressed else "next"
	elif e is InputEventJoypadButton:
		match e.button_index:
			JOY_BUTTON_A: return "play"
			JOY_BUTTON_B: return "back"
			JOY_BUTTON_RIGHT_SHOULDER: return "next"
			JOY_BUTTON_LEFT_SHOULDER: return "prev"
	return ""

## Gamepad inputs that act as an action (triggers first: RT throw reads better than nothing).
static func pad_inputs(action: String) -> Array:
	var out := []
	for axis in PAD_TRIGGERS:
		if PAD_TRIGGERS[axis] == action:
			out.append(PAD_TRIGGER_NAMES[axis])
	for button in PAD_BUTTONS:
		if PAD_BUTTONS[button] == action:
			out.append(PAD_NAMES[button])
	for mod in PAD_CHORDS:
		for button in PAD_CHORDS[mod]:
			if PAD_CHORDS[mod][button] == action:
				out.append("%s+%s" % [PAD_NAMES[mod], PAD_NAMES[button]])
	if PAD_EXTRA.has(action):
		out.append(PAD_EXTRA[action])
	return out

## A Controls page resolved for display: [[heading, [{label, keys, note, tip}, ...]], ...].
## keys are chip texts: bound keys (keyboard pages, so rebinds show) or pad inputs (gamepad).
static func page(which: String, bindings: Dictionary) -> Array:
	var src: Array = {"keyboard": PAGE_KEYBOARD, "more": PAGE_MORE, "gamepad": PAGE_GAMEPAD}[which]
	var out := []
	for section in src:
		var rows := []
		for r in section[1]:
			var keys := []
			var note := ""
			for k in r[1]:
				if k.begins_with("@"):
					keys.append(k.substr(1))
				elif k.begins_with("+"):
					note = k.substr(1)
				elif which == "gamepad":
					keys.append_array(pad_inputs(k))
				else:
					keys.append(key_name(key_for(k, bindings)))
			rows.append({"label": r[0], "keys": keys, "note": note, "tip": r[2]})
		out.append([section[0], rows])
	return out

## Plain-text form of the Keyboard and More pages (bound keys).
static func help_text(bindings: Dictionary) -> String:
	var lines := []
	for which in ["keyboard", "more"]:
		for section in page(which, bindings):
			lines.append(str(section[0]).to_upper())
			for r in section[1]:
				lines.append("  %-14s %s%s" % [r["label"], " / ".join(r["keys"]), (" " + r["note"]) if r["note"] != "" else ""])
	return "\n".join(lines)
