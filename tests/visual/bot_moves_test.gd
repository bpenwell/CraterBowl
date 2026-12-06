extends "res://tests/visual/harness.gd"
## #208: bots use the moves humans have. Real main scene, AI and host loop:
## 1. A bot CB dives at a bot WR carrying the ball; the carrier spins away (World.spin, a move
##    charge spent) and the dive misses. The dive is started on a tick whose hashed answer
##    (AIMoves.response) is a spin, so the capture is the same every run; it's taken mid-spin from
##    a camera fixed to the carrier (sim state, not wall clock).
## 2. Q4 0:45, the bot team down 7 and the clock running after a play in bounds: main.gd's host
##    tick calls the bot's timeout (TIMEOUT banner, one bar off its scorebug meter).

const T := preload("res://src/sim/tuning.gd")
const Tick := preload("res://src/sim/tick.gd")
const Moves := preload("res://src/sim/ai_moves.gd")

var game

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.auto_replay = false
	game.opening_kickoff = false
	game.pov_enabled = false
	game.configure(7)
	game.ai.defense_enabled = false   # the CB dives on cue; everyone else holds still
	game.ai.offense_enabled = false
	game.input_override = Vector2.ZERO
	game.series.start(0, 30.0)
	game.set_controlled(game.my_id)
	await _frames(5)
	_key(KEY_SPACE)
	var w = game.world
	check(w.phase == game.World.Phase.LIVE, "Space snaps")
	for i in 120:
		if w.carrier() != null:
			break
		await physics_frame
	await _spin(w)
	await _timeout()
	finish()

func _spin(w) -> void:
	var wr = w.find_role(0, game.Athlete.Role.WR)
	var cb = w.find_role(1, game.Athlete.Role.CB)
	var humans: Array = [game.controlled_id] + game.roster.humans()
	check(not humans.has(wr.id) and not humans.has(cb.id), "the WR and CB are bots")
	var dove := false
	for i in 240:
		await physics_frame   # main's step runs after this: the AI sees the dive this tick
		wr.position = Vector2(26.0, 40.0)
		wr.velocity = Vector2(0, T.RUN_SPEED)
		wr.facing = Vector2(0, 1)
		cb.position = wr.position + Vector2(0.4, 2.0)
		cb.velocity = Vector2.ZERO
		cb.facing = (wr.position - cb.position).normalized()
		w.ball.hold(wr.id)
		if Moves.response(wr.id, cb.id, roundi((w.play_time + T.DIVE_TIME) * Tick.HZ), game.ai.profiles[0]["moves"]) == "spin":
			dove = w.tackle(cb.id)
			break
	check(dove, "the CB dives on a tick the carrier answers with a spin")
	await physics_frame
	check(wr.is_spinning(), "the bot carrier spins away from the dive")
	check(absf(wr.move_charge - 1.0) < 0.05, "it cost a move charge (%.2f left)" % wr.move_charge)
	var view = game.views[wr.id]
	var cam := Camera3D.new()
	root.add_child(cam)
	var shot := false
	for i in 30:
		await physics_frame
		await process_frame
		if not shot and wr.move_t > 0.0 and wr.move_t <= T.SPIN_TIME * 0.5:
			shot = true
			cam.global_position = view.global_position + Vector3(3.0, 2.2, -4.0)
			cam.look_at(view.global_position + Vector3.UP * 0.9)
			cam.make_current()
			await capture("bot-carrier-spin")
	check(shot, "captured mid-spin")
	check(w.phase == game.World.Phase.LIVE and w.ball.is_held_by(wr.id), "the dive missed: still his ball, still live")
	cam.queue_free()

func _timeout() -> void:
	var s = game.series
	s.start(0, 30.0)   # a fresh presnap, the human's team (0) on offense
	game.set_controlled(game.my_id)
	await _settle()
	var limit: int = s.clock.timeout_limit
	s.clock.quarter = 4
	s.clock.remaining = 45.0
	s.score = [7, 0]   # the bot team trails
	s.clock.running_between_plays = true   # the last play ended in bounds
	await _frames(2)
	check(s.clock.timeouts == [limit, limit - 1], "the trailing bot team took a timeout (%s)" % [s.clock.timeouts])
	check(not s.clock.running_between_plays, "the clock stopped")
	await _frames(30)   # past the banner's pop-in
	var ov = game.pres.overlay
	check(ov.banner.visible and ov.banner.text == "TIMEOUT", "TIMEOUT banner (%s)" % ov.banner.text)
	await capture("bot-late-timeout")

func _key(code: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	game._unhandled_key_input(ev)

## Run frames until the camera has stopped moving, so captures don't depend on frame counts.
func _settle() -> void:
	var last: Transform3D = game.camera.global_transform
	var still := 0
	for frame in 400:
		await process_frame
		var t: Transform3D = game.camera.global_transform
		still = 0 if t.origin.distance_to(last.origin) > 0.0001 or not t.basis.is_equal_approx(last.basis) else still + 1
		last = t
		if still >= 3:
			break

func _frames(n: int) -> void:
	for i in n:
		await physics_frame
