extends "res://tests/flow/segment.gd"
## #33: a pad-only passer. No mouse or keyboard event: A snaps, the right stick turns the POV aim
## onto an open receiver (steered frame by frame from what the game shows, like a player), RT
## holds the charge until the reticle reaches him, and releasing RT completes the pass. Then, off
## the POV, the right stick orbits the follow camera (X) and sets the aim range (Y), the aim a
## kick or a non-QB throw uses; let go, it comes to rest and the aim stops moving.
## Every pad event goes through the real Launch layer (Controls.right_stick, PAD_TRIGGERS).

const AIM_UNTIL := 150   # frames to get the throw off

var previous_scene: Node
var wr = null
var stage := "snap"
var orbit0 := 0.0
var dist0 := 0.0

func setup() -> void:
	main.configure(3)
	main.opening_kickoff = false
	main.auto_next = false
	main.ai.defense_enabled = false
	main.ai.offense_enabled = false
	main.series.start(0, 25.0)
	main.set_controlled(main.my_id)
	previous_scene = main.get_tree().current_scene
	main.get_tree().current_scene = main   # Launch translates gamepad input in the match scene

func steps() -> Array:
	var out := [
		[2, func():
			check(main.pov_active() and absf(main.aim_yaw) < 0.001, "pad QB pre-snap: POV aim, looking downfield")
			_button(JOY_BUTTON_A, true)],
		[3, func(): _button(JOY_BUTTON_A, false)],
	]
	for f in range(4, AIM_UNTIL):
		out.append([f, _aim_and_throw])
	out.append([AIM_UNTIL, func(): check(stage == "flight", "the pass is off within %d frames (stage %s)" % [AIM_UNTIL, stage])])
	out.append([AIM_UNTIL + 40, func():
		check(wr != null and main.world.ball.is_held_by(wr.id), "the receiver the stick aimed at caught it (ball at %s, holder %d)" % [main.world.ball.position, main.world.ball.holder_id])
		check(not main.pov_active(), "off the POV after the throw")
		orbit0 = main.camera_orbit
		dist0 = main.aim_distance
		_axis(JOY_AXIS_RIGHT_X, 1.0)])
	out.append([AIM_UNTIL + 60, func():
		check(main.camera_orbit < orbit0 - 0.3, "right stick X orbits the follow camera (%.2f -> %.2f)" % [orbit0, main.camera_orbit])
		check(is_equal_approx(main.aim_distance, dist0), "stick X alone leaves the aim range")
		_axis(JOY_AXIS_RIGHT_X, 0.0)
		_axis(JOY_AXIS_RIGHT_Y, -1.0)])
	out.append([AIM_UNTIL + 80, func():
		check(main.aim_distance > dist0 + 4.0, "right stick up pushes the aim range out (%.1f -> %.1f)" % [dist0, main.aim_distance])
		_axis(JOY_AXIS_RIGHT_Y, 0.0)])
	out.append([AIM_UNTIL + 120, func():
		orbit0 = main.camera_orbit
		dist0 = main.aim_distance])
	out.append([AIM_UNTIL + 130, _finish])
	return out

## One frame of a pad player: steer the stick toward the receiver's bearing, then hold RT and
## let go once the reticle (the predicted landing spot) reaches him.
func _aim_and_throw() -> void:
	var w = main.world
	var qb = w.get_athlete(main.my_id)
	if stage == "snap":
		if w.phase != w.Phase.LIVE or not w.ball.is_held_by(qb.id):
			return
		wr = w.find_role(qb.team, main.Athlete.Role.WR)
		for a in w.athletes:   # everyone else well out of the throw's way
			if a != qb and a != wr:
				a.position = Vector2(-20.0 if a.team == qb.team else 20.0, qb.position.y - 10.0 - 2.0 * a.id)
		wr.position = qb.position + Vector2(8.0, 14.0)
		stage = "aim"
	if stage == "flight":
		return
	var to: Vector2 = wr.position - qb.position
	var err := wrapf(atan2(to.x, to.y) - main.aim_yaw, -PI, PI)
	_axis(JOY_AXIS_RIGHT_X, clampf(err * 8.0, -1.0, 1.0))
	if stage == "aim" and absf(err) < 0.03:
		check(main.aim_yaw > 0.4, "the right stick turned the aim right toward the receiver (%.2f rad)" % main.aim_yaw)
		_axis(JOY_AXIS_TRIGGER_RIGHT, 0.9)   # RT: hold to charge
		stage = "charge"
	elif stage == "charge" and main.charging and main.aim_point.distance_to(qb.position) >= to.length() - 0.3:
		_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)   # release RT: throw
		_axis(JOY_AXIS_RIGHT_X, 0.0)
		check(w.forward_pass_thrown, "releasing RT throws")
		check(Vector2(w.ball.velocity.x, w.ball.velocity.y).normalized().dot(to.normalized()) > 0.999,
			"the ball leaves along the stick's aim at the receiver")
		stage = "flight"

func _finish() -> void:
	check(main.camera_orbit == orbit0 and main.aim_distance == dist0, "stick at rest: the aim holds still")
	check(main.get_node("/root/Launch").pad_last, "the pad was the last device")
	main.get_node("/root/Launch").pad_last = false   # later segments expect keyboard hints (#717)
	main.get_tree().current_scene = previous_scene

func _axis(axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = value
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _button(button: JoyButton, down: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()
