extends "res://tests/test_case.gd"
## Line Play 2.0 feedback (#523): the contact cue detector (src/game/line_cues.gd) on a host
## World and on a joiner fed only snapshots, and the leverage bar component in the main scene.

const World := preload("res://src/sim/world.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Match := preload("res://src/sim/match.gd")
const LinePlay := preload("res://src/sim/line_play.gd")
const LineCues := preload("res://src/game/line_cues.gd")
const LineHud := preload("res://src/game/components/line_hud.gd")
const P := preload("res://src/net/protocol.gd")
const HeadlessMeshGuard := preload("res://src/game/headless_mesh_guard.gd")
const T := preload("res://src/sim/tuning.gd")
const Codec := preload("res://src/net/snapshot_codec.gd")   # the snapshot wire format (#164)
const DT := Tick.DT
const SNAPSHOT_EVERY := 2   # SnapshotRate.EVERY_LIVE: line play is LIVE (src/net/snapshot_rate.gd)

## Same pair as test_line_play.gd: a bot OL 0.9 yd in front of a DL, facing him; the C has the ball.
func _pair_world() -> World:
	var w := World.new()
	w.add_athlete(0, Athlete.Role.C, Vector2(26, 20))
	w.add_athlete(0, Athlete.Role.QB, Vector2(26, 15))
	w.add_athlete(0, Athlete.Role.OL, Vector2(40, 24.6))
	w.add_athlete(1, Athlete.Role.DL, Vector2(40, 25.5))
	w.setup_formation(25.0)
	w.athletes[2].position = Vector2(40, 24.6)
	w.athletes[3].position = Vector2(40, 25.5)
	w.snap()
	w.athletes[2].facing = Vector2(0, 1)
	return w

func _grab(dir: Vector2) -> Dictionary:
	return {"dir": dir, "block": true, World.HUMAN: true}

## Steps `inputs_at.call(tick) -> Dictionary` for `ticks`, observing the host world every tick
## and a joiner world (built the same, fed a snapshot every SNAPSHOT_EVERY ticks). `setup`
## runs on the host before the first step. Returns [host cue texts, joiner cue texts, host world].
func _run(setup: Callable, inputs_at: Callable, ticks: int) -> Array:
	var host := _pair_world()
	var joiner := _pair_world()
	var m := Match.new(host)
	var jm := Match.new(joiner)
	var hc := LineCues.new()
	var jc := LineCues.new()
	hc.observe(host)
	jc.observe(joiner)
	setup.call(host)
	var h_out := []
	var j_out := []
	for t in ticks:
		host.step(inputs_at.call(t), DT)
		for c in hc.observe(host):
			h_out.append(c["text"])
		if t % SNAPSHOT_EVERY == SNAPSHOT_EVERY - 1:
			P.apply_snapshot(jm, Codec.decode(Codec.encode(P.encode_snapshot(m, t))))
			for c in jc.observe(joiner):
				j_out.append(c["text"])
	return [h_out, j_out, host]

func _none(_w) -> void:
	pass

func _assert_cues(r: Array, want: Array, what: String) -> void:
	assert_eq(r[0], want, "%s: host cues" % what)
	assert_eq(r[1], want, "%s: joiner cues from snapshots only" % what)

func test_tie_grab_then_timeout_is_quiet() -> void:
	var r := _run(_none, func(_t): return {2: _grab(Vector2.ZERO)}, roundi(LinePlay.hold(LinePlay.Mode.ANCHOR) / DT) + 6)
	_assert_cues(r, ["TIE"], "a tie, then the hold runs out with no cue")

func test_win_grab() -> void:
	var setup := func(w):
		w.athletes[2].jump_t = T.JUMP_TIME   # blocker in the air vs a dipping rusher: HIGH > LOW
		w.athletes[3].velocity = Vector2(0, -5)
	var r := _run(setup, func(t): return {3: {"dir": Vector2(0, -1), "low": true}} if t == 0 else {}, 4)
	assert_eq(r[0].slice(0, 1), ["WIN"], "host")
	assert_eq(r[1].slice(0, 1), ["WIN"], "joiner")

## Rusher flicks every 6 ticks; the blocker follows (`mirror`) or stands still.
func _jukes(mirror: bool) -> Callable:
	return func(t):
		if t == 0:
			return {2: _grab(Vector2.ZERO)}   # a tie first, as test_line_play's _engaged()
		var s := 1.0 if floori(t / 6.0) % 2 == 0 else -1.0
		return {2: _grab(Vector2(s, 0) if mirror else Vector2.ZERO), 3: {"dir": Vector2(s, -0.3)}}

func test_pancake_and_shed() -> void:
	var r := _run(_none, _jukes(true), 60)
	_assert_cues(r, ["TIE", "PANCAKE"], "mirrored jukes")
	r = _run(_none, _jukes(false), 60)
	_assert_cues(r, ["TIE", "SHED"], "unmirrored jukes")

func test_spin_out_is_a_shed() -> void:
	var host := _pair_world()
	var c := LineCues.new()
	c.observe(host)
	host.step({2: _grab(Vector2.ZERO)}, DT)
	assert_eq(c.observe(host).map(func(x): return x["text"]), ["TIE"])
	assert_true(host.evade(3, true, Vector2(1, 0)), "spin starts")
	var got: Array = c.observe(host)
	assert_eq(got.map(func(x): return x["text"]), ["SHED"], "spin out")
	assert_eq([got[0]["blocker"], got[0]["defender"]], [2, 3], "pair ids")

## The reads that never pair, with a moving rusher (velocity along his dir) like test_line_play.
## `run`: a run call (DRIVE, #520), where a Low blocker chops; on a pass call Low reads as MID.
func _read(ol_in: Dictionary, dl_in: Dictionary, dl_jump := false, run := false) -> Array:
	var setup := func(w):
		if run:
			w.play_name = "Inside Zone"
		w.athletes[3].velocity = dl_in.get("dir", Vector2.ZERO) * 5.0
		if dl_jump:
			w.athletes[3].jump_t = T.JUMP_TIME
	return _run(setup, func(t): return {2: ol_in, 3: dl_in} if t == 0 else {}, 4)

func test_unpaired_reads() -> void:
	_assert_cues(_read({"low": true}, {"dir": Vector2(0, -1)}, false, true), ["CHOP"], "chop")
	_assert_cues(_read({}, {"dir": Vector2(0, -1)}, true), ["FLIP"], "flip")
	_assert_cues(_read({"low": true}, {"dir": Vector2(0, -1)}, true, true), ["HURDLE"], "hurdle")
	_assert_cues(_read({}, {"dir": Vector2(0.8, -0.6)}), ["BEAT"], "slip shows BEAT")

func test_a_repeat_outcome_cues_again() -> void:
	# Same pair, same SLIP twice: last_read doesn't change, the fresh burst does.
	var w := _pair_world()
	var c := LineCues.new()
	c.observe(w)
	w.athletes[3].velocity = Vector2(0.8, -0.6) * 5.0
	w.step({3: {"dir": Vector2(0.8, -0.6)}}, DT)
	assert_eq(c.observe(w).map(func(x): return x["text"]), ["BEAT"], "first slip")
	for i in 60:
		w.step({}, DT)
		c.observe(w)
	w.athletes[2].immune_t = 0.0
	w.athletes[3].immune_t = 0.0
	w.athletes[2].position = Vector2(40, 24.6)
	w.athletes[3].position = Vector2(40, 25.5)
	w.athletes[2].facing = Vector2(0, 1)
	w.athletes[3].velocity = Vector2(0.8, -0.6) * 5.0
	w.step({3: {"dir": Vector2(0.8, -0.6)}}, DT)
	assert_eq(w.athletes[3].last_read, LinePlay.Outcome.SLIP, "slipped again")
	assert_eq(c.observe(w).map(func(x): return x["text"]), ["BEAT"], "second slip cues too")

func test_first_observe_only_records() -> void:
	var w := _pair_world()
	w.step({2: _grab(Vector2.ZERO)}, DT)
	var c := LineCues.new()
	assert_eq(c.observe(w), [], "already engaged when we start watching: no cue")
	assert_eq(c.observe(w), [], "and nothing changed")

func test_cue_texts_and_winner() -> void:
	for text in ["WIN", "CHOP", "FLIP", "PANCAKE"]:
		assert_true(LineCues.blocker_won(text), text)
	for text in ["TIE", "BEAT", "HURDLE", "SHED"]:
		assert_true(not LineCues.blocker_won(text), text)
	for o in range(1, LinePlay.Outcome.size()):
		assert_true(LinePlay.LABELS[o] in LineCues.TEXTS, "read label %s is a cue" % LinePlay.LABELS[o])

func test_screen_value_puts_your_team_on_the_right() -> void:
	assert_eq(LineHud.screen_value(0.6, 0, 0), 0.6, "blocker's team: + fills right")
	assert_eq(LineHud.screen_value(0.6, 1, 0), -0.6, "rusher's team: blocker winning fills left")
	assert_eq(LineHud.screen_value(-0.4, -1, 0), -0.4, "spectator: blocker's end on the right")

func test_cue_pop_settles() -> void:
	assert_true(LineHud.cue_scale(0.0) < 1.0, "starts small")
	assert_near(LineHud.cue_scale(LineHud.CUE_POP), 1.3, 0.001, "overshoots")
	assert_near(LineHud.cue_scale(0.5), 1.0, 0.001, "settles")

# ---- the component, on a stand-in GameContext (the visual test runs it in the main scene) ----

class FakeView:
	var global_position := Vector3.ZERO

class FakeCtx:
	var world
	var views: Array = []
	var my_id := -1
	var controlled_id := -1
	var replay_active := false
	var team_colors: Array = [Color(0.95, 0.75, 0.15), Color(0.3, 0.8, 0.95)]
	func in_lobby() -> bool:
		return false

func _hud(w: World, my_id: int) -> Array:
	var ctx := FakeCtx.new()
	ctx.world = w
	ctx.my_id = my_id
	ctx.controlled_id = my_id
	for a in w.athletes:
		var v := FakeView.new()
		v.global_position = Vector3(a.position.x, 0, -a.position.y)
		ctx.views.append(v)
	var hud = LineHud.new()
	hud.ctx = ctx
	hud._ready()
	return [hud, ctx]

func test_hud_bars_and_cue() -> void:
	var w := _pair_world()
	w.add_athlete(0, Athlete.Role.OL, Vector2(10, 18.0))   # far apart: no bot block of their own
	w.add_athlete(1, Athlete.Role.DL, Vector2(10, 32.0))
	var r := _hud(w, 2)   # you are the OL in the first pair
	var hud = r[0]
	var popped := []
	hud.cue.connect(func(text, at, mine, won): popped.append([text, mine, won, at.y > 2.0]))
	hud.on_render()
	assert_eq(hud.shown_pairs.size(), 0, "no pairs, no bars")
	w.step({2: _grab(Vector2.ZERO)}, DT)
	hud.on_render()
	assert_eq(popped, [["TIE", true, false, true]], "TIE cue over your pair, through the audio signal")
	assert_eq(hud.live_cues(), ["TIE"], "label up")
	assert_true(hud.labels[0].visible and hud.labels[0].text == "TIE", "label shows the text")
	assert_eq(hud.shown_pairs, [[2, 3]], "your pair's bar")
	assert_true(not hud.bar_thin(0), "full bar for your pair")
	assert_true(hud.bars[0].visible and absf(hud.bars[0].position.y - LineHud.BAR_LIFT) < 0.001, "over the pair")
	# A second pair elsewhere: thin, after yours; the bar follows leverage, your end on the right.
	w.athletes[4].engaged_with = 5
	w.athletes[5].engaged_with = 4
	w.athletes[5].leverage = -0.4
	w.athletes[3].leverage = 0.6
	hud.on_render()
	assert_eq(hud.shown_pairs, [[2, 3], [4, 5]], "yours first, then the other pair")
	assert_true(hud.bar_thin(1), "the other pair's bar is thin")
	assert_near(hud.bar_value(0), 0.6, 0.0001, "you (blocker) winning fills right")
	assert_near(hud.bar_value(1), -0.4, 0.0001, "their rusher winning fills left")
	var pushes: int = hud.pushes
	hud.on_render()
	assert_eq(hud.pushes, pushes, "no uniform pushes when nothing changed")
	# The cue pops, then fades out.
	for i in 60:
		hud.on_frame(Tick.DT)
	assert_eq(hud.live_cues(), [], "cue gone after CUE_TIME")
	assert_true(not hud.labels[0].visible, "label hidden")
	# Seen from the rusher's team, the same pair reads the other way.
	var r2 := _hud(w, 3)
	r2[0].on_render()
	assert_near(r2[0].bar_value(0), -0.6, 0.0001, "the rusher sees the blocker winning on the left")
	# Replays hide everything.
	r[1].replay_active = true
	hud.on_render()
	assert_true(not hud.bars[0].visible and hud.shown_pairs.is_empty(), "hidden in replays")
	HeadlessMeshGuard.free_node(hud)
	HeadlessMeshGuard.free_node(r2[0])
