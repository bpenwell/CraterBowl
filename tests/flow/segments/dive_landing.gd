extends "res://tests/flow/segment.gd"
## #587: drive F through the real match input and sample the body lift as the dive lands.

var diver_id := -1
var samples := 0
var last_lift := 0.0
var largest_drop := 0.0

func setup() -> void:
	main.configure(3)
	main.ai.offense_enabled = false
	main.ai.defense_enabled = false
	main.series.start(0, 40.0)
	diver_id = main.world.find_role(0, main.Athlete.Role.WR).id
	main.set_controlled(diver_id)

func steps() -> Array:
	var out := [[2, _dive]]
	for frame in range(20, 53):
		out.append([frame, _sample_lift])
	out.append([53, _finish])
	return out

func _dive() -> void:
	var carrier = main.world.find_role(0, main.Athlete.Role.QB)
	var diver = main.world.get_athlete(diver_id)
	diver.position = Vector2(13, 46)
	diver.facing = Vector2(1, 0)
	main.world.start_live_with(carrier.id)
	flow._key(KEY_F)
	check(diver.is_diving(), "F launches a live dive")

func _sample_lift() -> void:
	var view = main.views[diver_id]
	if view._cur != view.PRONE_CLIP:
		return
	var lift: float = view._prone_lift
	if samples > 0:
		largest_drop = maxf(largest_drop, last_lift - lift)
	last_lift = lift
	samples += 1

func _finish() -> void:
	check(samples >= 20, "the diver lands in the prone clip")
	check(largest_drop < 0.14, "the body lift eases down after landing (largest step %.3f m)" % largest_drop)
