extends "res://tests/visual/harness.gd"
## #764: a 3v3 field length is a distance literal in this fixture.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	game.opening_kickoff = false
	game.auto_next = false
	root.add_child(game)
	current_scene = game
	game.configure(3)
	game.set_physics_process(false)
	game.series.huddles = false
	game.series.start(0, 16.0)
	game.series.downs.apply({"type": "tackle", "spot": 20.0})
	game.series._setup_formation()
	game.set_controlled(game.my_id)
	game.pres.overlay._text_t = 0.0
	game._render()
	for frame in 18:
		await process_frame

	var overlay = game.pres.overlay
	var expected_marks := Vector2(20.0, 26.0) / 60.0  # tick-rate: non-time 3v3 field length in yards
	check(overlay.down_l.text == "2ND & 6", "the 3v3 line to gain is six yards away")
	check(overlay.field_marks.is_equal_approx(expected_marks), "mini-field marks normalize by the field length")
	await capture("scorebug-60-yard-field")
	finish()
