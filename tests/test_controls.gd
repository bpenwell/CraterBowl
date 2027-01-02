extends "res://tests/test_case.gd"
## #138: Gridiron default keys (R dash, T timeout, C taunt, Q/E spin, F dive, WASD) and the
## migration of bindings saved under the old layout (C dash, U timeout, T taunt, R next).
## #298: every mapped controller input is listed in the in-game help.
## #517: C is Low (taunt moved to X), LT is Grab and LB is Low on the pad.
## #207: the kick call is a rebindable action (K), and RB + d-pad chords give the pad timeout,
## kick call, taunt and scoreboard. #697: LB + D-Left / D-Right give it spike / kneel.

const Controls := preload("res://src/ui/controls.gd")
const Settings := preload("res://src/ui/settings_store.gd")
const Wheel := preload("res://src/game/taunt_wheel.gd")
const BlockingCoach := preload("res://src/sim/blocking_coach.gd")

const TMP := "user://test_controls_settings.cfg"

func test_default_keys_match_gridiron() -> void:
	var want := {
		"move_up": KEY_W, "move_down": KEY_S, "move_left": KEY_A, "move_right": KEY_D,
		"sprint": KEY_SHIFT, "snap": KEY_SPACE, "throw": KEY_J, "lob": KEY_CTRL,
		"tackle": KEY_F, "spin_left": KEY_Q, "spin_right": KEY_E,
		"dash": KEY_R, "handoff": KEY_G, "pitch": KEY_H, "timeout": KEY_T, "spike": KEY_L, "kneel": KEY_N,
		"low": KEY_C, "taunt": KEY_X, "quick_chat": KEY_U, "ping": KEY_B, "chat": KEY_Y,
		"scoreboard": KEY_TAB, "next": KEY_ENTER, "replay": KEY_V, "try1": KEY_1, "try2": KEY_2,
		"kick_call": KEY_K, "motion": KEY_Z,
	}
	for action in want:
		assert_eq(Controls.default_key(action), want[action], "%s default" % action)
	assert_eq(Controls.ACTIONS.size(), want.size(), "no action added or removed")

func test_no_two_actions_share_a_default_key() -> void:
	var seen := {}
	for a in Controls.ACTIONS:
		assert_true(not seen.has(a[2]), "%s shares %s with %s" % [a[0], Controls.key_name(a[2]), seen.get(a[2], "")])
		seen[a[2]] = a[0]
	assert_eq(Controls.action_for_key(KEY_U, {}), "quick_chat", "U opens team quick chat")
	assert_eq(Controls.action_for_key(KEY_R, {}), "dash", "R dashes")
	assert_eq(Controls.action_for_key(KEY_T, {}), "timeout", "T calls timeout")
	assert_eq(Controls.action_for_key(KEY_C, {}), "low", "C is Low (#517)")
	assert_eq(Controls.action_for_key(KEY_X, {}), "taunt", "X taunts")
	assert_eq(Controls.action_for_key(KEY_ENTER, {}), "next", "Enter = next play")

func test_gamepad_follows_new_defaults() -> void:
	assert_eq(Controls.default_key(Controls.PAD_BUTTONS[JOY_BUTTON_DPAD_DOWN]), KEY_R, "d-pad down dashes (R)")
	assert_eq(Controls.default_key(Controls.PAD_BUTTONS[JOY_BUTTON_DPAD_UP]), KEY_ENTER, "d-pad up = next play (Enter)")
	assert_eq(Controls.default_key(Controls.PAD_BUTTONS[JOY_BUTTON_B]), KEY_F, "B dives (F)")
	assert_eq(Controls.default_key(Controls.PAD_BUTTONS[JOY_BUTTON_X]), KEY_Q, "X spins left (Q)")
	assert_eq(Controls.default_key(Controls.PAD_BUTTONS[JOY_BUTTON_LEFT_SHOULDER]), KEY_C, "LB is Low (C)")
	assert_eq(Controls.PAD_TRIGGERS[JOY_AXIS_TRIGGER_LEFT], "grab", "LT grabs")
	assert_eq(Controls.default_key("grab"), Controls.PAD_ONLY_KEYS["grab"], "Grab's pad key")
	assert_eq(Controls.action_for_key(Controls.PAD_ONLY_KEYS["grab"], {}), "", "Grab isn't a rebindable keyboard action")

## #517: Low is a rebindable action; a rebound key reaches the match as C, which main.gd reads.
func test_low_is_rebindable() -> void:
	var b := Controls.rebind({}, "low", KEY_P)
	assert_eq(Controls.key_for("low", b), KEY_P, "Low on P")
	assert_eq(Controls.translation(b).get(KEY_P), KEY_C, "P acts as C")
	assert_eq(Controls.translation(b).get(KEY_C), KEY_NONE, "C no longer goes Low")

func test_hint_copy_names_new_keys() -> void:
	var help := Controls.help_text({})
	assert_eq(_row(Controls.page("keyboard", {}), "Taunt")["keys"], ["X"], "taunt row names X")
	assert_eq(_row(Controls.page("keyboard", {}), "Low")["keys"], ["C"], "Low row names C")
	assert_true(help.to_lower().find("shield") < 0 and help.find("Block") < 0, "no shield / block copy: it's Grab (#517)")
	assert_true(help.find("T performs") < 0, "no stale taunt copy")
	assert_true(help.find("wheel: pick taunt") < 0, "the mouse wheel no longer picks taunts (#139)")

## #215: in-match hints name the player's bound key (Controls.hint), not the default.
## Taunt is X by default (#517), so the rebind goes to Z to tell the two apart.
func test_hints_name_the_bound_key() -> void:
	var b := Controls.rebind({}, "taunt", KEY_Z)
	assert_eq(Wheel.hub_lines("nope", b)[1], "RELEASE Z", "taunt rebound to Z: the wheel hub says Z")
	assert_eq(Wheel.hub_lines("nope", {})[1], "RELEASE X", "default taunt key")
	assert_eq(Wheel.hub_lines("", b), ["TAUNT", "DRAG TO PICK"], "nothing highlighted yet")
	assert_eq(Controls.hint("snap", {"snap": KEY_B}), "B", "rebound snap")
	assert_eq(Controls.hint("snap"), "Space", "no Launch settings here: the default")
	# src/sim can't see bindings: its text carries {action} and the HUD fills the key in.
	var dip := BlockingCoach.coach_line(BlockingCoach.O.SLIP, "dip")
	assert_true(dip.contains("{snap}"), "coach line leaves the key to the HUD: %s" % dip)
	assert_true(Controls.fill(dip, {"snap": KEY_B}).contains("JUMP (B) OVER A DIP"), "filled with the bound key")
	assert_eq(Controls.fill("{snap} TO SNAP NOW", {}), "SPACE TO SNAP NOW", "default, upper case like the HUD")
	assert_eq(Controls.fill("NO KEYS {", b), "NO KEYS {", "text without a token is unchanged")

## #134: the Pause -> Controls page.
static func _row(sections: Array, label: String) -> Dictionary:
	for s in sections:
		for r in s[1]:
			if r["label"] == label:
				return r
	return {}

static func _headings(sections: Array) -> Array:
	return sections.map(func(s): return s[0])

func test_controls_page_sections_short_and_small() -> void:
	assert_eq(_headings(Controls.page("keyboard", {})), ["Move", "Ball", "Line and team", "Game"], "keyboard sections")
	assert_eq(_headings(Controls.page("gamepad", {})), ["Move", "Ball", "Line and team", "Game", "Before the snap"], "gamepad sections")
	for which in ["keyboard", "more", "gamepad"]:
		for s in Controls.page(which, {}):
			assert_true(s[1].size() <= 6, "%s/%s: at most 6 rows (fits 1280x720)" % [which, s[0]])
			for r in s[1]:
				assert_true(r["label"].find("(") < 0 and r["label"].length() <= 16, "%s: short label, no parentheses" % r["label"])
				assert_true(not r["keys"].is_empty(), "%s/%s has a key" % [which, r["label"]])
	assert_eq(_row(Controls.page("keyboard", {}), "Throw")["keys"], ["L-Click", "J"], "mouse throw is a row")
	assert_eq(_row(Controls.page("keyboard", {}), "Grab")["keys"], ["R-Click"], "mouse grab is a row")
	var consts: Dictionary = (load("res://src/ui/controls.gd") as Script).get_script_constant_map()
	assert_true(consts.has("ACTIONS") and not consts.has("OTHER_CONTROLS"), "the footer wall is gone")

func test_controls_page_lists_every_action_with_its_bound_key() -> void:
	var b := Controls.rebind(Controls.rebind({}, "dash", KEY_X), "try1", KEY_8)
	for bindings in [{}, b]:
		var listed := {}
		for which in ["keyboard", "more"]:
			for s in Controls.PAGE_KEYBOARD if which == "keyboard" else Controls.PAGE_MORE:
				for r in s[1]:
					for k in r[1]:
						listed[k] = true
		for a in Controls.ACTIONS:
			assert_true(listed.has(a[0]), "%s is on the Keyboard or More tab" % a[0])
	assert_eq(_row(Controls.page("keyboard", b), "Dash")["keys"], ["X"], "rebound dash shows X")
	assert_eq(_row(Controls.page("more", b), "Extra point")["keys"], ["8"], "rebound try shows 8")
	assert_eq(_row(Controls.page("keyboard", {}), "Move")["keys"], ["W", "A", "S", "D"], "WASD")
	assert_eq(_row(Controls.page("more", {}), "Break stance")["note"], "x2", "double-tap shown")

func test_controls_page_gamepad_matches_pad_map() -> void:
	var listed := {}
	for s in Controls.PAGE_GAMEPAD:
		for r in s[1]:
			for k in r[1]:
				listed[k] = true
	for action in Controls.PAD_BUTTONS.values() + Controls.PAD_TRIGGERS.values():
		assert_true(listed.has(action), "pad action %s is on the Gamepad tab" % action)
	var pad := Controls.page("gamepad", {})
	assert_eq(_row(pad, "Throw")["keys"], ["RT"], "RT throws")
	assert_eq(_row(pad, "Sprint")["keys"], ["L3"], "L3 sprints (LT is Grab since #517)")
	assert_eq(_row(pad, "Grab")["keys"], ["LT"], "LT grabs")
	assert_eq(_row(pad, "Low")["keys"], ["LB"], "LB is Low")
	assert_eq(_row(pad, "Next play")["keys"], ["D-Up"], "d-pad up next play")
	assert_eq(_row(pad, "Hot route")["keys"], ["Y", "B"], "#662: Y picks the hot-route receiver, B its route")

func test_migration_untouched_player_gets_new_defaults() -> void:
	assert_eq(Controls.migrate_bindings({}, 1), {}, "never rebound: empty overrides = new defaults")
	var b := Controls.migrate_bindings({"snap": KEY_P}, 1)
	assert_eq(b, {"snap": KEY_P}, "unrelated rebind kept")
	assert_eq([Controls.key_for("dash", b), Controls.key_for("timeout", b), Controls.key_for("taunt", b), Controls.key_for("next", b)],
		[KEY_R, KEY_T, KEY_X, KEY_ENTER], "untouched actions take the new keys")
	assert_eq(Controls.key_for("low", b), KEY_C, "and Low gets C")

func test_migration_keeps_custom_bindings() -> void:
	var b := Controls.migrate_bindings({"dash": KEY_X, "timeout": KEY_P}, 1)
	assert_eq([Controls.key_for("dash", b), Controls.key_for("timeout", b)], [KEY_X, KEY_P], "custom keys mean the same action")
	assert_eq([Controls.key_for("taunt", b), Controls.key_for("next", b)], [KEY_C, KEY_ENTER], "rest move to new defaults")
	# A custom key that is the new default collapses to "no override".
	assert_eq(Controls.migrate_bindings({"timeout": KEY_T, "taunt": KEY_P}, 1), {"taunt": KEY_P}, "T timeout is now the default")
	# Already-migrated files are left alone.
	assert_eq(Controls.migrate_bindings({"dash": KEY_C}, Controls.BINDINGS_VERSION), {"dash": KEY_C}, "current version untouched")

## #91 (v3 -> v4): spike takes L and kneel N, unless the player already uses one of them;
## then both start unbound rather than share a key.
func test_migration_v3_adds_spike_and_kneel() -> void:
	var b := Controls.migrate_bindings({}, 3)
	assert_eq([Controls.key_for("spike", b), Controls.key_for("kneel", b)], [KEY_L, KEY_N], "untouched v3 player: L spike, N kneel")
	var clash := Controls.migrate_bindings({"throw": KEY_N}, 3)
	assert_eq([Controls.key_for("throw", clash), Controls.key_for("spike", clash), Controls.key_for("kneel", clash)],
		[KEY_N, KEY_NONE, KEY_NONE], "N taken: throw keeps it, spike and kneel unbound")

## #517 (v2 -> v3): taunt leaves C for X and the new Low takes C, unless the player's keys
## are in the way; then taunt stays on C and Low starts unbound (bind it in Settings).
func test_migration_v2_moves_taunt_and_adds_low() -> void:
	var b := Controls.migrate_bindings({}, 2)
	assert_eq(b, {}, "untouched v2 player: plain new defaults")
	assert_eq([Controls.key_for("taunt", b), Controls.key_for("low", b)], [KEY_X, KEY_C], "taunt X, Low C")
	var moved := Controls.migrate_bindings({"taunt": KEY_Y}, 2)
	assert_eq([Controls.key_for("taunt", moved), Controls.key_for("low", moved)], [KEY_Y, KEY_C], "custom taunt kept, Low on C")
	var clash := Controls.migrate_bindings({"dash": KEY_X, "replay": KEY_R}, 2)
	assert_eq([Controls.key_for("dash", clash), Controls.key_for("taunt", clash), Controls.key_for("low", clash)],
		[KEY_X, KEY_C, KEY_NONE], "X taken: taunt keeps C, Low unbound")
	var swapped := Controls.migrate_bindings({"dash": KEY_C, "taunt": KEY_R}, 2)
	assert_eq([Controls.key_for("dash", swapped), Controls.key_for("taunt", swapped), Controls.key_for("low", swapped)],
		[KEY_C, KEY_R, KEY_NONE], "C taken by dash: Low unbound rather than shared")

func test_migration_clash_keeps_the_old_layout() -> void:
	# Old layout: rebinding dash to R swapped next play onto C. C is now taunt's default,
	# so the moved actions keep their old keys: the player's layout is exactly as before.
	var v1 := {"dash": KEY_R, "next": KEY_C}
	var b := Controls.migrate_bindings(v1, 1)
	var keys := {}
	for a in Controls.ACTIONS:
		var k := Controls.key_for(a[0], b)
		if k == KEY_NONE:
			continue
		assert_true(not keys.has(k), "migrated layout has no duplicate on %s" % Controls.key_name(k))
		keys[k] = a[0]
	assert_eq([Controls.key_for("dash", b), Controls.key_for("next", b), Controls.key_for("taunt", b), Controls.key_for("timeout", b)],
		[KEY_R, KEY_C, KEY_T, KEY_U], "old layout preserved")
	# A player who put spin on Enter keeps it; next play falls back to its old key.
	var s := Controls.migrate_bindings({"spin_left": KEY_ENTER}, 1)
	assert_eq([Controls.key_for("spin_left", s), Controls.key_for("next", s)], [KEY_ENTER, KEY_R], "Enter stays on spin")
	assert_eq(Controls.key_for("dash", s), KEY_C, "dash keeps C so R isn't shared")

func test_settings_file_migrates_once() -> void:
	var cf := ConfigFile.new()
	cf.set_value("controls", "bindings", {"dash": KEY_R, "next": KEY_C})   # v1 file: no version key
	cf.save(TMP)
	var s := Settings.new()
	s.load_file(TMP)
	assert_eq(Controls.key_for("taunt", s.bindings), KEY_T, "v1 file loads with its old layout")
	assert_true(s.save(TMP), "saved")
	var check := ConfigFile.new()
	check.load(TMP)
	assert_eq(int(check.get_value("controls", "bindings_version", 0)), Controls.BINDINGS_VERSION, "version written")
	var t := Settings.new()
	t.load_file(TMP)
	assert_eq(t.bindings, s.bindings, "reload is stable")
	cf = ConfigFile.new()
	cf.set_value("player", "name", "Ace")   # v1 file, never rebound
	cf.save(TMP)
	var u := Settings.new()
	u.load_file(TMP)
	assert_eq(u.bindings, {}, "never rebound: new defaults")
	DirAccess.remove_absolute(TMP)

## #649: a key the match reads literally (M lobby mode, replay , . [ ] ...) can't take an action:
## Launch would translate it before main.gd saw it, and the key's own function would go dead.
func test_reserved_match_keys_are_refused() -> void:
	assert_eq(Controls.rebind({}, "snap", KEY_M), {}, "Snap onto M (lobby mode) is refused")
	var b := {"throw": KEY_Y}
	assert_eq(Controls.rebind(b, "throw", KEY_BACKSPACE), b, "a refusal keeps the old binding")
	assert_true(Controls.refusal(KEY_M).contains("lobby mode"), "the refusal says why: " + Controls.refusal(KEY_M))
	assert_eq(Controls.refusal(KEY_Y), "", "a free key is fine")
	assert_eq(Controls.rebind({}, "snap", KEY_P), {"snap": KEY_P}, "a free key still binds")
	for a in Controls.ACTIONS:
		assert_true(not Controls.RESERVED_KEYS.has(a[2]), "%s's default key isn't reserved" % a[0])

## Keeps RESERVED_KEYS in sync with the match: every KEY_ literal under src/game is an action's
## default key (it moves with the action) or reserved. A new fixed key fails here until reserved.
func test_reserved_keys_cover_match_literals() -> void:
	var known := Controls.RESERVED_KEYS.duplicate()
	for a in Controls.ACTIONS:
		known[a[2]] = a[0]
	var re := RegEx.create_from_string("\\bKEY_[A-Z0-9_]+")
	var seen := 0
	for path in _gd_files("res://src/game"):
		for m in re.search_all(FileAccess.get_file_as_string(path)):
			var token := m.get_string()
			var key := OS.find_keycode_from_string(token.trim_prefix("KEY_").replace("_", " "))   # 0 = unknown name
			seen += 1
			assert_true(token == "KEY_NONE" or known.has(key), "%s in %s is neither an action key nor in Controls.RESERVED_KEYS" % [token, path])
	assert_true(seen > 40, "the scan sees main.gd's key literals (%d)" % seen)

func _gd_files(dir: String) -> Array:
	var out := []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_gd_files(dir.path_join(d)))
	return out

## #207: K was a fixed key (#649 refused it). Now the kick call is an action: rebinding moves it,
## and binding another action onto K swaps the two like any other pair.
func test_kick_call_is_rebindable() -> void:
	assert_eq(Controls.refusal(KEY_K), "", "K isn't reserved any more")
	var b := Controls.rebind({}, "kick_call", KEY_P)
	assert_eq(Controls.key_for("kick_call", b), KEY_P, "kick call on P")
	assert_eq(Controls.translation(b).get(KEY_P), KEY_K, "P reaches the match as K, which main.gd reads")
	assert_eq(Controls.translation(b).get(KEY_K), KEY_NONE, "K no longer calls the kick")
	var swap := Controls.rebind({}, "snap", KEY_K)
	assert_eq([Controls.key_for("snap", swap), Controls.key_for("kick_call", swap)], [KEY_K, KEY_SPACE], "Snap onto K swaps with the kick call")
	assert_eq(_row(Controls.page("more", b), "Kick call")["keys"], ["P"], "the More tab shows the bound kick key")

## #207 (v4 -> v5): a save from before #649 could hold an action on K. That action keeps K and the
## new kick call starts unbound (bind it in Settings) rather than sharing the key.
func test_migration_v4_adds_kick_call() -> void:
	assert_eq(Controls.migrate_bindings({}, 4), {}, "untouched: kick call on K")
	var clash := Controls.migrate_bindings({"snap": KEY_K}, 4)
	assert_eq([Controls.key_for("snap", clash), Controls.key_for("kick_call", clash)], [KEY_K, KEY_NONE], "K taken: kick call unbound")

func test_migration_v6_keeps_a_custom_binding_on_u() -> void:
	assert_eq(Controls.key_for("quick_chat", Controls.migrate_bindings({}, 6)), KEY_U, "new default for an unused U")
	var clash := Controls.migrate_bindings({"snap": KEY_U}, 6)
	assert_eq(Controls.key_for("snap", clash), KEY_U, "the player's existing U action stays")
	assert_eq(Controls.key_for("quick_chat", clash), KEY_NONE, "quick chat stays unbound until the player picks a key")

## #862: the team ping takes B on an old save unless the player already put an action there.
func test_migration_v7_adds_ping_on_b() -> void:
	assert_eq(Controls.key_for("ping", Controls.migrate_bindings({}, 7)), KEY_B, "new default for an unused B")
	var clash := Controls.migrate_bindings({"snap": KEY_B}, 7)
	assert_eq([Controls.key_for("snap", clash), Controls.key_for("ping", clash)], [KEY_B, KEY_NONE], "B taken: ping unbound")

## #863 (v8 -> v9): text chat takes Y unless the player already put an action there.
func test_migration_v8_adds_text_chat_on_y() -> void:
	assert_eq(Controls.key_for("chat", Controls.migrate_bindings({}, 8)), KEY_Y, "new default for an unused Y")
	var clash := Controls.migrate_bindings({"snap": KEY_Y}, 8)
	assert_eq([Controls.key_for("snap", clash), Controls.key_for("chat", clash)], [KEY_Y, KEY_NONE], "Y taken: chat unbound")
	assert_eq(_row(Controls.page("keyboard", {}), "Chat")["keys"], ["U", "Y"], "the Keyboard tab lists quick chat and text chat")

## #207: the pad had no free buttons for timeout, kick call, taunt and scoreboard, so they are
## RB (Lob) + d-pad chords; #697: spike / kneel are LB (Low) + D-Left / D-Right; #348: motion is
## LB + D-Up. Hints and the
## Gamepad tab name the chord; no chord reuses a pad action's own input, and every keyboard
## action has a pad input.
func test_pad_chords_cover_the_missing_actions() -> void:
	var want := {"timeout": "RB+D-Up", "kick_call": "RB+D-Right", "taunt": "RB+D-Down", "scoreboard": "RB+D-Left",
		"spike": "LB+D-Left", "kneel": "LB+D-Right", "motion": "LB+D-Up", "quick_chat": "LB+Back", "ping": "RB+Back"}
	for action in want:
		assert_eq(Controls.pad_inputs(action), [want[action]], "%s on the pad" % action)
		assert_eq(Controls.hint(action, {}, true), want[action], "%s hint names the chord" % action)
		assert_eq(Controls.hint(action, {}, false), Controls.key_name(Controls.default_key(action)), "%s keyboard hint unchanged" % action)
	assert_eq(Controls.PAD_CHORDS.keys(), [JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_LEFT_SHOULDER], "chord modifiers: RB, LB")
	assert_eq(Controls.PAD_BUTTONS[JOY_BUTTON_RIGHT_SHOULDER], "lob", "RB only matters on a pass release")
	assert_eq(Controls.PAD_BUTTONS[JOY_BUTTON_LEFT_SHOULDER], "low", "LB only matters at contact")
	for mod in Controls.PAD_CHORDS:
		for button in Controls.PAD_CHORDS[mod]:
			var action: String = Controls.PAD_CHORDS[mod][button]
			assert_true(Controls.PAD_BUTTONS.has(button), "a chord rides a mapped button")
			assert_true(not Controls.PAD_BUTTONS.values().has(action), "%s has no plain button too" % action)
	for button in Controls.PAD_CHORDS[JOY_BUTTON_LEFT_SHOULDER]:
		assert_true(Controls.PAD_BUTTONS[button] in ["try1", "try2", "next", "replay"], "LB chords ride actions with no live-play input")
	assert_true(not Controls.PAD_CHORDS[JOY_BUTTON_LEFT_SHOULDER].has(JOY_BUTTON_DPAD_DOWN), "so a rusher's LB + D-Down still dashes")
	for a in Controls.ACTIONS:   # #863: text chat needs a keyboard to type; the pad's chat is quick chat
		assert_true(a[0] == "chat" or not Controls.pad_inputs(a[0]).is_empty(), "%s has a pad input (#207: a pad plays the whole match)" % a[0])
	var pad := Controls.page("gamepad", {})
	assert_eq(_row(pad, "Timeout")["keys"], ["RB+D-Up"], "Gamepad tab: timeout chord")
	assert_eq(_row(pad, "Kick call")["keys"], ["RB+D-Right"], "Gamepad tab: kick call chord")
	assert_eq([_row(pad, "Spike")["keys"], _row(pad, "Kneel")["keys"]], [["LB+D-Left"], ["LB+D-Right"]], "Gamepad tab: clock plays")
	assert_eq(Controls.fill("{kick_call}", {}, true), "RB+D-RIGHT", "sim text fills the chord")
	assert_eq(Controls.fill("{spike} SPIKE  ·  {kneel} KNEEL", {}, true), "LB+D-LEFT SPIKE  ·  LB+D-RIGHT KNEEL", "#91's prompt on a pad")

## #1007: the main menu's shortcuts read keys and pad buttons alike, and its hints name whichever the
## player last used.
func test_menu_shortcuts_and_hints_keys_or_pad() -> void:
	var t := "{menu_play}  PLAY  ·  {menu_mode}  CHANGE MODE  ·  {menu_back}"
	assert_eq(Controls.fill(t, {}, false), "ENTER  PLAY  ·  TAB  CHANGE MODE  ·  ESC", "keyboard: the keys the menu reads")
	assert_eq(Controls.fill(t, {}, true), "A  PLAY  ·  LB/RB  CHANGE MODE  ·  B", "pad: the buttons")
	var got := {}
	for code in [KEY_ENTER, KEY_KP_ENTER, KEY_ESCAPE, KEY_TAB, KEY_SPACE]:
		var k := InputEventKey.new()
		k.keycode = code
		k.pressed = true
		got[OS.get_keycode_string(code)] = Controls.menu_action(k)
	var shift_tab := InputEventKey.new()
	shift_tab.keycode = KEY_TAB
	shift_tab.shift_pressed = true
	shift_tab.pressed = true
	got["Shift+Tab"] = Controls.menu_action(shift_tab)
	for b in [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_LEFT_SHOULDER, Controls.PAD_PAUSE]:
		var e := InputEventJoypadButton.new()
		e.button_index = b
		e.pressed = true
		got[Controls.PAD_NAMES.get(b, "Start")] = Controls.menu_action(e)
	assert_eq(got, {"Enter": "play", "Kp Enter": "play", "Escape": "back", "Tab": "next", "Space": "", "Shift+Tab": "prev",
		"A": "play", "B": "back", "RB": "next", "LB": "prev", "Start": ""}, "menu shortcuts (Start stays the match's pause)")
	var up := InputEventJoypadButton.new()
	up.button_index = JOY_BUTTON_A
	assert_eq(Controls.menu_action(up), "", "a release is no shortcut")
	assert_eq(Controls.MENU_PAD_UI, {"ui_accept": JOY_BUTTON_A, "ui_cancel": JOY_BUTTON_B}, "the hints' A / B are what Launch adds to the GUI")
