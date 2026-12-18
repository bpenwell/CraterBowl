extends RefCounted
## #842: a real peer owns and moves the live ball, then ENet reports its disconnect.
## The same athlete takes the remaining yards as a bot and scores on the same down.

const Game := preload("res://scenes/main.tscn")
const NetSession := preload("res://src/net/net_session.gd")
const Tick := preload("res://src/sim/tick.gd")

func run(tree: SceneTree, port: int, check: Callable, capture := Callable()) -> void:
	var host = Game.instantiate()
	tree.root.add_child(host)
	tree.current_scene = host
	host.set_physics_process(false)
	host.auto_next = false
	host.auto_replay = false
	host._host_game(port, {"no_lobby": true})
	check.call(host.is_server(), "the match listens over ENet")
	if not host.is_server():
		return
	var client := NetSession.new()
	tree.root.add_child(client)
	var joined := client.join("127.0.0.1", port) == OK
	if not joined or not await _wait_for(tree, func(): return client.my_athlete >= 0):
		check.call(false, "the remote client receives its athlete")
		return
	var aid := client.my_athlete
	var peer_id := client.peer.get_unique_id()
	check.call(host.roster.athlete_of(peer_id) == aid, "the connected peer owns the carrier's seat")
	var world = host.world
	var carrier = world.get_athlete(aid)
	var team: int = carrier.team
	host.series.start(team, 40.0)
	for athlete in world.athletes:
		athlete.position.y = 37.0
	carrier.position = Vector2(world.field.width * 0.5, host.series.goal() - 8.0)
	world.start_live_with(aid)

	if not await _send_and_queue(tree, host.net, client, aid, 11):
		check.call(false, "the host queues the connected carrier's movement")
		return
	host._physics_process(Tick.DT)
	check.call(host.net.acks().get(aid) == 11 and world.ball.is_held_by(aid),
		"the host applies the connected carrier's input while the ball stays live")
	if not await _send_and_queue(tree, host.net, client, aid, 12):
		check.call(false, "a second carrier command is pending at disconnect")
		return
	if capture.is_valid():
		await capture.call(host, carrier, "carrier-connected")

	client.peer.close()
	if not await _wait_for(tree, func(): return not host.net.peer_athlete.has(peer_id)):
		check.call(false, "the host processes the ENet disconnect")
		return
	check.call(host.roster.athlete_of(peer_id) < 0 and not host.roster.humans().has(aid),
		"the disconnected peer's seat is available to the bot")
	check.call(not host.net.acks().has(aid) and host.net.take_input(aid).is_empty(),
		"the host clears the old input acknowledgement and pending command")
	check.call(world.phase == world.Phase.LIVE and world.ball.is_held_by(aid),
		"the same athlete still holds the live ball after the disconnect")
	var start_y: float = carrier.position.y
	for frame in 24:
		host._physics_process(Tick.DT)
	check.call(world.phase == world.Phase.LIVE and world.ball.is_held_by(aid) and carrier.position.y > start_y + 1.0,
		"the bot advances the same live ball downfield")
	if capture.is_valid():
		await capture.call(host, carrier, "carrier-bot-takeover")

	for frame in Tick.HZ * 2:
		if world.phase == world.Phase.DEAD:
			break
		host._physics_process(Tick.DT)
	check.call(world.phase == world.Phase.DEAD and host.series.last_result.get("type") == "touchdown",
		"the bot finishes the original down with a touchdown")
	host.next_play()
	check.call(host.series.score[team] == 6, "the host awards the touchdown to the carrier's team")

func _send_and_queue(tree: SceneTree, host: NetSession, client: NetSession, aid: int, sequence: int) -> bool:
	client.send_input(Vector2.LEFT, false, sequence)
	return await _wait_for(tree, func(): return not host._input_queues.get(aid, []).is_empty())

func _wait_for(tree: SceneTree, condition: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 15_000
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await tree.process_frame
	return condition.call()
