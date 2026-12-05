extends "res://tests/visual/harness.gd"
## #587: measure the pelvis as the dive blends into the prone pose at normal playing speed.

const Tick := preload("res://src/sim/tick.gd")
const BONES := ["pelvis", "Head", "hand_l", "hand_r"]

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.configure(3)
	game.auto_next = false
	game.auto_replay = false
	game.ai.offense_enabled = false
	game.ai.defense_enabled = false
	game.series.start(0, 40.0)
	var carrier = game.world.find_role(0, game.Athlete.Role.QB)
	var diver = game.world.find_role(0, game.Athlete.Role.WR)
	diver.position = Vector2(13, 46)
	diver.facing = Vector2(1, 0)
	game.set_controlled(diver.id)
	game.world.start_live_with(carrier.id)
	_key(game, KEY_F)
	check(diver.is_diving(), "F starts a real dive")
	var camera := Camera3D.new()
	camera.fov = 38.0
	root.add_child(camera)
	await _observe(game, game.views[diver.id], camera, "live")
	var path := "user://test_dive_landing.replay"
	check(game.replay.save(path) and game.open_replay(path) == "", "open the full recording")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	await _observe(game, game.views[diver.id], camera, "replay")
	finish()

func _observe(game, view, camera, name: String) -> void:
	var heights := {}
	var skeleton: Skeleton3D = view._skel
	var sample := func() -> void:
		for bone in BONES:
			heights[bone] = (skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(bone))).origin.y
	skeleton.skeleton_updated.connect(sample)
	var previous := INF
	var lowest := INF
	var max_drop := 0.0
	var prone_frames := 0
	for frame in 62:
		game._physics_process(Tick.DT)
		await process_frame
		if view._cur != view.PRONE_CLIP or heights.is_empty():
			continue
		var y: float = heights.pelvis
		if previous != INF:
			max_drop = maxf(max_drop, previous - y)
		previous = y
		lowest = minf(lowest, minf(heights.Head, minf(heights.hand_l, heights.hand_r)))
		prone_frames += 1
		if prone_frames == 17:
			var at: Vector3 = view.position + Vector3.UP * 0.3
			camera.look_at_from_position(at + Vector3(1.0, 1.2, 4.5), at)
			camera.make_current()
			await capture("dive-landing-%s" % name)
	skeleton.skeleton_updated.disconnect(sample)
	check(prone_frames >= 20, "%s samples the full landing fade" % name)
	check(max_drop < 0.18, "%s has no one-frame pelvis drop (largest %.3f m)" % [name, max_drop])
	check(lowest >= 0.0, "%s hands and head stay above the turf (lowest %.3f m)" % [name, lowest])

func _key(game, code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	game._unhandled_key_input(event)
