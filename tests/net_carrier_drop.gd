extends SceneTree
## #842: host + real ENet joiner in one process, with a disconnect while carrying the live ball.

const Driver := preload("res://tests/flow/dropped_carrier_driver.gd")

var ok := true

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var port := 32000 + randi() % 16000
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--port="):
			port = int(arg.get_slice("=", 1))
	await Driver.new().run(self, port, _check)
	await load("res://tests/audio_drain.gd").quiet(self)
	print("NET CARRIER DROP " + ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _check(condition: bool, message: String) -> void:
	print(("NET OK " if condition else "NET FAIL ") + message)
	ok = ok and condition
