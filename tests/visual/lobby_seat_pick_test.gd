extends "res://tests/visual/harness.gd"
## #856: private-lobby seat picks. The lobby lists both teams' seats with who holds them; a guest's
## granted request shows on its seat, then the host's real F key takes the next open seat.
## The refusal and the two-client race run over real packets in tests/net_lobby_seats.gd.

const LobbySeats := preload("res://src/net/lobby_seats.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	var port := 30000 + port_rng.randi() % 19000
	check(game._host_game(port, {"size": 5, "advertise": "127.0.0.1"}) != "", "private 5v5 lobby opens")
	if not game.is_server():
		await finish()
		return
	game.lobby.code = "ABCDE-FGHJK"
	game.lobby.set_name(1, "Coach")
	game.lobby.add(100, "Guest")
	check(LobbySeats.request(game.lobby, 100, 8), "the host grants the guest's request for AWAY WR/CB 1")
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(20.0, 12.0, -10.0)
	camera.look_at(Vector3(20.0, 1.0, -34.0))
	camera.make_current()
	await _frames(8)
	var hud: Label = game.hud
	check(hud.text.contains("HOME seats | QB/LB: open · WR/CB 1: open") and hud.text.contains("AWAY seats | QB/LB: open · WR/CB 1: Guest · WR/CB 2: open"),
		"the lobby lists every seat, the guest's held and the rest open")
	check(hud.text.contains("[F] pick a seat"), "the lobby names the seat key")
	await capture("lobby-seat-open")

	var pick := InputEventKey.new()
	pick.keycode = KEY_F
	pick.pressed = true
	game._unhandled_key_input(pick)
	await _frames(8)
	check(LobbySeats.seat_of(game.lobby, 1) == 0 and hud.text.contains("HOME seats | QB/LB: Coach · WR/CB 1: open"),
		"the host's F key takes the first open seat, HOME QB/LB")
	await capture("lobby-seat-picked")
	await finish()

func _frames(count: int) -> void:
	for _i in count:
		await process_frame
