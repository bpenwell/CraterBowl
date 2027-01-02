extends "res://tests/visual/harness.gd"
## #38: the hit-stop and camera shake at a big hit (components/juice.gd). A QB running at a linebacker
## takes his head-on dive: the tackle is a big hit, the picture holds (the tackler stops processing; the
## carrier is on his own contact freeze, tackle_fall.gd HIT_STOP) and the camera kicks. `hit-stop-big-hit`
## pins the hold and the shake at a fixed phase (juice.frozen), so it shows the contact frame with the
## camera offset by the wobble's sideways peak, the same pixels run to run (--fixed-fps: the capture
## lands inside the carrier's 0.07 s freeze, checked after it). The game path and timing: tests/flow/segments/hit_stop.gd.

const T := preload("res://src/sim/tuning.gd")
const PEAK_T := 1.0 / (4.0 * 17.0)   # s into the shake where its sideways wobble peaks (juice.gd SHAKE_HZ.x)

var game

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.configure(7)
	game.auto_next = false
	game.auto_replay = false
	game.pov_enabled = false
	game.ai.defense_enabled = false
	game.ai.offense_enabled = false
	game.set_physics_process(false)
	game.set_process(false)
	game.series.start(0, 30.0)
	game.set_controlled(game.my_id)
	var w = game.world
	var juice = game.get_node("Juice")
	check(w.snap(), "the down snaps")
	for i in 60:   # the shotgun snap reaches the QB
		if w.carrier() != null:
			break
		w.step({}, 1.0 / w.Tick.HZ)
	var qb = w.carrier()
	check(qb != null and qb.id == game.my_id, "the QB has the ball")
	if qb == null:
		finish()
		return
	for a in w.athletes:   # everyone else off to the sideline
		if a.id != qb.id:
			a.position = Vector2(1.0 + 1.5 * a.team, w.los_y - 4.0 - a.id)
	var lb = w.find_role(1, game.Athlete.Role.LB)
	qb.position = Vector2(w.field.width / 2.0, w.los_y + 2.0)
	qb.velocity = Vector2(0, T.RUN_SPEED)   # running at him
	qb.facing = Vector2(0, 1)
	lb.position = qb.position + Vector2(0, 2.0)
	lb.facing = Vector2(0, -1)
	game._render()   # sfx.gd reads the carrier's speed off the last live tick
	check(w.tackle(lb.id), "the LB dives at him head-on")
	for i in 60:
		if w.phase == w.Phase.DEAD:
			break
		w.step({}, 1.0 / w.Tick.HZ)
	check(w.phase == w.Phase.DEAD and game.sfx.played.get("big_hit", 0) == 1, "tackled head-on: a big hit")
	check(juice.kicks.get("big_hit", 0) == 1 and juice.holding() and juice.shake == juice.KICKS["big_hit"][1],
		"the big hit holds the picture and kicks the camera (%s, %.3f)" % [juice.kicks, juice.shake])
	check(game.views[lb.id].process_mode == Node.PROCESS_MODE_DISABLED, "the tackler stops processing while held")
	check(game.views[qb.id].process_mode == Node.PROCESS_MODE_INHERIT and game.views[qb.id].fall.holding(),
		"the carrier isn't held: he freezes on his own contact frame")
	juice.frozen = true   # hold and shake stay put for the capture
	juice.shake_t = PEAK_T
	game._render()
	var at: Vector3 = game.views[qb.id].position
	game.camera.global_position = at + Vector3(-3.0, 3.5, 6.0)
	game.camera.look_at(at + Vector3(0, 0.8, 0))
	var steady: Vector3 = game.camera.global_position
	for i in 2:
		await process_frame   # emitted before _process: the second wait follows juice.gd's _process
	var off: Vector3 = game.camera.global_position - steady
	check(off.length() > 0.1 and off.length() < 0.16, "the camera sits off its spot by the shake (%.3f yd)" % off.length())
	await capture("hit-stop-big-hit")
	check(juice.holding() and game.views[qb.id].fall.holding(), "still held for the capture, the carrier too")
	finish()
