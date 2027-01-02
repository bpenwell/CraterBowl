extends "res://tests/test_case.gd"
## #793: delta snapshots (src/net/snapshot_delta.gd over src/net/snapshot_codec.gd). The host picks each
## peer's baseline from its client's ack; the client, a real NetSession fed through `_on_packet`, rebuilds
## the host's exact frame or drops the packet. A lost, reordered or unknown-baseline delta never applies
## against the wrong baseline, and the keyframe rules hold: no ack yet, baseline out of the ring, every
## KEYFRAME_EVERY ticks, on request, another athlete count.

const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const AI := preload("res://src/sim/ai.gd")
const P := preload("res://src/net/protocol.gd")
const Codec := preload("res://src/net/snapshot_codec.gd")
const Delta := preload("res://src/net/snapshot_delta.gd")
const NetSession := preload("res://src/net/net_session.gd")
const T := preload("res://src/sim/tuning.gd")
const PEER := 2

## A bot game's snapshots, one every other tick as the host sends them in LIVE (ticks 2, 4, ...), from
## the kickoff or (`live`) from the first live play on, where everyone moves between two snapshots.
func _snaps(count: int, size := 7, first_tick := 0, live := false) -> Array:
	var w := World.new()
	w.set_ruleset("classic")
	Roster.new().build(w, size)
	var m := Match.new(w)
	m.start_match(1234)
	var ai := AI.new()
	var out := []
	var i := 0
	while out.size() < count:
		m.tick(Tick.DT)
		ai.presnap_tick(w, [], Tick.DT, m.downs.down, m.downs.distance(), T.AI_SNAP_DELAY)
		w.step(ai.think(w, []), Tick.DT)
		i += 1
		if i % 2 == 0 and (not live or w.phase == World.Phase.LIVE):
			out.append(P.encode_snapshot(m, first_tick + i, {0: i}))
	return out

func _client(athletes := 14) -> NetSession:
	var c := NetSession.new()
	c.mode = NetSession.Mode.CLIENT
	c.host_athletes = athletes
	return c

## What the client's next input packet tells the host.
func _ack(host: Delta, c: NetSession) -> void:
	host.ack(PEER, c.deltas.stamp({}, c.last_snapshot_tick).get("sa"))

## Lossless, acks a 100 ms round trip late (three 30 Hz sends): after the first keyframes nearly every
## snapshot is a delta on the one the client acked, and the client's copy of every tick is the host's
## frame, exactly (so is its Dictionary, which NetSession validated and applied).
func test_client_rebuilds_the_hosts_frames() -> void:
	var host := Delta.new()
	var c := _client()
	var deltas := 0
	var acks := []   # "sa" values on their way to the host
	for s in _snaps(300):
		var bytes := host.encode(PEER, s)
		deltas += int(bytes[0] == Codec.DELTA)
		c._on_packet(1, bytes)
		assert_eq(c.last_snapshot_tick, s["t"], "tick %d applied" % s["t"])
		assert_eq(c.deltas._got.get(s["t"]), host._sent[s["t"]], "tick %d is the host's frame" % s["t"])
		acks.append(c.deltas.stamp({}, c.last_snapshot_tick).get("sa"))
		if acks.size() > 3:
			host.ack(PEER, acks.pop_front())
	# keyframes at ticks 2-8 (no ack back yet), then every KEYFRAME_EVERY (120) ticks: 128, 248, 368, 488
	assert_eq(deltas, 292, "deltas once the first ack is back")
	c.free()

## A lost delta costs only its own tick; a reordered one meets NetSession's tick rule. Either way each
## decodes against the baseline it names, to the host's frame of its own tick.
func test_lost_and_reordered_deltas_keep_their_baseline() -> void:
	var host := Delta.new()
	var c := _client()
	var snaps := _snaps(8, 7, 0, true)
	var t := snaps.map(func(s): return s["t"])
	c._on_packet(1, host.encode(PEER, snaps[0]))
	_ack(host, c)
	var lost := host.encode(PEER, snaps[1])   # never arrives; the client keeps acking t[0]
	var after := host.encode(PEER, snaps[2])
	assert_eq([Codec.base_tick(lost), Codec.base_tick(after)], [t[0], t[0]], "both on the acked tick")
	c._on_packet(1, after)
	assert_eq(c.last_snapshot_tick, t[2], "the delta after a lost one applies")
	assert_eq(c.deltas._got[t[2]], host._sent[t[2]], "to the host's frame")
	_ack(host, c)
	var d3 := host.encode(PEER, snaps[3])
	var d4 := host.encode(PEER, snaps[4])
	assert_eq([Codec.base_tick(d3), Codec.base_tick(d4)], [t[2], t[2]], "on the new ack")
	c._on_packet(1, d4)
	c._on_packet(1, d3)   # late: older than the last applied tick
	assert_eq(c.last_snapshot_tick, t[4], "a late delta never rolls the client back")
	assert_eq(c.deltas._got[t[4]], host._sent[t[4]], "the newer one is the host's frame")
	assert_true(not c.deltas._got.has(t[3]), "the late one is not kept as a baseline")
	c.deltas.decode(lost)   # had the lost one turned up after all: still its own tick's frame, on t[0]
	assert_eq(c.deltas._read[1], host._sent[t[1]], "a stray delta decodes on the baseline it names")
	c.free()

## A delta on a tick the client never applied is dropped, and its next input asks for a keyframe.
func test_unknown_baseline_asks_for_a_keyframe() -> void:
	var host := Delta.new()
	var c := _client()
	var snaps := _snaps(6, 7, 0, true)
	for i in 3:
		host.encode(PEER, snaps[i])   # lost on the way
	host.ack(PEER, snaps[1]["t"])   # a stale ack (say, the peer id's earlier connection)
	var d := host.encode(PEER, snaps[3])
	assert_eq(d[0], Codec.DELTA, "the host trusts the ack")
	c._on_packet(1, d)
	assert_eq(c.last_snapshot_tick, -1, "nothing applied: the client has no frame for that tick")
	assert_true(c.deltas._got.is_empty(), "and keeps none")
	var packet := c.deltas.stamp({}, c.last_snapshot_tick)
	assert_eq(packet.get("sa"), -1, "its input asks for a keyframe")
	assert_eq(c.deltas.stamp({}, c.last_snapshot_tick).get("sa"), -1, "on every packet until one lands")
	host.ack(PEER, packet["sa"])
	var k := host.encode(PEER, snaps[4])
	assert_eq(k[0], Codec.FORMAT, "the host answers with a keyframe")
	c._on_packet(1, k)
	assert_eq(c.last_snapshot_tick, snaps[4]["t"], "which applies")
	assert_eq(c.deltas.stamp({}, c.last_snapshot_tick).get("sa"), snaps[4]["t"], "and is acked")
	assert_eq(c.deltas.stamp({}, c.last_snapshot_tick).get("sa"), null, "once: the ack rides only when it changes")
	c.free()

func test_keyframe_rules() -> void:
	var host := Delta.new()
	var snaps := _snaps(Delta.RING + 70)
	var kind := func(peer: int, s: Dictionary) -> String:
		return "key" if host.encode(peer, s)[0] == Codec.FORMAT else "delta"
	assert_eq(kind.call(PEER, snaps[0]), "key", "no ack yet: keyframe")
	host.ack(PEER, snaps[0]["t"])
	for i in range(1, Delta.RING):
		assert_eq(kind.call(PEER, snaps[i]), "delta", "snapshot %d: its baseline is still in the ring" % i)
	assert_eq(kind.call(PEER, snaps[Delta.RING]), "key", "the acked tick left the ring: keyframe")
	var key_t: int = snaps[Delta.RING]["t"]
	var last: Dictionary = {}
	for i in range(Delta.RING + 1, snaps.size()):
		host.ack(PEER, snaps[i - 1]["t"])
		last = snaps[i]
		if kind.call(PEER, last) == "key":
			break
	assert_eq(last["t"], key_t + Delta.KEYFRAME_EVERY, "a keyframe every KEYFRAME_EVERY ticks, acks or not")
	assert_eq(kind.call(9, last), "key", "a peer that never acks (a spectator) gets keyframes")
	# a tick's frame is fixed at its first send, so no later delta can name a baseline the client never saw
	var changed: Dictionary = last.duplicate(true)
	changed["s"] = PackedInt32Array([99, 99])
	assert_eq(Codec.read(host.encode(9, changed))[1], Codec.quantize(last), "a re-send of tick %d is its first frame" % last["t"])
	# a new match with another athlete count
	host.ack(PEER, last["t"])
	assert_eq(kind.call(PEER, _snaps(1, 5, last["t"])[0]), "key", "a baseline of another size: keyframe")
