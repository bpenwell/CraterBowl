extends "res://tests/visual/harness.gd"
## #869: a spectator's camera keys, pressed as real key events through Launch, on a real
## spectator watching a host's 3v3 (joined as `--join=CODE --watch` would). From the broadcast,
## Q follows the previous athlete, which is the last one, a defender (`spectator-follow-athlete`);
## F jumps to the offense's quarterback (`spectator-qb-view`); Space goes back to the broadcast.
## The host is a second main scene inside a SubViewport with its own 3D world that is never drawn,
## as in spectator_watch_test.gd. It freezes on an exact down (Q1 1:23, 7-3, lined up at the 30)
## and keeps resending it, so the athletes and the follow camera settle before each capture.

const NetSession := preload("res://src/net/net_session.gd")
const Protocol := preload("res://src/net/protocol.gd")
const Huddle := preload("res://src/sim/huddle.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Spectator := preload("res://src/game/components/spectator.gd")
const GAME_SCENE := "res://scenes/main.tscn"

var launch
var host
var player: NetSession

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	launch = root.get_node("Launch")
	launch.settings_path = "user://test_spectator_cams_settings.cfg"   # never leak into later cases
	launch.settings.player_name = "Sky"
	var code := _start_host()
	check(code != "", "a private 3v3 lobby opens (%s)" % code)
	if code == "":
		await finish()
		return
	launch.start_game({"join": code, "watch": true})
	var spec = await _scene(GAME_SCENE)
	check(spec != null, "the match scene opens for the spectator")
	if spec == null:
		await finish()
		return
	check(await _until(func(): return spec.in_lobby() and spec.lobby.players.size() == 2), "the spectator waits on the lobby screen")
	player.send_lobby_action({"a": "ready"})
	host.lobby.set_ready(1, true)
	check(await _until(func(): return spec.spectating() and not spec.in_lobby() and spec.match_size == 3 and spec.net.last_snapshot_tick >= 0),
		"the match starts and the spectator follows the host's 3v3")
	_freeze_host()
	check(await _until(func():
		_resend()
		return _settled(spec, Spectator.broadcast_pose(spec.world.ball.position))), "the broadcast camera settles on the frozen down")

	var last: int = spec.world.athletes.size() - 1
	_press(KEY_Q)
	check(spec.spectator.view == Spectator.View.ATHLETE and spec.spectator.follow_id == last, "Q from the broadcast follows the last athlete (%d)" % spec.spectator.follow_id)
	var a = spec.world.get_athlete(last)
	check(a.team != spec.world.offense_team, "who is a defender")
	check(await _until(func():
		_resend()
		return _settled(spec, Spectator.follow_pose(spec.views[last].global_position, true))), "the camera settles behind him")
	check(spec.spectator.tag.visible and spec.spectator.tag.text.begins_with("SPECTATING  ·  %s  BOT\nQ/E ATHLETES  ·  F QB" % Athlete.Role.find_key(a.role)),
		"the tag names who it follows and the keys: '%s'" % spec.spectator.tag.text)
	await capture("spectator-follow-athlete")

	_press(KEY_F)
	var qb = spec.world.find_role(spec.world.offense_team, Athlete.Role.QB)
	check(spec.spectator.view == Spectator.View.QB and qb != null and spec.spectator.subject() == qb, "F jumps to the offense's QB")
	check(await _until(func():
		_resend()
		return _settled(spec, Spectator.follow_pose(spec.views[qb.id].global_position))), "the camera settles behind the QB")
	check(spec.spectator.tag.text.begins_with("SPECTATING  ·  QB CAM  ·  QB  "), "the tag says QB CAM: '%s'" % spec.spectator.tag.text)
	await capture("spectator-qb-view")

	_press(KEY_SPACE)
	check(spec.spectator.view == Spectator.View.BROADCAST, "Space goes back to the broadcast")
	check(await _until(func():
		_resend()
		return _settled(spec, Spectator.broadcast_pose(spec.world.ball.position))), "the broadcast camera is back")
	launch.go_to_menu()
	check(await _scene("res://scenes/menu.tscn") != null, "back to the menu")
	player.peer.close()
	host.net.peer.close()
	await finish()

func _settled(spec, pose: Array) -> bool:
	return spec.camera.global_position.distance_to(pose[0]) < 0.001 and absf(spec.camera.fov - pose[2]) < 0.001 \
		and spec.world.athletes.all(func(a): return a.position.distance_to(host.world.athletes[a.id].position) < 0.01)

## A real key press and release: Launch._input, then main._unhandled_key_input.
func _press(code: int) -> void:
	for down in [true, false]:
		var key := InputEventKey.new()
		key.keycode = code
		key.pressed = down
		Input.parse_input_event(key)
		Input.flush_buffered_events()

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

func _until(predicate: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 20000
	while not predicate.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	return predicate.call()

func _frames(count: int) -> void:
	for _i in count:
		await process_frame
