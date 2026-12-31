extends RefCounted
## A Normal bot center and the local rusher start in an anchor grab with a neutral bar.
## Game flow and the renderer use the same roster and snap spot.

const Tick := preload("res://src/sim/tick.gd")

var blocker
var rusher

func setup(game) -> bool:
	game.opening_kickoff = false
	game.auto_next = false
	game.auto_replay = false
	game.pov_enabled = false
	game.configure(5)
	game.ai.set_difficulty("normal")
	game.ai.defense_enabled = false
	game.series.start(0, 40.0)
	var world = game.world
	blocker = world.find_role(0, game.Athlete.Role.C)
	rusher = world.find_role(1, game.Athlete.Role.DL)
	if not game.roster.claim(game.LOCAL_PLAYER, game.roster.slot_of_athlete(rusher.id)) or not world.snap():
		return false
	game.my_id = rusher.id
	game.set_controlled(rusher.id)
	game.cam_yaw = game._camera_target_yaw()
	for frame in 30:
		world.step({}, Tick.DT)
	for athlete in world.athletes:
		if athlete != blocker and athlete != rusher:
			athlete.position.y = 30.0 if athlete.team == 0 else 50.0
	blocker.reset_state()
	rusher.reset_state()
	var center: float = world.field.width * 0.5
	blocker.position = Vector2(center, 39.6)
	blocker.facing = Vector2.DOWN
	rusher.position = Vector2(center, 40.5)
	rusher.facing = Vector2.UP
	world.step({}, Tick.DT)
	return rusher.engaged_with == blocker.id and is_zero_approx(rusher.leverage)

## #938: the bot QB throws deep, away from the pair, so the grab goes on with the pass in the air.
func throw(game) -> bool:
	var qb = game.world.find_role(0, game.Athlete.Role.QB)
	return qb != null and game.world.throw(qb.id, Vector2(4.0, 75.0), 1.0)
