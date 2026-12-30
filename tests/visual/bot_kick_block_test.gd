extends "res://tests/visual/harness.gd"
## #914: a bot defense goes for the block on a bot punt (its kick_block share forced to every kick):
## the DL dashes out of his block, dives at the spot in front of the punter and blocks the punt
## mid-dive. Bots drive both teams through AI.think from the snap with main's physics tick off, one
## tick per drawn frame, so the dive clip and the ball keep step (fixed fps: same pixels run to run).
## Capture: bot-kick-block (side view, 4 ticks after the block: the bot DL in his dive under the
## ball popping up, BLOCKED PUNT banner).
const Tick := preload("res://src/sim/tick.gd")

const DT := Tick.DT
const AFTER_BLOCK := 4   # ticks between the block and the capture

var game
var world

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.auto_next = false
	game.auto_replay = false
	game.series.start(0, 30.0)
	await physics_frame
	await process_frame
	game.set_physics_process(false)
	world = game.world
	game.series.downs.reset(0, 30.0)
	game.series.downs.down = 4
	game.series._setup_formation()
	check(game.series.call_kick("punt"), "a punt is called")
	var defense: int = 1 - world.offense_team
	game.ai.profiles[defense] = game.ai.profiles[defense].merged({"kick_block": 1.0}, true)
	var got := {}
	world.event.connect(func(n: String, d: Dictionary) -> void: got[n] = d)
	check(world.snap(), "snapped")
	var punter = world.kicker()
	var blocker = null
	var after := -1
	for i in 120:
		world.step(game.ai.think(world, []), DT)
		game._render()
		await process_frame
		if got.has("kick_blocked") and after < 0:
			after = 0
			blocker = world.get_athlete(got["kick_blocked"]["by"])
			check(blocker.team == defense and blocker.role == game.Athlete.Role.DL and blocker.is_diving(), "a bot DL blocks the punt mid-dive")
		elif after >= 0:
			after += 1
			if after == AFTER_BLOCK:
				break
	check(got.has("kick") and after == AFTER_BLOCK, "the bot punted and the block came in the window (%s)" % [got.keys()])
	check(blocker != null and blocker.is_diving(), "still diving at the capture")
	check(game.pres.overlay.banner.visible and game.pres.overlay.banner.text == "BLOCKED PUNT", "BLOCKED PUNT banner")
	game.set_process(false)
	var at: Vector2 = (punter.position + blocker.position) / 2.0 if blocker else punter.position
	var at3 := Vector3(at.x, 0.0, -at.y)
	game.camera.look_at_from_position(at3 + Vector3(-7.0, 2.5, 1.0), at3 + Vector3(0.0, 1.0, 0.0))
	await capture("bot-kick-block")
	finish()
