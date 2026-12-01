extends "res://tests/visual/harness.gd"
## Playbook editor (main menu → PLAYBOOKS, src/ui/playbook_editor.gd): a new 7v7 offense
## playbook, a route drawn with real clicks on the board, a pulling guard, a pitch run; a
## defense playbook with a zone placed on the board; then the Vs-bots screen offers both as
## pre-match picks and the pick is saved per match size.

const Store := preload("res://src/ui/playbook_store.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var launch = root.get_node("Launch")
	launch.settings.player_name = "Ace"
	launch.settings.upnp = false
	var menu = preload("res://scenes/menu.tscn").instantiate()
	menu.set_meta("force_menu", true)
	root.add_child(menu)
	current_scene = menu
	await _frames(3)
	menu.show_screen("playbooks")
	await _frames(2)
	var ed = menu.content.get_node("PlaybookEditor")
	check(ed != null and ed.books.is_empty() and not ed._body.visible, "no playbooks yet: only the New buttons")
	_press(ed.find_child("NewOffense", true, false))
	await _frames(2)
	check(ed.book.get("side") == "offense" and ed.book.size == 7 and ed.book.plays.size() == 8, "a new 7v7 offense starts from the default plays")
	_press(ed.add_pass)
	await _frames(3)
	var play: Dictionary = ed._play()
	check(play.name == "New pass" and ed.play_select.selected == 8, "Add pass adds and selects a play")
	menu.content_scroll.ensure_control_visible(ed.board)   # the board sits below the fold at 720p
	await _frames(2)
	# Real clicks on the board: pick the left wideout, then draw his route.
	_click_at(ed.board, _dot(ed, 1))
	await _frames(2)
	check(ed.slot == 1 and ed.who.text == "WR L", "clicking a player selects him")
	_click_at(ed.board, _dot(ed, 1) + Vector2(0, -60))
	await _frames(2)
	_click_at(ed.board, _dot(ed, 1) + Vector2(70, -60))
	await _frames(2)
	var route = ed._play().routes.get(1)
	check(route is PackedVector2Array and route.size() == 3 and route[-1].x > 4.0 and route[-1].y > 4.0,
		"two clicks extend his route up and across (%s)" % str(route))
	_click_at(ed.board, _dot(ed, 5))
	await _frames(2)
	var job: OptionButton = ed.job_row.get_node("JobSelect")
	job.select(5)
	job.item_selected.emit(5)
	await _frames(2)
	check(ed._play().blocks.get(5) == "pull_right", "the left guard pulls right")
	await capture("playbook-editor-offense")

	# A custom formation: MOVE copies the play's alignment into a new one, then real clicks place WR R.
	ed.move_b.button_pressed = true
	await _frames(2)
	check(ed.moving and ed.book.formations.size() == 1 and ed._play().formation == 2, "MOVE starts Formation 1 from the play's alignment")
	var wr_r_x: float = ed.book.formations[0].spots[2].x
	_click_at(ed.board, _dot(ed, 2))
	await _frames(2)
	_click_at(ed.board, _dot(ed, 2) + Vector2(-90, 18))
	await _frames(2)
	var placed: Vector2 = ed.book.formations[0].spots[2]
	check(ed.slot == 2 and placed.x < wr_r_x - 5.0 and placed.y > 1.0, "WR R moves into the slot, off the ball (%s)" % str(placed))
	var fname: LineEdit = ed.job_row.get_node("FormationName")
	fname.text = "Slot Right"
	fname.text_changed.emit("Slot Right")
	await _frames(2)
	check(ed.book.formations[0].name == "Slot Right" and ed.formation_select.get_item_text(2) == "Slot Right", "the formation is renamed")
	await capture("playbook-editor-formation")
	ed.move_b.button_pressed = false
	await _frames(1)

	_press(ed.add_run)
	await _frames(2)
	ed.exchange_select.select(1)
	ed.exchange_select.item_selected.emit(1)
	await _frames(2)
	check(ed._play().kind == "run" and ed._play().exchange == "pitch", "a pitch run")
	menu.content_scroll.ensure_control_visible(ed.board)   # #555: the run options row moved the board down
	await _frames(2)
	await capture("playbook-editor-pitch")

	_press(ed.find_child("NewDefense", true, false))
	await _frames(2)
	check(ed.book.side == "defense" and ed.book.plays.size() == 9, "a new defense starts from the nine default calls")
	_click_at(ed.board, _dot(ed, 4))
	await _frames(2)
	job = ed.job_row.get_node("JobSelect")
	job.select(2)
	job.item_selected.emit(2)
	await _frames(2)
	_click_at(ed.board, _dot(ed, 4) + Vector2(-40, -50))
	await _frames(2)
	var dl: Dictionary = ed._play().assign.get(4, {})
	check(dl.get("kind") == "zone" and dl.spot.y > 3.0, "the DL drops into a zone placed on the board (%s)" % str(dl))
	await capture("playbook-editor-defense")

	var saved := Store.load_books()
	check(saved.size() == 2, "both playbooks are saved (%d)" % saved.size())
	menu.pick_size = 7
	menu.show_screen("bots")
	await _frames(2)
	var pick: OptionButton = menu.content.find_child("Playbook_offense", true, false)
	check(pick != null and pick.item_count == 2 and pick.get_item_text(0) == "Default", "Vs bots offers Default and the 7v7 offense playbook")
	pick.select(1)
	pick.item_selected.emit(1)
	check(launch.settings.playbook_pick.get("offense7") == saved[0].id, "the pick is saved for 7v7")
	await capture("bots-playbook-pickers")
	menu._size_buttons[0].pressed.emit()   # 3v3: no 3v3 playbooks yet
	await _frames(2)
	pick = menu.content.find_child("Playbook_offense", true, false)
	check(pick.item_count == 1, "other sizes only offer their own playbooks")
	finish()

func _dot(ed, slot: int) -> Vector2:
	for d in ed.board.geo.dots:
		if d.mine and d.slot == slot:
			return ed.board.to_px(d.p)
	return Vector2.ZERO

func _press(b: Button) -> void:
	b.pressed.emit()

func _click_at(c: Control, local: Vector2) -> void:
	var at := c.get_global_transform() * local
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = at
		event.global_position = at
		root.push_input(event)

func _frames(n: int) -> void:
	for i in n:
		await process_frame
