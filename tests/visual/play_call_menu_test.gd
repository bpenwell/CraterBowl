extends "res://tests/visual/harness.gd"
## Play-call menu (src/game/play_call_menu.gd): default plays with diagrams; a custom offense
## playbook with formations, the RUN tab and a pitch call picked with a real click (its route art:
## the toss, the back's path and a pulling guard); a custom defense playbook on defense; a new match
## opens on ALL even though the last one was left on RUN (#551).
const Tick := preload("res://src/sim/tick.gd")

const Playbook := preload("res://src/sim/playbook.gd")

func _initialize() -> void:
	_run.call_deferred()

func _offense_book() -> Dictionary:
	return {"id": "pb1", "name": "Air Raid", "side": "offense", "size": 7, "plays": [
		{"name": "Twins Hook", "kind": "pass", "formation": 1,
			"routes": {1: PackedVector2Array([Vector2(0, 6), Vector2(-4, 6)]), 2: "GO", 3: "WHEEL"}, "blocks": {}},
		{"name": "Smash", "kind": "pass", "formation": 0, "routes": {1: "CURL", 2: "CORNER", 3: "FLAT"}, "blocks": {}},
		{"name": "Toss Crack", "kind": "run", "formation": 0, "exchange": "pitch",
			"run": PackedVector2Array([Vector2(8, -5), Vector2(13, 0), Vector2(13, 14)]),
			"blocks": {4: "drive_left", 5: "pull_right", 6: "drive_right"}},
		{"name": "Counter", "kind": "run", "formation": 0, "exchange": "handoff",
			"run": PackedVector2Array([Vector2(-2, 1), Vector2(-4, 8)]), "blocks": {6: "pull_left"}},
		{"name": "Trips Seam", "kind": "pass", "formation": 2, "routes": {1: "POST", 2: "GO", 3: "OUT"}, "blocks": {}},
	], "formations": [{"name": "Trips Right", "spots": {1: Vector2(7, 1), 2: Vector2(13, 1), 3: Vector2(19, 1), 0: Vector2(0, 4)}}]}

func _defense_book() -> Dictionary:
	return {"id": "pb2", "name": "Bear Front", "side": "defense", "size": 7, "plays": [
		{"name": "Zone Drop", "assign": {4: {"kind": "zone", "spot": Vector2(-6, 7)}, 0: {"kind": "rush"}, 3: {"kind": "zone", "spot": Vector2(-10, 20)}}},
		{"name": "Spy Man", "assign": {0: {"kind": "spy"}, 3: {"kind": "man", "man": 3}}},
	]}

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.configure(7)
	game.auto_next = false
	game.set_physics_process(false)
	game.set_process(false)
	game.series.start(0, 30.0)
	game.set_controlled(game.my_id)
	var overlay = game.pres.overlay
	await _settle(game)
	check(overlay.picker.visible and overlay.picker.book_l.text == "DEFAULT PLAYBOOK", "default playbook in the menu")
	var cards: Array = overlay.picker_grid.get_children().filter(func(c): return c.visible)
	check(cards.size() == 10 and cards.all(func(c): return c.get_node("Diagram").geo.size() > 0), "ten cards, each with a diagram")
	await capture("play-menu-default-offense")

	game.playbooks.use_book("offense", _offense_book())
	await _settle(game)
	check(overlay.picker.book_l.text == "AIR RAID", "the custom playbook replaces the default plays")
	check(_card(overlay, "Twins Hook") == null and _card(overlay, "Smash") != null, "Balanced shows its own plays; Twins Right ones wait for that formation")
	await capture("play-menu-custom-offense")

	_click(overlay.picker.tabs[2])   # RUN
	await _settle(game)
	check(_card(overlay, "Smash") == null and _card(overlay, "Toss Crack") != null, "the RUN tab shows only runs")
	_click(_card(overlay, "Toss Crack"))
	await _settle(game)
	var w = game.world
	check(w.play_name == "Toss Crack" and w.is_pitch() and _card(overlay, "Toss Crack").button_pressed, "a click calls the custom pitch")
	check(game.route_mesh.get_surface_count() > 0, "its route art is drawn")
	await capture("play-menu-pitch-called")

	overlay.formation_select.item_selected.emit(1)
	_click(overlay.picker.tabs[0])   # ALL
	await _settle(game)
	check(_card(overlay, "Twins Hook") != null, "Twins Right shows its plays")
	_click(_card(overlay, "Twins Hook"))
	await _settle(game)
	check(w.play_name == "Twins Hook" and w.offensive_formation() == 1, "the drawn pass is called in its formation")
	await capture("play-menu-drawn-route")

	overlay.formation_select.item_selected.emit(2)
	await _settle(game)
	check(overlay.formation_select.item_count == 3 and _card(overlay, "Trips Seam") != null and _card(overlay, "Smash") == null,
		"the playbook's own formation is in the picker and shows its plays")
	_click(_card(overlay, "Trips Seam"))
	await _settle(game)
	var slot_wr = w.athlete_at_slot(0, 2)
	check(w.play_name == "Trips Seam" and w.current_formation() == 2
		and slot_wr.position.distance_to(Vector2(w.field.width * 0.5 + 13.0, w.los_y - 1.0)) < 0.01,
		"the call lines the offense up in Trips Right")
	await capture("play-menu-custom-formation")

	game.configure(7)
	game.series.start(1, 30.0)
	game.set_controlled(game.my_id)
	game.playbooks.use_book("defense", _defense_book())
	await _settle(game)
	overlay = game.pres.overlay
	check(overlay.picker_title.text == "Call a defense" and overlay.picker.book_l.text == "BEAR FRONT", "the defense menu shows the defensive playbook")
	_click(_card(overlay, "Zone Drop"))
	await _settle(game)
	check(game.world.defense_name() == "Zone Drop" and game.route_mesh.get_surface_count() > 0, "the custom defense is called and drawn")
	await capture("play-menu-custom-defense")

	# #551: the RUN tab picked in one match doesn't carry into the next match on the same side.
	_new_offense_match(game)
	await _settle(game)
	overlay.picker.tabs[2].pressed.emit()   # RUN (the clicks above already cover the tabs' input)
	await _settle(game)
	check(overlay.picker.filter == "run" and not _families(overlay).has("pass"), "RUN picked: only runs show")
	_new_offense_match(game)
	await _settle(game)
	check(overlay.picker.filter == "all" and overlay.picker.page == 0 and overlay.picker.tabs[0].button_pressed,
		"a new match opens the menu on ALL, page 1")
	check(_families(overlay).has("pass") and _families(overlay).has("run"), "pass and run plays both show")
	await capture("play-menu-new-match-all")
	finish()

func _new_offense_match(game) -> void:
	game.configure(7)
	game.series.start(0, 30.0)
	game.set_controlled(game.my_id)

func _families(overlay) -> Array:   # the play families on the visible cards
	var out := []
	for i in overlay.picker._plays.size():
		if overlay.picker_grid.get_child(i).visible:
			out.append(Playbook.family(overlay.picker._plays[i]))
	return out

func _settle(game) -> void:
	for i in 400:   # a call broke the huddle: let them jog to the line (no process, so step by hand)
		if game.world.huddle != game.world.Huddle.BREAK:
			break
		game.world.step({}, Tick.DT)
	game.play_picker_open = true   # Q: a pick closes the menu; reopen it to show the call
	var cx: float = game.world.field.width / 2.0   # frame the line the same way every time (no process)
	game.camera.global_position = Vector3(cx, 24, -(game.world.los_y - 14.0))
	game.camera.look_at(Vector3(cx, 0, -(game.world.los_y + 13.0)))
	game._render()
	game.pres.overlay._refresh_picker(game, false)
	for view in game.views:
		view.interpolate(1.0)
		view.set_process(false)   # no idle-animation drift between runs
		view.anim.pause()
	await process_frame
	await process_frame
	game.pres.overlay._refresh_picker(game, false)
	game._render()
	await process_frame

func _card(overlay, text: String) -> Button:
	for button in overlay.picker_grid.get_children():
		if button.visible and button.text == text:
			return button
	return null

func _click(button: Button) -> void:
	if button == null:
		check(false, "missing button")
		return
	var at := button.get_global_rect().get_center()
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = at
		event.global_position = at
		root.push_input(event)
