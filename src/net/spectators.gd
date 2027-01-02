extends RefCounted
## Viewer admission is independent of athlete seats and lobby readiness.
## It keeps `lobby.watchers` (#898) at the places taken, so the lobby state can show the count.

const CAPACITY := 4

var waiting := {}
var viewing := {}

func admit(id: int, lobby) -> String:
	if lobby == null or lobby.expected > 0:
		return "Spectators can only join direct-hosted lobbies"
	if count() >= CAPACITY:
		return "Spectator places are full"
	waiting[id] = true
	lobby.watchers = count()
	return ""

func start_waiting() -> Array:
	var starting := waiting.keys()
	viewing.merge(waiting)
	waiting.clear()
	return starting

func has(id: int) -> bool:
	return waiting.has(id) or viewing.has(id)

func count() -> int:
	return waiting.size() + viewing.size()

## Frees `id`'s place; true if it held one.
func remove(id: int, lobby = null) -> bool:
	var held := has(id)
	waiting.erase(id)
	viewing.erase(id)
	if lobby != null:
		lobby.watchers = count()
	return held
