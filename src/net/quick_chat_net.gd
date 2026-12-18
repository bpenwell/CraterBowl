extends RefCounted
## Team quick chat on the wire (#861): the client's `qc` request and the host's `qc_line` delivery.
## The host resolves roles, cools down and routes to teammates in src/game/components/quick_chat.gd;
## this only moves and validates packets. Owned by NetSession (`net.quick_chat`).

signal requested(athlete_id: int, choice: String)   # server: a seated client asked for a callout
signal received(athlete_id: int, preset: String)    # client: the host delivered a teammate's callout

var _net   # NetSession (untyped: it preloads this file)

func _init(net) -> void:
	_net = net

func send(choice: String) -> void:
	if _net.mode == _net.Mode.CLIENT and _net.my_athlete >= 0:
		_net._send(1, {"k": "qc", "q": choice}, true)

func send_line(id: int, athlete_id: int, preset: String) -> void:
	if _net.mode == _net.Mode.SERVER:
		_net._send(id, {"k": "qc_line", "by": athlete_id, "q": preset}, true)

func receive(from: int, msg: Dictionary) -> void:
	if msg.get("k") == "qc":
		var choice = msg.get("q")
		if (_net.mode == _net.Mode.SERVER and _net.peer_athlete.has(from) and choice is String
				and _net._action_rate.allow(from, _net._now())):
			requested.emit(_net.peer_athlete[from], choice)
		return
	var by = msg.get("by")
	var preset = msg.get("q")
	if _net.mode == _net.Mode.CLIENT and from == 1 and _net.my_athlete >= 0 and by is int and preset is String:
		received.emit(by, preset)
