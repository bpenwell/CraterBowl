extends RefCounted
## Bots on a run play before the exchange (#555). Pure: ai.gd calls these.
## - Handoff: the carrier (the RB, or a WR on an end around) meets the QB at World.mesh_point:
##   beside him on the side the play calls, so the handoff can go either way.
## - Pitch and option: the carrier runs his drawn path at once but stays a pitch behind the QB
##   (PITCH_TRAIL behind his depth) while the QB has the ball, so a QB on the move can always toss
##   it back to him; once the toss is up he runs his path and the pitch leads him.
## - Option: a bot QB runs World.option_path and pitches when a free defender gets within
##   AI_OPTION_READ of him, else keeps it.

const T := preload("res://src/sim/tuning.gd")
const Steer := preload("res://src/sim/ai_steer.gd")

## The carrier's input before he has the ball (the QB has it, or the snap or toss is in the
## air); `route_dir` = his drawn path's direction (ai.gd).
static func carrier(world, a, qb, route_dir: Vector2) -> Dictionary:
	if not world.is_pitch():
		return Steer.arrive(a, world.mesh_point(qb))
	if world.handoff_cooldown > 0.0:   # the toss is up: run, it leads him
		return {"dir": route_dir, "sprint": true}
	var to: Vector2 = a.position + route_dir * 2.0
	to.y = minf(to.y, qb.position.y - T.PITCH_TRAIL)
	var d: Vector2 = to - a.position
	return {"dir": d.normalized() if d.length() > 0.2 else Vector2.ZERO, "sprint": true}

## A bot QB's exchange (true = done): on a handoff called to a side, once the carrier reaches
## the mesh beside him (not as soon as he's in reach), so it happens on that side.
static func exchange(world, qb) -> bool:
	if world.is_option():
		return option_read(world, qb)
	var c = world.handoff_receiver(qb.id)
	if c != null and not world.is_pitch() and world.custom_play.has("side") \
			and c.position.distance_to(world.mesh_point(qb)) > T.MESH_SIDE:
		return false
	return world.handoff(qb.id)

## A bot QB on an option: pitch when a free defender closes on him. True = he pitched.
static func option_read(world, qb) -> bool:
	for d in world.athletes:
		if d.team != qb.team and d.can_act() and d.engaged_with < 0 \
				and d.position.distance_to(qb.position) < T.AI_OPTION_READ:
			return world.pitch(qb.id)
	return false
