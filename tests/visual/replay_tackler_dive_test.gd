extends "res://tests/visual/harness.gd"
## #586: compare a tackle and a strip with the same recorded instant in the replay.

const Tick := preload("res://src/sim/tick.gd")
const BONE := "Head"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.auto_next = false
	game.auto_replay = false
	var camera := Camera3D.new()
	camera.fov = 38.0
	root.add_child(camera)
	await _scenario(game, camera, false)
	await _scenario(game, camera, true)
	finish()

func _scenario(game, camera: Camera3D, strip: bool) -> void:
	game.configure(3)
	game.ai.offense_enabled = false
	game.ai.defense_enabled = false
	game.series.start(0, 40.0)
	var carrier = game.world.find_role(0, game.Athlete.Role.QB)
	var tackler = game.world.find_role(1, game.Athlete.Role.LB)
	carrier.position = Vector2(15, 39)
	tackler.position = carrier.position + Vector2(0, 1.2)
	tackler.facing = Vector2(0, -1)
	game.set_controlled(tackler.id)
	game.world.start_live_with(carrier.id)
	var contacts := []
	game.world.event.connect(func(event, data):
		if event in ["tackle", "fumble"] and data.get("by") == tackler.id:
			contacts.append(event))
	_key(game, KEY_F)
	check(tackler.is_diving(), "F starts the tackler dive")
	if strip:
		game.world._fumble(carrier, tackler)
	var name := "strip" if strip else "tackle"
	var view = game.views[tackler.id]
	var live_height := 0.0
	var replay_frame := -1
	for tick in 85:
		game._physics_process(Tick.DT)
		await process_frame
		if replay_frame < 0 and tick % 2 == 1 and tackler.is_grounded() and tackler.recover_t < 0.91:
			replay_frame = game.replay.frames.size() - 1
			live_height = _head_height(view)
			_focus(camera, view)
			await capture("%s-tackler-live" % name)
	check(contacts.has("fumble" if strip else "tackle"), "%s registered the tackler's contact" % name)
	check(replay_frame >= 0, "%s recorded the tackler's landing" % name)
	if replay_frame < 0:
		return
	var path := "user://test_replay_tackler.replay"
	check(game.replay.save(path), "save the tackle for the full replay viewer")
	check(game.open_replay(path) == "", "the saved replay opens")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_key(game, KEY_SPACE)
	var replay_view = game.views[tackler.id]
	game.replay.time = float(replay_frame)
	await _refresh(game)
	_focus(camera, replay_view)
	var replay_height := _head_height(replay_view)
	check(absf(live_height - replay_height) < 0.10, "%s landing height matches live (%.3f vs %.3f)" %
		[name, live_height, replay_height])
	await capture("%s-tackler-replay" % name)
	for frame in 2:
		_key(game, KEY_PERIOD)
	await _refresh(game)
	var stepped := _head_height(replay_view)
	check(absf(stepped - replay_height) > 0.01, "stepping changes the landing pose (%.3f to %.3f)" % [replay_height, stepped])
	for frame in 2:
		_key(game, KEY_COMMA)
	await _refresh(game)
	check(absf(_head_height(replay_view) - replay_height) < 0.005, "stepping back restores the paused pose")
	game.stop_replay()

func _refresh(game) -> void:
	game._render_replay()
	game._render_replay()
	for frame in 4:
		await process_frame

func _head_height(view) -> float:
	var skeleton: Skeleton3D = view._skel
	return (skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(BONE))).origin.y

func _focus(camera: Camera3D, view) -> void:
	var point: Vector3 = view.position + Vector3.UP * 0.45
	camera.look_at_from_position(point + Vector3(3.1, 1.0, 2.2), point)
	camera.make_current()

func _key(game, code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	game._unhandled_key_input(event)
