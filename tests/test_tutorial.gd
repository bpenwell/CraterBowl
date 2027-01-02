extends "res://tests/test_case.gd"
## Guided tutorial (#24, src/sim/tutorial.gd): the step kinds, each step's world, a step advancing
## only once it's won (a miss resets the rep, never skips), the last step finishing it, the prompts
## naming the bound key or pad input (Controls.fill), and the first-launch flag in settings.cfg.

const World := preload("res://src/sim/world.gd")
const Drills := preload("res://src/sim/drills.gd")
const Tutorial := preload("res://src/sim/tutorial.gd")
const AI := preload("res://src/sim/ai.gd")
const MatchConfig := preload("res://src/sim/match_config.gd")
const Controls := preload("res://src/ui/controls.gd")
const Settings := preload("res://src/ui/settings_store.gd")
const DT := Tick.DT

func _step(n: int) -> Array:
	var w := World.new()
	MatchConfig.apply_field(w.field, 7)   # what main does for every drill before build()
	var t := Tutorial.new()
	t.build(w, "tutorial" if n == 0 else "tutorial:%d" % n)
	w.event.connect(t.on_event)
	t.start_rep(w)
	return [w, t]

## Step like main does: tick (a miss resets the rep), the bots, the drill's overrides, then your
## input. Stops once a won step's pause is over (portal set, or done), or after max_frames.
func _run(w: World, t: Tutorial, policy: Callable, max_frames := 900) -> void:
	var ai := AI.new()
	for i in max_frames:
		if t.tick(w, DT):
			t.start_rep(w)
		if t.portal != "" or t.done:
			return
		var inputs := ai.think(w, [t.me])
		t.override_inputs(w, inputs)
		inputs[t.me] = policy.call(w, t)
		w.step(inputs, DT)

func _in(dir: Vector2, sprint := false, block := false) -> Dictionary:
	return {"dir": dir, "sprint": sprint, "block": block, World.HUMAN: true}

func _idle(_w, _t) -> Dictionary:
	return _in(Vector2.ZERO)

func _toward(w: World, t: Tutorial, to: Vector2, sprint := true) -> Dictionary:
	var d: Vector2 = to - w.get_athlete(t.me).position
	return _in(d.normalized() if d.length() > 0.3 else Vector2.ZERO, sprint)

func test_kinds() -> void:
	assert_true(Drills.valid("tutorial") and Drills.valid("tutorial:4") and Drills.is_training("tutorial"), "tutorial kinds")
	for n in Tutorial.STEPS.size():
		var t: Tutorial = _step(n)[1]
		assert_eq(t.step, n, "kind tutorial:%d" % n)
		assert_eq(t.kind, "tutorial", "every step is kind tutorial")
		assert_eq(t.title(), "TUTORIAL")
		assert_eq(t.banners[0][0], "STEP %d OF 5" % (n + 1), "each step opens with its banner")
	var t := Tutorial.new()
	t.build(World.new(), "tutorial:9")
	assert_eq(t.step, 4, "a step past the end clamps to the last")
	assert_eq(Tutorial.STEPS, ["move", "catch", "throw", "tackle", "block"], "the five steps, in order")

func test_move_needs_a_sprint() -> void:
	var r := _step(0)
	var w: World = r[0]
	var t: Tutorial = r[1]
	assert_true(w.phase == World.Phase.LIVE and w.ball.is_held_by(t.me), "you start live with the ball")
	_run(w, t, func(_w, _t): return _in(Vector2(0, 1)), 200)   # jog, no sprint
	assert_true(t.sprinted == 0.0 and not t.won and t.portal == "", "running without sprint doesn't count (%.1f)" % t.sprinted)
	_run(w, t, func(_w, _t): return _in(Vector2(0, 1), true))
	assert_true(t.won and t.sprinted >= Tutorial.SPRINT_YARDS, "sprinting %d yd wins the step" % int(Tutorial.SPRINT_YARDS))
	assert_eq(t.portal, "tutorial:1", "then the catch step loads")

func test_catch_waits_for_a_catch() -> void:
	var r := _step(1)
	var w: World = r[0]
	var t: Tutorial = r[1]
	assert_true(w.ball.is_held_by(t._qb) and w.phase == World.Phase.LIVE, "the passer has the ball")
	_run(w, t, _idle, 600)
	assert_true(not t._thrown and not t.rep_over and t.portal == "", "no throw (and no clock) until you head for the ring")
	# Get close enough for the lob, then turn away: it lands, the rep misses and resets.
	var away := func(ww, tt):
		return _toward(ww, tt, tt.target) if not tt._thrown else _in(Vector2(-1, -1), true)
	_run(w, t, away, 400)
	assert_true(t.reps >= 1 and t.successes == 0 and t.portal == "", "a dropped lob is a miss, not a pass (reps %d)" % t.reps)
	assert_eq(t.step, 1, "still on the catch step")
	_run(w, t, func(ww, tt): return _toward(ww, tt, tt.target))
	assert_true(t.won and t.portal == "tutorial:2", "standing under the lob catches it (portal %s)" % t.portal)

func test_throw_waits_for_a_completion() -> void:
	var r := _step(2)
	var w: World = r[0]
	var t: Tutorial = r[1]
	assert_true(w.phase == World.Phase.PRESNAP and w.ball.is_held_by(t.me), "you're the QB, waiting to snap")
	_run(w, t, _idle, 300)
	assert_true(w.phase == World.Phase.PRESNAP and t.portal == "", "nothing happens until you snap")
	var short := func(ww, _tt):
		if ww.phase == World.Phase.PRESNAP: ww.snap()
		elif ww.play_time > 0.4: ww.throw(t.me, Vector2(1.0, ww.get_athlete(t.me).position.y), 0.3)   # out to the far sideline: nobody there
		return _in(Vector2.ZERO)
	_run(w, t, short, 200)
	assert_true(t.reps >= 1 and not t.won and t.portal == "", "a throw into the turf is a miss")
	var good := func(ww, tt):
		if ww.phase == World.Phase.PRESNAP: ww.snap()
		elif ww.play_time > 0.8:
			var wr = ww.get_athlete(tt._carrier)
			ww.throw(tt.me, wr.position + wr.velocity * 0.8, 0.6)
		return _in(Vector2.ZERO)
	_run(w, t, good)
	assert_true(t.won and t.portal == "tutorial:3", "a completion to your receiver wins it (portal %s)" % t.portal)

func test_tackle_waits_for_your_tackle() -> void:
	var r := _step(3)
	var w: World = r[0]
	var t: Tutorial = r[1]
	assert_eq(w.get_athlete(t.me).team, 1, "you're on defense")
	assert_true(w.ball.is_held_by(t._carrier) and w.phase == World.Phase.LIVE, "the runner has it, live")
	_run(w, t, _idle, int(Tutorial.STEP_TIME / DT) + 5)
	assert_true(t.reps >= 1 and not t.won, "letting him run is a miss")
	var chase := func(ww, tt):
		var c = ww.get_athlete(tt._carrier)
		var me = ww.get_athlete(tt.me)
		if me.position.distance_to(c.position) < 2.0 and me.can_act():
			ww.tackle(tt.me)
		return _toward(ww, tt, c.position + c.velocity * 0.3)
	_run(w, t, chase)
	assert_true(t.won and t.portal == "tutorial:4", "your dive tackle wins it (portal %s)" % t.portal)

func test_block_needs_grab_and_finishes() -> void:
	var r := _step(4)
	var w: World = r[0]
	var t: Tutorial = r[1]
	assert_true(w.phase == World.Phase.PRESNAP and w.ball.is_held_by(t.me), "you're the center, waiting to snap")
	var no_grab := func(ww, _tt):
		if ww.phase == World.Phase.PRESNAP: ww.snap()
		return _in(Vector2.ZERO)
	_run(w, t, no_grab, int(Tutorial.STEP_TIME / DT) + 30)
	assert_true(t.reps >= 1 and not t.won, "without Grab the rusher runs by (a sack or the clock): a miss")
	var grab := func(ww, _tt):
		if ww.phase == World.Phase.PRESNAP: ww.snap()
		return _in(Vector2.ZERO, false, true)
	_run(w, t, grab)
	assert_true(t.won and t.done and t.portal == "", "a Grab block wins the last step and ends the tutorial")
	assert_eq(t.status(w), "TUTORIAL COMPLETE")
	assert_eq(t.card()[0], "TUTORIAL COMPLETE")
	assert_true(not t.tick(w, DT) and t.portal == "", "a finished tutorial never resets or moves on")

func test_prompts_name_your_bindings() -> void:
	var z := Controls.rebind({}, "sprint", KEY_Z)
	for n in Tutorial.STEPS.size():
		var r := _step(n)
		var t: Tutorial = r[1]
		for pad in [false, true]:
			var text: String = Controls.fill(t.card()[1] + "\n" + t.status(r[0]), {}, pad)
			assert_true(not text.contains("{"), "step %d (%s): every input is filled in: %s" % [n, "pad" if pad else "keys", text])
	var move: String = _step(0)[1].card()[1]
	assert_true(Controls.fill(move, {}, false).contains("MOVE WITH W A S D") and Controls.fill(move, {}, false).contains("HOLD SHIFT"), "keyboard: WASD and Shift")
	assert_true(Controls.fill(move, z, false).contains("HOLD Z"), "a rebound sprint key is named")
	assert_true(Controls.fill(move, {}, true).contains("MOVE WITH L-STICK") and Controls.fill(move, {}, true).contains("HOLD L3"), "pad: left stick and L3")
	var throw: String = _step(2)[1].card()[1]
	assert_true(Controls.fill(throw, {}, false).contains("AIM WITH MOUSE") and Controls.fill(throw, {}, false).contains("HOLD J"), "keyboard throw")
	assert_true(Controls.fill(throw, {}, true).contains("AIM WITH R-STICK") and Controls.fill(throw, {}, true).contains("HOLD RT"), "pad throw")
	var block: String = _step(4)[1].card()[1]
	assert_true(Controls.fill(block, {}, false).contains("HOLD RIGHT MOUSE") and Controls.fill(block, {}, true).contains("HOLD LT"), "Grab: right mouse / LT")
	assert_true(Controls.fill(_step(3)[1].card()[1], {}, true).contains("B DIVES"), "pad tackle is B")
	var last: Tutorial = _step(4)[1]
	last.done = true
	var keys := Controls.fill(last.card()[1], {}, false)
	var pad := Controls.fill(last.card()[1], {}, true)
	assert_true(keys.contains("\nBACKSPACE GOES TO THE TRAINING GROUND\n"), "keys: Backspace goes to the training ground (%s)" % keys)
	assert_true(pad.contains("\nTHE PAUSE MENU (START) GOES TO THE TRAINING GROUND\n") and not pad.contains("BACKSPACE"),
		"pad (#989): the pause menu, never Backspace, which no pad input is (%s)" % pad)

func test_first_launch_flag_persists() -> void:
	var path := "user://test_tutorial_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var s := Settings.new()
	assert_true(not s.tutorial_done, "a fresh install hasn't seen the tutorial offer")
	s.player_name = "Ace"
	assert_true(s.save(path), "saved")
	var old := Settings.new()
	old.load_file(path)
	assert_true(not old.tutorial_done, "unanswered stays unanswered")
	s.tutorial_done = true
	s.save(path)
	var back := Settings.new()
	back.load_file(path)
	assert_true(back.tutorial_done, "an answered offer is remembered in settings.cfg")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
