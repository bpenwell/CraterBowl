extends RefCounted
## Binary wire format for snapshots (#164 phase 1). `encode` packs the Dictionary that
## `Protocol.encode_snapshot` builds into a fixed field order; `decode` rebuilds the same Dictionary
## shape, so `Protocol.valid_snapshot` and `apply_snapshot` stay the single source of the rules.
## Layout, quantization and sizes: docs/design/netcode.md "Snapshot wire format".
##
## Untrusted input on the client: `decode` returns {} for a wrong format byte, a short or long
## buffer, a bad varint or a non-ASCII name. It checks types and lengths only; ranges are
## `valid_snapshot`'s job.

## First byte of every binary snapshot: format 1. `var_to_bytes` output starts with a Variant type
## id (Dictionary = 27), so NetSession tells the two apart by this byte. Change the layout -> new byte.
const FORMAT := 0xB1
const CM := 100.0           # positions and velocities: int16 centimetres (cm/s), +-327.67 m
const HEADING_STEPS := 256  # facing: one byte of angle, 1.4 degrees a step
const STAMINA_STEPS := 65535
const MAX_ATHLETES := 32
const NAME_MAX := 255

static func encode(s: Dictionary) -> PackedByteArray:
	var p := StreamPeerBuffer.new()
	p.put_u8(FORMAT)
	p.put_u32(s["t"])
	var a: PackedFloat32Array = s["a"]
	var r: PackedInt32Array = s["r"]
	var n := r.size() / 3
	p.put_u8(n)
	var acks: Dictionary = s.get("ack", {})
	var c: PackedFloat32Array = s["c"]
	p.put_u8(s["ph"] | s["off"] << 2 | s["ms"] << 3 | s.get("pt", s["off"]) << 5 | int(s.get("rf", false)) << 6
		| int(s.get("kk", false)) << 7)
	p.put_u8((s.get("tw", -1) + 1) | (clampi(int(c[3]), 0, 3) << 5) | int(s.has("fc")) << 3 | int(s.has("to")) << 4)
	p.put_u8(s["pf"])
	p.put_u8(s["tp"])
	p.put_float(s["los"])
	for i in n:
		var o := i * 7
		_put_cm(p, a[o])
		_put_cm(p, a[o + 1])
		_put_cm(p, a[o + 2])
		_put_cm(p, a[o + 3])
		p.put_u8(posmod(roundi(Vector2(a[o + 4], a[o + 5]).angle() / TAU * HEADING_STEPS), HEADING_STEPS))
		var st := clampf(a[o + 6], 0.0, 1.0)
		p.put_u16(maxi(roundi(st * STAMINA_STEPS), 1) if st > 0.0 else 0)   # never round a sliver to empty
		for k in 3:
			_put_varint(p, r[i * 3 + k] & 0xFFFFFFFF)
	var b: PackedFloat32Array = s["b"]
	p.put_u8(int(b[0]))
	p.put_u8(int(b[1]) + 1)
	for k in range(2, 8):
		_put_cm(p, b[k])
	var d: PackedFloat32Array = s["d"]
	p.put_u8(int(d[0]))
	p.put_u8(int(d[1]))
	p.put_float(d[2])
	p.put_float(d[3])
	p.put_u8(int(c[0]))
	p.put_float(c[1])
	p.put_float(c[2])
	p.put_u8(int(c[4]))
	p.put_float(c[5])
	if s.has("to"):
		p.put_u8(clampi(s["to"][0], 0, 255))
		p.put_u8(clampi(s["to"][1], 0, 255))
	for key in ["pl", "dc", "kp"]:
		var label := str(s.get(key, "")).to_ascii_buffer()
		p.put_u8(mini(label.size(), NAME_MAX))
		p.put_data(label.slice(0, NAME_MAX))
	var sc: PackedInt32Array = s["s"]
	var cs: PackedFloat32Array = s.get("cs", PackedFloat32Array([0, 0]))
	for v in [sc[0], sc[1], int(cs[0])]:   # scores and the Chaosball streak: small, so varints
		_put_varint(p, clampi(v, 0, 0xFFFFFFFF))
	p.put_float(s.get("hc", 0.0))
	p.put_float(cs[1])
	if s.has("fc"):
		p.put_u8(s["fc"])
	p.put_u8(acks.size())
	for aid in acks:
		p.put_u8(aid)
		_put_varint(p, acks[aid] & 0xFFFFFFFF)
	return p.data_array

## The snapshot Dictionary back from `bytes`, or {} when they are not a well-formed format-1 snapshot.
static func decode(bytes: PackedByteArray) -> Dictionary:
	var p := StreamPeerBuffer.new()
	p.data_array = bytes
	if not _has(p, 14) or p.get_u8() != FORMAT:
		return {}
	var s := {"k": "snap", "t": p.get_u32()}
	var n := p.get_u8()
	var bits := p.get_u8()
	var bits2 := p.get_u8()
	s["ph"] = bits & 3
	s["off"] = bits >> 2 & 1
	s["ms"] = bits >> 3 & 3
	s["pt"] = bits >> 5 & 1
	s["rf"] = (bits & 64) != 0
	s["kk"] = (bits & 128) != 0
	s["tw"] = (bits2 & 3) - 1
	s["pf"] = p.get_u8()
	s["tp"] = p.get_u8()
	s["los"] = p.get_float()
	if n > MAX_ATHLETES:
		return {}
	var a := PackedFloat32Array()
	var r := PackedInt32Array()
	a.resize(n * 7)
	r.resize(n * 3)
	for i in n:
		if not _has(p, 11):
			return {}
		var o := i * 7
		for k in 4:
			a[o + k] = p.get_16() / CM
		var facing := Vector2.from_angle(p.get_u8() * TAU / HEADING_STEPS)
		a[o + 4] = facing.x
		a[o + 5] = facing.y
		a[o + 6] = p.get_u16() / float(STAMINA_STEPS)
		for k in 3:
			var v := _get_varint(p)
			if v < 0:
				return {}
			r[i * 3 + k] = v   # PackedInt32Array wraps bit 31 back to negative, as before the wire
	s["a"] = a
	s["r"] = r
	var has_to := (bits2 & 16) != 0
	if not _has(p, 14 + 10 + 14 + (2 if has_to else 0)):
		return {}
	var b := PackedFloat32Array([p.get_u8(), p.get_u8() - 1])
	for k in 6:
		b.append(p.get_16() / CM)
	s["b"] = b
	s["d"] = PackedFloat32Array([p.get_u8(), p.get_u8(), p.get_float(), p.get_float()])
	var c := PackedFloat32Array([p.get_u8(), p.get_float(), p.get_float(), float((bits2 >> 5) & 3)])
	c.append(p.get_u8())
	c.append(p.get_float())
	s["c"] = c
	if has_to:
		s["to"] = PackedInt32Array([p.get_u8(), p.get_u8()])
	for key in ["pl", "dc", "kp"]:
		var label = _get_name(p)
		if label == null:
			return {}
		s[key] = label
	var small := PackedInt32Array()
	for k in 3:
		var v := _get_varint(p)
		if v < 0:
			return {}
		small.append(v)
	s["s"] = small.slice(0, 2)
	if not _has(p, 8 + (1 if bits2 & 8 else 0) + 1):
		return {}
	s["hc"] = p.get_float()
	s["cs"] = PackedFloat32Array([small[2], p.get_float()])
	if bits2 & 8:
		s["fc"] = p.get_u8()
	var acks := {}
	for i in p.get_u8():
		if not _has(p, 2):
			return {}
		var aid := p.get_u8()
		var seq := _get_varint(p)
		if seq < 0:
			return {}
		acks[aid] = seq
	s["ack"] = acks
	if p.get_available_bytes() != 0:
		return {}   # trailing bytes: not a snapshot this build wrote
	return s

static func _has(p: StreamPeerBuffer, count: int) -> bool:
	return p.get_available_bytes() >= count

static func _put_cm(p: StreamPeerBuffer, v: float) -> void:
	p.put_16(clampi(roundi(v * CM), -0x8000, 0x7FFF))

## Unsigned LEB128: the bit-packed ints are mostly small (a standing athlete's flags are 0).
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
