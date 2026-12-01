extends "res://tests/test_case.gd"
## #138: Gridiron default keys (R dash, T timeout, C taunt, Q/E spin, F dive, WASD) and the
## migration of bindings saved under the old layout (C dash, U timeout, T taunt, R next).
## #298: every mapped controller input is listed in the in-game help.
## #517: C is Low (taunt moved to X), LT is Grab and LB is Low on the pad.

const Controls := preload("res://src/ui/controls.gd")
const Settings := preload("res://src/ui/settings_store.gd")

const TMP := "user://test_controls_settings.cfg"

func test_default_keys_match_gridiron() -> void:
	var want := {
		"move_up": KEY_W, "move_down": KEY_S, "move_left": KEY_A, "move_right": KEY_D,
		"sprint": KEY_SHIFT, "snap": KEY_SPACE, "throw": KEY_J, "lob": KEY_CTRL,
		"tackle": KEY_F, "spin_left": KEY_Q, "spin_right": KEY_E,
		"dash": KEY_R, "handoff": KEY_G, "pitch": KEY_H, "timeout": KEY_T, "low": KEY_C, "taunt": KEY_X,
		"scoreboard": KEY_TAB, "next": KEY_ENTER, "replay": KEY_V, "try1": KEY_1, "try2": KEY_2,
	}
	for action in want:
		assert_eq(Controls.default_key(action), want[action], "%s default" % action)
	assert_eq(Controls.ACTIONS.size(), want.size(), "no action added or removed")

func test_no_two_actions_share_a_default_key() -> void:
	var seen := {}
	for a in Controls.ACTIONS:
		assert_true(not seen.has(a[2]), "%s shares %s with %s" % [a[0], Controls.key_name(a[2]), seen.get(a[2], "")])
		seen[a[2]] = a[0]
	assert_true(not seen.has(KEY_U), "U is free (timeout moved to T)")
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
	var b := Controls.rebind({}, "low", KEY_Z)
	assert_eq(Controls.key_for("low", b), KEY_Z, "Low on Z")
	assert_eq(Controls.translation(b).get(KEY_Z), KEY_C, "Z acts as C")
	assert_eq(Controls.translation(b).get(KEY_C), KEY_NONE, "C no longer goes Low")

func test_hint_copy_names_new_keys() -> void:
	var help := Controls.help_text({})
	assert_eq(_row(Controls.page("keyboard", {}), "Taunt")["keys"], ["X"], "taunt row names X")
	assert_eq(_row(Controls.page("keyboard", {}), "Low")["keys"], ["C"], "Low row names C")
	assert_true(help.to_lower().find("shield") < 0 and help.find("Block") < 0, "no shield / block copy: it's Grab (#517)")
	assert_true(help.find("T performs") < 0, "no stale taunt copy")
	assert_true(help.find("wheel: pick taunt") < 0, "the mouse wheel no longer picks taunts (#139)")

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
	assert_eq(_headings(Controls.page("keyboard", {})), ["Move", "Ball", "Line", "Game"], "keyboard sections")
	assert_eq(_headings(Controls.page("gamepad", {})), ["Move", "Ball", "Line", "Game"], "gamepad sections")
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
	var b := Controls.rebind(Controls.rebind({}, "dash", KEY_X), "try1", KEY_7)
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
	assert_eq(_row(Controls.page("more", b), "Extra point")["keys"], ["7"], "rebound try shows 7")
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

func test_migration_untouched_player_gets_new_defaults() -> void:
	assert_eq(Controls.migrate_bindings({}, 1), {}, "never rebound: empty overrides = new defaults")
	var b := Controls.migrate_bindings({"snap": KEY_K}, 1)
	assert_eq(b, {"snap": KEY_K}, "unrelated rebind kept")
	assert_eq([Controls.key_for("dash", b), Controls.key_for("timeout", b), Controls.key_for("taunt", b), Controls.key_for("next", b)],
		[KEY_R, KEY_T, KEY_X, KEY_ENTER], "untouched actions take the new keys")
	assert_eq(Controls.key_for("low", b), KEY_C, "and Low gets C")

func test_migration_keeps_custom_bindings() -> void:
	var b := Controls.migrate_bindings({"dash": KEY_X, "timeout": KEY_P}, 1)
	assert_eq([Controls.key_for("dash", b), Controls.key_for("timeout", b)], [KEY_X, KEY_P], "custom keys mean the same action")
	assert_eq([Controls.key_for("taunt", b), Controls.key_for("next", b)], [KEY_C, KEY_ENTER], "rest move to new defaults")
	# A custom key that is the new default collapses to "no override".
	assert_eq(Controls.migrate_bindings({"timeout": KEY_T, "taunt": KEY_Y}, 1), {"taunt": KEY_Y}, "T timeout is now the default")
	# Already-migrated files are left alone.
	assert_eq(Controls.migrate_bindings({"dash": KEY_C}, Controls.BINDINGS_VERSION), {"dash": KEY_C}, "current version untouched")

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
