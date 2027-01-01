extends "res://tests/visual/harness.gd"
## #33 right-stick aim, through the real Launch pad layer (no mouse):
## - `stick-aim-kickoff`: your kickoff, the stick pushed right and up. The follow camera orbits
##   right and the reticle + arc swing right and deeper (camera heading + aim range, the aim
##   kicks and non-QB throws use).
## - `stick-aim-pov`: the 3v3 QB just after the snap (nobody else moves), the stick pushed
##   right. The POV turns right and the arc follows it.
## The stick is held a fixed number of frames (--fixed-fps 60), then let go; each capture waits
## for the eased tilt to rest and the camera to stop (reproducible, #124).

const StickAim := preload("res://src/game/components/stick_aim.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	game.toss_cutscene = false
	root.add_child(game)
	current_scene = game   # Launch translates pad input in the match scene
	game.auto_next = false
	game.ai.defense_enabled = false
	await _frames(2)
	var series = game.series
	var w = game.world
	var mine: int = w.get_athlete(game.my_id).team
	series.start_match(mine, true)   # seed = my team: we win the toss
	series.tick(series.TOSS_REVEAL)   # #950: land the coin first; picks wait for it
	check(series.choose_toss(mine, "kick"), "we pick KICK")
	var k = w.kicker()
	game.set_controlled(k.id)
	game.aim_distance = 30.0
	for i in 120:   # the toss outro holds the kick (TOSS_OUTRO)
		await physics_frame
		if not w.kick_locked and i >= 60:
			break
	await _settle(game)
	check(game.can_kick() and game.reticle.visible, "your kickoff: reticle and arc up")
	var aim0: Vector2 = game.aim_point
	var orbit0: float = game.camera_orbit
	await _push(Vector2(0.8, -0.6), 20)
	await _settle(game)
	var to: Vector2 = game.aim_point - k.position
	check(game.camera_orbit < orbit0 - 0.2, "the stick orbited the camera right (%.2f -> %.2f)" % [orbit0, game.camera_orbit])
	check(game.aim_point.x > aim0.x + 3.0, "the reticle swung right (%.1f -> %.1f)" % [aim0.x, game.aim_point.x])
	check(game.aim_distance > 33.0 and absf(to.length() - game.aim_distance) < 0.01, "and deeper: range %.1f yd" % game.aim_distance)
	check(game.can_kick() and game.arc_dots[0].visible, "the arc still shows the kick")
	await capture("stick-aim-kickoff")

	game.opening_kickoff = false   # a scrimmage snap, not another toss + kickoff
	game.configure(3)
	game.ai.defense_enabled = false
	game.ai.offense_enabled = false   # everyone holds still: the capture is the same every run
	series.start(0)
	game.set_controlled(game.my_id)
	game.play_picker_open = false   # X closes the play-call menu on a pad; it holds the stick while up
	w = game.world
	await _settle(game)
	check(game.pov_active() and absf(game.aim_yaw) < 0.001, "QB pre-snap POV, looking downfield (phase %d, kick '%s', yaw %.2f)"
		% [w.phase, w.kick_play, game.aim_yaw])
	check(w.snap(), "snap")   # the arc shows once the QB can throw (live)
	for i in 90:
		await physics_frame
		if w.phase == w.Phase.LIVE and w.ball.is_held_by(game.my_id):
			break
	check(game.can_pass(), "QB has the ball, live")
	await _push(Vector2(1.0, 0.0), 15)
	await _settle(game)
	check(game.aim_yaw > 0.2, "the stick turned the POV aim right (%.2f rad)" % game.aim_yaw)
	check(game.crosshair.visible and game.arc_dots[0].visible, "crosshair and arc up")
	await capture("stick-aim-pov")
	finish()

## Hold the right stick at `v` for `frames` rendered frames, then let go.
func _push(v: Vector2, frames: int) -> void:
	_stick(JOY_AXIS_RIGHT_X, v.x)
	_stick(JOY_AXIS_RIGHT_Y, v.y)
	await _frames(frames)
	_stick(JOY_AXIS_RIGHT_X, 0.0)
	_stick(JOY_AXIS_RIGHT_Y, 0.0)

func _stick(axis: JoyAxis, value: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = value
	root.push_input(e)

## Run frames until the stick's eased tilt is at rest and the camera has stopped.
func _settle(game) -> void:
	var aim: StickAim = null
	for c in game.components:
		if c is StickAim:
			aim = c
	var last: Vector3 = game.camera.global_position
	for frame in 240:
		await process_frame
		var still: bool = game.camera.global_position.distance_to(last) < 0.0001
		last = game.camera.global_position
		if still and aim.tilt == Vector2.ZERO and (not game.pov_active() or game.pov_w >= 1.0):
			break

func _frames(n: int) -> void:
	for i in n:
		await process_frame
