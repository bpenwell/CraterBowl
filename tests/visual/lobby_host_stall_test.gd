extends "res://tests/visual/harness.gd"
## #175: a joiner waiting in a private lobby whose host goes silent (crashed, the ENet link not yet
## timed out) sees "Connection to host lost…" over the lobby after STALL_AFTER and is back on the
## menu with "Host disconnected" after DROP_AFTER, like in a match (#86), well before ENet's own
## 5-30 s peer timeout. A quiet lobby sends nothing, so the host's `hb` heartbeat (every
## LOBBY_BEAT) is what arms the watchdog there. The bare in-process host keeps ENet alive (it
## polls and acks); stopping its _process stops only the beats, so only the watchdog can fire.

const NetSession := preload("res://src/net/net_session.gd")
const Lobby := preload("res://src/net/lobby.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var port := 36000 + port_rng.randi() % 2000
	var launch = get_root().get_node("Launch")
	launch.settings_path = "user://test_lobby_host_stall_settings.cfg"
	launch.settings.player_name = "Rookie"
	var host := NetSession.new()
	host.name = "BareLobbyHost"
	root.add_child(host)
	check(host.host(port, func(_p): return -1, func(_p): pass) == OK, "lobby host listening on %d" % port)
	var lobby := Lobby.new()
	lobby.add(1, "Host")
	host.lobby = lobby
	host.lobby_mode = true
	host.lobby_changed.connect(func(): host.broadcast_lobby(lobby.to_dict()))

	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game._join_game("127.0.0.1", port, {})
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 20000 and not game.net.get("_host_beats"):
		await process_frame
	check(game.net.get("_host_beats") == true, "joiner heard the lobby heartbeat (%.2fs wall)" % ((Time.get_ticks_msec() - t0) / 1000.0))
	check(game.in_lobby() and lobby.players.size() == 2, "joiner waits in the lobby (%d players)" % lobby.players.size())
	check(not game.net.get("stalled"), "a beating lobby host doesn't warn")
	var banner = game.get_node_or_null("LinkBanner")

	# The host goes silent: no more beats. The watchdog warns at STALL_AFTER on its own clock.
	host.set_process(false)
	var t1 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t1 < 25000 and not game.net.get("stalled"):
		await process_frame
	var silence = game.net.get("host_silence")
	check(game.net.get("stalled") == true, "watchdog warns in the lobby (%.2fs wall)" % ((Time.get_ticks_msec() - t1) / 1000.0))
	check(silence != null and silence >= 2.0 and silence < 2.3, "warning comes at STALL_AFTER (2 s of silence): %s" % str(silence))
	check(banner != null and banner.visible and banner.title.text == "CONNECTION TO HOST LOST…",
		"'Connection to host lost…' banner is up over the lobby")
	check(current_scene == game and game.in_lobby(), "still in the lobby while warning")
	# Pin the watchdog clock so the capture doesn't depend on how long rendering took.
	game.net.set_process(false)
	game.net.set("host_silence", 2.0)
	if banner != null:
		banner._refresh()
		check(banner.sub.text == "Waiting for the host · back to the menu in 2s", "countdown: '%s'" % banner.sub.text)
	for i in Time.get_ticks_usec() % 23:   # TEMP PROBE #320: a different frame count each run
		await process_frame
	print("PROBE frames=%d" % Engine.get_frames_drawn())
	# #320: the waits above are on wall-clock conditions, so how many frames ran before this varies
	# run to run. Finish the follow camera's turn (from the join it eases ~2 s toward the other end)
	# and hold every athlete's idle clip at one phase, so the capture repeats.
	game.cam_yaw = game._camera_target_yaw()
	for v in game.views:
		if v.anim:
			v.anim.seek(0.5, true)
			v.anim.pause()
	await capture("lobby-host-stall-banner")

	# Still silent: back on the menu after DROP_AFTER, ENet still connected.
	game.net.set_process(true)
	var dropped_at := [-1.0]
	game.net.host_lost.connect(func(): dropped_at[0] = game.net.host_silence)
	var t2 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t2 < 40000:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == "res://scenes/menu.tscn":
			break
	var menu = current_scene
	check(menu != null and menu.scene_file_path == "res://scenes/menu.tscn", "joiner returned to the menu (%.2fs wall)" % ((Time.get_ticks_msec() - t2) / 1000.0))
	check(dropped_at[0] >= 4.0 and dropped_at[0] < 4.3, "drop comes at DROP_AFTER (4 s of silence) with ENet still connected: %.2f" % dropped_at[0])
	for frame in 20:
		await process_frame
	check(menu != null and menu.status_label.text == "Host disconnected", "menu status reads 'Host disconnected'")
	host.queue_free()
	finish()
