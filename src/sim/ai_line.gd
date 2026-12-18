extends RefCounted
## Bot linemen react to a rusher's leverage juke without changing their blocking assignment.
## These input fields are produced on the authority and never sent over the wire.

const Athlete := preload("res://src/sim/athlete.gd")
const Tick := preload("res://src/sim/tick.gd")
const T := preload("res://src/sim/tuning.gd")

const MIRROR_PROFILE := "bot_mirror_profile"

static func prepare_mirrors(world, inputs: Dictionary, profiles: Array) -> void:
	var team: int = world.possession_team()
	var snap_spot := roundi(world.los_y * 10.0)
	for id in inputs:
		var athlete = world.get_athlete(id)
		if athlete.team == team and (athlete.role == Athlete.Role.C or athlete.role == Athlete.Role.OL):
			inputs[id][MIRROR_PROFILE] = profiles[team]
			inputs[id]["bot_mirror_spot"] = snap_spot

## Called only while the rusher has a pending juke. The opening tick stays fixed as
## engagement time goes up and the mirror countdown goes down, so a miss gets one roll.
static func mirrors(blocker, rusher, input: Dictionary) -> bool:
	var profile: Dictionary = input[MIRROR_PROFILE]
	var elapsed: float = T.MIRROR_WINDOW - rusher.mirror_t
	if elapsed < float(profile["mirror_delay"]):
		return false
	var opening_tick := roundi((float(rusher.engage_t) - elapsed) / Tick.DT)
	var roll := hash(Vector4i(blocker.id, rusher.id, opening_tick, input["bot_mirror_spot"])) % 100
	return roll >= int(profile["mirror_miss"])
