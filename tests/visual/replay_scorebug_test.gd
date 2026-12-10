extends "res://tests/visual/harness.gd"
## #730: show the scorebug before and after a recorded possession change, then return live.
## A pre-scorebug replay still plays without displaying the current match's scorebug.
const Fixture := preload("res://tests/fixtures/replay_scorebug.gd")
const Tick := preload("res://src/sim/tick.gd")

var game

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	var change := Fixture.record(game)
	game.set_physics_process(false)
	var old_path := "user://pre-scorebug.replay"
	var f := FileAccess.open_compressed(old_path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	f.store_var({"version": 7, "meta": game.replay.meta, "frames": game.replay.frames, "plays": game.replay.plays})
	f.close()

	_key(KEY_V)
	_key(KEY_SPACE)
	await _draw_replay()
	_expect("3", "7", 0, "2ND & 6", "HEL 20", Vector2(20.0, 26.0) / Fixture.FIELD_LENGTH)
	var o = game.pres.overlay
	check(game.replay_active and game.replay.paused and not o.clock_l.visible and not o.play_clock_l.visible
		and not o.timeout_meters[0].visible and not o.timeout_meters[1].visible, "only recorded fields show")
	await capture("replay-scorebug-helios")

	_key(KEY_PERIOD)
	check(game.replay.time == change, "single frame step crosses the recorded possession change")
	await _draw_replay()
	_expect("3", "13", 1, "1ST & 10", "NEB 28", Vector2(28.0, 38.0) / Fixture.FIELD_LENGTH)
	await capture("replay-scorebug-nebula")

	_key(KEY_V)
	game._render()
	game._render_frame()
	await _settle()
	_expect("10", "13", 0, "3RD & 4", "NEB 17", Vector2(43.0, 47.0) / Fixture.FIELD_LENGTH)
	check(not game.replay_active and o.clock_l.visible and o.clock_l.text == "Q4 2:05"
		and o.timeout_meters[0].visible, "closing restores the live clock and timeouts")
	await capture("replay-scorebug-live")

	check(game.open_replay(old_path) == "", "the older recording opens")
	game.set_physics_process(false)
	_key(KEY_SPACE)
	await _draw_replay()
	check(game.replay_active and not game.pres.overlay.bug.is_visible_in_tree(),
		"no scorebug data is shown over footage that lacks it")
	await capture("replay-scorebug-legacy")
	finish()

func _expect(home: String, away: String, possession: int, down: String, spot: String, marks: Vector2) -> void:
	var o = game.pres.overlay
	check(o.bug.is_visible_in_tree() and o.team_score[0].text == home and o.team_score[1].text == away,
		"the scorebug reads %s–%s" % [home, away])
	check(o.poss[possession].modulate.a == 1.0 and o.poss[1 - possession].modulate.a == 0.0
		and o.down_l.text == down and o.spot_l.text == spot, "possession, down and spot read %s at %s" % [down, spot])
	check(o.field_strip.is_visible_in_tree() and o.field_marks.is_equal_approx(marks),
		"the field strip shows the line of scrimmage and line to gain at %s" % marks)

func _draw_replay() -> void:
	game._render_replay()
	game._render_replay()
	game._replay_cam_cut = true
	game._replay_camera(Tick.DT)
	await _settle()

func _settle() -> void:
	for i in 6:
		await process_frame

func _key(code: int) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	game._unhandled_key_input(event)
