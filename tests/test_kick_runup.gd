extends "res://tests/test_case.gd"
## #477: the kicker's run-up (src/game/components/kick_runup.gd) and the replayed kick swing.
## The run-up is view only. It ends on the kicker's own spot on the tick the sim kicks, which a
## bot's play clock or hold decides, and the sim never reads it: these drive the real component
## from a host loop (main._step_authoritative's order) and check the sim kicks on the same tick
## with and without it. A recorded kickoff, field goal and punt carry a `kick` move on the kick's
## exact tick, so a replayed view swings his leg on the replay's clock as live did. From that move
## a replay draws the run-up where live did (#995) and the ball leaving the tee or instep (#1018).

const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const LiveAnim := preload("res://src/game/live_anim.gd")
const Roster := preload("res://src/sim/roster.gd")
const AI := preload("res://src/sim/ai.gd")
const T := preload("res://src/sim/tuning.gd")
const Replay := preload("res://src/sim/replay.gd")
const RunUp := preload("res://src/game/components/kick_runup.gd")
const KickArt := preload("res://src/game/kick_art.gd")
const PlayerNode := preload("res://src/game/player.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Clock := preload("res://src/sim/clock.gd")

## What the component reads through src/game/game_context.gd, without a main scene.
class Ctx:
	var world
	var series
	var views: Array = []
	var replay_active := false
	var replay = null
	var human: Array = []
	func humans() -> Array:
		return human

## A bare view: where the component draws him, and the recorded speed a replay gives him.
class View extends Node3D:
	var replay_vel := Vector3.ZERO

func test_run_up_comes_in_to_his_spot_by_the_kick() -> void:
	for k in ["kickoff", "fg"]:
		var t: float = RunUp.run_time(k)
		var start: Vector3 = RunUp.START[k]
		assert_eq(RunUp.offset_at(k, t), start, "%s: waits at the start" % k)
		assert_eq(RunUp.offset_at(k, 5.0), start, "%s: long before the kick too" % k)
		assert_eq(RunUp.offset_at(k, 0.0), Vector3.ZERO, "%s: on his own spot when the kick comes" % k)
		assert_eq(RunUp.offset_at(k, -0.1), Vector3.ZERO, "%s: and stays there" % k)
		assert_true(start.z > 1.0, "%s: starts behind his spot (%s)" % [k, start])
		var prev := start.length()
		for i in range(1, 11):
			var d := RunUp.offset_at(k, t * (1.0 - i / 10.0)).length()
			assert_true(d < prev, "%s: always coming in (%.2f then %.2f yd)" % [k, prev, d])
			prev = d
		var step := t / 100.0
		var first := start.distance_to(RunUp.offset_at(k, t - step)) / step
		var last := RunUp.offset_at(k, step).length() / step
		assert_true(first < 0.2, "%s: from rest (%.2f yd/s)" % [k, first])
		assert_true(last > 2.0, "%s: into the plant at speed (%.2f yd/s)" % [k, last])

## A right-footed kicker plants his left foot beside the ball and swings his right through it:
## the tee stands at his right foot, level with his feet, and his run-up comes in from his left.
func test_the_tee_is_where_his_swing_meets_it() -> void:
	var tee := Vector3(-KickArt.TEE_SIDE, 0.0, -KickArt.TEE_AHEAD)   # kicker on his spot at the origin, facing -z
	assert_true(tee.x > KickArt.FOOT_SIDE and tee.x - KickArt.FOOT_SIDE < 0.25,
		"just outside his right foot's line: seen beside his legs, still met (%.2f yd right)" % tee.x)
	assert_true(-tee.z > KickArt.FOOT_AHEAD and -tee.z < KickArt.FOOT_AHEAD + 0.4,
		"a stride ahead: his foot at contact, once the sim has carried him on (%.2f yd ahead)" % -tee.z)
	assert_true(RunUp.START["kickoff"].x < 0.0, "in from his left, the ball on his right")

## A bot-run kickoff goes when the play clock runs out. The run-up waits at its start through
## the toss outro and ends on that tick.
func test_a_bot_kickoff_run_up_ends_on_the_kick_tick() -> void:
	var h := _host()
	var m: Match = h[1]
	m.start_match(0, true)
	m.tick(Match.TOSS_REVEAL)   # #950: land the coin first; picks wait for it
	assert_true(m.choose_toss(0, "receive"), "team 0 receives: the bots kick off")
	var r := _run(h, func(w): return w.kicked)
	assert_eq(r["kind"], "kickoff", "a kickoff run-up")
	assert_true(r["bot_run"], "the bots kick it off")
	assert_true(m.clock.play_clock <= 0.0, "on the play clock (%.3f)" % m.clock.play_clock)
	_assert_ends_on_the_kick(r)
	assert_true(r["etas"].size() > int(Match.TOSS_OUTRO * Tick.HZ), "it waited out the toss outro (%d ticks)" % r["etas"].size())
	assert_eq(r["etas"][0], r["etas"][int(Match.TOSS_OUTRO * Tick.HZ) - 2], "the play clock, held under the outro, holds the run-up")
	_free(h)

## A bot kicks a field goal (and a PAT) SNAP_TIME + AI_KICK_HOLD after the snap; the run-up
## starts with the snap and ends on that tick.
func test_a_bot_field_goal_run_up_ends_on_the_kick_tick() -> void:
	var h := _host()
	_fg_down(h[1])
	var r := _run(h, func(w): return w.kicked)
	assert_eq(r["kind"], "fg", "a field goal run-up")
	_assert_ends_on_the_kick(r)
	assert_true(r["snap_eta"] > RunUp.run_time("fg") - 0.0001 and r["snap_eta"] < RunUp.run_time("fg") + Tick.DT + 0.0001,
		"the run-up starts at the snap (%.4f s to the kick)" % r["snap_eta"])
	_free(h)

## The view never feeds back into the sim: the same bot field goal goes on the same tick, from
## the same spot, with the same launch, with the component running and without it.
func test_the_sim_kicks_on_the_same_tick_without_the_run_up() -> void:
	var got := []
	for with_view in [true, false]:
		var h := _host()
		_fg_down(h[1])
		var r := _run(h, func(w): return w.kicked, with_view)
		got.append([r["ticks"], h[0].kick_spot, h[0].ball.velocity])
		_free(h)
	assert_eq(got[0], got[1], "kick tick, spot and launch")

## A human kicks on the press. His kickoff run-up starts with the play clock (not under the toss)
## and he waits set on his spot; a press before he gets there blends the rest out.
func test_a_human_kickoff_run_up_starts_with_the_play_clock() -> void:
	var h := _host()
	var w: World = h[0]
	var m: Match = h[1]
	var c: Ctx = h[3]
	m.start_match(0, true)
	m.tick(Match.TOSS_REVEAL)   # #950: land the coin first; picks wait for it
	assert_true(m.choose_toss(0, "kick"), "team 0 kicks off")
	c.human = [w.kicker().id]
	var r := _run(h, func(_w): return m.clock.play_clock < Clock.PLAY_CLOCK - RunUp.KICKOFF_TIME - 0.5)
	assert_true(not r["bot_run"], "a human kicks it off")
	assert_eq(r["etas"][0], RunUp.KICKOFF_TIME, "no run-up under the toss outro")
	assert_true(r["etas"][-1] <= 0.0, "set on his spot once the run-up has run (eta %.2f)" % r["etas"][-1])
	assert_true(not w.kicked, "still waiting for the press")
	# A fresh kickoff, kicked at once: what's left of the run-up blends out after the press.
	var comp = h[5]
	comp.lead = 0.0
	var k := w.kicker()
	var v: Node3D = c.views[k.id]
	v.position = Vector3(k.position.x, 0, -k.position.y)
	comp.on_frame(Tick.DT)
	assert_true(comp.offset.length() > 1.0, "back at the start (%.2f yd)" % comp.offset.length())
	assert_true(w.kick(k.id, Vector2(w.field.width / 2.0, k.position.y + 40.0), 0.8), "he kicks")
	comp.on_render()
	assert_eq(comp.kicker, -1, "kicked: no run-up")
	for i in 20:
		v.position = Vector3(k.position.x, 0, -k.position.y)
		comp.on_frame(Tick.DT)
	assert_true(comp.offset == Vector3.ZERO and v.position.is_equal_approx(Vector3(k.position.x, 0, -k.position.y)),
		"blended out within 20 frames: on his spot (%s)" % comp.offset)
	_free(h)

## A recorded kickoff, punt and field goal each carry a `kick` move stamped on the kick's tick,
## with its kind; it follows the replay clock, survives saving, and older files have none.
func test_recorded_kicks_carry_the_swing_on_their_tick() -> void:
	var rec := _record_kicks()
	var r: Replay = rec[1]
	var at: Dictionary = rec[2]
	var kicks := r.moves.filter(func(mv): return mv[1] == "kick")
	assert_eq(kicks.size(), 3, "one kick move per kick")
	for mv in kicks:
		var want: Array = at[mv[4]]
		assert_near(mv[0], want[0], 0.0001, "%s: stamped on its tick" % mv[4])
		assert_eq(mv[2], want[1], "%s: the kicker" % mv[4])
		r.time = want[0]
		assert_near(r.active_moves()[want[1]]["t"], 0.0, 0.0001, "%s: the swing starts on the kick tick" % mv[4])
		assert_eq(r.active_moves()[want[1]]["kind"], mv[4], "%s: with its kind" % mv[4])
		r.time = want[0] + 3.0
		assert_near(r.sample()["moves"][want[1]]["t"], 3.0 / Replay.FPS, 0.0001, "%s: 3 frames later" % mv[4])
	assert_true(fmod(at["punt"][0], 1.0) != 0.0 and fmod(at["fg"][0], 1.0) == 0.0, "one kick between two recorded frames, one on a frame (%.1f, %.1f)" % [at["punt"][0], at["fg"][0]])
	var path := "user://test_kick_moves.replay"
	assert_true(r.save(path))
	var r2 := Replay.new()
	assert_true(r2.load_file(path))
	assert_eq(r2.moves, r.moves, "saved and loaded")
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	f.store_var({"version": 10, "meta": {}, "plays": r.plays, "frames": r.frames})
	f.close()
	assert_true(r2.load_file(path), "a v10 file still loads")
	r2.time = at["kickoff"][0] + 1.0
	assert_true(not r2.sample()["moves"].has(at["kickoff"][1]), "and swings no leg: it has no kick moves")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

## [world, replay, kind -> [the kick's tick in frames, kicker id]]: a kickoff, a punt and a field
## goal recorded in turn (the punt between two recorded frames, the others on one).
func _record_kicks() -> Array:
	var w := World.new()
	Roster.new().build(w, 7)
	var m := Match.new(w)
	m.start(0, 30.0)
	var r := Replay.new()
	r.attach(w)
	var ticks := 0
	var at := {}
	for kind in ["kickoff", "punt", "fg"]:
		if kind == "kickoff":
			w.setup_kickoff(35.0)
		else:
			m.downs.reset(0, 30.0)
			m.downs.down = 4
			m._setup_formation()
			assert_true(w.call_kick(kind), "%s called" % kind)
			w.snap()
		var k := w.kicker()
		for i in 120:
			if i >= 4 and w.ball.is_held_by(k.id) and (kind == "kickoff" or w.phase == World.Phase.LIVE):
				break
			w.step({}, Tick.DT)
			r.capture(w)
			ticks += 1
		if (ticks % 2 == 0) != (kind == "punt"):   # the punt between two recorded frames, the others on one
			w.step({}, Tick.DT)
			r.capture(w)
			ticks += 1
		assert_true(w.kick(k.id, Vector2(w.field.width / 2.0, k.position.y + 30.0), 0.7), "%s kicked" % kind)
		at[kind] = [float(ticks + 1) / Replay.FRAME_EVERY - 1.0, k.id]   # the kick's tick, in frames
		for i in 40:
			w.step({}, Tick.DT)
			r.capture(w)
			ticks += 1
	return [w, r, at]

## The replayed view takes the recorded swing from the move: as far into it as the replay is,
## on the replay's clock (a pause holds it), and nothing once it is over or for anyone else.
func test_a_replayed_view_swings_from_the_kick_move() -> void:
	var a = Athlete.new()
	var v = PlayerNode.new()
	v.setup(a, Color(0.8, 0.2, 0.2))
	v._ready()
	var smp := {"jump": [0.0], "landed": [Vector2(INF, 0.0)], "down": [Vector2.ZERO], "vel": [Vector2.ZERO],
		"moves": {0: {"name": "kick", "t": 0.1, "dir": Vector2.ZERO, "kind": "fg"}}, "evasions": {}}
	v.place_replay(Vector3(5, 0, -6), 0, smp, 0)
	assert_near(v.kick_t, 0.1, 0.0001, "0.1 s into the swing, as live 0.1 s after the kick event")
	if v.anim != null:   # the swing plants him on Idle, though he comes in running (live and replayed share it)
		LiveAnim.locomotion(v, 4.0, false, false, false)
		assert_eq(v._cur, "Idle", "mid-swing at a run's speed: planted")
	smp["moves"][0]["t"] = PlayerNode.KICK_TIME + 0.1
	v.place_replay(Vector3(5, 0, -6), 0, smp, 0)
	assert_eq(v.kick_t, -1.0, "over")
	if v.anim != null:
		LiveAnim.locomotion(v, 4.0, false, false, false)
		assert_eq(v._cur, "Jog_Fwd", "after the swing he runs on")
	v.kick_swing()   # a live kick event under the replay
	smp["moves"] = {}
	v.place_replay(Vector3(5, 0, -6), 0, smp, 0)
	assert_eq(v.kick_t, -1.0, "no recorded kick: no swing on a replayed view")
	v.free()

## #995: a replay draws the run-up from the recorded kick move where live drew it. A bot kickoff and
## a bot field goal are recorded from a host loop; on every tick of the run-up the replayed kicker
## (his recorded spot plus the component's offset, drawn behind by the same interpolation fraction)
## is where the live one was drawn, and he runs: his speed is the run-up's.
func test_a_replayed_run_up_is_where_live_drew_it() -> void:
	for kind in ["kickoff", "fg"]:
		var h := _host()
		var w: World = h[0]
		var m: Match = h[1]
		var c: Ctx = h[3]
		var comp = h[5]
		var r := Replay.new()
		r.attach(w)
		if kind == "kickoff":
			m.start_match(0, true)
			m.tick(Match.TOSS_REVEAL)
			assert_true(m.choose_toss(0, "receive"), "the bots kick off")
		else:
			_fg_down(m)
		var live := []   # [recorded frame of the tick, kicker id, his drawn offset]
		var sample := func() -> void:
			if comp.kicker < 0:
				return
			var k = w.get_athlete(comp.kicker)
			var v: Node3D = c.views[k.id]
			var spot := Vector3(k.position.x, 0.0, -k.position.y)
			v.position = spot
			comp.on_frame(Tick.DT)
			live.append([float(r._tick) / Replay.FRAME_EVERY - 1.0, k.id, v.position - spot])
		_run(h, func(ww): return ww.kicked, true, r, sample)
		var kick_at: float = r.moves.filter(func(mv): return mv[1] == "kick")[0][0]
		c.replay = r
		c.replay_active = true
		var moving := 0
		for s in live:
			if s[0] < kick_at - RunUp.run_time(kind) * Replay.FPS - 2.0:
				continue   # the last run_time (and a bit of the wait at START) is enough
			r.time = s[0]
			var v: Node3D = c.views[s[1]]
			var spot: Vector2 = r.sample()["pos"][s[1]]
			v.position = Vector3(spot.x, 0.0, -spot.y)
			v.replay_vel = Vector3.ZERO
			comp.on_frame(Tick.DT)
			var off: Vector3 = v.position - Vector3(spot.x, 0.0, -spot.y)
			assert_true(off.distance_to(s[2]) < 0.001, "%s, replayed frame %.1f: drawn %s from his spot, as live (%s)" % [kind, s[0], off, s[2]])
			var vel: Vector3 = v.replay_vel
			if off.length() > 0.05 and off.length() < RunUp.START[kind].length() - 0.05:
				moving += 1
				assert_true(vel.length() > 0.5 and vel.normalized().dot(-off.normalized()) > 0.9, "%s, frame %.1f: running in toward his spot (%s, %s off)" % [kind, s[0], vel, off])
		assert_true(moving >= 10, "%s: the run-up ran over %d replayed ticks" % [kind, moving])
		r.time = kick_at
		r.paused = true   # no interpolation lag: the kick tick itself
		var v: Node3D = c.views[live[-1][1]]
		v.position = Vector3.ZERO
		comp.on_frame(Tick.DT)
		assert_eq(v.position, Vector3.ZERO, "%s: on his spot on the kick's tick" % kind)
		_free(h)

## #995: on the replay's clock. Paused, a seek into the run-up draws him as far in as its time says
## and holds him there; a seek back to a dead ball before the lineup draws none, nor does a file
## with no kick moves (before v10).
func test_a_replayed_run_up_seeks_and_holds() -> void:
	var r := Replay.new()
	for i in 40:   # athlete 0 on (10, 20): a dead ball, then from frame 10 the field goal's lineup
		r.frames.append(PackedFloat32Array([2.0 if i < 10 else (0.0 if i < 20 else 1.0), 0.0, 0.0, 0.0, 10.0, 20.0, 0.0]))
	r.moves = [[35.0, "kick", 0, Vector2.ZERO, "fg"]]
	var c := Ctx.new()
	c.replay = r
	c.replay_active = true
	var v := View.new()
	c.views = [v]
	var comp = RunUp.new()
	comp.ctx = c
	assert_eq(comp.replay_kicks(r), [[35.0, 0, "fg", 10]], "the kick and its lineup: back to the dead ball")
	r.paused = true
	var drawn := func(time: float) -> Vector3:
		r.time = time
		v.position = Vector3(10.0, 0.0, -20.0)
		comp.on_frame(Tick.DT)
		return v.position - Vector3(10.0, 0.0, -20.0)
	var mid := 35.0 - RunUp.run_time("fg") * 0.5 * Replay.FPS
	assert_true(drawn.call(mid).is_equal_approx(RunUp.offset_at("fg", RunUp.run_time("fg") * 0.5)), "a seek mid run-up: halfway in (%s)" % drawn.call(mid))
	assert_true(drawn.call(mid).is_equal_approx(drawn.call(mid)), "paused: held")
	assert_true(drawn.call(12.0).is_equal_approx(RunUp.START["fg"]), "lined up, before the run-up: waits at START")
	assert_eq(drawn.call(5.0), Vector3.ZERO, "a dead ball before his lineup: none")
	assert_eq(drawn.call(36.0), Vector3.ZERO, "kicked: none")
	r.paused = false
	r.speed = 0.5
	var f := Engine.get_physics_interpolation_fraction()
	assert_true(drawn.call(mid).is_equal_approx(RunUp.offset_at("fg", RunUp.run_time("fg") * 0.5 + (1.0 - f) * Tick.DT * 0.5)),
		"slow motion: drawn (1 - f) of a half-speed tick behind, like the replayed views")
	r.moves = []
	assert_eq(drawn.call(mid), Vector3.ZERO, "a file with no kick moves: none")
	v.free()
	comp.free()

## #1018: a replayed punt's or field goal's ball leaves where live's did, on the replay's clock: his
## right instep (from where the recording has him on the kick), eased onto the recorded flight,
## which it reaches LAUNCH_BLEND of recorded time after the kick move. Held on pause; a seek lands
## on the same point. (A kickoff's leaves the tee: its node needs the scene, so
## tests/visual/kick_runup_test.gd checks that one, and the replayed tee.)
func test_a_replayed_kick_leaves_the_instep() -> void:
	var rec := _record_kicks()
	var w: World = rec[0]
	var r: Replay = rec[1]
	var main := FakeMain.new()
	main.replay = r
	for a in w.athletes:
		main.views.append(Node3D.new())
	var art := KickArt.new()
	r.paused = true
	for mv in r.moves.filter(func(m): return m[1] == "kick" and m[4] != "kickoff"):
		var first := ceilf(mv[0])   # the first recorded frame with the ball in flight
		var at: Vector2 = r.spot(mv[2], int(mv[0]))
		var foot := KickArt.foot_point(Vector3(at.x, 0.0, -at.y), 0.0)
		var seen := []
		for n in range(0, int(KickArt.LAUNCH_BLEND * Replay.FPS) + 3):
			r.time = first + n
			var s: float = (r.time - mv[0]) / Replay.FPS
			var sim := _recorded_ball(r)
			main.ball_view.global_position = sim
			art._replay_launch(main, r.ball_state())
			var drawn: Vector3 = main.ball_view.global_position
			var want := foot.lerp(sim, smoothstep(0.0, KickArt.LAUNCH_BLEND, s))
			assert_true(drawn.distance_to(want) < 0.001, "%s, %.3f s after the kick: drawn %s, want %s" % [mv[4], s, drawn, want])
			if s >= KickArt.LAUNCH_BLEND:
				assert_true(drawn.is_equal_approx(sim), "%s: the blend is over by LAUNCH_BLEND: the recorded ball" % mv[4])
			elif s <= 0.05:
				assert_true(drawn.distance_to(foot) < 0.1 and sim.distance_to(foot) > 0.3,
					"%s at contact (%.3f s): on his instep (%.2f yd), not the sim's launch (%.2f yd off)" % [mv[4], s, drawn.distance_to(foot), sim.distance_to(foot)])
			seen.append(drawn.distance_to(sim))
		assert_true(seen[0] > 0.3 and seen[-1] < 0.0001, "%s: from off the recorded ball onto it (%s)" % [mv[4], seen])
		r.time = first + 1.5   # a seek between frames, then the next frame paused: the same point
		var held := []
		for i in 2:
			main.ball_view.global_position = _recorded_ball(r)
			art._replay_launch(main, r.ball_state())
			held.append(main.ball_view.global_position)
		assert_true(held[0].is_equal_approx(held[1]) and held[0].distance_to(_recorded_ball(r)) > 0.05, "%s: paused, held off the recorded ball (%s)" % [mv[4], held])
	r.moves = []   # a file with no kick moves (before v10): the recorded ball
	r.time = ceilf(rec[2]["punt"][0])
	main.ball_view.global_position = _recorded_ball(r)
	art._replay_launch(main, r.ball_state())
	assert_true(main.ball_view.global_position.is_equal_approx(_recorded_ball(r)), "no kick moves: the recorded ball")
	for v in main.views:
		v.free()
	var keep: Array = [art.meter.mesh, art.tee.mesh]   # test_kick_meter.gd _free: no freed-mesh error
	art.free()
	keep.clear()

## The recorded ball at the replay's time, in view space (main._render_replay).
func _recorded_ball(r: Replay) -> Vector3:
	var b: Vector3 = r.sample()["ball"]
	return Vector3(b.x, b.z, -b.y)

## What kick_art.gd reads from main under a replay.
class FakeMain:
	var replay_active := true
	var replay
	var views: Array = []
	var ball_view := FakeBall.new()

class FakeBall:
	var global_position := Vector3.ZERO

## [world, match, ai, ctx, -, component]: a 7v7 host with the run-up component on 14 bare views.
func _host() -> Array:
	var w := World.new()
	Roster.new().build(w, 7)
	var m := Match.new(w)
	var ai := AI.new()
	ai.snaps_on_clock = true   # main: in a match the play clock is the bots' snap timer
	var c := Ctx.new()
	c.world = w
	c.series = m
	for a in w.athletes:
		c.views.append(View.new())
	var comp = RunUp.new()
	comp.ctx = c
	return [w, m, ai, c, null, comp]

func _free(h: Array) -> void:
	for v in h[3].views:
		v.free()
	h[5].free()

## Step the host as main does until `done(world)`, the run-up component after each tick (main._render).
## {"etas": its eta at the end of every tick of the run-up before, "kind", "bot_run", "snap_eta", "ticks"}.
## rec: a Replay recording each tick; each: called after the component's on_render.
func _run(h: Array, done: Callable, with_view := true, rec = null, each := Callable()) -> Dictionary:
	var w: World = h[0]
	var m: Match = h[1]
	var ai: AI = h[2]
	var c: Ctx = h[3]
	var comp = h[5]
	var out := {"etas": [], "kind": "", "bot_run": false, "snap_eta": -1.0, "ticks": 0}
	for i in 3000:
		out["ticks"] = i + 1
		var humans: Array = c.human
		m.tick(Tick.DT, func(): return ai.snap(w) if AI.offense_is_bot(w, humans) else w.snap())
		if AI.offense_is_bot(w, humans):
			m.huddle(AI.huddle_seconds(w, T.AI_SNAP_DELAY))
		ai.presnap_tick(w, humans, Tick.DT, m.downs.down, m.downs.distance())
		w.step(ai.think(w, humans), Tick.DT)
		if rec != null:
			rec.capture(w)
		if done.call(w):
			return out
		if with_view:
			comp.on_render()
			if each.is_valid():
				each.call()
			if comp.kicker >= 0:
				var e: float = comp.eta(comp.kind, comp.lead, comp._clock, comp.bot_run)
				out["etas"].append(e)
				out["kind"] = comp.kind
				out["bot_run"] = comp.bot_run
				if out["snap_eta"] < 0.0 and w.phase == World.Phase.LIVE:
					out["snap_eta"] = e
	assert_true(false, "the kick never came")
	return out

## The run-up's last tick is the one before the kick: eta is one tick there, and more before.
func _assert_ends_on_the_kick(r: Dictionary) -> void:
	var etas: Array = r["etas"]
	assert_true(etas.size() > 2, "ran (%d ticks)" % etas.size())
	if etas.size() < 2:
		return
	assert_true(etas[-1] > 0.0 and etas[-1] <= Tick.DT + 0.0001, "the tick before the kick: one tick to go (%.4f s)" % etas[-1])
	assert_true(etas[-2] > Tick.DT + 0.0001, "and two before it, more (%.4f s)" % etas[-2])
	assert_true(RunUp.offset_at(r["kind"], etas[-1]).length() < 0.1, "so he's all but on his spot (%.3f yd)" % RunUp.offset_at(r["kind"], etas[-1]).length())
	assert_eq(RunUp.offset_at(r["kind"], etas[-1] - Tick.DT), Vector3.ZERO, "and on it on the kick tick")

## 4th down at the opponents' 20: the bots line up a field goal.
func _fg_down(m: Match) -> void:
	m.start(0, 80.0)
	m.downs.reset(0, 80.0)
	m.downs.down = 4
	m._setup_formation()
