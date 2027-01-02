extends Node
## Headless matchmaking server: queues players, elects a host per match,
## relays the host's invite code to the others.

const MM := preload("res://src/net/matchmaker.gd")
const Wire := preload("res://src/net/wire_check.gd")   # typed reads of peer fields (#696)
const Registry := preload("res://src/net/lobby_registry.gd")
const P := preload("res://src/net/protocol.gd")
const InviteCode := preload("res://src/net/invite_code.gd")
const NP := preload("res://src/sim/new_player.gd")   # the ranked gate (#29)
const DEFAULT_PORT := 24600
## #303: seconds the elected host has to answer `hosting` with its invite code. A healthy host
## answers in the frame it gets the order (`main.gd` builds the lobby synchronously), so the reply
## is one round trip away. 10 s covers a slow world rebuild on weak hardware plus ENet resends on
## a lossy link, and still beats waiting for ENet's own disconnect timeout (5-30 s) on a host that
## died silently. Past it the match is dropped and the others are re-queued.
const HOST_REPLY_TIMEOUT := 10.0
## #55: packets a peer may send per second. A real client sends about one every 3 s (browser `list`
## every 3 s, lobby `register` every 5 s, one `enq`, one `hosting`); why 20: docs/design/matchmaking.md.
const RATE_MAX := 20
const ACCEPT_FLAG := "--accept-versions="   # #222, see accept_versions

var api: SceneMultiplayer
var peer: ENetMultiplayerPeer
var mm := MM.new()
var registry := Registry.new()   # public lobbies for the server browser
var pending := {}   # host peer id -> {"others": [queue entries], "match": Dictionary, "deadline": float}
var protocol_version := P.local_version()   # this build's version: always queued, names refusals (#165)
## #222: older/newer versions also queued during a rollout (`--accept-versions=31,32`). Each version
## is matched only with itself (`matchmaker.gd` groups by `v`), so no match mixes builds.
var accept_versions := accept_flag(OS.get_cmdline_user_args())
var rate := preload("res://src/net/rate_limit.gd").new(RATE_MAX, "MM rate cap")

func start(port: int) -> Error:
	api = SceneMultiplayer.new()
	get_tree().set_multiplayer(api, get_path())
	api.peer_packet.connect(_on_packet)
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_server(port, 64)
	if err != OK:
		return err
	api.multiplayer_peer = peer
	api.peer_disconnected.connect(_on_peer_left)
	print("MM accepts protocol v%d %s" % [protocol_version, str(accept_versions)])
	return OK

## The `--accept-versions=a,b` list (ints only); [] = just this build's version.
static func accept_flag(args: PackedStringArray) -> Array:
	for a in args:
		if a.begins_with(ACCEPT_FLAG):
			return Array(a.trim_prefix(ACCEPT_FLAG).split(",")).filter(func(x): return x.is_valid_int()).map(func(x): return int(x))
	return []

func accepts(v) -> bool:
	return v is int and (v == protocol_version or accept_versions.has(v))

func _on_peer_left(id: int) -> void:
	mm.dequeue(id)
	registry.remove(id)
	if pending.has(id):
		_drop_pending(id, "host disconnected")
	for h in pending:   # a joiner who left is not re-queued if its host fails later
		pending[h]["others"] = pending[h]["others"].filter(func(e): return e["id"] != id)

## #303: the elected host failed (left, went silent, or sent no code). Forget the match and put
## the others back in the queue with their queue time kept, so they re-form first. The failed host
## is not re-queued: if it is still connected and wants a match, its client queues again.
func _drop_pending(host: int, why: String) -> void:
	var others: Array = pending[host]["others"]
	pending.erase(host)
	mm.requeue(others)
	print("MM host %d failed (%s): %d players back in the queue" % [host, why, others.size()])

func _expire_host(host: int) -> void:
	_drop_pending(host, "no invite code in %.0f s" % HOST_REPLY_TIMEOUT)
	_send(host, {"k": "match", "role": "cancel"})

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

func _send(id: int, msg: Dictionary) -> void:
	api.send_bytes(var_to_bytes(msg), id, MultiplayerPeer.TRANSFER_MODE_RELIABLE, 0)

func _on_packet(from: int, bytes: PackedByteArray) -> void:
	if not rate.allow(from, _now()):   # before decoding: a flood costs a counter, not a `list` reply
		return
	var msg = bytes_to_var(bytes)
	if not (msg is Dictionary):
		return
	match msg.get("k", ""):
		"list":
			_send(from, {"k": "lobbies", "list": registry.listing(_now(), Wire.get_int(msg, "v", -1)), "queued": mm.queue.size()})
		"register":
			var info = msg.get("info", {})
			_send(from, {"k": "registered", "ok": info is Dictionary and registry.register(from, info, _now(), Wire.get_int(msg, "v", -1))})
		"unregister":
			registry.remove(from)
		"enq":
			var v = msg.get("v")
			if not accepts(v):   # #165, #222: never match players whose builds can't play together
				var why := P.version_refusal(v, protocol_version)
				_send(from, {"k": "refused", "why": why, "v": protocol_version})
				print("MM refused %d: %s" % [from, why])
				return
			# #29: ranked unlocks at a level or a match count. The menu disables its Ranked button, but the
			# gate is here; a client that sends neither (or too little) is refused with the reason.
			var level := Wire.get_int(msg, "level", 0)
			var games := Wire.get_int(msg, "games", 0)
			if Wire.get_str(msg, "mode") == "competitive" and not NP.ranked_unlocked(level, games):
				var locked := NP.lock_reason(level, games)
				_send(from, {"k": "refused", "why": locked, "v": protocol_version})
				print("MM refused %d: %s" % [from, locked])
				return
			# #696: a mistyped field falls back to its default instead of raising a script error.
			var ok := mm.enqueue(from, Wire.get_str(msg, "mode"), Wire.get_int(msg, "size", 7),
				Wire.get_num(msg, "rating", 1000.0), _now(), Wire.get_str(msg, "name").left(16),
				Wire.get_str(msg, "party").left(12), Wire.get_int(msg, "party_size", 1),
				"chaosball" if Wire.get_str(msg, "game") == "chaosball" else "classic", Wire.get_str(msg, "seat").left(32), v, games)
			_send(from, {"k": "queued", "ok": ok, "n": mm.queue.size()})
			print("MM enqueue %d -> %s (queue %d)" % [from, ok, mm.queue.size()])
		"hosting":
			if not pending.has(from):
				return
			# ENet can deliver a packet before this frame's deadline check in _process.
			if _now() >= pending[from]["deadline"]:
				_expire_host(from)
				return
			var code = msg.get("code", "")
			if not (code is String and InviteCode.is_canonical(code)):   # nothing to join (#303, #55)
				_drop_pending(from, "empty or malformed invite code")
				return
			for o in pending[from]["others"]:
				_send(o["id"], {"k": "match", "role": "join", "code": code})
			print("MM host %d ready with %s -> %d joiners" % [from, code, pending[from]["others"].size()])
			pending.erase(from)

func _process(_dt: float) -> void:
	if api == null:
		return
	var now := _now()
	for host in pending.keys():   # before tick, so the re-queued players can match this frame
		if now >= pending[host]["deadline"]:
			_expire_host(host)
	for m in mm.tick(now):
		var others: Array = m["entries"].filter(func(e): return e["id"] != m["host"])
		pending[m["host"]] = {"others": others, "match": m, "deadline": now + HOST_REPLY_TIMEOUT}
		_send(m["host"], {"k": "match", "role": "host", "mode": m["mode"], "size": m["size"],
			"expected": m["players"].size(), "teams": m["team_names"], "seats": m["team_seats"], "game": m["game"]})
		print("MM formed %s %dv%d: %s (host %d, v%d)" % [m["mode"], m["size"], m["size"], str(m["players"]), m["host"], m["v"]])
