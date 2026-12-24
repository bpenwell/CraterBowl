extends RefCounted
## The view's replay bits per athlete, recorded into each replay frame. Split out of player.gd
## (size budget); it reads player.gd's and athlete_look.gd's constants and helpers so live and replay agree.

const P := preload("res://src/game/player.gd")
const Look := preload("res://src/game/athlete_look.gd")

## Replay view bits per athlete (#374, player.gd constants), from the sim as the live view decides them:
## F_PUSH, an engaged block below PUSH_MAX_SPEED (_choose_anim, sim speed, no hysteresis);
## F_CATCH, the catch window of a pass in the air (athlete_look.gd watches_ball + _near_catch_point +
## CATCH_LEAD, without the camera gate); F_LINE, the line_pose.gd kind. Empty when nobody has any.
static func of(world) -> PackedInt32Array:
	var out := PackedInt32Array()
	var b = world.ball
	var flying: bool = int(b.state) == P.Ball.State.IN_FLIGHT and not world.snap_in_flight()
	var cp := Look.catch_point(b.position, b.velocity, world.gravity(), Look.CATCH_HEIGHT) if flying else Vector2.ZERO
	for i in world.athletes.size():
		var a = world.athletes[i]
		var bits := 0
		if a.engaged_with >= 0 and a.velocity.length() < P.PUSH_MAX_SPEED:
			bits = P.Replay.F_PUSH
		elif flying and not a.is_grounded() and not (a.is_diving() and (world.is_chaos() or world.kicked)):   # as live (athlete_look.gd update)
			var r := int(a.role)
			var chest := Vector3(a.position.x, a.position.y, Look.CATCH_HEIGHT + a.jump_height())   # as live (#361)
			if a.position.distance_to(cp) < Look.CATCH_RANGE and chest.distance_to(b.position) < Look.CATCH_LEAD * b.velocity.length() \
					and Look.watches_ball(a.team == world.offense_team, r >= 0 and r < P.ROLE_NAMES.size() and P.ROLE_NAMES[r] in P.LINEMEN,
						a.engaged_with >= 0 or a.blocking, false, P.Ball.State.IN_FLIGHT, chest.distance_to(b.position)):
				bits = P.Replay.F_CATCH
		bits |= P.LinePose.kind_of(a, world.athletes) << P.Replay.F_LINE_SHIFT
		if bits != 0:
			if out.is_empty():
				out.resize(world.athletes.size())   # zero-filled
			out[i] = bits
	return out
