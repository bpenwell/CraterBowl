extends "res://tests/visual/harness.gd"
## #620: the contact read from a real Grab stays readable beside a finished pancake.

const Driver := preload("res://tests/flow/contact_cue_driver.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	var scenario := Driver.pop_pair(game)
	check(scenario.grabbed, "RMB grabs the nearby rusher")
	var hud = game.line_hud
	check("TIE" in hud.live_cues() and "PANCAKE" in hud.live_cues(), "both contact cues appear")
	var camera := Camera3D.new()
	var focus := Vector3(scenario.x - 0.4, 1.8, -scenario.los)
	game.add_child(camera)
	camera.fov = 50.0
	camera.look_at_from_position(focus + Vector3(0.4, 1.7, 6.2), focus)
	camera.make_current()
	for frame in 12:
		await process_frame
	var tie: Label3D
	var pancake: Label3D
	for cue in hud.labels:
		if cue.visible and cue.text == "TIE":
			tie = cue
		elif cue.visible and cue.text == "PANCAKE":
			pancake = cue
	check(tie != null and pancake != null, "both cue labels remain visible")
	if tie != null and pancake != null:
		var read_bounds := _bounds(tie, camera)
		var result_bounds := _bounds(pancake, camera)
		check(read_bounds.has_area() and result_bounds.has_area(), "both labels have rendered bounds")
		check(not read_bounds.intersects(result_bounds), "TIE and PANCAKE bounds do not intersect")
	await capture("line-hud-overlapping-contact-cues")
	if tie != null and pancake != null:
		hud._cue_state[hud.labels.find(tie)]["t"] = hud.CUE_TIME
		hud.on_frame(0.0)
		var state: Dictionary = hud._cue_state[hud.labels.find(pancake)]
		var anchor: Vector3 = hud._mid(game.views, state.a, state.b)
		check(absf(pancake.position.y - anchor.y - hud.CUE_LIFT - hud.CUE_RISE * state.t / hud.CUE_TIME) < 0.001,
			"the remaining cue returns to its usual height")
		await capture("line-hud-single-contact-cue")
	finish()

func _bounds(label: Label3D, camera: Camera3D) -> Rect2:
	var size := label.get_aabb().size * label.global_basis.get_scale()
	var half_width := camera.global_basis.x * size.x * 0.5
	var half_height := camera.global_basis.y * size.y * 0.5
	var start := camera.unproject_position(label.global_position + half_height - half_width)
	var end := camera.unproject_position(label.global_position - half_height + half_width)
	return Rect2(start, end - start)
