extends "res://tests/flow/segment.gd"
## #566: Q and R record spin and dash poses. V and a pause show them at the recorded instant.

var athlete
var spin_frame: float
var dash_frame: float
var dash_pitch: float

func setup() -> void:
	main.configure(7)
	main.ai.offense_enabled = false
	main.ai.defense_enabled = false
	main.series.start(0, 35.0)
	athlete = main.world.find_role(0, main.Athlete.Role.QB)
	main.set_controlled(athlete.id)
	main.world.start_live_with(athlete.id)

func steps() -> Array:
	return [
		[3, _spin],
		[10, func(): spin_frame = float(main.replay.frames.size() - 1)],
		[26, _dash],
		[32, func(): dash_frame = float(main.replay.frames.size() - 1)],
		[42, _open_replay],
		[45, _show_dash],
		[48, _pause_dash],
		[53, _check_paused],
		[56, _check_step],
		[57, func(): flow._key(KEY_V)],
	]

func _spin() -> void:
	flow._key(KEY_Q)
	check(athlete.is_spinning() and athlete.spin_dir == -1, "Q starts a left spin")

func _dash() -> void:
	athlete.move_charge = 1.0
	flow._key(KEY_R)
	check(athlete.move_t > 0.0 and not athlete.is_spinning(), "R starts a dash")

func _open_replay() -> void:
	main.world._whistle("out_of_bounds", {"carrier": athlete.id, "team": athlete.team, "spot": athlete.position})
	flow._key(KEY_V)
	check(main.replay_active, "V opens the recorded play")
	flow._key(KEY_SPACE)
	check(main.replay.paused, "Space pauses playback")
	main.replay.time = spin_frame

func _show_dash() -> void:
	check(main.views[athlete.id].body.rotation.y > 0.3, "the replayed left spin turns the body")
	main.replay.time = dash_frame

func _pause_dash() -> void:
	dash_pitch = main.views[athlete.id].body.rotation.x
	check(dash_pitch < -0.2, "the replayed dash leans forward")
	flow._key(KEY_BRACKETLEFT)

func _check_paused() -> void:
	check(main.replay.speed == 0.25 and is_equal_approx(main.views[athlete.id].body.rotation.x, dash_pitch),
		"the paused pose stays put when the playback speed changes")
	flow._key(KEY_PERIOD)

func _check_step() -> void:
	check(main.replay.time == dash_frame + 1.0 and not is_equal_approx(main.views[athlete.id].body.rotation.x, dash_pitch),
		"stepping one frame updates the pose from the recording")
