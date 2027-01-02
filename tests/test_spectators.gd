extends "res://tests/test_case.gd"
## #867: a viewer occupies a separate place and the welcome never grants an athlete.
## #891: viewers share one snapshot encode per tick at 15 Hz, and still get every phase change.

const Lobby := preload("res://src/net/lobby.gd")
const NetSession := preload("res://src/net/net_session.gd")
const Spectators := preload("res://src/net/spectators.gd")
const Protocol := preload("res://src/net/protocol.gd")
const SnapshotRate := preload("res://src/net/snapshot_rate.gd")
const SnapshotDelta := preload("res://src/net/snapshot_delta.gd")
const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")

class RecordingClient extends NetSession:
	var packets := []

	func _send(_target: int, msg: Dictionary, _reliable: bool) -> void:
		packets.append(msg)

class CountingDelta extends SnapshotDelta:
	var encodes := []   # [peer id, tick] per encode

	func encode(peer_id: int, snap: Dictionary) -> PackedByteArray:
		encodes.append([peer_id, snap["t"]])
		return super(peer_id, snap)

class RecordingHost extends NetSession:
	var sent := []   # [target, tick or the viewers' bytes] per snapshot send

	func _send(target: int, msg: Dictionary, _reliable: bool) -> void:
		sent.append([target, msg["raw"] if msg.has("raw") else msg["t"]])

func test_direct_lobby_has_four_viewer_places_across_start() -> void:
	var lobby := Lobby.new()
	var viewers := Spectators.new()
	for id in range(2, 6):
		assert_eq(viewers.admit(id, lobby), "")
	assert_eq(viewers.start_waiting(), [2, 3, 4, 5])
	assert_eq(viewers.start_waiting(), [], "a refresh does not welcome viewers again")
	assert_eq(viewers.admit(6, lobby), "Spectator places are full")
	viewers.remove(3)
	assert_true(not viewers.has(3), "disconnect frees the place")
	assert_eq(viewers.admit(6, lobby), "")
	assert_eq(viewers.start_waiting(), [6])
	assert_true(lobby.players.is_empty(), "viewer admission never touches lobby player slots")

func test_matchmade_and_lobbyless_sessions_refuse_viewers() -> void:
	var lobby := Lobby.new()
	lobby.expected = 2
	var viewers := Spectators.new()
	assert_true(viewers.admit(2, lobby).contains("direct-hosted"))
	assert_true(viewers.admit(2, null).contains("direct-hosted"))
	assert_true(not viewers.has(2), "a refused peer is never admitted to the spectator feed")

func test_spectator_welcome_requires_no_athlete_and_blocks_client_input() -> void:
	var client := RecordingClient.new()
	client.mode = NetSession.Mode.CLIENT
	var packet := {"k": "welcome", "watch": true, "aid": -1, "size": 5, "mode": "classic", "v": Protocol.VERSION}
	client._on_packet(1, var_to_bytes(packet))
	assert_true(not client.watching, "a player join never falls back to viewer")
	client._watch_requested = true
	packet["aid"] = 3
	client._on_packet(1, var_to_bytes(packet))
	assert_true(not client.watching, "a viewer welcome cannot assign an athlete")
	packet["aid"] = -1
	client._on_packet(1, var_to_bytes(packet))
	assert_true(client.watching)
	assert_eq(client.my_athlete, -1)
	assert_eq(client.host_athletes, 10)
	client.send_input(Vector2.RIGHT, true)
	client.send_action({"a": "snap"})
	client.send_lobby_action({"a": "ready"})
	assert_eq(client.packets, [], "a viewer produces no player packets")
	client.free()

## #891: four viewers and two seats over a pre-snap, a play and a dead ball, the phases changing on
## ticks no 15 Hz slot holds. Players keep 30 Hz in LIVE; the viewers get 15 Hz in every phase plus the
## tick of each phase change, one encode per such tick for all four, the same bytes each. A viewer
## client (NetSession._on_packet) applies every one as a keyframe of the host's frame for that tick.
func test_viewers_share_one_encode_at_15_hz_and_every_phase_change() -> void:
	var w := World.new()
	w.set_ruleset("classic")
	Roster.new().build(w, 7)
	var m := Match.new(w)
	m.start_match(1234)
	var host := RecordingHost.new()
	host.mode = NetSession.Mode.SERVER
	host.deltas = CountingDelta.new()
	host.peer_athlete = {2: 0, 3: 7}
	for id in [10, 11, 12, 13]:
		host.spectators.viewing[id] = true
	var viewer := RecordingClient.new()
	viewer.mode = NetSession.Mode.CLIENT
	viewer._watch_requested = true
	viewer.watching = true
	var applied := []
	viewer.snapshot_received.connect(func(s): applied.append(s["t"]))
	var rate := SnapshotRate.new()   # main's: what reaches broadcast_snapshot
	var seated := []
	for t in range(1, 41):
		w.phase = World.Phase.PRESNAP if t < 11 else World.Phase.LIVE if t < 27 else World.Phase.DEAD
		if not rate.due(t, w.phase):
			continue
		host.sent.clear()
		host.broadcast_snapshot(Protocol.encode_snapshot(m, t))
		seated.append(host.sent[0][1])
		var to_viewers := host.sent.slice(2)
		if to_viewers.is_empty():
			continue
		assert_eq(to_viewers.map(func(s): return s[0]), [10, 11, 12, 13], "tick %d: every viewer, once" % t)
		assert_true(to_viewers.all(func(s): return s[1] == to_viewers[0][1]), "tick %d: the same bytes" % t)
		viewer._on_packet(1, to_viewers[0][1])
		assert_eq(viewer.deltas._read, [], "tick %d: the viewer kept the frame" % t)
		assert_eq(viewer.deltas._got.get(t), host.deltas._sent.get(t), "tick %d: the host's frame, exactly" % t)
	assert_eq(seated, [1, 4, 8, 11, 12, 14, 16, 18, 20, 22, 24, 26, 27, 28, 32, 36, 40], "players: 30 Hz LIVE, 15 Hz otherwise")
	var viewer_ticks := [1, 4, 8, 11, 12, 16, 20, 24, 27, 28, 32, 36, 40]
	assert_eq(applied, viewer_ticks, "viewers: 15 Hz in every phase, and each phase change (1, 11, 27) on its tick")
	assert_eq(host.deltas.encodes, viewer_ticks.map(func(t): return [Spectators.STREAM, t]), "one encode per viewer tick, for all four")
	assert_eq(viewer.last_snapshot_tick, 40, "the viewer is on the host's last tick")
	host.free()
	viewer.free()
