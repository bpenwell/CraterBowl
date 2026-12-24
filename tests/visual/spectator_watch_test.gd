extends "res://tests/visual/harness.gd"
## #868: WATCH on the Online screen joins a private match as a spectator, through the real menu
## and Launch: the lobby while it waits (`spectator-waiting-lobby`), then the broadcast camera
## with the scorebug's clock and score (`spectator-broadcast-view`), then Esc -> Leave match
## (`spectator-leave-menu`) frees the place on the host. `watch-online-screen` is the invite-code
## row with its new WATCH button. The host is a second main scene inside a SubViewport with its
## own 3D world that is never drawn, so the captures show only the spectator's screen. Before the
## live capture the host freezes on an exact down (Q1 1:23, 7-3, lined up at the 30) and keeps
## resending it, so the snapshots, the interpolation and the camera all settle on the same frame.
## It stays in Q1: a quarter change would fade a SWITCH ENDS banner through the capture.

const NetSession := preload("res://src/net/net_session.gd")
const Protocol := preload("res://src/net/protocol.gd")
const Huddle := preload("res://src/sim/huddle.gd")
const Spectator := preload("res://src/game/components/spectator.gd")
const MENU_SCENE := "res://scenes/menu.tscn"
const GAME_SCENE := "res://scenes/main.tscn"

var launch
var host
var player: NetSession

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	launch = root.get_node("Launch")
	launch.settings_path = "user://test_spectator_watch_settings.cfg"   # never leak into later cases
	launch.settings.player_name = "Sky"   # home screen, not first-run
	var code := _start_host()
	check(code != "", "a private 3v3 lobby opens (%s)" % code)
	launch.go_to_menu()
	var menu = await _scene(MENU_SCENE)
	check(menu != null, "menu loaded")
	if menu == null or code == "":
		await finish()
		return
	menu.show_screen("online")
	await _frames(10)
	var field: LineEdit = menu.content.find_child("JoinCode", true, false)
	var watch := _button(menu.content, "WATCH")
	check(field != null and watch != null, "the invite-code row has a WATCH button")
	if field == null or watch == null:
		await finish()
		return
	var join := _button(menu.content, "JOIN")
	check(watch.get_parent() == field.get_parent() and join.get_parent() == field.get_parent(), "WATCH sits next to JOIN on the invite-code row")
	var scroll := menu.content.get_parent() as ScrollContainer
	if scroll != null:
		scroll.ensure_control_visible(watch)
		await _frames(4)
	check(menu.panel.get_global_rect().encloses(watch.get_global_rect()), "WATCH is inside the panel")
	await capture("watch-online-screen")
	field.text = code.to_lower()
	watch.pressed.emit()
	check(launch.options.get("watch") == true and launch.options.get("join") == code, "WATCH launches a spectator join %s" % str(launch.options))

	var spec = await _scene(GAME_SCENE)
	check(spec != null, "the match scene opens for the spectator")
	if spec == null:
		await finish()
		return
	check(await _until(func(): return spec.in_lobby() and spec.lobby.players.size() == 2 \
		and spec.hud.text.contains(Spectator.LOBBY_LINE) and spec.hud.text.contains("Rookie")), "the spectator waits on the lobby screen")
	check(spec.spectating() and spec.net.my_athlete == -1 and spec.hud.text.contains("Invite code: %s" % host.lobby.code), "without a seat, under the host's invite code")
	check(not spec.hud.text.contains("ready. Starts") and host.net.spectators.waiting.size() == 1, "no ready key: the host holds a viewer place, not a seat")
	await _frames(6)
	await capture("spectator-waiting-lobby")

	player.send_lobby_action({"a": "ready"})
	host.lobby.set_ready(1, true)
	check(await _until(func(): return spec.spectating() and not spec.in_lobby() and spec.match_size == 3 and spec.net.last_snapshot_tick >= 0),
		"the match starts and the spectator follows the host's 3v3")
	check(host.net.peer_athlete.size() == 1 and host.net.spectators.viewing.size() == 1, "one seated player, one viewer")
	_freeze_host()
	var pose := []
	check(await _until(func():
		_resend()
		pose = Spectator.broadcast_pose(spec.world.ball.position)
		return spec.camera.global_position.distance_to(pose[0]) < 0.001 and absf(spec.camera.fov - pose[2]) < 0.001 \
			and spec.world.athletes.all(func(a): return a.position.distance_to(host.world.athletes[a.id].position) < 0.01)),
		"the broadcast camera settles on the frozen down, every athlete where the host put it (snapshots carry cm)")
	var overlay = spec.pres.overlay
	check(overlay.bug.visible and overlay.clock_l.text == "Q1 1:23" and overlay.team_score[0].text == "7" and overlay.team_score[1].text == "3",
		"the scorebug shows the game clock and score (%s, %s-%s)" % [overlay.clock_l.text, overlay.team_score[0].text, overlay.team_score[1].text])
	check(not overlay.picker.visible and not overlay.me_panel.visible and not spec.pres.ring.visible and not spec.pov_active(),
		"no play-call menu, stamina panel, ring or aim is the spectator's")
	check(spec.spectator.tag.visible and spec.spectator.tag.text.begins_with("SPECTATING"), "the SPECTATING tag is up")
	await capture("spectator-broadcast-view")

	var esc := InputEventKey.new()   # Launch._input opens the match menu, as a real Esc press
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	Input.parse_input_event(esc)
	await _frames(4)
	_resend()
	check(launch.menu_open(), "Esc opens the match menu over the broadcast")
	var leave: Button = _button(launch._overlay, "LEAVE MATCH") if launch.menu_open() else null
	check(leave != null, "the menu offers Leave match")
	await capture("spectator-leave-menu")
	if leave != null:
		leave.pressed.emit()
	check(await _scene(MENU_SCENE) != null, "Leave match returns the spectator to the menu")
	check(await _until(func(): return host.net.spectators.viewing.is_empty()), "the host frees the viewer place")
	player.peer.close()
	host.net.peer.close()
	await finish()

## Host + one seated player (a bare session named Rookie): two players are needed to start.
func _start_host() -> String:
	var view := SubViewport.new()
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(view)
	host = load(GAME_SCENE).instantiate()
	host.opening_kickoff = false
	host.auto_next = false
	view.add_child(host)
	var port := 30000 + port_rng.randi() % 19000
	var code: String = host._host_game(port, {"size": 3, "advertise": "127.0.0.1"})
	if code == "":
		return ""
	host.lobby.code = host.InviteCode.encode("127.0.0.1", 24565)   # what the lobby screens show: the same every run
	player = NetSession.new()
	root.add_child(player)
	player.lobby_received.connect(func(_st): player.send_lobby_action({"a": "name", "n": "Rookie"}), CONNECT_ONE_SHOT)
	check(player.join("127.0.0.1", port) == OK, "the player connects")
	return code

## An exact down that the host keeps sending while the spectator settles.
func _freeze_host() -> void:
	host.set_physics_process(false)
	var s = host.series
	s.start(0, 30.0)
	Huddle.line_up_now(host.world)
	for a in host.world.athletes:
		a.velocity = Vector2.ZERO
	s.score = [7, 3]
	s.clock.quarter = 1
	s.clock.remaining = 83.0

## The same frozen state, one tick on: it keeps the spectator's silence watchdog quiet.
func _resend() -> void:
	host.net_tick += 1
	host.net.broadcast_snapshot(Protocol.encode_snapshot(host.series, host.net_tick))

func _scene(path: String):
	for frame in 240:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path:
			return current_scene
	return null

func _button(node: Node, text: String) -> Button:
	for b in node.find_children("*", "Button", true, false):
		if b.text.to_upper() == text:
			return b
	return null

func _until(predicate: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 20000
	while not predicate.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	return predicate.call()

func _frames(count: int) -> void:
	for _i in count:
		await process_frame
