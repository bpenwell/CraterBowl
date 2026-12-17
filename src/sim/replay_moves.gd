extends RefCounted
## Samples momentary throws and timed evasion poses on the replay clock.

const EMPTY := {}

## Remaining move time in seconds. X is signed by the spin direction, Y is dash time.
static func record_evasion(frames: Dictionary, frame: int, index: int, athlete) -> void:
	if not frames.has(frame):
		frames[frame] = {}
	var left: float = athlete.move_t
	frames[frame][index] = Vector2(left * athlete.spin_dir, 0.0) if athlete.is_spinning() else Vector2(0.0, left)

static func sample_evasions(poses: Dictionary, elapsed: float) -> Dictionary:
	if poses.is_empty() or elapsed == 0.0:
		return poses
	var out := {}
	for id in poses:
		var pose: Vector2 = poses[id]
		out[id] = Vector2(signf(pose.x) * maxf(0.0, absf(pose.x) - elapsed), maxf(0.0, pose.y - elapsed))
	return out

## Athlete id -> {"name", "t": seconds since the move began, "dir", "kind"}: each athlete's latest
## move within `window`. A celebration or get-up only shows while the ball is `dead`, as live (#426, #561).
static func active_moves(moves: Array, time: float, fps: float, window: float, dead := true) -> Dictionary:
	var out := {}
	for move in moves:
		if move[0] > time:
			continue   # get-up/celebrate are stamped a frame back, so moves aren't strictly in order
		var elapsed: float = (time - move[0]) / fps
		if elapsed < window and (dead or not move[1] in ["celebrate", "get_up"]):
			out[move[2]] = {"name": move[1], "t": elapsed, "dir": move[3], "kind": str(move[4]) if move.size() > 4 else ""}
	return out
