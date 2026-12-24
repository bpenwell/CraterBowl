extends RefCounted
## Connection quality (#885). Once a second the host reads each seated peer's ENet round-trip time,
## its variance (the jitter) and packet loss, and sends the table as one unreliable `nq` packet to
## the seated peers and live viewers (not in the snapshot, which must fit one ENet packet). A client
## reads its own link to the host from its own ENet peer the same way. Owned by NetSession
## (`net.quality`); src/game/components/net_quality_hud.gd drives step() and draws it.

const SAMPLE_EVERY := 1.0   # s (the issue allows up to 2 Hz; ENet's RTT is already a smoothed mean)
const MAX_MS := 9999
## A flag turns on above ENTER and stays on until its value is back at EXIT or below, so a link
## sitting on a line doesn't blink the icon. Per value: [round trip ms, jitter ms, loss %].
const ENTER := [150, 40, 2]
const EXIT := [120, 30, 1]
const LAG := 1
const JITTER := 2
const LOSS := 4
const WORDS := ["LAG", "JITTER", "LOSS"]   # per flag bit
const WORST_FIRST := [2, 0, 1]   # a name tag names one: LOSS, then LAG, then JITTER

var table := {}   # athlete id -> [rtt, jitter, loss]: the host's last sample, or what it last sent us. rtt 0 = the host
var flags := {}   # athlete id -> LAG | JITTER | LOSS for `table`
var mine := []    # client: own link to the host, [] until sampled
var my_flags := 0
var _net   # NetSession (untyped: it preloads this file)
var _wait := 0.0

func _init(net) -> void:
	_net = net

## Per frame. Every SAMPLE_EVERY s, the host samples and sends the table (`host_athlete`, its own
## seat, goes in with rtt 0) and a client samples its link. True when a sample was taken.
func step(delta: float, host_athlete := -1) -> bool:
	_wait -= delta
	if _wait > 0.0 or _net.peer == null:
		return false
	_wait = SAMPLE_EVERY
	var peers: PackedInt32Array = _net._peers()
	if _net.mode == _net.Mode.SERVER:
		var t := {}
		if host_athlete >= 0:
			t[host_athlete] = [0, 0, 0]
		for id in _net.peer_athlete:
			if peers.has(id):
				t[_net.peer_athlete[id]] = sample(_net.peer.get_peer(id))
		_set_table(t)
		var msg := {"k": "nq", "q": t}
		for id in _net.peer_athlete.keys() + _net.spectators.viewing.keys():
			_net._send(id, msg, false)
	elif _net.mode == _net.Mode.CLIENT and peers.has(1):
		mine = sample(_net.peer.get_peer(1))
		my_flags = grade(mine, my_flags)
	return true

## Client: the host's table. A malformed entry drops the whole packet; values are clamped (clean).
func receive(from: int, msg: Dictionary) -> void:
	var q = msg.get("q")
	if _net.mode != _net.Mode.CLIENT or from != 1 or not q is Dictionary or q.size() > _net.host_athletes:
		return
	var t := {}
	for aid in q:
		var s := clean(q[aid])
		if not (aid is int and aid >= 0 and aid < _net.host_athletes) or s.is_empty():
			return
		t[aid] = s
	_set_table(t)

func _set_table(t: Dictionary) -> void:
	var f := {}
	for aid in t:
		f[aid] = grade(t[aid], flags.get(aid, 0))
	table = t
	flags = f

static func sample(p: ENetPacketPeer) -> Array:
	return clean([p.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME), p.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME_VARIANCE),
		p.get_statistic(ENetPacketPeer.PEER_PACKET_LOSS) * 100.0 / ENetPacketPeer.PACKET_LOSS_SCALE])

## [rtt, jitter, loss] as ints clamped to 0..MAX_MS, 0..MAX_MS, 0..100, or [] unless `v` is three numbers.
static func clean(v) -> Array:
	if not (v is Array and v.size() == 3):
		return []
	for x in v:
		if not (x is int or x is float):
			return []
	return [clampi(roundi(v[0]), 0, MAX_MS), clampi(roundi(v[1]), 0, MAX_MS), clampi(roundi(v[2]), 0, 100)]

## LAG | JITTER | LOSS for sample `s` given the flags `was` (hysteresis: ENTER to set, EXIT to clear).
static func grade(s: Array, was: int) -> int:
	var out := 0
	for i in 3:
		if s[i] > (EXIT[i] if was & (1 << i) else ENTER[i]):
			out |= 1 << i
	return out

## The worst flag's word for a name tag ("" for none): LOSS, then LAG, then JITTER.
static func worst(bits: int) -> String:
	for i in WORST_FIRST:
		if bits & (1 << i):
			return WORDS[i]
	return ""
