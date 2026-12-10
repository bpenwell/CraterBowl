extends "res://tests/flow/segment.gd"
## #723: replace a field with active stumble ragdolls while opening a saved replay.

const Quality := preload("res://src/game/art/quality.gd")

var previous_quality := ""
var tackler_id := -1
var landing_frame := 0.0

func setup() -> void:
	previous_quality = Quality.level()
	Quality.set_level("high")
	main.configure(3)
	main.ai.offense_enabled = false
	main.ai.defense_enabled = false
	main.series.start(0, 40.0)
	var carrier = main.world.find_role(0, main.Athlete.Role.QB)
	var tackler = main.world.find_role(1, main.Athlete.Role.LB)
	carrier.position = Vector2(15, 39)
	tackler.position = carrier.position + Vector2(0, 1.2)
	tackler.facing = Vector2(0, -1)
	tackler_id = tackler.id
	main.set_controlled(tackler_id)
	main.world.start_live_with(carrier.id)

func steps() -> Array:
	return [
		[2, _dive],
		[30, func(): landing_frame = float(main.replay.frames.size() - 1)],
		[39, _open_saved_replay],
		[42, _step],
		[46, _close],
	]

func _dive() -> void:
	flow._key(KEY_F)
	check(main.world.get_athlete(tackler_id).is_diving(), "F launches the tackler")

func _open_saved_replay() -> void:
	var active: Array = main.views.filter(func(view): return view.stumble_rag.running)
	check(not active.is_empty(), "the outgoing field has active stumble ragdolls")
	var path := "user://test_flow_replay_detach.replay"
	check(main.replay.save(path) and main.open_replay(path) == "", "the full replay opens")
	for view in active:
		check(not view.stumble_rag.running and not main.get_tree().physics_frame.is_connected(view.stumble_rag._cap),
			"detaching athlete %d releases its stumble callback" % view.athlete.id)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	flow._key(KEY_SPACE)
	main.replay.time = landing_frame

func _step() -> void:
	check(main.replay_viewer and main.replay.paused, "Space pauses the saved replay viewer")
	flow._key(KEY_PERIOD)

func _close() -> void:
	check(is_equal_approx(main.replay.time, landing_frame + 1.0), "period advances the viewer one frame")
	main.stop_replay()
	Quality.set_level(previous_quality)
