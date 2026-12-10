extends RefCounted
## A replay's ball trail, read from its frames (split out of replay.gd for its size budget).

const Ball := preload("res://src/sim/ball.gd")

## Where the ball flew over the last `n` ticks, newest first (sim space). Read from the frames, so
## a pause, a seek or a step back shows the right trail. Runs out n ticks after the flight ends.
static func of(r, n: int) -> Array:
	var out := []
	for k in n:
		var t: float = r.time - float(k) / r.FRAME_EVERY
		if t < 0.0 or r.frames.is_empty():
			break
		var i := mini(int(t), r.frames.size() - 1)
		if r._ball_state_at(i) == Ball.State.IN_FLIGHT:
			var a: PackedFloat32Array = r.frames[i]
			var b: PackedFloat32Array = r.frames[mini(i + 1, r.frames.size() - 1)]
			out.append(Vector3(a[1], a[2], a[3]).lerp(Vector3(b[1], b[2], b[3]), clampf(t - i, 0.0, 1.0)))
		elif not out.is_empty():
			break   # the launch
	return out
