extends "res://tests/test_case.gd"
## #477: the kicker's run-up (src/game/components/kick_runup.gd) and the replayed kick swing.
## The run-up is view only. It ends on the kicker's own spot on the tick the sim kicks, which a
## bot's play clock or hold decides, and the sim never reads it: these drive the real component
## from a host loop (main._step_authoritative's order) and check the sim kicks on the same tick
## with and without it. A recorded kickoff, field goal and punt carry a `kick` move on the kick's
## exact tick, so a replayed view swings his leg on the replay's clock as live did.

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
	var human: Array = []
	func humans() -> Array:
		return human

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
		c.views.append(Node3D.new())
	var comp = RunUp.new()
	comp.ctx = c
	return [w, m, ai, c, null, comp]

func _free(h: Array) -> void:
	for v in h[3].views:
		v.free()
	h[5].free()

## Step the host as main does until `done(world)`, the run-up component after each tick (main._render).
## {"etas": its eta at the end of every tick of the run-up before, "kind", "bot_run", "snap_eta", "ticks"}.
func _run(h: Array, done: Callable, with_view := true) -> Dictionary:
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
		if done.call(w):
			return out
		if with_view:
			comp.on_render()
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
