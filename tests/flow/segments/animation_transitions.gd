extends "res://tests/flow/segment.gd"
## #471: signal and field a kickoff through the Space-key path, then score on a
## scrimmage snap with Flip equipped and check the two animation transitions.

var _signal_view
var _flip_view

func setup() -> void:
	super.setup()
	main.ai.offense_enabled = false
	main.ai.defense_enabled = false
	main.series.start(1, 30.0)
	main.series._kickoff(0)
	main.series._setup_formation()
	var w = main.world
	var ret = w.returner()
	main.set_controlled(ret.id)
	_signal_view = main.views[ret.id]
	w.kick(w.kicker().id, ret.position, 0.9)

func steps() -> Array:
	return [
		[3, func(): flow._key(KEY_SPACE)], [12, _wave], [13, _approach], [23, _reach], [35, _caught],
		[44, _setup_flip], [48, _score], [69, _flip], [130, _stand], [143, _land],
	]

func _wave() -> void:
	check(_signal_view._cur == "Pistol_Aim_Up" and _signal_view.fair_catch_shown, "Space raises the fair-catch signal")

func _approach() -> void:
	var ball = main.world.ball
	var at: Vector2 = _signal_view.athlete.position
	ball.position = Vector3(at.x, at.y - 0.25, 4.4)
	ball.velocity = Vector3(0.0, 1.5, -6.0)

func _reach() -> void:
	check(_signal_view.fair_catch_shown and _signal_view._cur == "Idle" and _signal_view.pose.catch_weight > 0.5,
		"reaching hands supersede the wave while the fair-catch label stays up")

func _caught() -> void:
	check(main.world.phase == main.World.Phase.DEAD and main.last_whistle == "FAIR CATCH", "the whistle ends the fair catch")

func _setup_flip() -> void:
	main.configure(3)
	main.ai.offense_enabled = false
	main.ai.defense_enabled = false
	main.series.huddles = false
	main.series.start(0, main.world.field.length - 4.0)
	main.set_controlled(main.my_id)
	main.looks[main.my_id] = {"celebration": "flip"}
	_flip_view = main.views[main.my_id]

func _score() -> void:
	flow._key(KEY_SPACE)
	_flip_view.athlete.position.y = main.world.field.length + 0.05

func _flip() -> void:
	check(main.last_whistle.contains("TOUCHDOWN") and _flip_view._cur == "Crouch_Idle"
		and absf(_flip_view.body.rotation.x) > 0.5, "the scorer somersaults in a tuck")

func _stand() -> void:
	check(_flip_view.celebrate_t > 0.0 and _flip_view._cur == "Idle", "Flip blends to standing before the celebration ends")

func _land() -> void:
	check(_flip_view.celebrate_t == 0.0 and _flip_view._cur == "Idle"
		and _flip_view.body.position.y < 0.001, "the scorer lands in standing pose")
