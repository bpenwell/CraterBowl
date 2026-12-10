extends "res://tests/flow/segment.gd"
## #586: a real tackle key and replay controls preserve the landing while paused and stepping.

var tackler_id := -1
var landing_frame := 0.0
var landing_age := 0.0

func setup() -> void:
	main.configure(3)
	main.ai.offense_enabled = false
	main.ai.defense_enabled = false
	main.series.start(0, 40.0)
	tackler_id = main.world.find_role(1, main.Athlete.Role.LB).id
	main.set_controlled(tackler_id)

func steps() -> Array:
	return [
		[2, _start_play],
		[6, _dive],
		[34, func(): landing_frame = float(main.replay.frames.size() - 1)],
		[39, _open],
		[42, _step],
		[46, _check_step],
	]

func _start_play() -> void:
	var carrier = main.world.find_role(0, main.Athlete.Role.QB)
	carrier.position = Vector2(15, 39)
	main.world.start_live_with(carrier.id)

func _dive() -> void:
	var tackler = main.world.get_athlete(tackler_id)
	var carrier = main.world.carrier()
	tackler.position = carrier.position + Vector2(0, 1.2)
	tackler.facing = Vector2(0, -1)
	main.world.play_time = 0.0  # use the same contact roll as the rendered tackle
	flow._key(KEY_F)
	check(tackler.is_diving(), "F launches the tackler")

func _open() -> void:
	check(main.world.phase == main.World.Phase.DEAD, "the tackle ends the down (%s)" % main.last_whistle)
	flow._key(KEY_V)
	check(main.replay_active, "V starts the replay")
	flow._key(KEY_SPACE)
	main.replay.stop_at = -1.0  # use the full recording because the instant clip ends at the whistle (#561)
	main.replay.time = landing_frame

func _step() -> void:
	var view = main.views[tackler_id]
	landing_age = view.replay_dive_pose._age
	check(main.replay.paused and landing_age > 0.0 and landing_age < view.PRONE_BLEND,
		"Space holds the tackler partway through his landing")
	flow._key(KEY_PERIOD)

func _check_step() -> void:
	var view = main.views[tackler_id]
	check(view.replay_dive_pose._age > landing_age, "frame stepping advances the landing blend")
	flow._key(KEY_V)
