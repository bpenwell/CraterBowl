extends "res://tests/visual/harness.gd"
## #29: ranked unlocks at level 5 or after 10 matches. Below both, the Online tab's Ranked button is
## disabled with the reason under the queue row, and pressing it puts the reason in the footer
## instead of queueing. Unlocked, the button is live again and the Leaderboard tab (and the profile
## chip's text) show the placement label from this install's own ranked record (#969: read by install
## id, not display name). The chip's text runs off a 1280 px window, a top-bar overflow older than
## this (#982), so the capture shows the Leaderboard tab, where the whole label fits.

const Cosmetics := preload("res://src/sim/cosmetics.gd")
const Ranked := preload("res://src/sim/ranked.gd")
const REASON := "Ranked unlocks at level 5 or after 10 matches. You: level 1, 3 matches."
const MINE := "00112233445566aa"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var launch = root.get_node("Launch")
	launch.settings.player_name = "Ace"
	launch.settings.upnp = false              # never touch a real router from tests
	var profile_path := "user://test_ranked_locked_profile.json"
	var ranked_path := "user://test_ranked_locked_ranked.json"
	_save_profile(profile_path, 600, 3)       # level 1, 3 matches: locked
	var menu = preload("res://scenes/menu.tscn").instantiate()
	menu.set_meta("force_menu", true)
	menu.profile_path = profile_path
	menu.ranked_path = ranked_path
	root.add_child(menu)
	current_scene = menu
	await _frames(3)
	menu.show_screen("online")
	await _frames(2)
	var ranked := _button(menu.content, "Ranked")
	var note: Label = menu.content.find_child("RankedLocked", true, false)
	check(ranked != null and ranked.disabled, "Ranked is disabled for a level-1 player with 3 matches")
	check(note != null and note.text == REASON and note.is_visible_in_tree(), "the note under the queue row says why (%s)" % (note.text if note else "none"))
	check(not _button(menu.content, "Quick match").disabled and not _button(menu.content, "Co-op vs bots").disabled, "casual and co-op stay open")
	menu._queue("competitive")   # the home PLAY selector's 5v5 ranked takes this path too
	await _frames(2)
	check(current_scene == menu and menu.current == "online" and menu.status_label.text == REASON,
		"a locked ranked queue doesn't launch; the footer says why (%s)" % menu.status_label.text)
	await capture("ranked-locked-online")

	# Unlocked by 10 matches (still level 1), three placement games into the season.
	_save_profile(profile_path, 600, 10)
	var rk := Ranked.new()
	rk.season = Ranked.season_id(Time.get_unix_time_from_system())
	rk.get_player(Ranked.id_key(MINE)).merge({"rating": 1032.0, "peak": 1032.0, "games": 3, "wins": 2, "name": "Ace"}, true)
	check(rk.save(ranked_path), "seeded ranked file")
	menu._status("")
	menu.show_screen("home")
	menu.show_screen("online")
	await _frames(2)
	ranked = _button(menu.content, "Ranked")
	check(ranked != null and not ranked.disabled and menu.content.find_child("RankedLocked", true, false) == null, "10 matches unlock Ranked")
	menu.show_screen("leaders")
	await _frames(4)
	check(menu.profile_sub.text == "LV 1  ·  1032 PLACEMENT 3/5 (2-1)", "profile chip text has the placement label (%s)" % menu.profile_sub.text)
	var line: Label = null
	for l in menu.content.find_children("*", "Label", true, false):
		if l.text.begins_with("Ranked: "):
			line = l
	check(line != null and line.text == "Ranked: 1032 Placement 3/5 (2-1)" and line.is_visible_in_tree()
		and root.get_visible_rect().encloses(line.get_global_rect()),
		"the Leaderboard tab shows the whole placement label on screen (%s)" % (line.text if line else "none"))
	await capture("ranked-placement-leaderboard")
	finish()

func _save_profile(path: String, xp: int, games: int) -> void:
	var p := Cosmetics.new()
	p.xp = xp
	p.games = games
	p.install_id = MINE
	check(p.save(path), "profile saved (xp %d, %d matches)" % [xp, games])

func _button(node: Node, text: String) -> Button:
	for n in node.find_children("*", "Button", true, false):
		if n.text.to_upper() == text.to_upper():
			return n
	return null

func _frames(n: int) -> void:
	for i in n:
		await process_frame
