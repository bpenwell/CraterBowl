extends RefCounted
## Binary wire format for snapshots: keyframes (#164 phase 1) and deltas (#793). `quantize` turns the
## Dictionary that `Protocol.encode_snapshot` builds into a frame, [ints in wire order, the three call
## names]. A keyframe writes the whole frame; a delta writes only what differs from a baseline frame the
## client acked (src/net/snapshot_delta.gd picks it). `read` rebuilds the frame exactly and `to_dict` the
## same Dictionary shape, so `Protocol.valid_snapshot` and `apply_snapshot` stay the single source of the
## rules. Layout, quantization and sizes: docs/design/netcode.md "Snapshot wire format".
##
## Untrusted input on the client: `read` returns [] for a wrong format byte, a short or long buffer, a
## bad varint, a non-ASCII name, or a delta whose baseline has another size or whose value leaves its
## field's width. It checks types and widths only; ranges are `valid_snapshot`'s job.

## First byte of every binary snapshot. `var_to_bytes` output starts with a Variant type id (Dictionary
## = 27), so NetSession tells them apart by this byte. Change a layout -> new byte.
const FORMAT := 0xB2   # keyframe (0xB1 until protocol 64: optional timeouts and fair catch, names mid-tail)
const DELTA := 0xB3    # delta against the frame of tick t - back
const CM := 100.0           # positions and velocities: int16 centimetres (cm/s), +-327.67 m
const HEADING_STEPS := 256  # facing: one byte of angle, 1.4 degrees a step
const STAMINA_STEPS := 65535
const MAX_ATHLETES := 32
const NAME_MAX := 255
const NAMES := ["pl", "dc", "kp"]
const BAD := -(1 << 62)     # a read that ran out of buffer

## One field's wire type. An F32 field holds the float32's bits, so frames compare exactly.
enum { U8, U16, I16, F32, VAR }
const SIZE := [1, 2, 2, 4, 0]
const LOW := [0, 0, -0x8000, 0, 0]
const HIGH := [0xFF, 0xFFFF, 0x7FFF, 0xFFFFFFFF, 0xFFFFFFFF]
const HEAD := [U8, U8, U8, U8, F32]   # two bytes of bits (see quantize), pf, tp, los
## Per athlete: position, velocity, heading, stamina, then the role, flags and team ints (unsigned LEB128:
## mostly small, a standing athlete's flags are 0).
const ATHLETE := [I16, I16, I16, I16, U8, U16, VAR, VAR, VAR]
const TAIL := [U8, U8, I16, I16, I16, I16, I16, I16,   # ball state, holder + 1, position, velocity
	U8, U8, F32, F32,   # downs: offense, down, los, first-down y
	U8, F32, F32, U8, F32,   # clock: half, remaining, play clock, quarter, quarter length
	U8, U8, VAR, VAR, VAR, F32, F32, U8]   # timeouts, scores, Chaosball streak, handoff cooldown, hold time, fair catch

## The snapshot as a frame: [PackedInt64Array in HEAD, ATHLETE per athlete, TAIL order; PackedStringArray names].
static func quantize(s: Dictionary) -> Array:
	var c: PackedFloat32Array = s["c"]
	var q := PackedInt64Array([s["ph"] | s["off"] << 2 | s["ms"] << 3 | s.get("pt", s["off"]) << 5
		| int(s.get("rf", false)) << 6 | int(s.get("kk", false)) << 7,
		(s.get("tw", -1) + 1) | int(c[3] > 0.5) << 2 | int(s.has("fc")) << 3 | int(s.has("to")) << 4,
		s["pf"], s["tp"], _bits(s["los"])])
	var a: PackedFloat32Array = s["a"]
	var r: PackedInt32Array = s["r"]
	for i in r.size() / 3:
		var o := i * 7
		var st := clampf(a[o + 6], 0.0, 1.0)
		q.append_array([_cm(a[o]), _cm(a[o + 1]), _cm(a[o + 2]), _cm(a[o + 3]),
			posmod(roundi(Vector2(a[o + 4], a[o + 5]).angle() / TAU * HEADING_STEPS), HEADING_STEPS),
			maxi(roundi(st * STAMINA_STEPS), 1) if st > 0.0 else 0,   # never round a sliver to empty
			r[i * 3] & 0xFFFFFFFF, r[i * 3 + 1] & 0xFFFFFFFF, r[i * 3 + 2] & 0xFFFFFFFF])
	var b: PackedFloat32Array = s["b"]
	var d: PackedFloat32Array = s["d"]
	var to: PackedInt32Array = s.get("to", PackedInt32Array([0, 0]))
	var sc: PackedInt32Array = s["s"]
	var cs: PackedFloat32Array = s.get("cs", PackedFloat32Array([0, 0]))
	q.append_array([int(b[0]), int(b[1]) + 1, _cm(b[2]), _cm(b[3]), _cm(b[4]), _cm(b[5]), _cm(b[6]), _cm(b[7]),
		int(d[0]), int(d[1]), _bits(d[2]), _bits(d[3]), int(c[0]), _bits(c[1]), _bits(c[2]), int(c[4]), _bits(c[5]),
		clampi(to[0], 0, 255), clampi(to[1], 0, 255), clampi(sc[0], 0, 0xFFFFFFFF), clampi(sc[1], 0, 0xFFFFFFFF),
		clampi(int(cs[0]), 0, 0xFFFFFFFF), _bits(s.get("hc", 0.0)), _bits(cs[1]), s.get("fc", 0)])
	var names := PackedStringArray()
	for key in NAMES:   # as the wire carries them, so the host's frame is the client's
		names.append(str(s.get(key, "")).to_ascii_buffer().slice(0, NAME_MAX).get_string_from_ascii())
	return [q, names]

## A keyframe of `s` (its own "t" and "ack").
static func encode(s: Dictionary) -> PackedByteArray:
	return write_key(quantize(s), s["t"], s.get("ack", {}))

## A keyframe: every field of frame `f`.
static func write_key(f: Array, t: int, acks: Dictionary) -> PackedByteArray:
	var q: PackedInt64Array = f[0]
	var p := _start(FORMAT, t, q)
	var kinds := _kinds(q.size())
	for i in q.size():
		_put(p, kinds[i], q[i])
	for label in f[1]:
		_put_name(p, label)
	return _end(p, acks)

## A delta of frame `f` against `base`, the frame of tick t - back: one bit per field and name (set =
## changed), then each changed one: float bits raw, the bit-packed ints XORed with the baseline, other
## numbers as a zigzag varint of the difference, names in full.
static func write_delta(f: Array, base: Array, t: int, back: int, acks: Dictionary) -> PackedByteArray:
	var q: PackedInt64Array = f[0]
	var bq: PackedInt64Array = base[0]
	var p := _start(DELTA, t, q)
	p.put_u8(back)
	var kinds := _kinds(q.size())
	var mask := PackedByteArray()
	mask.resize((q.size() + NAMES.size() + 7) / 8)
	var body := StreamPeerBuffer.new()
	for i in q.size():
		if q[i] != bq[i]:
			mask[i >> 3] |= 1 << (i & 7)
			match kinds[i]:
				F32: body.put_u32(q[i])
				VAR: _put_varint(body, q[i] ^ bq[i])
				_: _put_varint(body, (q[i] - bq[i]) << 1 if q[i] >= bq[i] else ((bq[i] - q[i]) << 1) - 1)
	for k in NAMES.size():
		if f[1][k] != base[1][k]:
			mask[(q.size() + k) >> 3] |= 1 << ((q.size() + k) & 7)
			_put_name(body, f[1][k])
	p.put_data(mask)
	p.put_data(body.data_array)
	return _end(p, acks)

## The baseline tick a delta needs, or -1 when `bytes` aren't a delta.
static func base_tick(bytes: PackedByteArray) -> int:
	return bytes.decode_u32(1) - bytes[6] if bytes.size() >= 7 and bytes[0] == DELTA else -1

## [t, frame, acks] from `bytes`, or [] when they are not a well-formed snapshot. A delta needs `base`, the
## frame of its `base_tick`; a keyframe ignores it.
static func read(bytes: PackedByteArray, base: Array = []) -> Array:
	var p := StreamPeerBuffer.new()
	p.data_array = bytes
	if not _has(p, 6):
		return []
	var format := p.get_u8()
	var t := p.get_u32()
	var n := p.get_u8()
	if n > MAX_ATHLETES or format not in [FORMAT, DELTA]:
		return []
	var kinds := _kinds(HEAD.size() + n * ATHLETE.size() + TAIL.size())
	var q := PackedInt64Array()
	q.resize(kinds.size())
	var names := PackedStringArray()
	if format == FORMAT:
		for i in kinds.size():
			q[i] = _field(p, kinds[i])
			if q[i] == BAD:
				return []
		for k in NAMES.size():
			var label = _get_name(p)
			if label == null:
				return []
			names.append(label)
	else:
		var mask_size := (kinds.size() + NAMES.size() + 7) / 8
		if base.size() != 2 or (base[0] as PackedInt64Array).size() != kinds.size() or not _has(p, 1 + mask_size):
			return []   # no baseline, or one with another athlete count
		p.get_u8()   # back: base_tick read it
		var mask: PackedByteArray = p.get_data(mask_size)[1]
		var bq: PackedInt64Array = base[0]
		for i in kinds.size():
			q[i] = bq[i]
			if mask[i >> 3] & (1 << (i & 7)):
				var kind: int = kinds[i]
				var v := _field(p, F32 if kind == F32 else VAR)
				if v == BAD:
					return []
				if kind == VAR:
					v ^= bq[i]
				elif kind != F32:
					v = bq[i] + (v >> 1 if v & 1 == 0 else -((v + 1) >> 1))
				if v < LOW[kind] or v > HIGH[kind]:
					return []
				q[i] = v
		for k in NAMES.size():
			var i := kinds.size() + k
			var label = _get_name(p) if mask[i >> 3] & (1 << (i & 7)) else base[1][k]
			if label == null:
				return []
			names.append(label)
	if not _has(p, 1):
		return []
	var acks := {}
	for i in p.get_u8():
		if not _has(p, 2):
			return []
		var aid := p.get_u8()
		var seq := _get_varint(p)
		if seq < 0:
			return []
		acks[aid] = seq
	if p.get_available_bytes() != 0:
		return []   # trailing bytes: not a snapshot this build wrote
	return [t, [q, names], acks]

## The snapshot Dictionary of a `read` result, as `Protocol.encode_snapshot` built it (within the quantization).
static func to_dict(got: Array) -> Dictionary:
	var q: PackedInt64Array = got[1][0]
	var bits := q[0]
	var bits2 := q[1]
	var s := {"k": "snap", "t": got[0], "ph": bits & 3, "off": bits >> 2 & 1, "ms": bits >> 3 & 3, "pt": bits >> 5 & 1,
		"rf": (bits & 64) != 0, "kk": (bits & 128) != 0, "tw": (bits2 & 3) - 1, "pf": q[2], "tp": q[3], "los": _float(q[4]),
		"ack": got[2]}
	var n := (q.size() - HEAD.size() - TAIL.size()) / ATHLETE.size()
	var a := PackedFloat32Array()
	var r := PackedInt32Array()
	a.resize(n * 7)
	r.resize(n * 3)
	for i in n:
		var o := HEAD.size() + i * ATHLETE.size()
		for k in 4:
			a[i * 7 + k] = q[o + k] / CM
		var facing := Vector2.from_angle(q[o + 4] * TAU / HEADING_STEPS)
		a[i * 7 + 4] = facing.x
		a[i * 7 + 5] = facing.y
		a[i * 7 + 6] = q[o + 5] / float(STAMINA_STEPS)
		for k in 3:
			r[i * 3 + k] = q[o + 6 + k]   # PackedInt32Array wraps bit 31 back to negative, as before the wire
	s["a"] = a
	s["r"] = r
	var o := HEAD.size() + n * ATHLETE.size()
	var b := PackedFloat32Array([q[o], q[o + 1] - 1])
	for k in 6:
		b.append(q[o + 2 + k] / CM)
	s["b"] = b
	s["d"] = PackedFloat32Array([q[o + 8], q[o + 9], _float(q[o + 10]), _float(q[o + 11])])
	s["c"] = PackedFloat32Array([q[o + 12], _float(q[o + 13]), _float(q[o + 14]), 1.0 if bits2 & 4 else 0.0,
		q[o + 15], _float(q[o + 16])])
	if bits2 & 16:
		s["to"] = PackedInt32Array([q[o + 17], q[o + 18]])
	s["s"] = PackedInt32Array([q[o + 19], q[o + 20]])
	s["cs"] = PackedFloat32Array([q[o + 21], _float(q[o + 23])])
	s["hc"] = _float(q[o + 22])
	if bits2 & 8:
		s["fc"] = q[o + 24]
	for k in NAMES.size():
		s[NAMES[k]] = got[1][1][k]
	return s

## The snapshot Dictionary of a keyframe, or {} when `bytes` aren't one.
static func decode(bytes: PackedByteArray) -> Dictionary:
	var got := read(bytes)
	return {} if got.is_empty() else to_dict(got)

static func _kinds(size: int) -> Array:
	var out := HEAD.duplicate()
	for i in (size - HEAD.size() - TAIL.size()) / ATHLETE.size():
		out.append_array(ATHLETE)
	out.append_array(TAIL)
	return out

static func _start(format: int, t: int, q: PackedInt64Array) -> StreamPeerBuffer:
	var p := StreamPeerBuffer.new()
	p.put_u8(format)
	p.put_u32(t)
	p.put_u8((q.size() - HEAD.size() - TAIL.size()) / ATHLETE.size())
	return p

static func _end(p: StreamPeerBuffer, acks: Dictionary) -> PackedByteArray:
	p.put_u8(acks.size())
	for aid in acks:
		p.put_u8(aid)
		_put_varint(p, acks[aid] & 0xFFFFFFFF)
	return p.data_array

static func _put(p: StreamPeerBuffer, kind: int, v: int) -> void:
	match kind:
		U8: p.put_u8(v)
		U16: p.put_u16(v)
		I16: p.put_16(v)
		F32: p.put_u32(v)
		VAR: _put_varint(p, v)

## One field of `kind`, or BAD when the buffer ends first or a varint runs past 32 bits.
static func _field(p: StreamPeerBuffer, kind: int) -> int:
	if kind == VAR:
		var v := _get_varint(p)
		return BAD if v < 0 else v
	if not _has(p, SIZE[kind]):
		return BAD
	match kind:
		U8: return p.get_u8()
		U16: return p.get_u16()
		I16: return p.get_16()
	return p.get_u32()

static func _has(p: StreamPeerBuffer, count: int) -> bool:
	return p.get_available_bytes() >= count

static func _cm(v: float) -> int:
	return clampi(roundi(v * CM), -0x8000, 0x7FFF)

static func _bits(v: float) -> int:   # a float's float32 bits
	var b := PackedByteArray([0, 0, 0, 0])
	b.encode_float(0, v)
	return b.decode_u32(0)

static func _float(bits: int) -> float:
	var b := PackedByteArray([0, 0, 0, 0])
	b.encode_u32(0, bits)
	return b.decode_float(0)

## Unsigned LEB128.
static func _put_varint(p: StreamPeerBuffer, v: int) -> void:
	while v >= 0x80:
		p.put_u8(v & 0x7F | 0x80)
		v >>= 7
	p.put_u8(v)

## -1 when the buffer ends mid-varint or it runs past 32 bits.
static func _get_varint(p: StreamPeerBuffer) -> int:
	var v := 0
	for shift in [0, 7, 14, 21, 28]:
		if not _has(p, 1):
			return -1
		var byte := p.get_u8()
		v |= (byte & 0x7F) << shift
		if byte < 0x80:
			return v if v <= 0xFFFFFFFF else -1
	return -1

static func _put_name(p: StreamPeerBuffer, label: String) -> void:
	var raw := label.to_ascii_buffer().slice(0, NAME_MAX)
	p.put_u8(raw.size())
	p.put_data(raw)

## A length-prefixed printable-ASCII name, or null (short buffer, other bytes). ASCII only, so a
## peer can't feed parse_utf8 bytes it would log errors about.
static func _get_name(p: StreamPeerBuffer):
	if not _has(p, 1):
		return null
	var size := p.get_u8()
	if not _has(p, size):
		return null
	var raw: PackedByteArray = p.get_data(size)[1]
	for ch in raw:
		if ch < 32 or ch > 126:
			return null
	return raw.get_string_from_ascii()
