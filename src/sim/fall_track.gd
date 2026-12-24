extends RefCounted
## A tackle fall as it was drawn (#561), packed for replay.gd's `falls`. Pure data: the game records
## and plays it (src/game/art/replay_fall.gd).
##
## A track is {"id": athlete, "at": the frame of each sample (rising), "data": the samples, STRIDE
## bytes each}. A sample is:
## - FLOATS float32s: where the body is on the ground (x, z), the view's yaw, the pelvis (x, y, z)
##   in the world, and the ball hug (0..1)
## - 3 int16s (1/PLACE) for each of the first JOINTS bones: the pelvis's scale, then where each
##   joint sits in its parent. The ragdoll moves these a few cm: rotations alone pointed the head
##   up to 5 deg off.
## - an int16 quaternion per bone: the pelvis's in the world, the others' in their parent
## A slow computer draws less often than it records, so samples can be more than a frame apart.

## The ragdoll's bones (tackle_fall.gd), then the others. Not the fingers.
const BONES := ["pelvis", "spine_01", "spine_02", "spine_03", "Head", "thigh_l", "calf_l", "foot_l", "thigh_r", "calf_r", "foot_r",
	"neck_01", "ball_l", "ball_r", "clavicle_l", "upperarm_l", "lowerarm_l", "hand_l",
	"clavicle_r", "upperarm_r", "lowerarm_r", "hand_r"]
const FLOATS := 7
const JOINTS := 11
const PLACES := FLOATS * 4            # byte offset of the first place
const ROTS := PLACES + JOINTS * 6     # and of the first quaternion
const STRIDE := ROTS + 22 * 8         # 22 = BONES.size()
const PELVIS_Y := 16                  # byte offset of the pelvis height
const PLACE := 16384.0                # int16s cover +-2 in steps of 0.06 mm
const UNIT := 32767.0
const BLEND := 3.0                    # frames of blend from the replay's own pose before a fall, and back after it
const UP := 0.7                       # yd: a pelvis this high at the end means he's up, so blend out
const LONGEST := 300                  # frames (10 s): a fall stops recording here, so showing() looks only near t (#888)

static func start(id: int) -> Dictionary:
	return {"id": id, "at": PackedInt32Array(), "data": PackedByteArray()}

## Add the pose drawn on `frame` (later than the last one). s: as sample() returns it.
static func add(track: Dictionary, frame: int, s: Dictionary) -> void:
	var b := PackedByteArray()
	b.resize(STRIDE)
	var f := [s["ground"].x, s["ground"].y, s["yaw"], s["pelvis"].x, s["pelvis"].y, s["pelvis"].z, s["secure"]]
	for i in FLOATS:
		b.encode_float(i * 4, f[i])
	for i in JOINTS:
		for c in 3:
			b.encode_s16(PLACES + i * 6 + c * 2, clampi(roundi(s["places"][i][c] * PLACE), -32768, 32767))
	for i in BONES.size():
		var q: Quaternion = s["rots"][i]
		var parts := [q.x, q.y, q.z, q.w]
		for c in 4:
			b.encode_s16(ROTS + i * 8 + c * 2, roundi(clampf(parts[c], -1.0, 1.0) * UNIT))
	track["data"].append_array(b)   # in place (#888)
	track["at"].append(frame)

## A track that can be played. Files can hold anything, so check every part of it.
static func is_valid(t) -> bool:
	if not (t is Dictionary and t.get("id") is int and t.get("at") is PackedInt32Array and t.get("data") is PackedByteArray):
		return false
	var at: PackedInt32Array = t["at"]
	var data: PackedByteArray = t["data"]
	if at.is_empty() or at[0] < 0 or data.size() != at.size() * STRIDE or at[at.size() - 1] - at[0] > LONGEST:
		return false
	for i in at.size():
		if i > 0 and at[i] <= at[i - 1]:
			return false
		for f in FLOATS:
			if not is_finite(data.decode_float(i * STRIDE + f * 4)):
				return false
	return true

## athlete id -> his track among `tracks` showing at frame `t` (fractional). `tracks` are in the
## order they start and none is longer than LONGEST, so only those starting near `t` can show (#888).
static func showing(tracks: Array, t: float) -> Dictionary:
	var out := {}
	var i := _first_starting(tracks, t - BLEND - LONGEST)
	while i < tracks.size() and tracks[i]["at"][0] < t + BLEND:
		if weight(tracks[i], t) > 0.0:
			out[tracks[i]["id"]] = tracks[i]
		i += 1
	return out

## The index of the first of `tracks` that starts at or after frame `t` (binary search).
static func _first_starting(tracks: Array, t: float) -> int:
	var lo := 0
	var hi := tracks.size()
	while lo < hi:
		var mid := (lo + hi) >> 1
		if tracks[mid]["at"][0] < t:
			lo = mid + 1
		else:
			hi = mid
	return lo

## How much of the fall shows at frame `t` (fractional): 1 from the first sample to the last. It
## blends in before the first. It blends out after the last only if he's up by then. A fall cut
## short while he's down (the next play, a replay) cuts, as live.
static func weight(track: Dictionary, t: float) -> float:
	var at: PackedInt32Array = track["at"]
	var last := at.size() - 1
	if t < at[0]:
		return maxf(0.0, 1.0 - (at[0] - t) / BLEND)
	if t <= at[last]:
		return 1.0
	var up: bool = track["data"].decode_float(last * STRIDE + PELVIS_Y) > UP
	return maxf(0.0, 1.0 - (t - at[last]) / BLEND) if up else 0.0

## The pose at frame `t`, between the samples around it (the first or last one outside them):
## {"ground": Vector2 (world x, z), "yaw", "pelvis": Vector3, "secure",
## "places": JOINTS Vector3s, "rots": quaternions in BONES order}.
static func sample(track: Dictionary, t: float) -> Dictionary:
	var at: PackedInt32Array = track["at"]
	var data: PackedByteArray = track["data"]
	var i := maxi(at.bsearch(floori(t) + 1) - 1, 0)   # the last sample at or before t
	var j := mini(i + 1, at.size() - 1)
	var k := clampf((t - at[i]) / maxf(at[j] - at[i], 1.0), 0.0, 1.0)
	var a := i * STRIDE
	var b := j * STRIDE
	var f := PackedFloat32Array()
	for n in FLOATS:
		var from := data.decode_float(a + n * 4)
		var to := data.decode_float(b + n * 4)
		f.append(lerp_angle(from, to, k) if n == 2 else lerpf(from, to, k))
	var places: Array[Vector3] = []
	for n in JOINTS:
		places.append(_place(data, a + PLACES + n * 6).lerp(_place(data, b + PLACES + n * 6), k))
	var rots: Array[Quaternion] = []
	for n in BONES.size():
		rots.append(_rot(data, a + ROTS + n * 8).slerp(_rot(data, b + ROTS + n * 8), k))
	return {"ground": Vector2(f[0], f[1]), "yaw": f[2], "pelvis": Vector3(f[3], f[4], f[5]), "secure": f[6],
		"places": places, "rots": rots}

static func _place(data: PackedByteArray, at: int) -> Vector3:
	return Vector3(data.decode_s16(at), data.decode_s16(at + 2), data.decode_s16(at + 4)) / PLACE

static func _rot(data: PackedByteArray, at: int) -> Quaternion:
	var q := Quaternion(data.decode_s16(at), data.decode_s16(at + 2), data.decode_s16(at + 4), data.decode_s16(at + 6))
	return q.normalized() if q.length_squared() > 1.0 else Quaternion.IDENTITY   # a file can hold zeros
