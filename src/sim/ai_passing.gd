extends RefCounted
## Host-side QB read (moved out of ai.gd). Situational reads change the read time, pass power or
## rank receivers by the predicted early throwing lane before the underneath defenders settle:
## - every 3v3 Classic play (#615)
## - larger Classic Deep Shots against built-in zones (#613)
## - 3v3 Mesh and Slants against Cover 2 (#614)
## - 5v5 Slants against Cover 2 (#754)
## - 7v7 Slants against Cover 3 (#755)
## - 7v7 Deep Shot against Cover 1 (#756)
## - 3v3 crossing routes against Cover 1 (#761)
## - any forced throw into tight coverage checks the whole arc (#772)

const T := preload("res://src/sim/tuning.gd")
const Passing := preload("res://src/sim/passing.gd")
const BotDifficulty := preload("res://src/sim/bot_difficulty.gd")
const DefensivePlaybook := preload("res://src/sim/defensive_playbook.gd")

const CROSSING_PLAYS := ["Mesh", "Slants"]

static func decide(world, qb, profile: Dictionary, lead: Callable) -> void:
	var pressure := INF
	for a in world.athletes:
		if a.team != qb.team:
			pressure = minf(pressure, a.position.distance_to(qb.position))
	var built_in_defense: bool = not world.is_chaos() and world.custom_defense.is_empty()
	var small: bool = world.athletes.size() == 6 and not world.is_chaos()
	var read_deep: bool = built_in_defense and world.athletes.size() > 6 and world.play_name == "Deep Shot" \
		and DefensivePlaybook.CALLS.get(world.defensive_call, {}).get("family") == DefensivePlaybook.Family.ZONE
	var read_slants: bool = built_in_defense and world.athletes.size() == 14 and world.play_name == "Slants" \
		and world.defensive_call == "cover_3" and profile["level"] != "easy"
	var small_cover_one: bool = small and built_in_defense and world.defensive_call == "cover_1" \
		and profile["level"] == "normal"
	var read_lane: bool = small or read_deep or read_slants
	var power: float = profile["pass_power"]
	if read_slants:
		power = T.AI_QB_SLANTS_COVER_3_POWER
	if small_cover_one and world.play_name == "Mesh":
		power = T.AI_QB_MESH_COVER_1_POWER
	var read_time: float = T.AI_QB_THROW_TIME + fmod(world.los_y * 0.37 + world.athletes.size(), 1.0) - 0.4 + profile["read_delay"]
	if read_slants:
		read_time -= T.AI_QB_SLANTS_COVER_3_ADVANCE
	elif read_deep:
		read_time -= T.AI_QB_DEEP_READ_ADVANCE
	if built_in_defense and world.athletes.size() == 14 and world.play_name == "Deep Shot" \
			and world.defensive_call == "cover_1" and profile["level"] == "normal":
		read_time -= T.AI_QB_DEEP_COVER_1_ADVANCE
	if small and world.play_name in CROSSING_PLAYS and world.defensive_call == "cover_2" \
			and world.custom_defense.is_empty() and profile["read_delay"] <= 0.0:
		read_time -= T.AI_QB_COVER_2_CROSSING_ADVANCE
	if small_cover_one and world.play_name == "Slants":
		read_time += T.AI_QB_SLANTS_COVER_1_DELAY
	if built_in_defense and world.athletes.size() == 10 and world.play_name == "Slants" \
			and world.defensive_call == "cover_2" and profile["level"] != "easy":
		read_time -= T.AI_QB_SLANTS_COVER_2_ADVANCE
	if world.play_time < read_time and pressure > T.AI_QB_PRESSURE:
		return
	var from := Vector3(qb.position.x, qb.position.y, T.RELEASE_HEIGHT)
	var best = null
	var best_sep := -INF
	var best_read := -INF
	var best_target := Vector2.ZERO
	var best_clear := false
	for r in world.athletes:
		if r.team != qb.team or r.id == qb.id or not world.is_eligible_receiver(r) or r.position.y <= world.los_y:
			continue
		var sep := INF
		for d in world.athletes:
			if d.team != qb.team:
				sep = minf(sep, d.position.distance_to(r.position))
		# #803: a receiver jammed this play is behind his route with the CB on him: let him run
		# (through his stumble and AI_QB_JAM_DELAY past the read) while the QB can still wait
		if r.jammed and (r.is_stumbling() or world.play_time < read_time + T.AI_QB_JAM_DELAY) \
				and pressure > T.AI_QB_PRESSURE and world.play_time < T.AI_QB_MAX_HOLD + profile["read_delay"]:
			continue
		var read: float = sep + (r.position.y - world.los_y) * T.AI_QB_DEPTH_WEIGHT
		var target := Vector2.ZERO
		var clear := true
		if read_lane:
			target = _target(world, from, r, profile, lead, power)
			clear = lane_clear(world, qb.team, from, target, power)
		if (clear and not best_clear) or (clear == best_clear and read > best_read):
			best = r
			best_sep = sep
			best_read = read
			best_target = target
			best_clear = clear
	if best == null:
		return
	var forced: bool = best_sep < T.AI_QB_MIN_SEPARATION
	# Wait for separation unless pressured or out of time.
	if forced and pressure > T.AI_QB_PRESSURE and world.play_time < T.AI_QB_MAX_HOLD + profile["read_delay"]:
		return
	var target := best_target if read_lane else _target(world, from, best, profile, lead, power)
	# #772: a forced throw checks the whole flight. A man defender trailing on the receiver's
	# back sits under the descent and picks the ball, so prefer any receiver with a clear arc.
	if forced and not lane_clear(world, qb.team, from, target, power, 1.0):
		target = _clear_arc_target(world, qb, from, profile, lead, power, target)
	world.throw(qb.id, target, power, false, false)

## Best separation + depth read among receivers whose whole flight is clear, else `fallback`.
static func _clear_arc_target(world, qb, from: Vector3, profile: Dictionary, lead: Callable, power: float, fallback: Vector2) -> Vector2:
	var best_read := -INF
	var out := fallback
	for r in world.athletes:
		if r.team != qb.team or r.id == qb.id or not world.is_eligible_receiver(r) or r.position.y <= world.los_y:
			continue
		var sep := INF
		for d in world.athletes:
			if d.team != qb.team:
				sep = minf(sep, d.position.distance_to(r.position))
		var read: float = sep + (r.position.y - world.los_y) * T.AI_QB_DEPTH_WEIGHT
		if read <= best_read:
			continue
		var target := _target(world, from, r, profile, lead, power)
		if lane_clear(world, qb.team, from, target, power, 1.0):
			best_read = read
			out = target
	return out

static func _target(world, from: Vector3, receiver, profile: Dictionary, lead: Callable, power: float) -> Vector2:
	var target: Vector2 = lead.call(world, from, receiver, power)
	target += BotDifficulty.miss(profile, world.los_y, world.play_time)
	target.x = clampf(target.x, 1.5, world.field.width - 1.5)
	return target

## Find the closest point to each defender in the early flight (or `fraction` of it), using their
## current horizontal velocity. A reachable ball in that lane makes the receiver a worse read.
static func lane_clear(world, team: int, from: Vector3, target: Vector2, power: float, fraction: float = T.AI_QB_LANE_FRACTION) -> bool:
	var gravity: float = world.gravity()
	var v := Passing.solve_velocity(from, target, power, gravity)
	var flat := Vector2(v.x, v.y)
	var start := Vector2(from.x, from.y)
	var last := Passing.time_to_height(v, from.z, T.CATCH_HEIGHT, gravity) * fraction
	var first := T.MIN_PASS_TRAVEL / flat.length()
	if first > last:
		return true
	for d in world.athletes:
		if d.team == team:
			continue
		var relative: Vector2 = flat - d.velocity
		var offset: Vector2 = d.position - start
		var t := clampf(relative.dot(offset) / maxf(relative.length_squared(), 0.001), first, last)
		var height := from.z + v.z * t - 0.5 * gravity * t * t
		if height >= T.CATCH_MIN_HEIGHT and height <= T.CATCH_MAX_HEIGHT + T.JUMP_HEIGHT \
				and (offset - relative * t).length() <= T.INT_RADIUS + T.CONTEST_MARGIN:
			return false
	return true
