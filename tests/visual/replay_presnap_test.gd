extends "res://tests/visual/harness.gd"
## #570: a replay's pre-snap frames pose the views as live did: the linemen in their stance, in the
## huddle and lined up, over the recorded line of scrimmage, line to gain and neutral-zone wall. An
## instant replay opens on that stance at the snap. A real 7v7 down with huddles is recorded, saved
## and opened in the viewer, where the pre-snap frames wear the sides of the play lining up (#991).
## Each frame is paused, and the replayed blends settle before its checks and capture, so the shots
## don't depend on frame timing.

const Tick := preload("res://src/sim/tick.gd")
const Huddle := preload("res://src/sim/huddle.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const LOS := 35.0
const HUDDLE_TICKS := 40    # 20 recorded frames in the huddle...
const LINED_UP_TICKS := 40  # ...then 20 lined up before the snap
const SETTLE := 0.75        # s for the replayed arm and head blends to finish

var game
var cam: Camera3D

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.configure(7)
	game.auto_next = false
	game.auto_replay = false
	game.pov_enabled = false
	game.ai.offense_enabled = false
	game.ai.defense_enabled = false
	game.series.huddles = true
	game.series.start(0, LOS)
	game.set_controlled(game.my_id)
	game.set_physics_process(false)
	cam = Camera3D.new()
	cam.fov = 40.0
	root.add_child(cam)
	_record_down()
	var center: int = game.world.find_role(0, Athlete.Role.C).id

	_key(KEY_V)
	check(game.replay_active and game.replay.time == float(game.replay.last_play()["start"]), "V opens the play at its snap")
	game.replay.paused = true
	await _show(Vector3(-15.0, 7.0, 3.0))
	_check_stance("the instant replay opens on the stance at the snap")
	check(not game.pres.barrier.visible and not game.fd_marker.visible, "from the snap on, no wall or line to gain (#624)")
	await capture("replay-snap-stance")
	_key(KEY_V)

	var path := "user://presnap.replay"
	check(game.replay.save(path), "the down saves")
	check(game.open_replay(path) == "", "and opens in the viewer")
	game.set_physics_process(false)
	game.replay.paused = true
	game.replay.time = 10.0
	await _show(Vector3(-27.0, 19.0, 4.0))
	check(game.views[center]._role == "C", "before the first snap the recorded offense wears its builds (#991): %s" % game.views[center]._role)
	_check_stance("the replayed huddle")
	_check_lines("the replayed huddle")
	await capture("replay-presnap-huddle")

	game.replay.time = 30.0   # recorded frames 20-39 are lined up
	await _show(Vector3(-15.0, 7.0, 3.0))
	_check_stance("lined up before the snap")
	_check_lines("lined up before the snap")
	await capture("replay-presnap-lineup")
	finish()

## Huddle, line up, snap, then the whistle.
func _record_down() -> void:
	var w = game.world
	for i in HUDDLE_TICKS:
		game._physics_process(Tick.DT)
	check(w.phase == w.Phase.PRESNAP and w.huddle == w.Huddle.IN, "the offense huddles")
	Huddle.line_up_now(w)
	for i in LINED_UP_TICKS:
		game._physics_process(Tick.DT)
	_key(KEY_SPACE)
	check(w.phase == w.Phase.LIVE, "Space snaps")
	for i in 32:   # past the snap's flight (SNAP_TIME): the QB has it
		game._physics_process(Tick.DT)
	var carrier = w.carrier()
	w._whistle("out_of_bounds", {"carrier": carrier.id, "team": carrier.team, "spot": carrier.position})
	game._physics_process(Tick.DT)

## Draw the paused replay frame from `offset` off the line of scrimmage (field center) and settle.
func _show(offset: Vector3) -> void:
	game._render_replay()
	game._render_replay()   # previous and current pose the same: no interpolation left
	var focus := Vector3(game.field.width * 0.5, 0.0, -LOS)
	cam.look_at_from_position(focus + offset, focus)
	cam.make_current()
	var t := 0.0
	while t < SETTLE:
		await process_frame
		t += maxf(root.get_process_delta_time(), 1.0 / 240.0)

func _check_stance(when: String) -> void:
	var linemen := 0
	var wideouts := 0
	for v in game.views:
		if v._role in ["C", "OL", "DL"]:
			linemen += 1
			check(v._cur == "Crouch_Idle", "%s: %s %d is in his stance (%s)" % [when, v._role, v.athlete.id, v._cur])
		elif v._role == "WR":
			wideouts += 1
			check(v._cur == "Idle", "%s: WR %d stands (%s)" % [when, v.athlete.id, v._cur])
	check(linemen >= 2 and wideouts >= 1, "%s: %d linemen and %d wideouts checked" % [when, linemen, wideouts])

func _check_lines(when: String) -> void:
	check(game.los_marker.visible and is_equal_approx(-game.los_marker.position.z, LOS), "%s: the recorded line of scrimmage" % when)
	check(game.fd_marker.visible and is_equal_approx(-game.fd_marker.position.z, LOS + 10.0), "%s: the recorded line to gain" % when)
	check(game.pres.barrier.visible and is_equal_approx(-game.pres.barrier.position.z, LOS), "%s: the neutral-zone wall" % when)

func _key(code: int) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	game._unhandled_key_input(event)
