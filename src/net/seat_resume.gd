extends RefCounted
## Host-side reconnect state for a football match. Active connections own tickets, and only
## disconnected ones can redeem them. A reservation holds an athlete while the AI plays it.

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

func stat_player(peer_id: int) -> int:
	return _active[peer_id]["player"] if _active.has(peer_id) else peer_id

func drop(peer_id: int, aid: int, now: float) -> void:
	if not _active.has(peer_id):
		return
	var entry: Dictionary = _active[peer_id]
	_active.erase(peer_id)
	var display_name: String = _ctx.owner_name(aid)
	if _ctx.net.lobby == null:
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

func restore(peer_id: int, token, now: float) -> int:
	expire(now)
	if not valid_token(token) or not _reserved.has(token) or _ctx.series.is_final():
		return -1
	var entry: Dictionary = _reserved[token]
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
