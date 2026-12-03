extends "res://tests/visual/play_call_menu_test.gd"
## #643: the play-call menu in a Chaosball presnap. The offense calls pass plays only (ALL and PASS
## tabs, no RUN tab and no run cards); the defense gets no menu, since Chaosball has no defensive
## calls. A classic 3v3 (no back) also loses its empty RUN tab. Reuses play_call_menu_test's helpers.

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.auto_next = false
	game.set_physics_process(false)
	game.set_process(false)
	var overlay = game.pres.overlay
	_start(game, "chaosball", 0)
	await _settle(game)
	check(game.world.is_chaos() and overlay.picker.visible and overlay.picker_title.text == "Call an offensive play",
		"the Chaosball offense gets the play-call menu")
	check(_tabs(overlay) == ["ALL", "PASS"], "only the ALL and PASS tabs show: %s" % [_tabs(overlay)])
	check(_families(overlay) == ["pass", "pass", "pass", "pass", "pass", "pass"], "six pass cards, no runs")
	await capture("chaos-play-menu-offense")
	_card(overlay, "Slants").pressed.emit()   # play_call_menu_test covers real clicks
	await _settle(game)
	check(game.world.play_name == "Slants" and not game.world.route_of.is_empty(), "the Slants card calls the pass")

	_start(game, "chaosball", 1)
	overlay = game.pres.overlay
	await _settle(game)
	check(game.world.is_chaos() and not overlay.picker.visible, "the Chaosball defense gets no play-call menu")
	await capture("chaos-presnap-defense")

	_start(game, "classic", 0)
	overlay = game.pres.overlay
	await _settle(game)
	check(overlay.picker.visible and _tabs(overlay) == ["ALL", "PASS"], "a classic 3v3 without a back has no RUN tab")
	finish()

func _start(game, mode: String, team: int) -> void:
	game.configure(3, "", mode)
	game.series.start(team, 30.0)
	game.set_controlled(game.my_id)

func _tabs(overlay) -> Array:   # the visible tab labels
	return overlay.picker.tabs.filter(func(t): return t.visible).map(func(t): return t.text)
