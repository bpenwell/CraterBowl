extends RefCounted
## Bots on punts, field goals and kickoffs (moved out of ai.gd, #588). Pure: ai.gd calls these.
## `offense_on`/`defense_on` are ai.gd's offense_enabled/defense_enabled switches.

const T := preload("res://src/sim/tuning.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const World := preload("res://src/sim/world.gd")
const Steer := preload("res://src/sim/ai_steer.gd")
const KickRush := preload("res://src/sim/ai_kick_rush.gd")

## Punt / field goal before the kick: a bot kicker kicks once the snap is in; the
## line protects; rushers (DL) pursue the kicker, or on the defense's hashed share of kicks
## (`profiles`, one BotDifficulty profile per team: `kick_block`) dash free and dive at the kick
## (#914); the rest hold their spots.
static func protect(world, human_ids: Array, k, offense_on: bool, defense_on: bool, profiles: Array) -> Dictionary:
	var out := {}
	var block: bool = KickRush.goes(world, k, profiles[1 - k.team]["kick_block"])
	if not human_ids.has(k.id) and world.play_time >= T.SNAP_TIME + T.AI_KICK_HOLD[world.kick_play]:
		_kick(world, k)
		if world.kicked:
			return out
	for a in world.athletes:
		if human_ids.has(a.id) or a.id == k.id:
			continue
		if a.team == world.offense_team:
			if not offense_on:
				continue
			if a.role == Athlete.Role.OL or a.role == Athlete.Role.C:
				out[a.id] = Steer.protect(world, a, k)
			elif world.kick_play == "punt":
				out[a.id] = {"dir": Vector2(0, 1), "sprint": false}   # release into coverage
		elif defense_on and a.role == Athlete.Role.DL:
			out[a.id] = KickRush.rush(world, a, k) if block else Steer.pursue(world, a, k)
	return out

static func _kick(world, k) -> void:
	var cx: float = world.field.width / 2.0
	if world.kick_play == "fg":
		var dist: float = world.field.posts_y() - k.position.y
		var p := clampf(World.kick_power_for("fg", dist + 6.0, T.CROSSBAR_HEIGHT + 2.0, world.gravity()), 0.0, 1.0)
		world.kick(k.id, Vector2(cx, world.field.posts_y()), p)
	else:
		world.kick(k.id, Vector2(cx + (world.los_y - floorf(world.los_y)) * 6.0 - 3.0, k.position.y + 40.0), 0.86)

## Bot fair-catch rule (#189), deterministic: once the punt/kickoff is coming down,
## wave it off if any coverage man is within AI_FAIR_CATCH_PRESSURE of the landing spot.
static func wants_fair_catch(world, landing: Vector2) -> bool:
	if world.kick_play not in ["punt", "kickoff"] or not world.kick_free or world.ball.velocity.z >= 0.0:
		return false
	for a in world.athletes:
		if a.team == world.offense_team and a.can_act() and a.position.distance_to(landing) <= T.AI_FAIR_CATCH_PRESSURE:
			return true
	return false

## Kick in the air: coverage sprints to the landing spot in lanes; the nearest
## returner settles under it and the rest of the return team forms a wall.
static func coverage(world, human_ids: Array, landing: Vector2, offense_on: bool, defense_on: bool) -> Dictionary:
	var out := {}
	if world.kick_play == "fg":
		return out
	var cx: float = world.field.width / 2.0
	var ret = null
	var rd := INF
	for a in world.athletes:
		if a.team != world.offense_team and a.can_act() and a.position.distance_to(landing) < rd:
			rd = a.position.distance_to(landing)
			ret = a
	for a in world.athletes:
		if human_ids.has(a.id):
			continue
		if a.team == world.offense_team:
			if offense_on:
				var lane := Vector2(landing.x + (a.home_x - cx) * 0.4, landing.y)
				out[a.id] = {"dir": (lane - a.position).normalized(), "sprint": true}
		elif defense_on:
			if a == ret:
				out[a.id] = Steer.arrive(a, landing)
				if wants_fair_catch(world, landing):
					world.signal_fair_catch(a.id)
			else:
				var wall := Vector2(landing.x + (a.home_x - cx) * 0.5, landing.y - 10.0)
				out[a.id] = Steer.arrive(a, wall)
	return out
