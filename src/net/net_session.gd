extends Node
## ENet transport. Server: assigns athletes to peers, collects inputs/actions,
## broadcasts snapshots + events. Client: sends inputs/actions, receives state.

signal welcomed(athlete_id: int)
signal spectator_started()
signal snapshot_received(snap: Dictionary)
signal event_received(n: String, d: Dictionary)
signal peer_joined(peer_id: int, athlete_id: int)
signal peer_left(peer_id: int, athlete_id: int)
signal lobby_received(state: Dictionary)
signal lobby_changed()
signal refused(reason: String)
signal connection_failed()     # client: the initial connection never reached the host
signal host_lost()             # client: the host went away (quit, crashed, timed out) mid-session
signal host_stalled()          # client: in the match or lobby, nothing from the host for STALL_AFTER s (#86, #175)
signal host_recovered()        # client: the host was heard from again before DROP_AFTER

const P := preload("res://src/net/protocol.gd")
const Spectators := preload("res://src/net/spectators.gd")
const DEFAULT_PORT := 24565
const MAX_PEERS := 13
const INPUT_BUFFER_LIMIT := 6  # 100 ms at the 60 Hz sim rate
const NO_INPUT := {}
const REFUSE_GRACE := 1.0      # s: server drops a refused peer after this (the client normally hangs up first)
const FULL_MATCH_REASON := "Match full: every seat is taken"
# #86 host-silence watchdog (client, in the match). The host sends 30 snapshots/s, so silence
# means trouble long before ENet's own peer timeout (5-30 s, measured 5.8-9.7 s). Decision and
# why: docs/features/online.md "Design decisions".
const STALL_AFTER := 2.0       # s of silence: warn ("Connection to host lost...")
const DROP_AFTER := 4.0        # s of silence: give up -> host_lost (the #17 reconnect grace would go here)
const SILENCE_STEP_MAX := 0.25 # s: one frame counts at most this much, so our own hitch isn't the host's silence
const LOBBY_BEAT := 1.0        # s: host -> lobby heartbeat, so a quiet lobby isn't silence (#175)
const HELLO_TIMEOUT := 5.0      # s: server refuses a peer that never says hello (a pre-#165 build)
# #55: `act` + `lact` a peer may queue per second. A real client sends one per non-echo key press or
# menu click, plus 4 `lact` in one frame on joining; why 30: docs/design/netcode.md "Rate limits".
const ACTION_RATE_MAX := 30
const DUEL_ATHLETES := 3       # a 1v1 Catching world (#698): the QB, the host's catcher, the rival

enum Mode { OFFLINE, SERVER, CLIENT }

var mode: Mode = Mode.OFFLINE
var peer: ENetMultiplayerPeer
var api: SceneMultiplayer
var assign_fn: Callable       # server: func(peer_id) -> athlete_id or -1
var release_fn: Callable      # server: func(peer_id)
var peer_athlete := {}         # server: peer_id -> athlete_id
var spectators := Spectators.new() # server: peers admitted without a seat
var initial_calls: Callable    # server: custom calls for a connection joining live
var watching := false          # client: spectator welcome arrived
var _watch_requested := false   # client: asked to join without a seat
var _input_queues := {}        # server: athlete_id -> pending movement commands
var _input_acks := {}          # server: athlete_id -> last consumed sequence
var actions: Array = []        # server: [[peer_id, athlete_id, action], ...] pending
var my_athlete := -1           # client
var match_size := 7            # server: sent in welcome
var match_mode := "classic"    # server: sent in welcome
var host_size := 7             # client: host's match size from welcome
var host_mode := "classic"     # client: host's ruleset from welcome
var host_athletes := 14        # client: athletes in the host's world (snapshot size)
var lobby_mode := false        # server: joiners wait in the lobby (no athlete) until start
var lobby                      # server: Lobby (set by main)
var lobby_actions: Array = []  # server: [[peer_id, action], ...]
var last_snapshot_tick := -1
var refused_reason := ""       # client: why the host turned us away ("" = not refused)
var host_silence := 0.0        # client: seconds since the last packet from the host (watchdog clock)
var stalled := false           # client: the watchdog is warning (host_stalled sent, not yet recovered)
var _host_gone := false        # client: host_lost already sent (once per session)
var _watch_us := 0             # client: wall clock of the previous watchdog step
var _host_beats := false       # client: heard a lobby heartbeat, so silence counts in the lobby too (#175)
var _beat_t := 0.0             # server: s since the last lobby heartbeat
var version_refused := false   # client: the refusal was a protocol version mismatch (#165)
var protocol_version := P.local_version()   # both: announced (client) / required (server) wire version
var _awaiting_hello := {}      # server: peer_id -> true until its hello arrives (#165)
var _action_rate := preload("res://src/net/rate_limit.gd").new(ACTION_RATE_MAX, "NET action cap")   # server (#55)
var quick_chat := preload("res://src/net/quick_chat_net.gd").new(self)   # team callouts (#861)
var quality := preload("res://src/net/net_quality.gd").new(self)   # ping and loss table (#885)
var team_ping := preload("res://src/net/ping_net.gd").new(self)   # team pings (#862)
var text_chat := preload("res://src/net/text_chat_net.gd").new(self)     # team / all text chat (#863)
var deltas := preload("res://src/net/snapshot_delta.gd").new()   # binary snapshots (#164), deltas against the acked one (#793)
var _routes := {"qc": quick_chat, "qc_line": quick_chat, "ping": team_ping, "ping_at": team_ping, "tc": text_chat, "tc_line": text_chat, "nq": quality}   # packet kind -> helper with receive(from, msg) (#901)

func _ready() -> void:
	api = SceneMultiplayer.new()
	get_tree().set_multiplayer(api, get_path())
	api.peer_packet.connect(_on_packet)

func host(port: int, assign: Callable, release: Callable, allow_spectators := false) -> Error:
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_PEERS + (Spectators.CAPACITY if allow_spectators else 0))
	if err != OK:
		return err
	api.server_relay = false  # clients send to the host, never through it to other clients
	api.multiplayer_peer = peer
	assign_fn = assign
	release_fn = release
	api.peer_connected.connect(_on_peer_connected)
	api.peer_disconnected.connect(_on_peer_disconnected)
	mode = Mode.SERVER
	return OK

func join(address: String, port: int, as_spectator := false) -> Error:
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		return err
	api.server_relay = true  # an older host may send announcements before its version refusal
	api.multiplayer_peer = peer
	host_silence = 0.0
	stalled = false
	_host_gone = false
	_host_beats = false
	if not api.server_disconnected.is_connected(_on_server_disconnected):
		api.server_disconnected.connect(_on_server_disconnected)
	if not api.connection_failed.is_connected(_on_connection_failed):
		api.connection_failed.connect(_on_connection_failed)
	if not api.connected_to_server.is_connected(_say_hello):
		api.connected_to_server.connect(_say_hello)
	_watch_requested = as_spectator
	watching = false
	my_athlete = -1
	last_snapshot_tick = -1
	mode = Mode.CLIENT
	return OK

func _on_connection_failed() -> void:
	if mode == Mode.CLIENT:
		mode = Mode.OFFLINE
		connection_failed.emit()

## Client: the connection to the host dropped. A refused client hung up on purpose
## (and already shows why), so only an unexpected loss counts.
func _on_server_disconnected() -> void:
	if mode == Mode.CLIENT and refused_reason == "":
		_lose_host("disconnected")

func _lose_host(why: String) -> void:
	if _host_gone:
		return
	_host_gone = true
	print("NET host lost (%s)" % why)
	host_lost.emit()

## Client watchdog (#86): armed once we're seated in the match (the host then sends snapshots
## every other tick) or have heard a lobby heartbeat (#175: the host beats every LOBBY_BEAT s
## until the match starts). Wall clock, so time scale doesn't matter; each frame counts at most
## SILENCE_STEP_MAX so a hitch on our side (loading, a debugger) isn't blamed on the host.
func _process(delta: float) -> void:
	if mode == Mode.SERVER:
		_beat_lobby(delta)
	if mode != Mode.CLIENT or (my_athlete < 0 and not watching and not _host_beats) or refused_reason != "" or _host_gone:
		_watch_us = 0
		return
	var now := Time.get_ticks_usec()
	var step := 0.0 if _watch_us == 0 else minf((now - _watch_us) / 1000000.0, SILENCE_STEP_MAX)
	_watch_us = now
	watch_host(step)

## Advance the silence clock by `step` seconds: warn at STALL_AFTER, give up at DROP_AFTER.
## Hearing from the host (any packet) resets it in _heard_host. #17 (reconnect) slots in at the
## DROP_AFTER branch: try to rejoin during a grace window instead of leaving.
func watch_host(step: float) -> void:
	host_silence += step
	if not stalled and host_silence >= STALL_AFTER:
		stalled = true
		print("NET host stalled (%.1fs silent)" % host_silence)
		host_stalled.emit()
	if host_silence >= DROP_AFTER:
		_lose_host("silent %.1fs" % host_silence)
		if peer != null:
			peer.close.call_deferred()   # stop sending into the void; the menu frees us anyway

## Server (#175): a lobby where nothing changes sends nothing, so the host says "hb" to its
## lobby players every LOBBY_BEAT s; from the start on, snapshots keep the watchdog fed.
func _beat_lobby(delta: float) -> void:
	if not (lobby_mode and lobby != null and lobby.phase == lobby.Phase.LOBBY):
		return
	_beat_t += delta
	if _beat_t >= LOBBY_BEAT:
		_beat_t = 0.0
		_send_admitted({"k": "hb"})

func _heard_host() -> void:
	host_silence = 0.0
	if stalled and not _host_gone:
		stalled = false
		print("NET host recovered")
		host_recovered.emit()

func human_athletes() -> Array:
	return peer_athlete.values()

func _send(target: int, msg: Dictionary, reliable: bool) -> void:
	# A peer may be disconnecting before its SceneMultiplayer removal callback runs.
	if target > 1:
		if not _peers().has(target) or peer.get_peer(target).get_state() != ENetPacketPeer.STATE_CONNECTED:
			return
	var m := MultiplayerPeer.TRANSFER_MODE_RELIABLE if reliable else MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED
	var bytes: PackedByteArray = msg["raw"] if msg.has("raw") else deltas.encode(target, msg) if msg.get("k") == "snap" else var_to_bytes(msg)   # raw: viewers' shared bytes (#891)
	api.send_bytes(bytes, target, m, 0 if reliable else 1)

## Client: the first message on a new connection announces our protocol version (#165).
func _say_hello() -> void:
	if mode == Mode.CLIENT:
		var hello := P.hello(protocol_version)
		if _watch_requested:
			hello["watch"] = true
		_send(1, hello, true)

# ---- server ----
## A new peer gets nothing until its hello proves a matching protocol version (#165).
## Builds from before the handshake never send one and are refused after HELLO_TIMEOUT.
func _on_peer_connected(id: int) -> void:
	_awaiting_hello[id] = true
	if is_inside_tree():
		get_tree().create_timer(HELLO_TIMEOUT).timeout.connect(func():
			if mode == Mode.SERVER and _awaiting_hello.has(id):
				_on_hello(id, {}))

func _on_hello(id: int, msg: Dictionary) -> void:
	if not _awaiting_hello.has(id):
		return   # one hello per connection
	_awaiting_hello.erase(id)
	var why := P.version_refusal(msg.get("v"), protocol_version)
	if why != "":
		print("NET peer %d build %s: protocol v%s, need v%d" % [id, str(msg.get("build", "?")).left(32), str(msg.get("v", "?")).left(8), protocol_version])
		refuse(id, why, true)
		return
	var watch = msg.get("watch", false)
	if not watch is bool:
		refuse(id, "Invalid spectator request")
	elif watch:
		var reason := spectators.admit(id, lobby if lobby_mode else null)
		if reason == "":
			lobby_changed.emit()
		else:
			refuse(id, reason)
	else:
		_admit(id)

func _admit(id: int) -> void:
	if lobby_mode and lobby != null and lobby.phase == lobby.Phase.LOBBY:
		if lobby.is_full():
			refuse(id, lobby.full_reason())
			return
		lobby.add(id)
		lobby_changed.emit()
		return
	var aid: int = assign_fn.call(id)
	if aid < 0:
		refuse(id, FULL_MATCH_REASON)
		return
	set_assignment(id, aid)
	_send_initial_calls(id)
	peer_joined.emit(id, aid)

## Server: tell a peer why it can't join, then drop it. ENet's disconnect discards queued
## packets, so the drop waits REFUSE_GRACE (the client hangs up itself on receipt).
func refuse(id: int, reason: String, version_mismatch := false) -> void:
	print("NET refused peer %d: %s" % [id, reason])
	var msg := {"k": "refused", "why": reason}
	if version_mismatch:
		msg["v"] = protocol_version
	_send(id, msg, true)
	if not is_inside_tree():
		return
	get_tree().create_timer(REFUSE_GRACE).timeout.connect(func():
		if mode == Mode.SERVER and api.get_peers().has(id):
			peer.disconnect_peer(id))

## Server: (re)assign a peer to an athlete and tell them.
func set_assignment(id: int, aid: int) -> void:
	if peer_athlete.has(id):
		_clear_inputs(peer_athlete[id])
	peer_athlete[id] = aid
	_send(id, {"k": "welcome", "aid": aid, "size": match_size, "mode": match_mode, "v": protocol_version}, true)

## Server (#695 Shuffle rematch): move peers onto new athletes (`moves`: old athlete -> new) without
## a `welcome`; the `rematch` event tells each client, and its input seq carries on, so its ack moves
## with it. Every athlete involved drops its queue first, so nobody inherits another peer's seq.
func move_athletes(moves: Dictionary) -> void:
	var acks := {}   # new athlete -> its mover's last consumed seq
	for id in peer_athlete:
		var aid: int = peer_athlete[id]
		if moves.has(aid):
			if _input_acks.has(aid):
				acks[moves[aid]] = _input_acks[aid]
			peer_athlete[id] = moves[aid]
	for aid in moves.keys() + moves.values():
		_clear_inputs(aid)
	_input_acks.merge(acks, true)

## Server: one reliable event for one peer (#513: catching up a peer seated mid-match).
func send_event(id: int, n: String, d: Dictionary) -> void:
	if mode == Mode.SERVER:
		_send(id, {"k": "ev", "n": n, "d": d}, true)

func _send_initial_calls(id: int) -> void:
	if initial_calls.is_valid():
		send_event(id, "custom_call", initial_calls.call())

func _on_peer_disconnected(id: int) -> void:
	_awaiting_hello.erase(id)
	if spectators.remove(id, lobby): lobby_changed.emit()   # #898: every lobby shows the freed viewer place
	if lobby != null and lobby.players.has(id):
		lobby.remove(id)
		lobby_changed.emit()
	if peer_athlete.has(id):
		var aid: int = peer_athlete[id]
		peer_athlete.erase(id)
		_clear_inputs(aid)
		release_fn.call(id)
		peer_left.emit(id, aid)

func _clear_inputs(aid: int) -> void:
	_input_queues.erase(aid)
	_input_acks.erase(aid)

func _queue_input(aid: int, input: Dictionary) -> void:
	if input.is_empty():
		return
	if not _input_queues.has(aid):
		_input_queues[aid] = []
	var pending: Array = _input_queues[aid]
	var latest: int = _input_acks.get(aid, -1) if pending.is_empty() else pending.back()["seq"]
	if input["seq"] <= latest:
		return
	if pending.size() == INPUT_BUFFER_LIMIT:
		pending.pop_front()
	pending.append(input)

## Server: consume at most one movement command per remote athlete per sim tick.
func take_input(aid: int) -> Dictionary:
	if not _input_queues.has(aid):
		return NO_INPUT
	var pending: Array = _input_queues[aid]
	if pending.is_empty():
		return NO_INPUT
	var input: Dictionary = pending.pop_front()
	_input_acks[aid] = input["seq"]
	return input

## Server: athlete_id -> last consumed input seq (for client reconciliation).
func acks() -> Dictionary:
	return _input_acks.duplicate()

## Each seated peer gets the snapshot with only its own input ack: an ack for every client grew
## the shared packet 16 bytes per client, past ENet's MTU in a full 7v7 (#645). Viewers share one (#891).
func broadcast_snapshot(snap: Dictionary) -> void:
	if mode != Mode.SERVER:
		return
	for id in peer_athlete:
		var aid: int = peer_athlete[id]
		snap["ack"] = {aid: _input_acks[aid]} if _input_acks.has(aid) else {}
		_send(id, snap, false)
	var viewers := {"k": "snap", "raw": spectators.snapshot(snap, deltas)}   # 15 Hz, every phase change, one encode (#891)
	for id in spectators.viewing if not viewers["raw"].is_empty() else {}:
		_send(id, viewers, false)

func broadcast_event(n: String, d: Dictionary) -> void:
	if mode == Mode.SERVER and (not peer_athlete.is_empty() or not spectators.viewing.is_empty()):
		_send_admitted({"k": "ev", "n": n, "d": d})

func broadcast_lobby(state: Dictionary) -> void:
	if mode != Mode.SERVER:
		return
	_send_admitted({"k": "lobby", "s": state, "v": protocol_version})
	if lobby != null and lobby.phase == lobby.Phase.IN_GAME:
		for id in spectators.start_waiting():
			_send(id, {"k": "welcome", "watch": true, "aid": -1, "size": match_size, "mode": match_mode, "v": protocol_version}, true)
			_send_initial_calls(id)

## Server, reliable: one send per admitted player or spectator (#667, #675).
## A peer still awaiting its hello or being refused is in neither, so it hears nothing before it is let in.
func _send_admitted(msg: Dictionary) -> void:
	for id in _peers():
		if peer_athlete.has(id) or spectators.has(id) or (lobby != null and lobby.players.has(id)):
			_send(id, msg, true)

func _peers() -> PackedInt32Array:   # connected peer ids (tests fake this, as they fake _send)
	return api.get_peers()

func _now() -> float:   # s, for the action cap (tests fake it)
	return Time.get_ticks_msec() / 1000.0

func take_lobby_actions() -> Array:
	var out := lobby_actions
	lobby_actions = []
	return out

func send_lobby_action(action: Dictionary) -> void:
	if mode == Mode.CLIENT and not _watch_requested:
		_send(1, {"k": "lact", "act": action}, true)

func take_actions() -> Array:
	var out := actions
	actions = []
	return out

# ---- client ----
func send_input(dir: Vector2, sprint: bool, seq: int = 0, block := false, low := false, reach := false) -> void:
	if mode == Mode.CLIENT and my_athlete >= 0:
		_send(1, deltas.stamp(P.input_packet(dir, sprint, seq, block, low, reach), last_snapshot_tick), false)

func send_action(action: Dictionary) -> void:
	if mode == Mode.CLIENT and my_athlete >= 0:
		_send(1, {"k": "act", "act": action}, true)

## Client: the host turned us away (a `refused` packet, or a welcome on another version): hang up.
func _refused_by_host(reason: String, version_mismatch: bool) -> void:
	refused_reason = reason
	version_refused = version_mismatch
	print("NET refused by host: %s" % refused_reason)
	refused.emit(refused_reason)
	peer.close.call_deferred()

## Client (#224, #317): a pre-#165 host never checked our hello, so check the `v` on its first
## `lobby` or `welcome`. A missing or different version hangs up like a version refusal.
func _host_version_ok(msg: Dictionary) -> bool:
	var why := P.host_version_refusal(msg.get("v"), protocol_version)
	if why != "":
		_refused_by_host(why, true)
	return why == ""

# ---- both ----
func _on_packet(from: int, bytes: PackedByteArray) -> void:
	# A binary snapshot (keyframe or delta) starts with its format byte; anything else is a var_to_bytes Dictionary.
	var msg = deltas.decode(bytes) if deltas.is_snapshot(bytes) else bytes_to_var(bytes)   # never decodes objects
	if not (msg is Dictionary):
		return
	if mode == Mode.CLIENT and refused_reason != "":
		return   # turned away: ignore anything still in flight
	if mode == Mode.CLIENT and from == 1:
		_heard_host()
	match msg.get("k", ""):
		"hello":
			if mode == Mode.SERVER:
				_on_hello(from, msg)
		"refused":
			if mode == Mode.CLIENT and from == 1:
				var why = msg.get("why", "")
				_refused_by_host(str(why).left(120) if why is String and why != "" else "The host refused the connection", msg.has("v"))
		"in":
			if mode == Mode.SERVER and peer_athlete.has(from):
				_queue_input(peer_athlete[from], P.sanitize_input(msg))
				deltas.ack(from, msg.get("sa"))
		"act":
			if (mode == Mode.SERVER and peer_athlete.has(from) and P.is_action(msg.get("act"))
					and _action_rate.allow(from, _now())):
				actions.append([from, peer_athlete[from], msg["act"]])
		"lact":
			# Drained only while the lobby is open (main._step_lobby), so later ones would pile up (#55).
			if (mode == Mode.SERVER and lobby != null and lobby.phase == lobby.Phase.LOBBY and lobby.players.has(from)
					and msg.get("act") is Dictionary and _action_rate.allow(from, _now())):
				lobby_actions.append([from, msg["act"]])
		"hb":
			if mode == Mode.CLIENT and from == 1:
				_host_beats = true
		"lobby":
			if mode == Mode.CLIENT and from == 1 and msg.get("s") is Dictionary and _host_version_ok(msg):
				lobby_received.emit(msg["s"])
		"welcome":
			if mode == Mode.CLIENT and from == 1 and _host_version_ok(msg):
				var size = msg.get("size", 7)
				var rules = msg.get("mode", "classic")
				var aid = msg.get("aid")
				var watch = msg.get("watch", false)
				if not (watch is bool and watch == _watch_requested):
					return
				if not (size is int and size in [3, 5, 7]):
					return
				if not (rules is String and rules in ["classic", "chaosball", "duel"]):
					return
				# Chaosball always creates a 3v3 world, independently of the supplied size.
				var team_size: int = 3 if rules == "chaosball" else size
				# 1v1 Catching (#698, src/sim/catch_duel.gd): the QB and the two catchers.
				var athletes: int = DUEL_ATHLETES if rules == "duel" else team_size * 2
				if not (aid is int and (aid == -1 if watch else aid >= 0 and aid < athletes)):
					return
				host_size = team_size
				host_athletes = athletes
				host_mode = rules
				my_athlete = aid
				watching = watch
				if watching:
					spectator_started.emit()
				else:
					welcomed.emit(my_athlete)
		"snap":
			var tick = msg.get("t")
			if (mode == Mode.CLIENT and from == 1 and (not _watch_requested or watching)
					and tick is int and tick > last_snapshot_tick
					and P.valid_snapshot(msg, host_athletes)):
				last_snapshot_tick = deltas.keep(tick)   # and its frame, a baseline for deltas
				snapshot_received.emit(msg)
		"ev":
			if mode == Mode.CLIENT and from == 1 and (not _watch_requested or watching):
				event_received.emit(str(msg.get("n", "")), msg.get("d", {}) if msg.get("d") is Dictionary else {})
		_ when _routes.has(msg.get("k")): _routes[msg.get("k")].receive(from, msg)   # each helper checks its own packets
