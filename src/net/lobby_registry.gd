extends RefCounted
## Public lobby registry for the server browser (matchmaker side). Pure.
## Hosts register/refresh their open lobby; entries expire if not refreshed.

const TTL := 20.0          # seconds without a refresh before a lobby disappears
const MAX_LISTED := 50
const Wire := preload("res://src/net/wire_check.gd")

var lobbies := {}          # host key (peer id) -> entry

## info: {code, name, size, mode, players, max, in_game}, straight off the wire: every field is
## read typed (#696). Returns false if malformed; a mistyped optional field gets its default.
## v: the host's protocol version (#222), -1 = a host that sent none.
func register(key, info: Dictionary, now: float, v: int = -1) -> bool:
	var code := Wire.get_str(info, "code")
	var size := Wire.get_int(info, "size")
	if code.length() < 7 or code.length() > 32 or not [3, 5, 7].has(size):
		return false
	var mode := Wire.get_str(info, "mode", "classic")
	var duel := mode == "duel"
	var capacity := 2 if duel else size * 2
	lobbies[key] = {
		"code": code,
		"name": Wire.get_str(info, "name", "Match").strip_edges().left(24),
		"size": size,
		"mode": mode if mode in ["classic", "chaosball", "duel"] else "classic",
		"players": clampi(Wire.get_int(info, "players", 1), 0, capacity if duel else 14),
		"max": capacity,
		"in_game": Wire.get_flag(info, "in_game"),
		"v": v,
		"seen": now,
	}
	return true

func remove(key) -> void:
	lobbies.erase(key)

func expire(now: float) -> void:
	for k in lobbies.keys():
		if now - float(lobbies[k]["seen"]) > TTL:
			lobbies.erase(k)

## Open lobbies first, then fuller ones (more fun), then newest. #222: a client that sent its
## version `v` doesn't see lobbies of another version; -1 on either side (a build from before #222)
## hides nothing, as before.
func listing(now: float, v: int = -1) -> Array:
	expire(now)
	var rows := []
	for k in lobbies:
		var lv: int = lobbies[k]["v"]
		if v != -1 and lv != -1 and lv != v:
			continue
		var e: Dictionary = lobbies[k].duplicate()
		e.erase("seen")
		rows.append(e)
	rows.sort_custom(func(a, b):
		if a["in_game"] != b["in_game"]:
			return not a["in_game"]
		var fa: bool = a["players"] < a["max"]
		var fb: bool = b["players"] < b["max"]
		if fa != fb:
			return fa
		return a["players"] > b["players"])
	return rows.slice(0, MAX_LISTED)
