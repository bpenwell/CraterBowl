extends SceneTree
## Two-client smoke matchmaker (#810). Hold matching until both independent clients are queued.
## The solo menu flow uses the normal server and checks the five-second fallback separately.

class PairedServer extends "res://src/net/mm_server.gd":
	var waiting_for_pair := true

	func _process(delta: float) -> void:
		if waiting_for_pair:
			if mm.queue.size() < 2:
				return
			waiting_for_pair = false
		super._process(delta)

func _initialize() -> void:
	_start.call_deferred()

func _start() -> void:
	var port := 0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--port="):
			port = int(arg.trim_prefix("--port="))
	if port <= 0 or port > 65535:
		printerr("MM COOP TEST FAIL: supply a valid --port")
		quit(1)
		return
	var server := PairedServer.new()
	root.add_child(server)
	var err := server.start(port)
	# The --matchmaker line, error too: listen (scripts/wait_lib.sh) retries a taken port (#941).
	print("MM server on %d: %s" % [port, error_string(err)])
	if err != OK:
		quit(1)
