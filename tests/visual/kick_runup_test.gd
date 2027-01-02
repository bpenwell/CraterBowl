extends "res://tests/visual/harness.gd"
## #477: the kicker's run-up and the replayed swing. The bots kick off to us: their kicker waits
## behind his spot, runs up over the last KICKOFF_TIME of the play clock and is on his spot on the
## kick tick (components/kick_runup.gd), where his right foot meets the ball on the tee (kick_art.gd) at
## contact. V replays it: the replayed kicker runs up as live did (#995) and swings on the recorded
## tick (the `kick` move), and the replayed ball leaves the tee at contact (#1018). Before, he stood
## on his spot the whole time, the tee 0.7 yd to the left of his right foot's swing, and the replay
## showed no swing; until #995/#1018 the replayed kicker stood still, then swung at a ball already
## launched from his own spot.
## Captures (side camera on his spot, no easing): `kick-runup-stride` (halfway through the
## run-up), `kick-runup-plant` (the kick tick), `kick-replay-runup` (the instant replay paused
## halfway through the run-up) and `kick-replay-contact` (paused at contact). The live ones start
## from the physics tick before the frame they draw, so the checks after them read the frame in the
## PNG. The swing plants him on Idle (live_anim.gd).

const Kicking := preload("res://src/sim/kicking.gd")
const Replay := preload("res://src/sim/replay.gd")
const RUNUP := "res://src/game/components/kick_runup.gd"
const KICKOFF_TIME := 0.6   # kick_runup.gd: not preloaded, so before_after.sh can run this on main

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	game.toss_cutscene = false
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.ai.defense_enabled = false   # our return team stands still
	await _frames(2)
	var w = game.world
	var series = game.series
	var mine: int = w.get_athlete(game.my_id).team
	series.start_match(mine, true)   # seed = my team: we win the toss
	series.tick(series.TOSS_REVEAL)   # #950: land the coin first; picks wait for it
	check(series.choose_toss(mine, "receive"), "we receive: the bots kick off")
	var k = w.kicker()
	check(k != null and k.team != mine and w.ball.is_held_by(k.id), "their kicker has the ball on the tee")
	var comp = null
	for c in game.components:
		if c.get_script() != null and c.get_script().resource_path == RUNUP:
			comp = c
	var view = game.views[k.id]
	var sk: Skeleton3D = view._skel
	var spot := Vector3(k.position.x, 0.0, -k.position.y)
	var cam := Camera3D.new()
	cam.fov = 40.0
	root.add_child(cam)
	cam.look_at_from_position(spot + Vector3(4.0, 1.6, -2.2), spot + Vector3(-0.2, 0.7, 0.8))
	cam.make_current()
	var got := {}   # the bones as drawn: Godot restores the clip pose after the modifiers run
	var grab := func() -> void:
		for b in ["foot_l", "foot_r", "thigh_r"]:
			got[b] = sk.global_transform * sk.get_bone_global_pose(sk.find_bone(b)).origin
	view.pose.modification_processed.connect(grab)

	# Halfway through the run-up: the play clock (held under the toss outro, then 2.5 s) says when.
	for i in 600:
		await physics_frame
		if series.clock.play_clock <= KICKOFF_TIME * 0.5:
			break
	await capture("kick-runup-stride")
	var off: Vector3 = view.global_position - spot
	check(comp != null and comp.kicker == k.id and comp.bot_run, "the bots' kicker is in his run-up")
	check(off.z > 0.5 and off.z < 1.8 and off.x < -0.1, "behind his spot and to his left, coming in (%s yd)" % off)
	check(view._cur == "Jog_Fwd" or view._cur == "Sprint", "running (%s)" % view._cur)
	check(not w.kicked and view.kick_t < 0.0, "no kick yet")

	# On to the kick: the bots kick on the tick after the play clock shows 0.
	for i in 120:
		await physics_frame
		if series.clock.play_clock <= 0.0001 or w.kicked:
			break
	got.clear()
	await capture("kick-runup-plant")
	var tee: Vector3 = game.pres.kick_art.tee.global_position
	off = view.global_position - spot
	check(w.kicked and view.kick_t >= 0.0 and view.kick_t < 0.02, "the kick tick, and the swing starts (%.3f s in)" % view.kick_t)
	check(Vector2(off.x, off.z).length() < 0.15, "on the kick tick he is on his spot (%.2f yd off)" % Vector2(off.x, off.z).length())
	var side: float = tee.x - spot.x
	var stride: float = spot.z - tee.z
	check(side > 0.15 and side < 0.5 and stride > 0.8 and stride < 1.4, "the tee is a stride ahead, on his right (%.2f yd right, %.2f yd ahead)" % [side, stride])
	check(view._cur == "Idle", "the swing plants him: off the run clip (%s)" % view._cur)
	for i in 10:   # on to contact (swing phase 0.1): his right foot meets the ball
		got.clear()
		await RenderingServer.frame_post_draw
		if view.pose.kick_phase >= 0.1 and not got.is_empty():
			break
	var miss: float = got.get("foot_r", Vector3.INF).distance_to(game.ball_view.global_position)
	check(miss < 0.4, "at contact his right foot meets the ball (%.2f yd apart, phase %.2f)" % [miss, view.pose.kick_phase])

	# The play out, then V: the instant replay of the kickoff, paused at contact.
	await _frames(120)
	if w.phase != w.Phase.DEAD:
		Kicking.dead(w, "touchback", Vector2(w.field.width * 0.5, w.field.length), {})
	await _frames(2)
	check(game.toggle_replay(), "V opens the kickoff")
	var r = game.replay
	var kick_at: float = float(r.plays[r.last_play_index()]["start"])
	for mv in r.moves:
		if mv[1] == "kick" and mv[2] == k.id:
			kick_at = mv[0]
	r.paused = true
	r.time = kick_at - KICKOFF_TIME * 0.5 * Replay.FPS   # halfway through the run-up, as kick-runup-stride
	game._render_replay()
	await _frames(20)
	await capture("kick-replay-runup")
	var roff: Vector3 = view.global_position - spot
	check(roff.z > 0.5 and roff.z < 1.8 and roff.x < -0.1, "replayed: behind his spot and to his left, coming in as live (%s yd)" % roff)
	check(view._cur == "Jog_Fwd" or view._cur == "Sprint", "replayed: running, not sliding (%s)" % view._cur)
	var tee_r: Vector3 = game.pres.kick_art.tee.global_position
	check(Vector2(tee_r.x - tee.x, tee_r.z - tee.z).length() < 0.01, "replayed: the tee stands where it did live, not with him")
	var contact := 0.05   # s into the swing: athlete_pose.gd KICK_CURVE meets the ball at phase 0.1 of 0.5 s
	r.time = kick_at + contact * Replay.FPS
	game._render_replay()
	await _frames(20)
	got.clear()
	await capture("kick-replay-contact")
	check(absf(view.kick_t - contact) < 0.002 and absf(view.pose.kick_phase - 0.1) < 0.005,
		"the replayed kicker is at contact, as live 0.05 s after the kick (kick_t %.3f, phase %.3f)" % [view.kick_t, view.pose.kick_phase])
	if not got.is_empty():
		var fwd := Vector3(-sin(view.rotation.y), 0.0, -cos(view.rotation.y))
		var ahead: float = (got["foot_r"] - got["thigh_r"]).dot(fwd)
		check(ahead > 0.25 and got["foot_r"].y > got["foot_l"].y + 0.25 and view._cur == "Idle",
			"replayed contact: planted (%s), the right foot out in front and up (ahead %.2f, above the left foot %.2f)" % [view._cur, ahead, got["foot_r"].y - got["foot_l"].y])
	# #1018: the ball leaves the tee (before: the sim's launch, at his chest). His foot is a little
	# further off it than live's 0.33 yd: a replay has no recorded facing (#209), so paused he turns
	# to the way the sim carries him after the kick, and he is drawn at the exact recorded time, a
	# tick further on than the live view at the same swing phase. 0.44 yd on the first CI run.
	var rmiss: float = got.get("foot_r", Vector3.INF).distance_to(game.ball_view.global_position)
	var on_tee: float = game.ball_view.global_position.distance_to(game.pres.kick_art.ball_transform().origin)
	check(rmiss < 0.5 and on_tee < 0.15, "replayed contact: the ball leaves the tee and his right foot meets it (%.2f yd from the foot, %.2f from the tee)" % [rmiss, on_tee])
	view.pose.modification_processed.disconnect(grab)
	finish()

func _frames(n: int) -> void:
	for i in n:
		await physics_frame
