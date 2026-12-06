extends "res://tests/visual/harness.gd"
## #457: no hand goes into the turf through the LayToIdle get-up. Three real knockdowns, each in
## a fresh match, cover every way a body still reaches that clip after #429 moved dives off it:
## - knockdown: a receiver knocked down without a tackle (recover_t, as a Chaosball blow-up or a
##   fumble without tackle_fall). He slides, then the 0.15 s blend into LayToIdle; on main that
##   blend swung a hand 0.09 m under the turf.
## - dead: a tackled carrier (tackle_fall.gd) lies, then rises through Hold into the clip.
## - fumble: the stripped carrier scrambles up early, still mid-fall; on main the Hold blend put
##   a hand 0.05 m under.
## Every frame the clip plays, both wrist bones are read as drawn (skeleton_updated, after every
## modifier) and must stay at least MIN_WRIST up. Captures are keyed to clip frames.
## m: hand_floor.gd HAND_FLOOR (0.025) less 0.005. A literal, so before_after.sh can run this
## test on a main without hand_floor.gd.
const Tick := preload("res://src/sim/tick.gd")
const MIN_WRIST := 0.02
const CLIP := "u2/LayToIdle"

var _hands := Vector2.INF   # this frame's wrist heights (world y), left and right
var _low_at := Vector3.ZERO  # this frame's lower wrist (world)
var _pelvis := Vector3.ZERO  # and the pelvis

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await _case("knockdown", 2)
	await _case("dead", 12)
	await _case("fumble", 12)
	finish()

## shot_at: the get-up clip frame to capture (where main sank the hand deepest).
func _case(kind: String, shot_at: int) -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.auto_replay = false
	game.opening_kickoff = false
	game.ai.defense_enabled = false
	game.ai.offense_enabled = false
	game.series.start(0, 40.0)
	game.set_controlled(game.my_id)
	await _frames(5)
	var ev := InputEventKey.new()
	ev.keycode = KEY_SPACE
	ev.pressed = true
	game._unhandled_key_input(ev)
	await _frames(30)
	var world = game.world
	var c = world.carrier()
	check(c != null and c.team == 0, "%s: QB has the snap" % kind)
	game.set_controlled(c.id)
	game.pov_enabled = false
	var lb = world.find_role(1, game.Athlete.Role.LB)
	var lb_at := Vector2(0, 1.1) if kind == "dead" else Vector2(0, -1.1)
	var cx: float = world.field.width / 2.0
	var y := 44.0
	for i in 5:   # the carrier jogs upfield, the linebacker on him
		y += game.T.RUN_SPEED / Tick.HZ
		c.position = Vector2(cx, y)
		c.velocity = Vector2(0, game.T.RUN_SPEED)
		c.facing = Vector2(0, 1)
		c.stamina = 1.0
		lb.position = c.position + lb_at
		lb.facing = -lb_at.normalized()
		await physics_frame
	var a = world.find_role(0, game.Athlete.Role.WR) if kind == "knockdown" else c
	var v = game.views[a.id]
	var sk: Skeleton3D = v._skel
	var hl := sk.find_bone("hand_l")
	var hr := sk.find_bone("hand_r")
	var pv := sk.find_bone("pelvis")
	var read := func() -> void:
		var l := sk.global_transform * sk.get_bone_global_pose(hl).origin
		var r := sk.global_transform * sk.get_bone_global_pose(hr).origin
		_hands = Vector2(l.y, r.y)
		_low_at = l if l.y < r.y else r
		_pelvis = sk.global_transform * sk.get_bone_global_pose(pv).origin
	sk.skeleton_updated.connect(read)
	if kind == "knockdown":
		a.recover_t = game.T.FUMBLE_KNOCKDOWN
	else:
		check(world.tackle(lb.id), "%s: LB dives" % kind)
		if kind == "fumble":
			world._fumble(c, lb)
	var frames := 0
	var lowest := INF
	for f in 240:
		_hands = Vector2.INF
		await process_frame
		if v._cur != CLIP or _hands == Vector2.INF:
			if frames > 0 and v._cur != CLIP:
				break   # up: the clip handed over
			continue
		frames += 1
		lowest = minf(lowest, minf(_hands.x, _hands.y))
		if frames == shot_at:
			paused = true   # hold this frame's pose for the shot
			for o in game.views:
				o.visible = o == v   # the tackler stands over him: only the athlete getting up
			_close_up(v, _low_at, _pelvis)
			await capture("layto-idle-hands-" + kind)
			for o in game.views:
				o.visible = true
			paused = false
	sk.skeleton_updated.disconnect(read)
	check(frames > 20, "%s: gets up through LayToIdle (%d frames)" % [kind, frames])
	check(lowest >= MIN_WRIST, "%s: wrists stay out of the turf through the get-up: lowest %.3f m (min %.3f)" % [kind, lowest, MIN_WRIST])
	game.queue_free()
	await _frames(2)

## Low and just off the turf, outside the lower hand (looking back past it at the body), so a
## hand through the turf shows.
func _close_up(v, hand: Vector3, at: Vector3) -> void:
	var cam := Camera3D.new()
	cam.fov = 40
	v.get_parent().add_child(cam)
	var out := Vector3(hand.x - at.x, 0.0, hand.z - at.z).normalized()
	var side := out.cross(Vector3.UP)
	cam.global_position = Vector3(hand.x, 0.0, hand.z) + out * 2.2 + side * 1.2 + Vector3.UP * 0.25
	cam.look_at(Vector3(hand.x, 0.15, hand.z))
	cam.make_current()

func _frames(n: int) -> void:
	for i in n:
		await physics_frame
