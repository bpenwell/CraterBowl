extends RefCounted
## Host-side QB read. On larger Classic Deep Shots against built-in zones,
## check the early throwing lane before the underneath defenders settle.

const T := preload("res://src/sim/tuning.gd")
const Passing := preload("res://src/sim/passing.gd")
const BotDifficulty := preload("res://src/sim/bot_difficulty.gd")
const DefensivePlaybook := preload("res://src/sim/defensive_playbook.gd")

static func decide(world, qb, profile: Dictionary, lead: Callable) -> void:
	var pressure := INF
	for a in world.athletes:
		if a.team != qb.team:
			pressure = minf(pressure, a.position.distance_to(qb.position))
	var read_lane: bool = world.athletes.size() > 6 and world.play_name == "Deep Shot" and not world.is_chaos() \
		and world.custom_defense.is_empty() \
		and DefensivePlaybook.CALLS.get(world.defensive_call, {}).get("family") == DefensivePlaybook.Family.ZONE
	var read_time: float = T.AI_QB_THROW_TIME + fmod(world.los_y * 0.37 + world.athletes.size(), 1.0) - 0.4 + profile["read_delay"]
	if read_lane:
		read_time -= T.AI_QB_DEEP_READ_ADVANCE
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
		var read: float = sep + (r.position.y - world.los_y) * T.AI_QB_DEPTH_WEIGHT
		var target := Vector2.ZERO
		var clear := true
		if read_lane:
			target = _target(world, from, r, profile, lead)
			clear = lane_clear(world, qb.team, from, target, profile["pass_power"])
		if (clear and not best_clear) or (clear == best_clear and read > best_read):
			best = r
			best_sep = sep
			best_read = read
			best_target = target
			best_clear = clear
	if best == null:
		return
	# Wait for separation unless pressured or out of time.
	if best_sep < T.AI_QB_MIN_SEPARATION and pressure > T.AI_QB_PRESSURE and world.play_time < T.AI_QB_MAX_HOLD + profile["read_delay"]:
		return
	var target := best_target if read_lane else _target(world, from, best, profile, lead)
	world.throw(qb.id, target, profile["pass_power"], false, false)

static func _target(world, from: Vector3, receiver, profile: Dictionary, lead: Callable) -> Vector2:
	var target: Vector2 = lead.call(world, from, receiver, profile["pass_power"])
	target += BotDifficulty.miss(profile, world.los_y, world.play_time)
	target.x = clampf(target.x, 1.5, world.field.width - 1.5)
	return target

## Find the closest point to each defender in the early flight, using their
## current horizontal velocity. A reachable ball in that lane makes the receiver a worse read.
static func lane_clear(world, team: int, from: Vector3, target: Vector2, power: float) -> bool:
	var gravity: float = world.gravity()
	var v := Passing.solve_velocity(from, target, power, gravity)
	var flat := Vector2(v.x, v.y)
	var start := Vector2(from.x, from.y)
	var last := Passing.time_to_height(v, from.z, T.CATCH_HEIGHT, gravity) * T.AI_QB_LANE_FRACTION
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
