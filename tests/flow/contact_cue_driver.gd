extends RefCounted
## Stage adjacent blocking pairs and use real Grab input to produce simultaneous cue labels.

const Tick := preload("res://src/sim/tick.gd")

static func pop_pair(game) -> Dictionary:
	game.start_practice("blocking")
	game.ai.offense_enabled = false
	game.ai.defense_enabled = false
	var world = game.world
	game.drill.level = 2
	game.drill.start_rep(world)
	var carrier = world.find_role(0, game.Athlete.Role.QB)
	var center = world.get_athlete(game.drill.me)
	var guard = world.get_athlete(game.drill._blockers[0])
	var first = world.get_athlete(game.drill._rushers[0])
	var second = world.get_athlete(game.drill._rushers[1])
	var los: float = world.los_y
	for athlete in world.athletes:
		athlete.position.y = los + (-10.0 if athlete.team == 0 else 10.0)
	var x: float = world.field.width * 0.5
	center.position = Vector2(x, los - 0.4)
	first.position = Vector2(x, los + 0.5)
	guard.position = Vector2(x - 0.8, los - 0.4)
	second.position = Vector2(x - 0.8, los + 0.5)
	guard.facing = Vector2.DOWN
	second.facing = Vector2.UP
	game.set_controlled(guard.id)
	world.start_live_with(carrier.id)
	center.engaged_with = first.id
	first.engaged_with = center.id
	game._render()
	_grab(true)
	game._physics_process(Tick.DT)
	_grab(false)
	var grabbed: bool = second.engaged_with == guard.id
	center.engaged_with = -1
	first.engaged_with = -1
	first.leverage = 1.0
	first.recover_t = 1.0
	game._render()
	return {"grabbed": grabbed, "x": x, "los": los}

static func _grab(held: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = held
	Input.parse_input_event(event)
	Input.flush_buffered_events()
