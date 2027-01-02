extends RefCounted
## Delta snapshots (#793, #164 phase 2). The host sends each seated peer only what changed since the
## newest snapshot its client applied, which the client reports as "sa" on its input packet. Both sides
## keep the frames (SnapshotCodec.quantize) of their last RING snapshots by tick, so a delta names its
## baseline tick and the client rebuilds the full snapshot from its own copy of exactly that frame.
## A keyframe goes out instead with no ack yet (a new peer, spectators: they send no input), when the
## acked tick left the ring, every KEYFRAME_EVERY ticks, and when the client asks ("sa" = -1: it got a
## delta on a baseline it doesn't have). Rules and numbers: docs/design/netcode.md "Delta snapshots".

const Codec := preload("res://src/net/snapshot_codec.gd")
## Frames kept on each side. The client can always find the host's baseline: a delta's baseline is in the
## host's last RING sends, and the client applied at most RING - 1 of those since. 1 s at 30 Hz.
const RING := 32
const KEYFRAME_EVERY := 120   # ticks (2 s): a full snapshot now and then, whatever the acks say
const MAX_BACK := 255         # a delta's baseline is at most this many ticks back (one byte)

# host
var _sent := {}      # tick -> frame the host sent then (one per tick, the same for every peer), oldest first
var _acked := {}     # peer id -> newest tick its client applied. ponytail: gone peers keep their entry (a few
var _key_at := {}    # peer id -> tick of its last keyframe     bytes); a reused id asks for a keyframe
# client
var _got := {}       # tick -> frame of a snapshot this client applied, oldest first
var _read := []      # [tick, frame, acks] of the packet decode just read, kept once NetSession accepts it
var need_key := false   # a delta arrived on a baseline we don't have: "sa" asks for a keyframe until one lands
var _stamped := -2   # the last "sa" sent

## Host: the wire bytes of `snap` for `peer_id`. A tick's frame is fixed at its first send, so whatever
## goes out for tick t, keyframe or delta, is built from the one frame a later delta may name as baseline.
func encode(peer_id: int, snap: Dictionary) -> PackedByteArray:
	var t: int = snap["t"]
	if not _sent.has(t):
		_keep(_sent, t, Codec.quantize(snap))
	var base: int = _acked.get(peer_id, -1)
	var acks: Dictionary = snap.get("ack", {})
	if (_sent.has(base) and base < t and t - base <= MAX_BACK and t - _key_at.get(peer_id, t - KEYFRAME_EVERY) < KEYFRAME_EVERY
			and _sent[base][0].size() == _sent[t][0].size()):
		return Codec.write_delta(_sent[t], _sent[base], t, t - base, acks)
	_key_at[peer_id] = t
	return Codec.write_key(_sent[t], t, acks)

## Host: `peer_id`'s input packet said its client applied snapshot `sa`, or asked for a keyframe (-1).
func ack(peer_id: int, sa) -> void:
	if sa is int and sa >= 0:
		_acked[peer_id] = maxi(sa, _acked.get(peer_id, -1))
	elif sa is int and sa == -1:
		_acked.erase(peer_id)

## Both: is this packet a binary snapshot?
static func is_snapshot(bytes: PackedByteArray) -> bool:
	return not bytes.is_empty() and (bytes[0] == Codec.FORMAT or bytes[0] == Codec.DELTA)

## Client: the snapshot Dictionary in `bytes`, or {} (malformed, or a delta on a baseline we don't have).
func decode(bytes: PackedByteArray) -> Dictionary:
	var base := []
	if bytes[0] == Codec.DELTA:
		var tick := Codec.base_tick(bytes)
		if not _got.has(tick):
			need_key = true
			return {}
		base = _got[tick]
	_read = Codec.read(bytes, base)
	return {} if _read.is_empty() else Codec.to_dict(_read)

## Client: NetSession accepted the snapshot `decode` just returned; keep its frame as a baseline.
## Returns `tick`, the new last applied tick.
func keep(tick: int) -> int:
	if not _read.is_empty() and _read[0] == tick:
		_keep(_got, tick, _read[1])
		need_key = false
	_read = []
	return tick

## Client: `packet` (an input) with "sa" added when the last applied tick changed since the last one,
## or -1 on every packet while we need a keyframe.
func stamp(packet: Dictionary, last_tick: int) -> Dictionary:
	var sa := -1 if need_key else last_tick
	if sa != _stamped or need_key:
		packet["sa"] = sa
		_stamped = sa
	return packet

## First in, first out: a stale frame from an earlier session ages out like any other.
func _keep(ring: Dictionary, tick: int, frame: Array) -> void:
	ring[tick] = frame
	if ring.size() > RING:
		ring.erase(ring.keys()[0])
