extends RefCounted
## Host-side reconnect state for a football match. Active connections own tickets, and only
## disconnected ones can redeem them. A reservation holds an athlete while the AI plays it.

const Roster := preload("res://src/sim/roster.gd")
const Cosmetics := preload("res://src/sim/cosmetics.gd")

const WINDOW_SECONDS := 120.0
const TOKEN_BYTES := 16
# Keep stat identities separate from ENet's positive 32-bit peer IDs. Delayed stats can
# still refer to the same player after the original connection has gone away.
const FIRST_PLAYER := 1 << 32

var _ctx
var _active := {}                # peer id -> {token, player}
var _reserved := {}              # token -> {player, aid, until, name, look, install}
var _next_player := FIRST_PLAYER

func _init(ctx) -> void:
	_ctx = ctx

func issue(peer_id: int) -> String:
	if _ctx.match_mode == "duel":
		return ""
	if not _active.has(peer_id):
		_active[peer_id] = {"token": _new_token(), "player": _next_player}
		_next_player += 1
	return _active[peer_id]["token"]

## Stat identity for seat owner `peer_id` on athlete `aid`. A reserved seat keeps booking to the
## disconnected player, so plays the bot makes during the gap come back with them on restore.
func stat_player(peer_id: int, aid := -1) -> int:
	if _active.has(peer_id):
		return _active[peer_id]["player"]
	if peer_id == Roster.RESERVED_OWNER:
		for entry in _reserved.values():
			if entry["aid"] == aid:
				return entry["player"]
	return peer_id

func drop(peer_id: int, aid: int, now: float) -> void:
	if not _active.has(peer_id):
		return
	var entry: Dictionary = _active[peer_id]
	_active.erase(peer_id)
	var display_name: String = _ctx.owner_name(aid)
	if _ctx.net.lobby == null:   # no-lobby host: NetSession won't remove the name restore() added
		_ctx.lobby.remove(peer_id)
	var look: Dictionary = _ctx.peer_looks.get(peer_id, {})
	var install: String = _ctx.peer_installs.get(peer_id, "")
	_ctx.peer_looks.erase(peer_id)
	_ctx.peer_installs.erase(peer_id)
	if _ctx.series.is_final() or not _ctx.roster.reserve(peer_id, aid):
		return
	_reserved[entry["token"]] = {"player": entry["player"], "aid": aid, "until": now + WINDOW_SECONDS,
		"name": display_name, "look": look, "install": install}

func in_use(token) -> bool:
	if not valid_token(token):
		return false
	for entry in _active.values():
		if entry["token"] == token:
			return true
	return false

## `install` is the joiner's install id from its hello. The ticket travels in hello and welcome,
## so a reservation that knows the dropped player's install id only opens for that same id.
func restore(peer_id: int, token, now: float, install = "") -> int:
	expire(now)
	if not valid_token(token) or not _reserved.has(token) or _ctx.series.is_final():
		return -1
	var entry: Dictionary = _reserved[token]
	if not Cosmetics.valid_install_id(install):
		install = ""
	if entry["install"] != "" and install != entry["install"]:
		return -1
	if entry["install"] == "":
		entry["install"] = install   # host never learned it (joined mid-match): adopt the returning one
	var aid: int = entry["aid"]
	if not _ctx.roster.restore(peer_id, aid):
		return -1
	_reserved.erase(token)
	_active[peer_id] = {"token": _new_token(), "player": entry["player"]}
	_ctx.lobby.add(peer_id, entry["name"])
	if not entry["look"].is_empty():
		_ctx.peer_looks[peer_id] = entry["look"]
	if entry["install"] != "":
		_ctx.peer_installs[peer_id] = entry["install"]
	return aid

func expire(now: float) -> void:
	for token in _reserved.keys():
		var entry: Dictionary = _reserved[token]
		if now >= entry["until"]:
			_ctx.roster.unreserve(entry["aid"])
			_reserved.erase(token)

func sync_looks() -> void:
	_ctx.sync_looks()

static func valid_token(value) -> bool:
	return value is String and value.length() == TOKEN_BYTES * 2 and value.is_valid_hex_number(false)

static func _new_token() -> String:
	return Crypto.new().generate_random_bytes(TOKEN_BYTES).hex_encode()
