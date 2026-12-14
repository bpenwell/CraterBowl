extends "res://tests/visual/harness.gd"
## #843: give a player jersey 88, then rejoin the live match with a local preset of 22.
## A second ENet client joins while the player is away. The returning player gets their own
## athlete and the outfit kept by the host. Capture the original seat and the field after rejoin.

var driver := preload("res://tests/flow/reconnect_driver.gd").new()

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var port := 30000 + port_rng.randi() % 20000
	if await driver.run(self, port, check, _original):
		await _seat_capture("returning-player")
		driver.client.hide()
		for layer in driver.client.find_children("*", "CanvasLayer", true, false):
			layer.hide()
		await driver.try_active_ticket()
		await _settle()
		await capture("previous-connection-closing")
	await finish()

func _original() -> void:
	await _seat_capture("original-player")

func _seat_capture(name: String) -> void:
	await _settle()
	var game = driver.client
	var athlete = game.world.get_athlete(game.my_id)
	var spot := Vector3(athlete.position.x, 0.0, -athlete.position.y)
	game.set_process(false)
	game.camera.position = spot + Vector3(3.0, 5.0, 8.0)
	game.camera.look_at(spot + Vector3(0.0, 1.0, -2.0))
	await capture(name)
	game.set_process(true)

func _settle() -> void:
	for _frame in 20:
		await physics_frame
