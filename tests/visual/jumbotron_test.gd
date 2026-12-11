extends "res://tests/visual/harness.gd"
## #135: both physical stadium screens show the selected teams and three-digit scores.

const TeamLogos := preload("res://src/game/art/team_logos.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	game.opening_kickoff = false
	game.auto_next = false
	root.add_child(game)
	current_scene = game
	game.configure(7)
	game.pres.overlay.set_teams(["eclipse", "tycho"])
	game.series.start(0, game.field.length - 5.0)
	game.series.score = [101, 108]
	game.series.clock.quarter = 4
	game.series.clock.remaining = 138.0
	game.series.downs.down = 4
	game.set_physics_process(false)
	game.set_process(false)
	game.pres.overlay.visible = false   # clear the quarter-change banner and play picker from the board's view
	var stadium = game.pres.stadium
	var frame: Node3D = stadium.root.get_node("Jumbotron")
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	await _view(camera, frame.global_position, Vector3(22, -27, 82), 61.0, "jumbotron-field")
	await _view(camera, frame.global_position, Vector3(-38, -20, 70), 34.0, "jumbotron-broadcast")

	var board = stadium.get("jumbotron")
	check(board is SubViewport, "stadium has a scoreboard viewport")
	if board is SubViewport:
		var screens: Array[Node] = stadium.root.find_children("JumbotronDisplay", "MeshInstance3D", true, false)
		check(screens.size() == 2, "both jumbotron faces exist")
		for screen in screens:
			check(screen.material_override.get_shader_parameter("board") == board.get_texture(),
				"the screen displays the shared scoreboard texture")
		check(board.team_codes[0].text == "ECL" and board.team_codes[1].text == "TYC", "selected team codes displayed")
		check(board.team_logos[0].texture == TeamLogos.logo("eclipse")
			and board.team_logos[1].texture == TeamLogos.logo("tycho"), "selected team logos displayed")
		check(board.scores[0].text == "101" and board.scores[1].text == "108", "both three-digit scores are present")
		check(board.clock.text == "Q4 2:18" and board.situation.text == "4TH & GOAL", "quarter clock and situation displayed")
	finish()

func _view(camera: Camera3D, at: Vector3, offset: Vector3, fov: float, capture_name: String) -> void:
	camera.fov = fov
	camera.look_at_from_position(at + offset, at)
	for frame in 6:
		await process_frame
	await capture(capture_name)
