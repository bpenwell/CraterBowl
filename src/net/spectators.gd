extends RefCounted
## Viewer admission is independent of athlete seats and lobby readiness.
## It keeps `lobby.watchers` (#898) at the places taken, so the lobby state can show the count.

const Rate := preload("res://src/net/snapshot_rate.gd")
const CAPACITY := 4
const STREAM := 0   # SnapshotDelta peer id of the viewers' one shared stream: ENet gives no peer id 0

var waiting := {}
var viewing := {}
var _rate := Rate.new(Rate.EVERY_IDLE)   # #891: 15 Hz in every phase, and still every phase change

## Host (#891): the bytes every live viewer gets for the player snapshot `snap`, encoded once for all of
## them, or none this tick. Players get 30 Hz in LIVE; viewers 15 Hz in every phase, still on the tick of
## each phase change (#794): called with every player snapshot, so it sees each one. Viewers send no
## input, so never ack (`deltas` has nothing for STREAM): the bytes are a keyframe with an empty `ack`.
func snapshot(snap: Dictionary, deltas) -> PackedByteArray:
	if viewing.is_empty() or not _rate.due(snap["t"], snap["ph"]):
		return PackedByteArray()
	snap["ack"] = {}
	return deltas.encode(STREAM, snap)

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
