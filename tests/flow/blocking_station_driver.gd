extends RefCounted
## Shared scripted Grab inputs for the station sweep and scene tests.

const Steer := preload("res://src/sim/ai_steer.gd")
const World := preload("res://src/sim/world.gd")

static func grab(world, drill, mirror: bool) -> Dictionary:
	var center = world.get_athlete(drill.me)
	var rusher = world.get_athlete(drill._rushers[0])
	var input := Steer.protect(world, center, world.get_athlete(drill._qb))
	input["block"] = true
	input[World.HUMAN] = true
	if center.engaged_with == rusher.id:
		var axis: Vector2 = (rusher.position - center.position).normalized()
		input["dir"] = Vector2(axis.y, -axis.x) * drill.coach.juke_sign(world) if mirror else Vector2.ZERO
	return input

static func start(game, level: int) -> void:
	game.start_practice("blocking")
	game.drill.level = level
	game.drill.streak = (level - 1) * game.drill.LEVEL_EVERY
	game.drill.best_streak = game.drill.streak
	game.drill.successes = game.drill.streak
	game.drill.reps = game.drill.streak
	game.drill.start_rep(game.world)

static func hold_grab(pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()
