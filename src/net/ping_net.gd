extends RefCounted
## Team pings on the wire (#862): the client's `ping` request and the host's `ping_at` delivery.
## The host checks the target, cools senders down and routes to teammates in
## src/game/components/team_ping.gd; this only moves packets and checks their types.
## Owned by NetSession (`net.team_ping`). Same shape as quick_chat_net.gd (#861).

signal requested(athlete_id: int, target: int, spot: Vector2)   # server: a seated client pinged
signal received(athlete_id: int, target: int, spot: Vector2)    # client: the host delivered a teammate's ping

var _net   # NetSession (untyped: it preloads this file)

func _init(net) -> void:
	_net = net

## target: an athlete id, or -1 for the spot. The request names no sender: the host uses the seat.
func send(target: int, spot: Vector2) -> void:
	if _net.mode == _net.Mode.CLIENT and _net.my_athlete >= 0:
		_net._send(1, {"k": "ping", "t": target, "p": spot}, true)

func send_to(id: int, athlete_id: int, target: int, spot: Vector2) -> void:
	if _net.mode == _net.Mode.SERVER:
		_net._send(id, {"k": "ping_at", "by": athlete_id, "t": target, "p": spot}, true)

func receive(from: int, msg: Dictionary) -> void:
	var target = msg.get("t")
	var spot = msg.get("p")
	if not (target is int and spot is Vector2):
		return
	if msg.get("k") == "ping":
		if _net.mode == _net.Mode.SERVER and _net.peer_athlete.has(from) and _net._action_rate.allow(from, _net._now()):
			requested.emit(_net.peer_athlete[from], target, spot)
		return
	var by = msg.get("by")
	if _net.mode == _net.Mode.CLIENT and from == 1 and _net.my_athlete >= 0 and by is int:
		received.emit(by, target, spot)
