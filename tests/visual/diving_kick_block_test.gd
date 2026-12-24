extends "res://tests/visual/harness.gd"
## #887: a rusher diving at the punter blocks the punt mid-dive. The snap, dive and kick run through
## the sim with main's physics tick off; from the dive on it is one tick per drawn frame, so the dive
## clip and the ball keep step (fixed fps: same pixels run to run).
## Capture: diving-kick-block (side view, 4 ticks after the block: the DL still in his dive under the
## ball popping up, BLOCKED PUNT banner).
const Tick := preload("res://src/sim/tick.gd")

const DT := Tick.DT
const AFTER_BLOCK := 4   # ticks between the block and the capture (the dive lasts 21)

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
	var got := {}
	world.event.connect(func(n: String, d: Dictionary) -> void: got[n] = d)
	check(world.snap(), "snapped")
	var punter = world.kicker()
	for i in 120:
		if world.ball.is_held_by(punter.id):
			break
		world.step({}, DT)
	var dl = world.find_role(1 - world.offense_team, game.Athlete.Role.DL)
	for a in world.athletes:   # out of the way: only the punter and the diver play
		if a != punter and a != dl:
			a.position = Vector2(1.0 + a.id * 0.5, world.field.length * 0.5)
			a.velocity = Vector2.ZERO
	dl.position = punter.position + Vector2(0, 2.5)
	dl.facing = Vector2(0, -1)
	check(world.tackle(dl.id), "the DL dives at the punter")
	check(world.kick(punter.id, Vector2(world.field.width / 2.0, 70.0), 0.8), "punted into the dive")
	var at: Vector2 = (punter.position + dl.position) / 2.0
	var after := -1
	for i in 30:
		world.step({}, DT)
		game._render()
		await process_frame
		if got.has("kick_blocked") and after < 0:
			after = 0
			check(got["kick_blocked"]["by"] == dl.id and dl.is_diving(), "blocked by the DL mid-dive")
		elif after >= 0:
			after += 1
			if after == AFTER_BLOCK:
				break
	check(after == AFTER_BLOCK, "blocked within the window (%s)" % [got.keys()])
	check(dl.is_diving(), "still diving at the capture")
	check(game.pres.overlay.banner.visible and game.pres.overlay.banner.text == "BLOCKED PUNT", "BLOCKED PUNT banner")
	game.set_process(false)
	var at3 := Vector3(at.x, 0.0, -at.y)
	game.camera.look_at_from_position(at3 + Vector3(-7.0, 2.5, 1.0), at3 + Vector3(0.0, 1.0, 0.0))
	await capture("diving-kick-block")
	finish()
