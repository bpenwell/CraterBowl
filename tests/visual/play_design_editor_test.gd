extends "res://tests/visual/harness.gd"
## #555 in the playbook editor (main menu → PLAYBOOKS): an option run (the QB's path inside the
## pitch man's, a dashed pitch between them), then a jet sweep built with real clicks: WR L is
## given the ball (his path cleared) and his sweep drawn from scratch, the handoff is called to
## the QB's left, MOTION draws his motion across the formation and the snap cue is set to 3/4.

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
	ed.find_child("NewOffense", true, false).pressed.emit()
	await _frames(2)
	menu.content_scroll.ensure_control_visible(ed.board)
	ed.add_run.pressed.emit()
	await _frames(2)
	_pick(ed.exchange_select, 2)
	await _frames(2)
	check(ed._play().exchange == "option" and not ed.side_select.visible, "an option run (no handoff side to pick)")
	var qb_lines: Array = ed.board.geo.lines.filter(func(l): return l.slot == 0)
	check(qb_lines.size() == 1, "the board draws the option QB's own path")
	await _frame_board(menu, ed)
	await capture("playbook-editor-option")

	ed.add_run.pressed.emit()
	await _frames(2)
	_click_at(ed.board, _px(ed, 1))   # WR L
	await _frames(2)
	ed.job_row.get_node("CarrierButton").pressed.emit()
	await _frames(2)
	check(ed._play().get("carrier") == 1 and ed._play().run.is_empty(), "WR L is given the ball, his path cleared to draw from scratch")
	for q in [Vector2(8, -1), Vector2(16, 4), Vector2(16, 14)]:   # sweep right after the handoff
		_click_at(ed.board, ed.board.to_px(Vector2(ed.board.geo.width * 0.5, 0) + q))
		await _frames(2)
	var run_pts: PackedVector2Array = ed._play().run
	check(run_pts.size() == 3 and run_pts[0].distance_to(Vector2(8, -1)) < 0.5 and run_pts[2].distance_to(Vector2(16, 14)) < 0.5,
		"three clicks draw his path, nothing forced (%s)" % str(run_pts))
	_pick(ed.side_select, 1)
	await _frames(2)
	check(ed._play().get("side") == "left", "the handoff meets the QB on his left")
	ed.job_row.get_node("MotionButton").button_pressed = true
	await _frames(2)
	check(ed.motion_on, "MOTION: board clicks draw his motion")
	_click_at(ed.board, _px(ed, 1, Vector2(8, -1)))
	await _frames(2)
	_click_at(ed.board, _px(ed, 1, Vector2(14, -2.5)))
	await _frames(2)
	var m: Dictionary = ed._play().get("motion", {})
	check(m.get("slot") == 1 and m.get("path", []).size() == 2 and m.path[1].x > 12.0, "two clicks draw his motion across (%s)" % str(m))
	check(ed.cue_select.visible, "a motion play shows its snap cue")
	_pick(ed.cue_select, 1)
	await _frames(2)
	check(ed._play().motion.snap == 0.75, "snap at 3/4 of the motion")
	var dashed: Array = ed.board.geo.lines.filter(func(l): return l.get("dash", false) and l.slot == 1)
	var run: Array = ed.board.geo.lines.filter(func(l): return l.c == ed.board.RUN and l.slot == 1)
	check(dashed.size() == 1 and run.size() == 1, "the board draws the motion (dashed) and WR L's run")
	await _frame_board(menu, ed)
	await capture("playbook-editor-jet-sweep")
	finish()

## Scroll the whole board into view (a new options row moves it down), so captures show the backfield.
func _frame_board(menu, ed) -> void:
	await _frames(2)
	menu.content_scroll.ensure_control_visible(ed.board)
	await _frames(2)

## Board pixels of slot `slot`'s dot, plus `off` yards.
func _px(ed, slot: int, off := Vector2.ZERO) -> Vector2:
	for d in ed.board.geo.dots:
		if d.mine and d.slot == slot:
			return ed.board.to_px(d.p + off)
	return Vector2.ZERO

func _pick(ob: OptionButton, i: int) -> void:
	ob.select(i)
	ob.item_selected.emit(i)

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
