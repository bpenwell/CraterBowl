extends "res://tests/visual/harness.gd"
## #561: a replay shows a tackle fall, a fumble's fall and a touchdown celebration as they were
## drawn live. Each is staged through the real sim (world.tackle, a run or dive over the goal line)
## and presentation.gd, measured live on every recorded frame, then replayed paused and measured on
## the same frames. Captures: replay-fall, replay-get-up, replay-fumble-fall, replay-celebration and
## replay-dive-get-up (#561: the diving scorer getting up before his dance), each with a -live one of the same recorded moment from the same camera.
##
## Only the captures are drawn (render_loop_enabled): bones, physics and replays update without
## drawing, and software GL takes about 0.1 s a frame.

const Tick := preload("res://src/sim/tick.gd")
const JOG_FRAMES := 20
## Captures of each tackle: [name, recorded frames after the hit].
const SHOTS := {"dead": [["replay-fall", 18], ["replay-get-up", 46]], "fumble": [["replay-fumble-fall", 13]]}
## The pelvis is stored as float32s and put back in the same place: only rounding is left.
const MAX_PELVIS := 0.001   # yd
## Bone directions in the world. Places and turns are stored, but not the ~1% the ragdoll scales
## each bone, so a direction can be up to 0.6 deg off (measured). Without the places it's 5 deg at the head.
const MAX_TURN := 1.0       # deg
## The flip's clip is held in a fast part, and live draws it up to a frame later (9.5 deg measured).
## Let run, it tucks into a somersault.
const MAX_FLIP_TURN := 12.0   # deg
const MAX_BALL := 0.01      # yd, against the pelvis (0.003 measured, for the same reason)
## A replayed get-up played at 1x, from one drawn frame to the next: 0.036 yd and 22 deg measured (the
## dance's first frame). Live jumps 0.49 yd and 74 deg as he starts getting up (#587).
const MAX_STEP := 0.1         # yd, the hips
const MAX_STEP_TURN := 30.0   # deg, a limb
const MAX_GROUND := 0.001  # yd: ring and shadow, against the live shadow (the live ring is drawn a frame late)
const LIMBS := [["pelvis", "spine_03"], ["spine_03", "Head"], ["thigh_l", "calf_l"], ["calf_l", "foot_l"],
	["thigh_r", "calf_r"], ["calf_r", "foot_r"], ["upperarm_l", "lowerarm_l"], ["lowerarm_l", "hand_l"],
	["upperarm_r", "lowerarm_r"], ["lowerarm_r", "hand_r"]]

var game
var view
var cam: Camera3D
var now := {}        # the pose on screen, as of the last skeleton update
var live := {}       # replay frame -> that pose, the first time it was drawn live
var watching := false

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	RenderingServer.render_loop_enabled = false
	seed(561)
	cam = Camera3D.new()
	cam.fov = 45.0
	root.add_child(cam)
	await _tackle_case("dead", Vector2(0, 1.1), Vector2(0, -1))
	await _tackle_case("fumble", Vector2(0, -1.1), Vector2(0, 1))
	await _run_in_case()
	await _dive_in_case()
	print("VISUAL drawn frames: %d of %d" % [Engine.get_frames_drawn(), Engine.get_process_frames()])
	finish()

# --- tackles ---

## lb_at: the diver's offset from the carrier; lb_face: the way he dives (as tackle_getup_test.gd).
func _tackle_case(kind: String, lb_at: Vector2, lb_face: Vector2) -> void:
	await _start(40.0)
	var world = game.world
	var c = world.carrier()
	check(c != null and c.team == 0, "%s: QB has the snap" % kind)
	if c == null:
		return
	game.set_controlled(c.id)
	_watch(game.views[c.id])
	var lb = world.find_role(1, game.Athlete.Role.LB)
	var y := 44.0
	for i in JOG_FRAMES:
		y += game.T.RUN_SPEED * Tick.DT
		c.position = Vector2(world.field.width / 2.0, y)
		c.velocity = Vector2(0, game.T.RUN_SPEED)
		c.facing = Vector2(0, 1)
		lb.position = c.position + lb_at
		lb.facing = lb_face
		await physics_frame
	check(world.tackle(lb.id), "%s: the linebacker dives" % kind)
	if kind == "fumble":
		for a in world.athletes:   # nobody between him and the camera
			if a != c and a != lb:
				a.position.y -= 30.0
		world._fumble(c, lb)
	else:   # as if driven back 1.5 yd first: the whistle puts him back at his forward progress
		world._fp_open = true
		world._fp_carrier = c.id
		world._fp_best = c.position.y + 1.5
		world._fp_pushed = 1.5
		world._fp_grace = 1.0
	for i in 20:
		if view.is_falling():
			break
		await physics_frame
	check(view.is_falling() and (world.phase == world.Phase.LIVE) == (kind == "fumble"), "%s: he goes down" % kind)
	var r = game.replay
	var contact: int = r.frames.size()
	var shots := []   # [name, replay time, camera]
	for i in 400:
		await process_frame
		var next: Array = SHOTS[kind][shots.size()] if shots.size() < SHOTS[kind].size() else []
		if not next.is_empty() and r.frames.size() > contact + next[1]:
			cam.look_at_from_position(view.ground_position() + Vector3(3.2, 1.6, 1.8), view.ground_position() + Vector3(0, 0.4, 0))
			cam.make_current()
			shots.append([next[0], await _shoot(next[0] + "-live"), cam.transform])
		if not view.is_falling() and not view.chase_sim:
			break
	check(not view.is_falling() and not view.chase_sim, "%s: up and back on his spot" % kind)
	for i in 20:
		await process_frame
	watching = false
	check(shots.size() == SHOTS[kind].size(), "%s: %d live captures" % [kind, shots.size()])

	check(r.falls.size() == 1, "%s: one fall recorded (%d)" % [kind, r.falls.size()])
	if r.falls.is_empty():
		return _end()
	var at: PackedInt32Array = r.falls[0]["at"]
	print("VISUAL %s fall: %d samples over %d frames, %d bytes, %d zstd" % [kind, at.size(), at[-1] - at[0] + 1,
		r.falls[0]["data"].size(), r.falls[0]["data"].compress(FileAccess.COMPRESSION_ZSTD).size()])
	check(absi(at[0] - contact) <= 1 and at.size() > 30, "%s: from contact until he's back (%d samples)" % [kind, at.size()])
	if kind == "dead":
		var play: Dictionary = r.last_play()
		check(play["end"] == play["whistle"] + r.TAIL, "his clip runs on into the fall (%d frames)" % (play["end"] - play["whistle"]))
		var moved: float = r.spot(c.id, at[0]).distance_to(r.spot(c.id, at[0] - 1))
		check(moved > 1.0, "the sim moves him to his forward progress as he goes down (%.1f yd)" % moved)
	_open(at[0] - 10)
	var worst := {"pelvis": 0.0, "turn": 0.0, "ball": 0.0, "ground": 0.0}
	var where := ""
	for f in at:
		await _seek(f)
		var off := _compare(live[f], now)
		if off["turn"] > worst["turn"]:
			where = "%s, frame %d" % [off["limb"], f]
		for key in worst:
			worst[key] = maxf(worst[key], off[key])
		if kind == "dead" and view.ball_node == null:
			worst["ball"] = INF
	check(worst["pelvis"] < MAX_PELVIS, "%s: the body is where it fell live, at most %.5f yd off (< %.3f)" % [kind, worst["pelvis"], MAX_PELVIS])
	check(worst["turn"] < MAX_TURN, "%s: in the pose drawn live, at most %.2f deg off (< %.1f; %s)" % [kind, worst["turn"], MAX_TURN, where])
	check(worst["ground"] < MAX_GROUND, "%s: the ring and shadow follow the body as live, at most %.5f yd off" % [kind, worst["ground"]])
	if kind == "dead":
		check(worst["ball"] < MAX_BALL, "dead: the ball is in his arms as live, at most %.3f yd off (< %.2f)" % [worst["ball"], MAX_BALL])

	# Held, sought and stepped: the same frame always shows the same pose.
	var mid := at[0] + 15.5   # between two samples
	await _seek(mid)
	var first := now
	var drift := 0.0
	for i in 60:
		await process_frame
		drift = maxf(drift, _difference(first, now))
	check(drift < 0.0001, "%s: a pause holds the pose (%.6f over 60 frames)" % [kind, drift])
	for away in [float(at[0] - 8), float(at[-1]), mid - 1.0, mid + 1.0]:
		await _seek(away)
		check(_difference(first, now) > 0.005, "%s: frame %.1f shows another pose" % [kind, away])
		await _seek(mid)
		check(_difference(first, now) < 0.0001, "%s: back from there, the same pose (%.6f)" % [kind, _difference(first, now)])

	await _blends(kind, at)

	for s in shots:
		cam.transform = s[2]
		await _seek(s[1])
		await _shoot(s[0])
	if kind == "dead":
		await _seek(r.last_play()["end"])
		check(now["head"].y > 1.3, "dead: he is up when his clip ends (head %.2f yd up)" % now["head"].y)
		await _seek(mid)
		for n in ["tackle", "fumble"]:   # the host's match keeps running: he's hit live
			game._on_world_event(n, {"carrier": c.id, "by": lb.id})
		for i in 3:
			await process_frame
		check(not view.is_falling() and r.falls.size() == 1 and _difference(first, now) < 0.0001, "a live hit doesn't change the replayed fall")

	# Straight from the middle of the fall back to live play.
	await _seek(mid)
	game.stop_replay()
	for i in 20:
		await process_frame
	check(_modifiers().all(func(m): return not m.active) and view.pose.secure == 0.0,
		"%s: back live, the replayed fall is off (hug %.2f)" % [kind, view.pose.secure])
	check(now["head"].y > 1.3 and view.position.distance_to(view.target_position()) < 0.05,
		"%s: on his feet (head %.2f yd up) at his spot" % [kind, now["head"].y])
	check(r.falls.size() == 1 and r.falls[0]["at"] == at, "%s: watching the replay records nothing" % kind)
	_end()

## Into the fall and out of it, the body never jumps or spins between two steps of a quarter frame.
func _blends(kind: String, at: PackedInt32Array) -> void:
	for side in ["in", "out"]:
		var from: float = at[0] - 4.0 if side == "in" else at[-1] - 1.0
		await _seek(from)
		var last := now
		var step := 0.0
		var turn := 0.0
		for i in 21:
			await _seek(from + i * 0.25)
			step = maxf(step, now["pelvis"].distance_to(last["pelvis"]))
			turn = maxf(turn, rad_to_deg(now["front"].angle_to(last["front"])))
			last = now
		check(step < 0.15 and turn < 20.0, "%s: no jump blending %s, at most %.3f yd (< 0.15) and %.0f deg (< 20) per quarter frame" % [kind, side, step, turn])

func _modifiers() -> Array:
	return view._skel.get_children().filter(func(n): return n.get_script() == preload("res://src/game/art/replay_fall.gd"))

# --- touchdowns ---

func _run_in_case() -> void:
	var qb = await _score("flip", false)
	if qb == null:
		return
	var r = game.replay
	var shot := -1.0
	var shown := {}
	for i in 120:
		await process_frame
		if shot < 0.0 and view.is_celebrating() and view.celebrate_t < 0.9:
			cam.look_at_from_position(view.position + Vector3(4.2, 1.8, 2.5), view.position + Vector3(0, 1.3, 0))
			cam.make_current()
			shot = await _shoot("replay-celebration-live")
			shown = now
		if shot > 0.0 and not view.is_celebrating():
			break
	watching = false
	var danced: Array = live.keys().filter(func(f): return live[f]["cheer"])
	check(shot > 0.0 and danced.size() >= 44, "he flips live (%d recorded frames)" % danced.size())
	var starts: Array = r.moves.filter(func(m): return m[1] == "celebrate")
	check(starts.size() == 1 and starts[0][2] == qb.id and starts[0][4] == "flip", "recorded once, with its kind: %s" % [starts])
	if starts.size() != 1:
		return _end()
	_open(r.last_play()["whistle"] - 10)
	await _seek(starts[0][0] - 2.0)
	check(not view.is_celebrating() and view.body.rotation == Vector3.ZERO, "before the touchdown he only runs")
	var clip_off := 0.0
	var body_off := 0.0
	for f in danced:
		await _seek(f)
		clip_off = maxf(clip_off, absf(now["clip_at"] - live[f]["clip_at"]) if now["clip"] == live[f]["clip"] else INF)
		body_off = maxf(body_off, _body_off(live[f], now) if now["cheer"] and not now["held"] and not live[f]["held"] else INF)
	check(clip_off < 0.02, "the same part of the clip as live, at most %.3f s off (< 0.02: a tick)" % clip_off)
	check(body_off < 0.001, "the same flip and lift as live, the ball out of his hands (%.4f off)" % body_off)
	await _seek(shot)
	var first := now
	for i in 60:
		await process_frame
	check(_body_off(first, now) == 0.0 and absf(now["clip_at"] - first["clip_at"]) < 0.001, "a pause holds it")
	for away in [5, -5, 1, -1]:
		await _seek(shot + away)
		check(_body_off(first, now) > 0.05, "%+d frames shows another part" % away)
		await _seek(shot)
		check(_body_off(first, now) < 0.001 and absf(now["clip_at"] - first["clip_at"]) < 0.001, "and back, the same")
	await _shoot("replay-celebration")
	var turn: float = _compare(shown, now)["turn"]
	check(turn < MAX_FLIP_TURN, "drawn in the pose live drew, at most %.1f deg off (< %.0f)" % [turn, MAX_FLIP_TURN])
	game.stop_replay()
	for i in 20:
		await process_frame
	check(view.body.rotation == Vector3.ZERO and view.body.position == Vector3.ZERO and not view.is_celebrating() and view._cur == "Idle",
		"back live, he stands: %s" % view._cur)
	_end()

## A diving scorer gets up first (#426), and the replay waits for that too.
func _dive_in_case() -> void:
	var qb = await _score("dance", true)
	if qb == null:
		return
	var r = game.replay
	var shot := -1.0
	var shown := {}
	for i in 160:
		await process_frame
		if shot < 0.0 and view._cur == "u2/LayToIdle" and view.anim.current_animation_position > 0.6:
			cam.look_at_from_position(view.position + Vector3(4.2, 1.8, 2.5), view.position + Vector3(0, 0.8, 0))
			cam.make_current()
			shot = await _shoot("replay-dive-get-up-live")
			shown = now
		if view.celebrate_t == 0.0:
			break
	watching = false
	var danced: Array = live.keys().filter(func(f): return live[f]["cheer"])
	var began: int = danced[0] if not danced.is_empty() else -1
	var whistle: int = r.last_play()["whistle"]
	var starts: Array = r.moves.filter(func(m): return m[1] == "celebrate")
	check(starts.size() == 1 and began > whistle + 15, "live, he gets up, then dances (%d frames after the whistle)" % (began - whistle))
	if starts.size() != 1:
		return _end()
	check(absf(starts[0][0] - began) <= 1.0, "recorded when he starts: frame %.1f, live %d" % [starts[0][0], began])
	check(r.last_play()["end"] >= danced[-1], "his clip runs to the end of the dance (frame %d, the last live one %d)" % [r.last_play()["end"], danced[-1]])
	_open(whistle - 5)
	await _seek(shot)
	await _shoot("replay-dive-get-up")
	var off: Dictionary = _compare(shown, now)
	check(shot > 0.0 and now["clip"] == "u2/LayToIdle" and off["pelvis"] < MAX_PELVIS and off["turn"] < MAX_TURN,
		"captured mid-get-up, drawn as live: %s, hips %.4f yd off; %s %.2f deg off (< %.1f: a seek snaps the ball arm) (clip %.3f, live %.3f, frame %.1f)" % [now["clip"], off["pelvis"], off["limb"], off["turn"], MAX_TURN, now["clip_at"], shown["clip_at"], shot])
	await _seek(began - 2.0)
	check(not view.is_celebrating() and view._cur != "Dance", "replayed, he isn't dancing while he gets up: %s" % view._cur)
	check(view._cur == "u2/LayToIdle" and view.ball_node != null, "replayed, he gets up as live did, ball in hand: %s" % view._cur)
	await _seek(began + 4.0)
	check(view.is_celebrating() and view._cur == "Dance" and view.ball_node == null, "then he dances: %s" % view._cur)
	# At playing speed, from the whistle into the dance: the same clips at the same moments, and no
	# drawn frame jumps once he gets up (without the get-up he pops up off the ground).
	_open(whistle)
	await _seek(float(whistle))
	r.paused = false
	var played := []
	while r.time < began + 8.0 and played.size() < 600:
		await process_frame
		played.append(now.merged({"at": r.time}))
	var drawn: Array = range(whistle, began + 9).filter(func(f): return live.has(f)).map(func(f): return live[f].merged({"at": float(f)}))
	for clip in ["u2/LayToIdle", "Dance"]:
		var a := _first(drawn, clip)
		var b := _first(played, clip)
		check(absf(a - b) <= 1.0, "played, %s starts at frame %.1f, live %.1f" % [clip, b, a])
	r.paused = true
	var clip_off := 0.0
	for p in drawn.filter(func(p): return p["clip"] == "u2/LayToIdle"):
		await _seek(p["at"])
		clip_off = maxf(clip_off, absf(now["clip_at"] - p["clip_at"]) if now["clip"] == p["clip"] else INF)
	check(clip_off < 0.02, "paused, the same part of the get-up as live, at most %.3f s off (< 0.02)" % clip_off)
	var rose := _first(drawn, "u2/LayToIdle")   # from there on: the dive's landing is #587
	var moved := _motion(played.filter(func(p): return p["at"] >= rose))
	var moved_live := _motion(drawn.filter(func(p): return p["at"] >= rose))   # a frame here is 2 ticks
	check(moved.x < MAX_STEP and moved.y < MAX_STEP_TURN, "played, no frame jumps: hips %.3f yd (< %.2f), a limb %.1f deg (< %.0f); live %.3f yd, %.1f deg"
		% [moved.x, MAX_STEP, moved.y, MAX_STEP_TURN, moved_live.x, moved_live.y])
	await _get_up_controls(drawn.filter(func(p): return p["clip"] == "u2/LayToIdle"))
	_end()

## The replay keys in the middle of the get-up: a pause holds him, a step on and back returns the
## same pose, a quarter speed keeps the clip on the replay clock, and V hands him back live at once (#569).
func _get_up_controls(ups: Array) -> void:
	var r = game.replay
	check(ups.size() > 4, "live, he gets up over %d frames" % ups.size())
	if ups.size() <= 4:
		return game.stop_replay()
	var mid: float = ups[ups.size() / 2]["at"]
	await _seek(mid)
	var first := now
	for i in 30:
		await process_frame
	check(first["clip"] == "u2/LayToIdle" and now["clip_at"] == first["clip_at"] and _compare(first, now)["pelvis"] == 0.0,
		"mid-get-up, a pause holds him (%s at %.3f)" % [now["clip"], now["clip_at"]])
	_key(KEY_PERIOD)
	await _seek(r.time)
	check(r.time == mid + 1.0 and now["clip_at"] > first["clip_at"], "a step on gets him further up (%.3f, was %.3f)" % [now["clip_at"], first["clip_at"]])
	_key(KEY_COMMA)
	await _seek(r.time)
	check(r.time == mid and absf(now["clip_at"] - first["clip_at"]) < 0.001 and _compare(first, now)["pelvis"] < 0.001, "and a step back, the same pose")
	_key(KEY_BRACKETLEFT)
	_key(KEY_BRACKETLEFT)
	await _seek(ups[0]["at"] - 1.0)
	_key(KEY_SPACE)
	var off := 0.0
	var seen := 0
	var start: float = r.time
	for i in 600:   # a bound: 75 replay frames at a quarter speed
		if r.time >= ups[-1]["at"]:
			break
		var at: float = r.time   # a drawn frame back: playing draws the get-up's first frame one late, as above
		await process_frame
		var f := floori(at)
		if live.has(f) and live.has(f + 1) and live[f]["clip"] == "u2/LayToIdle" and live[f + 1]["clip"] == "u2/LayToIdle":
			var want: float = lerpf(live[f]["clip_at"], live[f + 1]["clip_at"], at - f)
			off = maxf(off, absf(now["clip_at"] - want) if now["clip"] == "u2/LayToIdle" else INF)
			seen += 1
	_key(KEY_SPACE)
	var span: float = ups[-1]["at"] - start
	check(r.speed == 0.25 and seen > span * 3.0 and off < 0.02,
		"at a quarter speed, the get-up keeps to the replay clock: at most %.3f s off (< 0.02) over %d frames for %.0f replay frames" % [off, seen, span])
	_key(KEY_BRACKETRIGHT)
	_key(KEY_BRACKETRIGHT)
	await _seek(mid)
	_key(KEY_V)
	await process_frame
	await process_frame
	check(not game.replay_active and view.replay_flags < 0 and view._cur == "Idle" and view.body.rotation == Vector3.ZERO,
		"V mid-get-up: back live at once, standing (%s)" % view._cur)

## The replay frame a pose list first shows `clip`, or INF.
func _first(poses: Array, clip: String) -> float:
	for p in poses:
		if p["clip"] == clip:
			return p["at"]
	return INF

## The biggest step between two poses in a row: x = the hips (yd), y = a limb's turn (deg).
func _motion(poses: Array) -> Vector2:
	var out := Vector2.ZERO
	for i in range(1, poses.size()):
		var d := _compare(poses[i - 1], poses[i])
		out = Vector2(maxf(out.x, d["pelvis"]), maxf(out.y, d["turn"]))
	return out

## The QB takes the snap and scores: he runs in, or dives.
func _score(kind: String, dive: bool):
	await _start(50.0)
	var world = game.world
	var qb = world.carrier()
	check(qb != null, "%s: the QB holds the snap" % kind)
	if qb == null:
		return null
	game.set_controlled(qb.id)
	_watch(game.views[qb.id])
	game.looks[qb.id] = {"celebration": kind}
	qb.position = Vector2(26.0, world.field.length - 1.5)
	qb.facing = Vector2(0, 1)
	if dive:
		_key(KEY_F)
	else:
		game.input_override = Vector2(0, 1)
	for i in 90:
		if world.phase == world.Phase.DEAD:
			break
		await physics_frame
	game.input_override = Vector2.ZERO
	check(game.last_whistle.contains("TOUCHDOWN"), "%s: touchdown (%s)" % [kind, game.last_whistle])
	return qb

# --- helpers ---

func _start(los: float) -> void:
	game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.auto_replay = false
	game.opening_kickoff = false
	game.pov_enabled = false
	game.ai.defense_enabled = false
	game.ai.offense_enabled = false
	game.input_override = Vector2.ZERO
	game.series.start(0, los)
	game.set_controlled(game.my_id)
	for i in 5:
		await physics_frame
	_key(KEY_SPACE)
	for i in 120:
		if game.world.carrier() != null:
			break
		await physics_frame

func _end() -> void:
	game.free()
	game = null
	view = null

func _watch(v) -> void:
	view = v
	live = {}
	watching = true
	view._skel.skeleton_updated.connect(_measure)

## After every modifier, on every skeleton update.
func _measure() -> void:
	var sk: Skeleton3D = view._skel
	var at := {}
	for limb in LIMBS:
		for b in limb:
			if not at.has(b):
				at[b] = sk.global_transform * sk.get_bone_global_pose(sk.find_bone(b)).origin
	now = {"pelvis": at["pelvis"], "head": at["Head"],
		"front": (sk.global_basis * sk.get_bone_global_pose(sk.find_bone("pelvis")).basis.z).normalized(), "dirs": LIMBS.map(func(l): return (at[l[1]] - at[l[0]]).normalized()),
		"ball": game.ball_view.global_position - at["pelvis"],
		"ring": Vector2(game.pres.ring.global_position.x, game.pres.ring.global_position.z),
		"shadow": Vector2(view._shadow.global_position.x, view._shadow.global_position.z),
		"cheer": view.is_celebrating(), "held": view.ball_node != null, "clip": view._cur,
		"clip_at": view.anim.current_animation_position if view.anim.current_animation != "" else 0.0, "turn": view.body.rotation, "lift": view.body.position}
	var frame: int = game.replay.frames.size() - 1
	if watching and not live.has(frame):
		live[frame] = now

func _compare(a: Dictionary, b: Dictionary) -> Dictionary:
	var out := {"pelvis": a["pelvis"].distance_to(b["pelvis"]), "turn": 0.0, "limb": "", "ball": a["ball"].distance_to(b["ball"]),
		"ground": maxf(a["shadow"].distance_to(b["ring"]), a["shadow"].distance_to(b["shadow"]))}
	for i in LIMBS.size():
		var turn := rad_to_deg(a["dirs"][i].angle_to(b["dirs"][i]))
		if turn > out["turn"]:
			out["turn"] = turn
			out["limb"] = LIMBS[i][0]
	return out

## How far two poses are apart: the pelvis (yd) plus the furthest bone direction.
func _difference(a: Dictionary, b: Dictionary) -> float:
	var out := 0.0
	for i in LIMBS.size():
		out = maxf(out, a["dirs"][i].distance_to(b["dirs"][i]))
	return out + a["pelvis"].distance_to(b["pelvis"])

func _body_off(a: Dictionary, b: Dictionary) -> float:
	return a["turn"].distance_to(b["turn"]) + a["lift"].distance_to(b["lift"])

func _open(start: int) -> void:
	game.replay.play_range(start, game.replay.frames.size() - 1)
	game.replay.paused = true
	game.replay_active = true

func _seek(t: float) -> void:
	game.replay.time = t
	for i in 4:
		await process_frame

## Draw and save one frame. Returns the replay time it shows live: a frame is recorded every 2nd tick.
func _shoot(name: String) -> float:
	RenderingServer.render_loop_enabled = true
	await capture(name)
	RenderingServer.render_loop_enabled = false
	return float(game.replay._tick) / game.Replay.FRAME_EVERY - 1.0

func _key(code: int) -> void:
	var input := InputEventKey.new()
	input.keycode = code
	input.pressed = true
	game._unhandled_key_input(input)
