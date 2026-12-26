extends "res://tests/visual/harness.gd"
## #828 and #830: the athlete name clears contact cues and leverage bars from a real 7v7 Grab.

const Tick := preload("res://src/sim/tick.gd")
const CueLayout := preload("res://src/game/contact_cue_layout.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.configure(7)
	game.pov_enabled = false
	game.set_physics_process(false)
	game.ai.offense_enabled = false
	game.ai.defense_enabled = false
	game.series.start(0, 40.0)
	var world = game.world
	var x: float = world.field.width * 0.5
	var los: float = world.los_y
	var carrier = world.find_role(0, game.Athlete.Role.QB)
	var blocker = world.find_role(0, game.Athlete.Role.OL)
	var rusher = world.find_role(1, game.Athlete.Role.DL)
	for athlete in world.athletes:
		athlete.position = Vector2(x - 14.0, los + float(athlete.id))
	carrier.position = Vector2(x - 7.0, los - 7.0)
	blocker.position = Vector2(x, los - 0.4)
	blocker.facing = Vector2.DOWN
	rusher.position = Vector2(x, los + 0.5)
	rusher.facing = Vector2.UP
	game.set_controlled(blocker.id)
	world.start_live_with(carrier.id)
	game._render()
	_grab(true)
	game._physics_process(Tick.DT)
	_grab(false)
	check(blocker.engaged_with == rusher.id, "right click grabs the nearby rusher")

	var camera := Camera3D.new()
	game.add_child(camera)
	camera.fov = 50.0
	var focus := Vector3(x, 2.2, -los)
	camera.look_at_from_position(focus + Vector3(0.0, 2.7, 18.0), focus)
	camera.make_current()
	for frame in 12:
		await process_frame
	var tag := game.get_node_or_null("AthleteNameplates/Overlay/Name%d" % blocker.id) as Label
	var cue: Label3D = game.line_hud.labels[0]
	var bar: MeshInstance3D = game.line_hud.bars[0]
	check(cue.visible and cue.text == "TIE", "the pair shows the live TIE result")
	check(bar.visible, "the pair shows its leverage bar")
	check(tag != null and tag.is_visible_in_tree(), "the blocker's name is visible")
	var cue_rect := CueLayout.screen_bounds(cue, camera)
	var with_cue := tag.position.y if tag != null else 0.0
	check(tag != null and not tag.get_global_rect().grow(3.0).intersects(cue_rect), "the name and outline clear the live cue")
	await capture("nameplate-contact-live")

	game.line_hud.on_frame(game.line_hud.CUE_TIME)
	for frame in 3:
		await process_frame
	check(not cue.visible, "the expired cue is hidden")
	check(tag != null and tag.is_visible_in_tree() and tag.position.y > with_cue + 3.0, "the name moves down after the cue expires")
	check(bar.visible, "the leverage bar stays visible after the cue expires")
	check(tag != null and not tag.get_global_rect().grow(3.0).intersects(_bar_bounds(bar, camera)),
		"the name and outline clear the remaining bar")
	var with_bar := tag.position.y if tag != null else 0.0
	await capture("nameplate-contact-expired")

	game._physics_process(Tick.DT)   # Grab is released, so the block and bar clear on this tick.
	for frame in 3:
		await process_frame
	check(not bar.visible, "releasing Grab clears the bar")
	check(tag != null and tag.is_visible_in_tree() and tag.position.y > with_bar + 3.0,
		"the name returns to its usual height after the bar clears")
	await capture("nameplate-feedback-cleared")
	finish()

func _bar_bounds(bar: MeshInstance3D, camera: Camera3D) -> Rect2:
	var size := (bar.mesh as QuadMesh).size
	var across := camera.global_basis.x * size.x * 0.5
	var up := camera.global_basis.y * size.y * 0.5
	var top_left := camera.unproject_position(bar.global_position - across + up)
	var bottom_right := camera.unproject_position(bar.global_position + across - up)
	return Rect2(top_left, bottom_right - top_left)

func _grab(held: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = held
	Input.parse_input_event(event)
	Input.flush_buffered_events()
