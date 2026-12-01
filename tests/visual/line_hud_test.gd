extends "res://tests/visual/harness.gd"
## #523: Line Play 2.0 feedback. You (the center) have grabbed a rusher and lead the leverage
## bar: the full bar over your pair fills right, in your team's gold. A bot pair beside you
## shows a thin bar its rusher leads (filling left, in his blue). Then you mirror his jukes
## until the bar fills: the PANCAKE cue pops over your pair and the rusher is down.

const Tick := preload("res://src/sim/tick.gd")
const LinePlay := preload("res://src/sim/line_play.gd")

func _initialize() -> void:
	_run.call_deferred()

func _grab(dir: Vector2) -> Dictionary:
	return {"dir": dir, "block": true, "human": true}

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.configure(7)
	game.auto_next = false
	game.auto_replay = false
	game.pov_enabled = false
	game.ai.offense_enabled = false
	game.ai.defense_enabled = false
	game.series.start(0, 40.0)
	game.set_controlled(game.my_id)
	await physics_frame
	var snap := InputEventKey.new()
	snap.keycode = KEY_SPACE
	snap.pressed = true
	game._unhandled_key_input(snap)
	var world = game.world
	check(world.phase == world.Phase.LIVE, "Space snaps the ball")
	game.set_physics_process(false)
	for i in 35:
		world.step({}, Tick.DT)
	var blocker = world.find_role(0, game.Athlete.Role.C)
	var defender = world.find_role(1, game.Athlete.Role.DL)
	var ol = world.find_role(0, game.Athlete.Role.OL)
	var d2 = null
	for a in world.athletes:
		if a.team == 1 and a != defender and a.role != game.Athlete.Role.CB:
			d2 = a
			break
	check(blocker != null and defender != null and ol != null and d2 != null, "two linemen and two rushers")
	if blocker == null or defender == null or ol == null or d2 == null:
		finish()
		return
	game.set_controlled(blocker.id)   # you are the center
	var hud = game.line_hud
	var x: float = world.field.width * 0.5
	for a in world.athletes:   # everyone else well clear of the two pairs
		if a not in [blocker, defender, ol, d2]:
			a.position = Vector2(a.position.x, 30.0 if a.team == 0 else 50.0)
	blocker.position = Vector2(x, 39.6)
	blocker.facing = Vector2.DOWN
	defender.position = Vector2(x, 40.5)
	defender.facing = Vector2.UP
	ol.position = Vector2(x - 3.2, 39.6)
	ol.facing = Vector2.DOWN
	d2.position = Vector2(x - 3.2, 40.5)
	d2.facing = Vector2.UP
	game._render()
	hud.cue_log.clear()   # whatever the 35 unrendered ticks did; from here on only this test's cues
	world.step({blocker.id: _grab(Vector2.ZERO)}, Tick.DT)
	game._render()
	check(defender.engaged_with == blocker.id and defender.last_read == LinePlay.Outcome.TIE, "a tie: grabbed")
	check(hud.cue_log.has("TIE"), "the TIE cue popped (%s)" % [hud.cue_log])
	# Freeze a mid-struggle moment: you lead your bar, the bot pair's rusher leads his.
	defender.leverage = 0.5
	if d2.engaged_with < 0:
		ol.engaged_with = d2.id
		d2.engaged_with = ol.id
		d2.engage_t = 0.0
	d2.leverage = -0.4
	game._render()
	check(hud.shown_pairs.size() == 2 and hud.shown_pairs[0] == [blocker.id, defender.id], "your pair first, then the bot pair (%s)" % [hud.shown_pairs])
	check(not hud.bar_thin(0) and hud.bar_thin(1), "yours is the full bar, the other thin")
	check(absf(hud.bar_value(0) - 0.5) < 0.001 and absf(hud.bar_value(1) + 0.4) < 0.001, "values (%.2f, %.2f)" % [hud.bar_value(0), hud.bar_value(1)])
	var camera := Camera3D.new()
	game.add_child(camera)
	var focus := Vector3(x - 1.4, 1.7, -40.0)
	camera.fov = 50.0
	camera.look_at_from_position(focus + Vector3(0.6, 1.9, 5.6), focus)
	camera.make_current()
	for i in 70:   # the TIE cue (CUE_TIME 0.9 s) has gone; the bars stay
		await process_frame
	check(hud.live_cues().is_empty(), "TIE cue faded")
	check(hud.bars[0].visible and hud.bars[1].visible, "both bars up")
	await capture("line-hud-bar")
	# Mirror every juke: the bar fills and the PANCAKE cue pops.
	defender.leverage = 0.0
	for t in 60:
		var s := 1.0 if floori(t / 6.0) % 2 == 0 else -1.0
		world.step({blocker.id: _grab(Vector2(s, 0)), defender.id: {"dir": Vector2(s, -0.3)}}, Tick.DT)
		game._render()
		if defender.engaged_with < 0:
			break
	check(defender.engaged_with == -1 and defender.is_grounded(), "pancaked: the rusher is down")
	check(hud.cue_log.back() == "PANCAKE" and hud.live_cues().has("PANCAKE"), "PANCAKE cue up (%s)" % [hud.cue_log])
	check(hud.shown_pairs.size() == 1 and hud.bar_thin(0), "your bar is gone, the bot pair's thin bar stays")
	for i in 14:   # past the pop: settled at full size
		await process_frame
	await capture("line-hud-cue")
	finish()
