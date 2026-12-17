extends "res://tests/visual/harness.gd"
## #751: the profile screen with fixed career lines (QB with QBR, WR, CB). Seeded data, no clock.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var launch = root.get_node("Launch")
	launch.settings.player_name = "Ace"
	launch.settings.upnp = false
	var menu = preload("res://scenes/menu.tscn").instantiate()
	menu.set_meta("force_menu", true)
	menu.leaderboard_path = "user://profile_career_lb.json"
	var lb = menu.Leaderboard.new()
	lb.record_match({"Ace|QB": {"att": 30.0, "comp": 20.0, "pass_yds": 250.0, "pass_td": 2.0, "int_thrown": 1.0, "rush_yds": 12.0},
		"Ace|WR": {"rec": 4.0, "rec_yds": 61.0, "rec_td": 1.0}, "Ace|CB": {"tkl": 5.0, "int": 1.0, "pbu": 2.0}})
	lb.record_match({"Ace|QB": {"att": 20.0, "comp": 15.0, "pass_yds": 180.0, "pass_td": 3.0}}, true)
	lb.save(menu.leaderboard_path)
	root.add_child(menu)
	current_scene = menu
	await _frames(3)
	menu.find_child("Avatar", true, false).pressed.emit()
	await _frames(3)
	check(menu.current == "profile", "profile chip opens the profile")
	var qb: Label = menu.content.find_child("Career_QB", true, false)
	check(qb != null and qb.text.contains("QBR 121."), "QB line shows QBR 121.x: " + str(qb.text if qb else ""))
	check(menu.content.find_child("Career_WR", true, false) != null and menu.content.find_child("Career_CB", true, false) != null, "WR and CB lines")
	await capture("profile-career")
	var ob: OptionButton = menu.content.find_child("QueueFilter", true, false)
	ob.select(2)
	ob.item_selected.emit(2)
	await _frames(3)
	check(menu.content.find_child("Career_QB", true, false).text.contains("15/20"), "ranked view: only the ranked QB game")
	check(menu.content.find_child("Career_CB", true, false) == null, "ranked view: no casual CB line")
	await capture("profile-career-ranked")
	finish()

func _frames(n: int) -> void:
	for i in n:
		await process_frame
