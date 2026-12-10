extends "res://tests/visual/harness.gd"
## #471: the wave yields as a fair catch approaches, and Flip reaches standing
## before its body motion ends. Drive the real scene at fixed sim ticks.
const Tick := preload("res://src/sim/tick.gd")

const DT := Tick.DT

var game
var cam: Camera3D

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/main.tscn").instantiate()
	game.opening_kickoff = false
	game.auto_next = false
	game.auto_replay = false
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	cam = Camera3D.new()
	root.add_child(cam)
	cam.make_current()
	await _fair_catch()
	await _flip_landing()
	finish()

func _setup() -> void:
	game.configure(3)
	game.ai.offense_enabled = false
	game.ai.defense_enabled = false
	game.series.huddles = false

func _fair_catch() -> void:
	_setup()
	var w = game.world
	game.series.start(1, 30.0)
	game.series._kickoff(0)
	game.series._setup_formation()
	var ret = w.returner()
	game.set_controlled(ret.id)
	check(w.kick(w.kicker().id, ret.position, 0.9), "the kickoff is in flight")
	_frame_at(ret.position)
	await _advance(4)
	_space()
	await _advance(15)
	var view = game.views[ret.id]
	check(view.fair_catch_shown and view._cur == "Pistol_Aim_Up", "Space starts the visible fair-catch wave")
	w.ball.position = Vector3(ret.position.x, ret.position.y - 0.25, 4.4)
	w.ball.velocity = Vector3(0.0, 1.5, -6.0)
	game.pres.trail_pts.clear()   # discard the skipped part of the kick flight
	await _advance(11)
	check(view.fair_catch_label.visible and view._cur == "Idle" and view.pose.catch_weight > 0.5,
		"the returner reaches with the signal label still visible (clip %s, reach %.2f)" % [view._cur, view.pose.catch_weight])
	await capture("fair-catch-before-contact")
	await _advance(14)
	check(game.last_whistle == "FAIR CATCH", "the catch ends play")

func _flip_landing() -> void:
	_setup()
	var w = game.world
	game.series.start(0, w.field.length - 4.0)
	game.set_controlled(game.my_id)
	var qb = w.get_athlete(game.my_id)
	game.looks[qb.id] = {"celebration": "flip"}
	await _advance(2)
	_space()
	qb.position.y = w.field.length + 0.05
	for a in w.athletes:
		if a.team != qb.team:
			a.position.x = minf(a.position.x + 7.0, w.field.width - 1.0)
	_frame_at(qb.position)
	await _advance(25)
	var view = game.views[qb.id]
	check(game.last_whistle.contains("TOUCHDOWN") and view._cur == "Crouch_Idle"
		and absf(view.body.rotation.x) > 0.5, "the scorer tucks into the somersault")
	game.pres.overlay.banner_t = 0.0   # keep the touchdown banner out of the landing close-up
	await _advance(62)
	check(view.celebrate_t > 0.0 and view.celebrate_t < 0.09 and view._cur == "Idle",
		"standing blend has finished before touchdown celebration expiry (%.2f s, %s)" % [view.celebrate_t, view._cur])
	await capture("flip-landing")
	await _advance(8)
	check(view.celebrate_t == 0.0 and view.body.position.y < 0.001, "the scorer is standing on the turf")

func _frame_at(at: Vector2) -> void:
	var feet := Vector3(at.x, 0.0, -at.y)
	cam.look_at_from_position(feet + Vector3(3.2, 1.7, -3.2), feet + Vector3.UP * 1.45)

func _space() -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	game._unhandled_key_input(key)

func _advance(n: int) -> void:
	for i in n:
		game._physics_process(DT)
		await process_frame
