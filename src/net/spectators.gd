extends RefCounted
## Viewer admission is independent of athlete seats and lobby readiness.

const CAPACITY := 4

var waiting := {}
var viewing := {}

func admit(id: int, lobby) -> String:
	if lobby == null or lobby.expected > 0:
		return "Spectators can only join direct-hosted lobbies"
	if waiting.size() + viewing.size() >= CAPACITY:
		return "Spectator places are full"
	waiting[id] = true
	return ""

func start_waiting() -> Array:
	var starting := waiting.keys()
	viewing.merge(waiting)
	waiting.clear()
	return starting

func has(id: int) -> bool:
	return waiting.has(id) or viewing.has(id)

func remove(id: int) -> void:
	waiting.erase(id)
	viewing.erase(id)
