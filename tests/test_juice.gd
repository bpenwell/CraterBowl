extends "res://tests/test_case.gd"
## #38: hit-stop and screenshake (components/juice.gd). A big hit and a strip hold and shake, a touchdown
## and an interception only shake; an ordinary tackle and every other event kick neither, and nothing does with the
## Screen shake setting off or under a replay. The shake decays to exactly zero at any frame rate and
## leaves the camera where main put it; the hold keeps the views and ball on their transforms, stops
## their processing, lets go on time and puts their process mode back; a falling carrier is never held. The real game path:
## tests/flow/segments/hit_stop.gd; the capture: tests/visual/hit_stop_test.gd.

const Juice := preload("res://src/game/components/juice.gd")
const Settings := preload("res://src/ui/settings_store.gd")

class FakeSfx:
	var big := false
	func is_big_hit(n: String, _d: Dictionary) -> bool:
		return n == "tackle" and big

class FakeCtx:
	var views := [Node3D.new(), Node3D.new()]
	var ball_view := Node3D.new()
	var camera := Camera3D.new()
	var sfx := FakeSfx.new()
	var screen_shake := true
	var replay_active := false

func _juice() -> Node:
	var j = Juice.new()
	j.ctx = FakeCtx.new()
	return j

func _free(j) -> void:
	for n in j.ctx.views + [j.ctx.ball_view, j.ctx.camera]:
		n.free()
	j.free()

func test_big_moments_kick_and_ordinary_ones_dont() -> void:
	assert_eq(Juice.moment("tackle", true), "big_hit", "a tackle at BIG_HIT_SPEED is a big hit")
	assert_eq(Juice.moment("tackle", false), "", "any other tackle is ordinary")
	for m in ["big_hit", "touchdown", "interception", "fumble"]:
		var k: Array = Juice.kick_for(m, true)
		var holds: bool = m in ["big_hit", "fumble"]
		assert_true((k[0] > 0.0 if holds else k[0] == 0.0) and k[0] <= 0.15 and k[1] > 0.0,
			"%s shakes%s (%s)" % [m, " and holds briefly" if holds else ", no hold", k])
		assert_eq(Juice.kick_for(m, false), [0.0, 0.0], "%s does nothing with Screen shake off" % m)
	for n in ["tackle", "catch", "whistle", "snap", "throw", "incomplete", "kick"]:
		assert_eq(Juice.kick_for(Juice.moment(n, false), true), [0.0, 0.0], "%s kicks nothing" % n)
	assert_true(Juice.kick_for("big_hit", true)[1] > Juice.kick_for("fumble", true)[1], "a big hit shakes hardest")

func test_shake_decays_to_zero_at_any_frame_rate() -> void:
	for hz in [30.0, 60.0, 144.0]:
		var a := 0.15
		var t := 0.0
		var last := a
		while a > 0.0 and t < 2.0:
			a = Juice.decay(a, 1.0 / hz)
			t += 1.0 / hz
			assert_true(a < last, "it only falls (%.0f Hz)" % hz)
			last = a
		assert_eq(a, 0.0, "settled to exactly 0 at %.0f Hz" % hz)
		assert_true(t > 0.4 and t < 0.7, "in about half a second at %.0f Hz (%.2f s)" % [hz, t])
	assert_near(Juice.decay(Juice.decay(0.15, 0.05), 0.05), Juice.decay(0.15, 0.1), 1e-6, "frame-rate independent")
	for i in 50:
		var t := i * 0.013
		assert_true(Juice.offset(0.1, t).length() <= 0.1 * sqrt(2.0) + 1e-6 and Juice.offset(0.1, t).z == 0.0, "the offset stays in the camera plane, within the amplitude")
	assert_eq(Juice.offset(0.0, 0.3), Vector3.ZERO, "no amplitude, no offset")

func test_big_hit_holds_the_views_then_lets_go() -> void:
	var j = _juice()
	var ctx = j.ctx
	var at: Vector3 = ctx.views[0].position
	ctx.sfx.big = true
	j.on_world_event("tackle", {})
	assert_true(j.holding() and j.kicks.get("big_hit", 0) == 1, "a big hit holds the picture")
	assert_eq(j.shake, Juice.KICKS["big_hit"][1], "and kicks the camera")
	for n in ctx.views + [ctx.ball_view]:
		assert_eq(n.process_mode, Node.PROCESS_MODE_DISABLED, "%s stops processing (clips, skeleton) while held" % n)
	var frames := 0
	while j.holding() and frames < 60:
		ctx.views[0].position += Vector3(0.1, 0.0, 0.0)   # main interpolating it toward the sim spot
		ctx.ball_view.position.y += 0.1
		j.on_frame(Tick.DT)
		assert_eq(ctx.views[0].position, at, "the view stays where the hit was (frame %d)" % frames)
		assert_eq(ctx.ball_view.position, Vector3.ZERO, "so does the ball")
		j._process(Tick.DT)
		frames += 1
	var want := roundi(Juice.KICKS["big_hit"][0] / Tick.DT)
	assert_true(absi(frames - want) <= 1, "the hold lasts about 0.1 s (%d frames, want %d)" % [frames, want])
	for n in ctx.views + [ctx.ball_view]:
		assert_eq(n.process_mode, Node.PROCESS_MODE_INHERIT, "%s runs again" % n)
	_free(j)

func test_ordinary_tackle_setting_off_and_replay_kick_nothing() -> void:
	var j = _juice()
	var ctx = j.ctx
	j.on_world_event("tackle", {})
	assert_true(not j.holding() and j.shake == 0.0 and j.kicks.is_empty(), "an ordinary tackle: no hold, no shake")
	ctx.sfx.big = true
	ctx.screen_shake = false
	for n in ["tackle", "touchdown", "interception", "fumble"]:
		j.on_world_event(n, {})
	assert_true(not j.holding() and j.shake == 0.0 and j.kicks.is_empty(), "Screen shake off: nothing holds or shakes")
	ctx.screen_shake = true
	ctx.replay_active = true
	for n in ["tackle", "touchdown", "interception", "fumble"]:
		j.on_world_event(n, {})
	assert_true(not j.holding() and j.shake == 0.0 and j.kicks.is_empty(), "under a replay: nothing")
	assert_eq(ctx.views[0].process_mode, Node.PROCESS_MODE_INHERIT, "nothing was stopped")
	_free(j)

func test_touchdown_and_turnovers_kick_and_the_shake_leaves_the_camera_where_it_was() -> void:
	var j = _juice()
	var ctx = j.ctx
	var cam: Camera3D = ctx.camera
	cam.position = Vector3(1.0, 8.0, 12.0)
	cam.transform = Transform3D(Basis.looking_at(-cam.position), cam.position)
	for n in ["touchdown", "interception", "fumble"]:
		j.on_world_event(n, {})
		assert_eq(j.kicks.get(n, 0), 1, "%s kicks" % n)
		assert_eq(j.holding(), n == "fumble", "%s: only a strip holds the picture (no impact to hold on otherwise)" % n)
	ctx.sfx.big = true
	j.on_world_event("tackle", {})
	assert_eq(j.stop_left, Juice.KICKS["big_hit"][0], "kicks in a row hold for the longest one")
	var moved := 0.0
	for i in 90:   # 1.5 s of ticks; nobody re-places the camera, so each offset replaces the last
		j.on_frame(Tick.DT)
		j._process(Tick.DT)
		moved = maxf(moved, cam.position.distance_to(Vector3(1.0, 8.0, 12.0)))
	assert_true(moved > 0.05 and moved < 0.2, "the camera shook, within the kick (%.3f yd)" % moved)
	assert_eq(j.shake, 0.0, "the shake settled")
	assert_true(cam.position.distance_to(Vector3(1.0, 8.0, 12.0)) < 1e-5, "and left the camera where it was (%s)" % cam.position)
	assert_true(not j.holding(), "the hold let go")
	_free(j)

func test_screen_shake_setting_saves_and_reaches_the_match() -> void:
	var path := "user://test_juice_settings.cfg"
	var s := Settings.new()
	assert_true(s.screen_shake, "on by default: the game as before")
	s.screen_shake = false
	assert_true(s.save(path), "saved")
	var t := Settings.new()
	t.load_file(path)
	assert_true(not t.screen_shake, "off survives a save/load")
	DirAccess.remove_absolute(path)
	assert_true(Settings.CAMERA_CHECKS.any(func(c): return c[0] == "screen_shake"), "Settings → Camera lists it")
	var m = load("res://scenes/main.tscn").instantiate()
	assert_true(m.ctx.screen_shake, "a match starts with it on")
	t.apply_camera(m)
	assert_true(not m.ctx.screen_shake, "apply_camera turns it off in the match")
	m.free()

class FallingView extends Node3D:
	var down := true
	func is_falling() -> bool:
		return down

## The tackled carrier is never held (tackle_fall.gd freezes his contact frame, replay_fall.gd records
## his fall from the drawn skeleton), and one who goes down during a hold runs again at the next frame,
## where he is: tackle_fall.gd aims the hit from there (moving him back made the ragdoll NaN, #1026).
func test_a_falling_view_is_never_held() -> void:
	var j = _juice()
	var ctx = j.ctx
	var down := FallingView.new()
	ctx.views.append(down)
	j.on_world_event("fumble", {})
	assert_true(j.holding() and ctx.views[0].process_mode == Node.PROCESS_MODE_DISABLED, "a strip holds the others")
	assert_eq(down.process_mode, Node.PROCESS_MODE_INHERIT, "but not the carrier going down")
	j.release()
	var late := FallingView.new()
	late.down = false
	ctx.views.append(late)
	j.on_world_event("fumble", {})
	assert_eq(late.process_mode, Node.PROCESS_MODE_DISABLED, "standing when the hold began: held")
	late.down = true   # then tackled during the hold
	late.position = Vector3(5.0, 0.0, 0.0)
	j.on_frame(Tick.DT)
	assert_eq(late.process_mode, Node.PROCESS_MODE_INHERIT, "he runs again at the next frame")
	assert_eq(late.position, Vector3(5.0, 0.0, 0.0), "where his fall starts")
	assert_true(j.holding() and ctx.views[0].process_mode == Node.PROCESS_MODE_DISABLED, "the others stay held")
	_free(j)
