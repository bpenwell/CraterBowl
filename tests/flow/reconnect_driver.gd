extends RefCounted
## Real ENet and game scenes shared by the reconnect smoke and rendered test.

const Game := preload("res://scenes/main.tscn")
const NetSession := preload("res://src/net/net_session.gd")

var tree: SceneTree
var check: Callable
var host
var client
var _side: SubViewport
var _code: String

func run(scene_tree: SceneTree, port: int, report: Callable, before_disconnect := Callable()) -> bool:
	tree = scene_tree
	check = report
	_side = SubViewport.new()
	_side.own_world_3d = true
	_side.render_target_update_mode = SubViewport.UPDATE_DISABLED
	tree.root.add_child(_side)
	host = _game(_side)
	_code = host._host_game(port, {"size": 3, "advertise": "127.0.0.1"})
	if not _expect(_code != "", "started the private football lobby"):
		return false
	host._unhandled_key_input(_key(KEY_ENTER))
	client = _join(tree.root, 88)
	if not await _wait_until(func(): return client.lobby.players.size() == 2, "client sees both lobby players"):
		print("Reconnect lobby diagnostics: host peers %s, client transport %s, host lobby %s" % [
			host.net.api.get_peers(), client.net.peer.get_connection_status(), host.lobby.players.size()])
		return false
	client._unhandled_key_input(_key(KEY_ENTER))
	if not await _wait_until(func(): return client.net.my_athlete >= 0, "client gets a seat through the ready key"):
		return false
	var old_peer: int = client.net.peer.get_unique_id()
	var aid: int = client.net.my_athlete
	var player: int = host.ctx.player_on_athlete(aid)
	if not await _wait_until(func(): return host.peer_looks.get(old_peer, {}).get("number") == 88,
			"host knows the original jersey"):
		return false
	host.stats._on_event("breakup", {"by": aid})
	var original_stats: Array = host.stats.player_summary(player)
	if not _expect(not original_stats.is_empty(), "the original player recorded a breakup"):
		return false
	if before_disconnect.is_valid() and await _wait_until(func(): return client.looks.get(aid, {}).get("number") == 88,
			"original client displays the host's jersey"):
		await before_disconnect.call()
	if not await _disconnect(old_peer):
		return false
	check.call(aid not in host.roster.humans() and aid not in host.net.human_athletes(),
		"the disconnected athlete is available to bot AI while away")
	check.call(host.ctx.player_on_athlete(aid) == player, "plays during the gap book to the disconnected player")

	var regular := NetSession.new()
	_side.add_child(regular)
	if not _expect(regular.join("127.0.0.1", port) == OK, "another client connects without a ticket"):
		return false
	if not await _wait_until(func(): return regular.my_athlete >= 0, "the regular join is assigned a seat"):
		return false
	check.call(regular.my_athlete != aid, "the regular join cannot take a reserved seat")

	client = _join(tree.root, 22)
	if not await _wait_until(func(): return client.net.my_athlete >= 0 and client.latest_snap_tick >= 0,
			"returning client receives its welcome and a snapshot"):
		return false
	var new_peer: int = client.net.peer.get_unique_id()
	check.call(new_peer != old_peer, "the returning client uses a new transport peer")
	var resumed: bool = "resumed" in client.net and client.net.resumed
	check.call(resumed and client.net.my_athlete == aid and host.roster.athlete_of(new_peer) == aid,
		"the same invite restores the original team and position")
	check.call(host.owner_name(aid) == "Riley", "the host retains the seated player's name")
	check.call(host.ctx.player_on_athlete(aid) == player and host.stats.summaries_for([aid])[aid] == original_stats,
		"the original match stat line follows the new peer")
	if resumed:
		host.stats._on_event("breakup", {"by": aid})
		check.call(host.stats.award_stats[player]["pbu"] == 2, "new plays add to that same player's match totals")
	var expected_number := 88 if resumed else 22
	if not await _wait_until(func(): return client.looks.get(client.my_id, {}).get("number") == expected_number,
			"the client displays the host's jersey after rejoining"):
		return false
	check.call(client.looks[client.my_id]["number"] == 88, "the original jersey survives a different local preset")
	return true

func try_active_ticket() -> Node:
	var waiting = _join(tree.root, 22)
	if not await _wait_until(func(): return waiting.net.my_athlete >= 0 or waiting.hud.text.begins_with("COULDN'T JOIN"),
			"the second connection gets a seat or a refusal"):
		return waiting
	check.call(waiting.net.refused_reason.begins_with("Previous connection") and waiting.net.my_athlete == -1,
		"an active ticket asks the player to retry")
	check.call(waiting.hud.text.contains("Try again in a moment") and not waiting.hud.text.contains("bigger match"),
		"the join screen shows the reconnect timing message")
	return waiting

func check_expiry() -> void:
	var waiting := await try_active_ticket()
	waiting.queue_free()
	await tree.process_frame   # let the refused peer's deferred close complete
	var departed: int = client.net.peer.get_unique_id()
	var aid: int = client.net.my_athlete
	var old_player: int = host.ctx.player_on_athlete(aid)
	if not await _disconnect(departed):
		return
	host.net.seat_resume.expire(host.net._now() + 120.0)
	client = _join(tree.root, 22)
	if await _wait_until(func(): return client.net.my_athlete >= 0, "client with expired ticket joins normally"):
		check.call(not client.net.resumed, "the expired ticket does not restore the disconnected player")
		var player: int = host.ctx.player_on_athlete(client.net.my_athlete)
		check.call(player != old_player and host.stats.player_summary(player).is_empty(),
			"an expired ticket starts with a new identity and empty match stats")

func _game(parent: Node) -> Node:
	var game = Game.instantiate()
	parent.add_child(game)
	game.opening_kickoff = false
	game.auto_next = false
	return game

func _join(parent: Node, number: int) -> Node:
	var game = _game(parent)
	game.player_name = "Riley"
	game.profile.equipped["number"] = number
	game._join_game(_code, 0, {})
	return game

func _disconnect(peer_id: int) -> bool:
	client.set_physics_process(false)
	client.net.peer.close()
	client.queue_free()
	return await _wait_until(func(): return not host.net.peer_athlete.has(peer_id), "host processes the disconnect")

func _wait_until(condition: Callable, message: String) -> bool:
	var deadline := Time.get_ticks_msec() + 15000
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await tree.process_frame
	return _expect(condition.call(), message)

func _expect(value: bool, message: String) -> bool:
	check.call(value, message)
	return value

static func _key(code: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	return event
