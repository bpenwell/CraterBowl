extends "res://tests/visual/harness.gd"
## #469: the punted ball passed up through the punter's body. The sim launches every kick
## from the kicker's own spot at KICK_HEIGHT (world.kick), so the drawn ball dropped from his
## hands to his shins and climbed just in front of his chest and helmet. kick_art.gd now starts
## the drawn flight on his right instep (the kick swing's contact) and eases it onto the sim's.
## Real main scene, real punt and field goal through main.kick_ball(); the drawn ball is
## measured against the kicker's torso and head bones as drawn, every frame of the launch.
## Captures `punt-launch-contact` (side view at contact) and `punt-launch-rise` (follow camera).
## #1018: V then replays the punt paused at contact, and the replayed ball is on his instep too, not
## half a yard above and ahead of it where the sim launched it: `punt-replay-contact`.

const CLEAR := 0.45   # yd: ball centre ahead of a torso/head bone (body front + ball radius + margin)
const Kicking := preload("res://src/sim/kicking.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	game.toss_cutscene = false
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.ai.defense_enabled = false
	await _frames(2)
	var mine: int = game.world.get_athlete(game.my_id).team
	game.series.start_match(mine, true)   # seed = my team: we win the toss
	await _kickoff(game, mine)
	await _kick(game, mine, "punt", 36.0, true)
	await _kick(game, mine, "punt", 8.0, false)   # minimum power: the slowest, steepest-rising ball
	await _kick(game, mine, "fg", 30.0, false)
	finish()

## The kickoff leaves from the tee: before, the drawn ball hopped ~1.2 yd from the tee to the
## kicker's own spot on the kick frame (kicking.md, #68).
func _kickoff(game, team: int) -> void:
	var w = game.world
	game.series.tick(game.series.TOSS_REVEAL)   # #950: land the coin first; picks wait for it
	check(game.series.choose_toss(team, "kick"), "we pick KICK")
	var k = w.kicker()
	game.set_controlled(k.id)
	game.cam_yaw = 0.0
	game.aim_distance = 48.0
	for i in 120:   # the toss outro holds the kick (TOSS_OUTRO)
		await physics_frame
		if not w.kick_locked and i >= 90:
			break
	await RenderingServer.frame_post_draw
	var on_tee: Vector3 = game.ball_view.global_position
	game.kick_ball()
	check(w.kicked, "kickoff: the kick goes")
	await RenderingServer.frame_post_draw
	var hop: float = game.ball_view.global_position.distance_to(on_tee)
	check(hop < 0.3, "kickoff: the first drawn frame of the flight leaves from the tee (%.2f yd away)" % hop)
	await _frames(300)   # let the return play out

## Line up a 4th-down `kind` (punt/fg) at our 30, snap, kick it, and check the launch.
func _kick(game, team: int, kind: String, aim: float, shots: bool) -> void:
	var series = game.series
	var w = game.world
	series.start(team, 30.0 if kind == "punt" else 70.0)
	series.downs.down = 4
	check(series.call_kick(kind), "%s called" % kind)
	var k = w.kicker()
	game.set_controlled(k.id)
	game.cam_yaw = 0.0
	game.aim_distance = aim
	await _frames(5)
	check(w.snap(), "snap")
	for i in 120:
		await physics_frame
		if w.ball.is_held_by(k.id):
			break
	await _frames(40)   # camera settles on the kicker
	check(game.can_kick(), "%s: the kicker has the ball" % kind)
	var view = game.views[k.id]
	var sk: Skeleton3D = view._skel
	var got := {}
	# Godot restores the clip pose after the modifiers run: read the bones as they are drawn.
	var grab := func() -> void:
		for b in ["pelvis", "spine_03", "neck_01", "Head", "foot_r"]:
			got[b] = sk.global_transform * sk.get_bone_global_pose(sk.find_bone(b)).origin
	view.pose.modification_processed.connect(grab)
	var cam: Camera3D = null
	if shots:
		cam = Camera3D.new()
		cam.fov = 40.0
		root.add_child(cam)
		cam.global_position = view.global_position + Vector3(4.2, 1.2, 0.6)
		cam.look_at(view.global_position + Vector3(0.0, 0.9, -0.6))
		cam.make_current()
	game.kick_ball()
	check(w.kicked, "%s: the kick goes" % kind)
	var fwd := Vector3(-sin(view.rotation.y), 0.0, -cos(view.rotation.y))   # the kicker's facing
	var worst := INF    # least clearance ahead of his torso/head while the ball is below his crown
	var worst_at := ""
	var contact := false
	var rise := false
	for i in 30:
		got.clear()
		# After the draw: the bones and the ball as drawn this frame (process_frame comes right
		# after the physics tick put the ball back on its sim spot, before presentation ran).
		await RenderingServer.frame_post_draw
		if got.is_empty() or int(w.ball.state) != 1:
			continue
		var b: Vector3 = game.ball_view.global_position
		if b.y < got["Head"].y + 0.3:
			for n in ["pelvis", "spine_03", "neck_01", "Head"]:
				var ahead: float = Vector3(b.x - got[n].x, 0.0, b.z - got[n].z).dot(fwd)
				if ahead < worst:
					worst = ahead
					worst_at = "frame %d, %s, ball %.2f yd up" % [i, n, b.y]
		if not contact and view.pose.kick_phase >= 0.1:
			contact = true
			var off: float = b.distance_to(got["foot_r"])
			check(off < 0.4, "%s: at contact the ball is on his foot (%.2f yd from the foot bone)" % [kind, off])
			if shots:
				await capture("punt-launch-contact")
		elif shots and contact and not rise and b.y > got["Head"].y:
			rise = true
			cam.current = false
			game.camera.make_current()
			await capture("punt-launch-rise")
	view.pose.modification_processed.disconnect(grab)
	if cam:
		cam.queue_free()
	check(contact, "%s: the swing reached contact" % kind)
	check(not shots or rise, "%s: the ball rose past his head" % kind)
	check(worst >= CLEAR, "%s (aim %d yd): the ball stays in front of his torso and head (least %.2f yd ahead at %s; need %.2f)" % [kind, int(aim), worst, worst_at, CLEAR])
	await _frames(240)   # let the kick land and the play end
	if shots:
		await _replay_contact(game, k.id, kind)

## #1018: V replays the kick, paused at contact (0.05 s into the swing, as live): the replayed ball
## is on his right instep, not where the sim launched it.
func _replay_contact(game, id: int, kind: String) -> void:
	var w = game.world
	if w.phase != w.Phase.DEAD:
		Kicking.dead(w, "touchback", Vector2(w.field.width * 0.5, w.field.length), {})
	await _frames(2)
	check(game.replay_active or game.toggle_replay(), "V opens the %s (or its auto highlight is up)" % kind)
	var r = game.replay
	var kick_at := -1.0
	for mv in r.moves:
		if mv[1] == "kick" and mv[2] == id:
			kick_at = mv[0]
	check(kick_at >= 0.0, "%s: the recording has its kick move" % kind)
	r.paused = true
	r.time = kick_at + 0.05 * r.FPS
	game._render_replay()
	await _frames(20)
	var view = game.views[id]
	var sk: Skeleton3D = view._skel
	var got := {}
	var grab := func() -> void:
		got["foot_r"] = sk.global_transform * sk.get_bone_global_pose(sk.find_bone("foot_r")).origin
	view.pose.modification_processed.connect(grab)
	var cam := Camera3D.new()
	cam.fov = 40.0
	root.add_child(cam)
	cam.global_position = view.global_position + Vector3(4.2, 1.2, 0.6)
	cam.look_at(view.global_position + Vector3(0.0, 0.9, -0.6))
	cam.make_current()
	await capture("punt-replay-contact")
	var off: float = got.get("foot_r", Vector3.INF).distance_to(game.ball_view.global_position)
	check(absf(view.kick_t - 0.05) < 0.002 and off < 0.4, "%s replayed at contact (kick_t %.3f): the ball is on his foot (%.2f yd from the foot bone)" % [kind, view.kick_t, off])
	view.pose.modification_processed.disconnect(grab)
	cam.queue_free()
	game.stop_replay()
	game.camera.make_current()
	await _frames(2)

func _frames(n: int) -> void:
	for i in n:
		await physics_frame
