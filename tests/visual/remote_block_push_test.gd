extends "res://tests/visual/harness.gd"
## #432: a real loopback joiner sees a remote block engage: both athletes get their partner from
## the snapshot, and the defender's view leans into the push layer like on the host (the
## grabbing blocker pushes too; Idle_Shield is gone since #517).
## Positions and facings are set on the host; frames are counted in sim ticks.

const NetSession := preload("res://src/net/net_session.gd")
const Protocol := preload("res://src/net/protocol.gd")
const Replay := preload("res://src/sim/replay.gd")
const Tick := preload("res://src/sim/tick.gd")

var game
var hosted_match
var host := NetSession.new()
var tick := 0
var host_inputs := {}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.opening_kickoff = false
	game.configure(3)
	game.pov_enabled = false
	var world = game.World.new()
	game.Roster.new().build(world, 3)
	hosted_match = game.Match.new(world)
	hosted_match.start(0, 25.0)
	root.add_child(host)
	host.match_size = 3
	var port := 30000 + port_rng.randi() % 20000
	var result := host.host(port, func(_peer): return 3, func(_peer): pass)
	check(result == OK, "loopback host bound its port")
	if result != OK:
		finish()
		return
	world.event.connect(host.broadcast_event)
	game._join_game("127.0.0.1", port, {})
	for frame in 120:
		if game.net.my_athlete >= 0:
			break
		await process_frame
	check(game.net.my_athlete == 3, "real client joined the host")
	if game.net.my_athlete != 3:
		finish()
		return
	await _advance(4)
	check(world.snap(), "down snapped")
	await _advance(4)

	# A remote blocker squares up a remote defender beside the joiner's athlete (seat 3).
	var b = null
	for a in world.athletes:
		if a.team == world.offense_team and not world.ball.is_held_by(a.id):
			b = a
			break
	var d = world.athletes[4] if world.athletes[4].team != world.offense_team else world.athletes[5]
	b.position = world.athletes[3].position + Vector2(-3.0, 0.0)
	b.velocity = Vector2.ZERO
	b.facing = Vector2(0, 1)
	d.position = b.position + Vector2(0, 0.8)
	d.velocity = Vector2.ZERO
	d.facing = Vector2(0, -1)
	host_inputs = {b.id: {"dir": Vector2.ZERO, "sprint": false, "block": true}}   # 3v3 has no linemen: the WR shields
	await _advance(1)
	check(b.engaged_with == d.id and d.engaged_with == b.id, "host engages the block (%d <-> %d)" % [b.engaged_with, d.engaged_with])
	var seen_b = game.world.athletes[b.id]
	var seen_d = game.world.athletes[d.id]
	var view = game.views[d.id]
	var engaged_at := -1
	for i in 40:   # well inside the hold (DRIVE_HOLD 1.2 s / ANCHOR_HOLD 1.8 s)
		await _advance(1)
		if engaged_at < 0 and seen_b.engaged_with == d.id and seen_d.engaged_with == b.id:
			engaged_at = tick
	print("BLOCK432 engaged_at=%d tick=%d seen_b=%d seen_d=%d push=%s weight=%.2f" % [engaged_at, tick,
		seen_b.engaged_with, seen_d.engaged_with, view._push, view.pose.push_weight if view.pose else -1.0])
	check(engaged_at >= 0, "joiner sees both sides of the block engaged")
	check(seen_b.engaged_with == d.id and seen_d.engaged_with == b.id, "the engagement holds on the joiner")
	check(view._push, "joiner's defender view plays the push")
	check(view.pose != null and view.pose.push_weight > 0.5, "push layer blended in (%.2f)" % (view.pose.push_weight if view.pose else -1.0))
	await capture("remote-block-push")
	finish()

func _advance(count: int) -> void:
	for i in count:
		tick += 1
		hosted_match.world.step(host_inputs, Tick.DT)
		if tick % Replay.FRAME_EVERY == 0:
			host.broadcast_snapshot(Protocol.encode_snapshot(hosted_match, tick))
		await process_frame
		game._physics_process(Tick.DT)
