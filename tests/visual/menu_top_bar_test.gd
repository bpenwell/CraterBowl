extends "res://tests/visual/harness.gd"
## #982: the menu's top bar fits a 1280x720 window (the smallest the game gets: the stretch aspect
## only ever widens it). Every bar control (logo, tabs, profile chip, Settings gear) lies inside the
## window, and the chip shows its whole text for the longest realistic one: a two-digit level during
## placement games (`LV 12 · 1032 PLACEMENT 3/5 (2-1)`). A chip longer than any real one ends in
## an ellipsis instead of pushing the gear off screen.

const Cosmetics := preload("res://src/sim/cosmetics.gd")
const Ranked := preload("res://src/sim/ranked.gd")
const MINE := "00112233445566aa"
const CHIP := "LV 12  ·  1032 PLACEMENT 3/5 (2-1)"
const PROFILE := "user://test_menu_top_bar_profile.json"
const RANKED := "user://test_menu_top_bar_ranked.json"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var launch = root.get_node("Launch")
	launch.settings_path = "user://test_menu_top_bar_settings.cfg"
	launch.settings.player_name = "Ace"
	launch.settings.upnp = false
	_save(12, 1032.0, 3, 2)
	var menu = preload("res://scenes/menu.tscn").instantiate()
	menu.set_meta("force_menu", true)
	menu.profile_path = PROFILE
	menu.ranked_path = RANKED
	root.add_child(menu)
	current_scene = menu
	await _frames(10)
	var win: Rect2 = root.get_visible_rect()
	check(win.size.x == 1280, "window is 1280 px wide (%s)" % win.size)
	check(menu.profile_sub.text == CHIP, "chip reads the long placement line (%s)" % menu.profile_sub.text)
	_check_bar(menu, win)
	check(_shows_all(menu.profile_sub) and _shows_all(menu.profile_name), "the chip shows its whole name and rating line")
	await capture("menu-top-bar-long-chip")

	# Longer than any real chip: it ends in an ellipsis, the gear stays put.
	_save(999, 1999.0, 99999999, 50000000)
	menu._refresh_profile()
	await _frames(3)
	check(menu.profile_sub.text.length() > CHIP.length(), "chip reads an over-long line (%s)" % menu.profile_sub.text)
	_check_bar(menu, win)
	check(not _shows_all(menu.profile_sub) and menu.profile_sub.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS,
		"an over-long chip ends in an ellipsis")
	finish()

## Every visible control on the bar sits inside the window, the Settings gear included.
func _check_bar(menu, win: Rect2) -> void:
	var bar: Control = menu.get_node("TopBar")
	var out := []
	for c in bar.find_children("*", "Control", true, false):
		var r: Rect2 = c.get_global_rect()
		if c.is_visible_in_tree() and r.size.x > 0 and not win.encloses(r):
			out.append("%s %s" % [c.name, r])
	check(out.is_empty(), "every top-bar control is inside the window %s" % [out])
	var gear: Control = menu.nav_buttons["settings"]
	check(gear.is_visible_in_tree() and win.encloses(gear.get_global_rect()), "the Settings gear is on screen (%s)" % gear.get_global_rect())

## The label is wide enough for its whole text on one line.
func _shows_all(l: Label) -> bool:
	var w := l.get_theme_font("font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x
	print("  '%s' needs %.0f px, has %.0f" % [l.text, w, l.size.x])
	return w <= l.size.x + 0.5

## This install's profile at `level` and its ranked record (`games` played, `wins` won) this season.
func _save(level: int, rating: float, games: int, wins: int) -> void:
	var p := Cosmetics.new()
	p.xp = level * Cosmetics.XP_PER_LEVEL
	p.games = 10   # ranked unlocked (#29)
	p.install_id = MINE
	check(p.save(PROFILE), "profile saved (level %d)" % level)
	var rk := Ranked.new()
	rk.season = Ranked.season_id(Time.get_unix_time_from_system())
	rk.get_player(Ranked.id_key(MINE)).merge({"rating": rating, "peak": rating, "games": games, "wins": wins, "name": "Ace"}, true)
	check(rk.save(RANKED), "ranked record saved (%d-%d)" % [wins, games - wins])

func _frames(n: int) -> void:
	for i in n:
		await process_frame
