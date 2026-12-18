extends "res://tests/visual/harness.gd"
## #265: a real co-op lobby seats two humans against bots. At FINAL, both local profiles
## save their own XP and game count, while both existing ranked files stay byte-identical.

const Game := preload("res://scenes/main.tscn")
const MMServer := preload("res://src/net/mm_server.gd")
const Cosmetics := preload("res://src/sim/cosmetics.gd")
const Ranked := preload("res://src/sim/ranked.gd")
const START_XP := 400
const START_GAMES := 4
const START_REWARDS := ["S8000-Gold"]

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var mm := MMServer.new()
	mm.name = "Matchmaker"
	root.add_child(mm)
	var port := port_rng.randi_range(31000, 47000)
	if mm.start(port) != OK:
		check(false, "matchmaker listens on a local port")
		finish()
		return
	var host = _game(root, "Ann", "0000000000000001")
	current_scene = host

	# Render the joiner's own HUD for its capture, without mixing the two stadiums.
	var layer := CanvasLayer.new()
	layer.layer = 100
	root.add_child(layer)
	var screen := SubViewportContainer.new()
	screen.size = root.get_visible_rect().size
	screen.stretch = true
	screen.hide()
	layer.add_child(screen)
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	screen.add_child(viewport)
	var client = _game(viewport, "Ben", "0000000000000002")
	var queue := {"queue": "coop", "size": 3, "mm": "127.0.0.1:%d" % port, "host-port": port + 1,
		"advertise": "127.0.0.1", "party": "PALS:2", "no-warmup": true}
	var host_ranked := FileAccess.get_file_as_bytes(host.ranked_path)
	var client_ranked := FileAccess.get_file_as_bytes(client.ranked_path)
	host._queue_up(queue)
	if not await _wait_for(func(): return mm.mm.queue.size() == 1, "Ann queues first"):
		finish()
		return
	client._queue_up(queue)
	var match_started := func() -> bool:
		return host.is_server() and not host.in_lobby() and client.is_client() and not client.in_lobby() \
			and client.latest_snap_tick > 0
	if not await _wait_for(match_started, "two queued humans start one hosted co-op match"):
		finish()
		return
	var humans: Array = host.roster.humans()
	check(host.match_size == 3 and client.match_size == 3 and humans.size() == 2
		and host.my_id != client.my_id and humans.has(host.my_id) and humans.has(client.my_id)
		and humans.all(func(id): return host.world.get_athlete(id).team == 0),
		"both humans are teammates in 3v3, with only bots on the other side")
	var final_events: Array[String] = []
	client.net.event_received.connect(func(kind: String, _data: Dictionary): final_events.append(kind))

	# Pick up the match on a dead ball at the end of Q4. Only Ann made the last tackle.
	host.auto_next = false
	host.series.start(1, 40.0)
	var carrier = host.world.find_role(1, host.Athlete.Role.QB)
	host.world.event.emit("snap", {"qb": carrier.id})
	host.world.event.emit("tackle", {"by": host.my_id, "carrier": carrier.id,
		"spot": Vector2(carrier.position.x, host.world.los_y + 2.0), "team": 1})
	host.series.score = [7, 0]
	host.series.clock.quarter = 4
	host.series.clock.remaining = 0.0
	host.world.phase = host.World.Phase.DEAD
	host.next_play()

	await _wait_for(func(): return client.series.is_final() and final_events.has("summary"),
		"joiner receives the final score and summary over ENet")
	check(final_events.count("awards") == 1 and not final_events.has("ranked"),
		"joiner receives one match award and no ranked result")
	for game in [host, client]:
		game.set_physics_process(false)
		game._render()
		for view in game.views:
			view.interpolate(1.0)
		game.cam_yaw = game._camera_target_yaw()
		game.camera_follow = game.player.global_position
	for frame in 12:
		await process_frame
	_verify_result(host, host_ranked, 160)
	_verify_result(client, client_ranked, 150)
	await capture("coop-progression-host")
	screen.show()
	await capture("coop-progression-joiner")
	finish()

func _game(parent: Node, player_name: String, install_id: String) -> Node:
	var game = Game.instantiate()
	game.name = player_name
	game.player_name = player_name
	game.profile_path = "user://test_coop_%s_profile.json" % player_name
	game.ranked_path = "user://test_coop_%s_ranked.json" % player_name
	game.leaderboard_path = "user://test_coop_%s_lb.json" % player_name
	game.replay_dir = "user://test_coop_%s_replays" % player_name
	var profile := Cosmetics.new()
	profile.install_id = install_id
	profile.xp = START_XP
	profile.games = START_GAMES
	profile.achievements = ["first_win"]
	profile.season_rewards = START_REWARDS.duplicate()
	check(profile.save(game.profile_path), "%s's starting profile is saved" % player_name)
	var ranked := Ranked.new()
	# An old season makes an accidental ranked write observable even with no human opponents.
	ranked.season = Ranked.season_id(Time.get_unix_time_from_system()) - 1
	ranked.get_player(Ranked.id_key(install_id)).merge({"rating": 1400, "peak": 1500, "games": 8, "wins": 5}, true)
	check(ranked.save(game.ranked_path), "%s's ranked history is saved" % player_name)
	parent.add_child(game)
	return game

func _wait_for(condition: Callable, message: String) -> bool:
	var deadline := Time.get_ticks_msec() + 30_000
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	var met: bool = condition.call()
	check(met, message)
	return met

func _verify_result(game, before_ranked: PackedByteArray, award: int) -> void:
	var profile := Cosmetics.new()
	profile.load_file(game.profile_path)
	check(game.series.is_final() and game.series.score == [7, 0], "%s sees the co-op win at FINAL" % game.player_name)
	check(profile.xp == START_XP + award and profile.games == START_GAMES + 1,
		"%s saves one game and +%d XP (saved XP %d, games %d)" % [game.player_name, award, profile.xp, profile.games])
	check(game.hud.text.contains("XP +%d" % award), "%s sees the award on the final screen" % game.player_name)
	check(not before_ranked.is_empty() and FileAccess.get_file_as_bytes(game.ranked_path) == before_ranked
		and profile.season_rewards == START_REWARDS and game.awards.ranked_line.is_empty(),
		"%s's ranked record and rewards are intact, with no rating message" % game.player_name)
