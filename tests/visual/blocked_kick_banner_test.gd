extends "res://tests/visual/harness.gd"
## #607: the live banner calls a blocked punt BLOCKED PUNT, and the defense scooping it is
## BLOCKED PUNT / RECOVERED, not RECOVERED / TURNOVER. A real fumble the other team recovers
## later in the play still says RECOVERED / TURNOVER. Then the match runs on: the auto highlight
## starts 1 s after the whistle, while that banner still has time left, and the replay hides it.
## The snap, block, scoop and fumble run through the sim with main's physics tick off (as in
## replay_blocked_punt_label_test.gd), and main's recorder captures every tick.
## Captures: blocked-kick-banner (the block), blocked-kick-banner-scoop (the defense has it).
const Tick := preload("res://src/sim/tick.gd")

const DT := Tick.DT

var game
var world
var ov

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.auto_next = false
	game.series.start(0, 30.0)
	await physics_frame
	await process_frame   # the overlay has seen the world before the snap
	game.set_physics_process(false)
	world = game.world
	ov = game.pres.overlay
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
		_step(1)
	var dl = world.find_role(1 - world.offense_team, game.Athlete.Role.DL)
	for a in world.athletes:   # out of the way: only the punter and the blocker play
		if a != punter and a != dl:
			a.position = Vector2(1.0 + a.id * 0.5, world.field.length * 0.5)
			a.velocity = Vector2.ZERO
	dl.position = punter.position + Vector2(0, 1.5)
	check(world.kick(punter.id, Vector2(world.field.width / 2.0, 70.0), 0.8), "punted")
	_step(3)
	check(got.has("kick_blocked"), "and it's blocked")
	check(ov.banner.visible and ov.banner.text == "BLOCKED PUNT" and not ov.banner_sub.visible, "the block has a banner: %s / %s" % [ov.banner.text, ov.banner_sub.text])
	await _capture_at(punter.position, "blocked-kick-banner")

	punter.position = Vector2(1.0, world.field.length * 0.5 - 4.0)
	for i in 200:   # the blocker scoops it
		if world.ball.state == world.ball.State.HELD:
			break
		dl.position = Vector2(world.ball.position.x, world.ball.position.y)
		_step(1)
	check(world.ball.is_held_by(dl.id) and got["recovery"]["turnover"] and got["recovery"].get("blocked_kick", false), "the blocker scoops it: %s" % [got.get("recovery")])
	check(ov.banner.text == "BLOCKED PUNT" and ov.banner_sub.text == "RECOVERED", "the scoop is the block's banner: %s / %s" % [ov.banner.text, ov.banner_sub.text])
	check(ov.whistle_summary("TACKLE", world) == "BLOCKED PUNT", "the dead-ball line would say BLOCKED PUNT, not FUMBLE LOST")
	await _capture_at(dl.position, "blocked-kick-banner-scoop")

	world._fumble(dl, punter)   # a real fumble later in the play
	got.erase("recovery")
	for i in 200:   # the punter falls on it
		if world.ball.state == world.ball.State.HELD:
			break
		punter.position = Vector2(world.ball.position.x, world.ball.position.y)
		_step(1)
	check(world.ball.is_held_by(punter.id) and not got["recovery"].has("blocked_kick"), "the punter recovers the fumble: %s" % [got.get("recovery")])
	check(ov.banner.text == "RECOVERED" and ov.banner_sub.text == "TURNOVER", "a fumble lost is still a TURNOVER: %s / %s" % [ov.banner.text, ov.banner_sub.text])
	var lb = world.find_role(1 - world.offense_team, game.Athlete.Role.LB)
	lb.position = punter.position + Vector2(0, 0.9)
	lb.facing = Vector2(0, -1)
	check(world.tackle(lb.id), "and is tackled")
	for i in 60:
		if world.phase == world.Phase.DEAD:
			break
		_step(1)
	check(world.phase == world.Phase.DEAD and ov.banner_t > 1.0, "whistle with the TURNOVER banner still up (%.2f s left)" % ov.banner_t)

	game.set_process(true)
	game.set_physics_process(true)   # the match runs on: a block is a highlight
	for i in 120:
		if game.replay_active:
			break
		await physics_frame
	await process_frame
	check(game.replay_active and game.replay_auto, "the block replays itself")
	check(not ov.banner.visible and not ov.banner_sub.visible, "no live banner over the replay: %s / %s" % [ov.banner.text, ov.banner_sub.text])
	finish()

func _step(ticks: int) -> void:
	for i in ticks:
		world.step({}, DT)
		game.replay_motion.record()
		game._render()

## Frame `at` from a fixed spot (main's camera eases) with the views and the banner settled.
func _capture_at(at2: Vector2, name: String) -> void:
	game.set_process(true)
	for i in 2:
		await process_frame
	game.set_process(false)
	var at := Vector3(at2.x, 0.0, -at2.y)
	game.camera.look_at_from_position(at + Vector3(-6.0, 5.0, 10.0), at + Vector3.UP)
	await capture(name)
