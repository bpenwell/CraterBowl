extends "res://tests/flow/segment.gd"
## #559: V opens a kickoff at the kick and shows the empty tee from the recorded field spot.
const Kicking := preload("res://src/sim/kicking.gd")

var tee_spot: Vector3

func setup() -> void:
	main.configure(7)
	main.series.start(0, 35.0)
	main.ai.offense_enabled = false
	main.ai.defense_enabled = false
	main.world.setup_kickoff(35.0)
	main.set_controlled(main.world.kicker().id)

func steps() -> Array:
	return [
		[5, _kick],
		[12, _open_clip],
		[16, _check_clip],
		[17, func(): flow._key(KEY_V)],
	]

func _kick() -> void:
	tee_spot = main.pres.kick_art.tee.global_position
	flow._key(KEY_SPACE)
	check(main.world.phase == main.World.Phase.LIVE and main.world.kicked, "Space launches the kickoff")

func _open_clip() -> void:
	var world = main.world
	Kicking.dead(world, "touchback", Vector2(world.field.width * 0.5, world.field.length), {})
	flow._key(KEY_V)
	check(main.replay_active, "V opens the finished kickoff")
	main.replay.paused = true

func _check_clip() -> void:
	var tee: Node3D = main.pres.kick_art.tee
	check(tee.visible and tee.global_position.is_equal_approx(tee_spot),
		"the instant replay shows the tee where the ball left it")
	check(not main.ball_view.global_position.is_equal_approx(main.pres.kick_art.ball_transform().origin),
		"the replayed kick has already left the tee")
