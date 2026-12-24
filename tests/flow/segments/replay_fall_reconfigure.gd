extends "res://tests/flow/segment.gd"
## #889: a tackled carrier's replay fall never stays stuck on a replay it was recording into.
## Mid-fall, a reconfigure (a fresh replay, then ReplayMotion.on_configure, in main.configure's
## order, keeping his view) stops the recording, and his next fall records into the new replay.
## Handed yet another replay mid-fall, his same ReplayFall moves to it. Counts the recorders on his
## skeleton: a replay that's been swapped out gets no frames, so its track can't grow anyway.

var carrier_id := -1
var lb_id := -1

func setup() -> void:
	main.configure(7)
	main.auto_next = false
	main.auto_replay = false
	main.opening_kickoff = false
	main.ai.defense_enabled = false
	main.series.start(0, 40.0)
	main.set_controlled(main.my_id)

func steps() -> Array:
	return [
		[3, func(): flow._key(KEY_SPACE)],
		[29, _move_carrier],
		[33, _tackle],
		[46, _reconfigure],   # a beat after the dive's contact
		[50, _fall_again],
		[58, _hand_over],
		[62, _fall_again],
		[70, _check.bind("the same ReplayFall records into the replay it was handed")],
	]

func _move_carrier() -> void:
	var carrier = main.world.carrier()
	check(carrier != null, "Space snaps to the carrier")
	if carrier != null:
		carrier_id = carrier.id
		carrier.position.y += 1.5

func _tackle() -> void:
	if carrier_id < 0:
		return
	var lb = main.world.find_role(1, main.Athlete.Role.LB)
	lb_id = lb.id
	lb.position = main.world.get_athlete(carrier_id).position + Vector2(0, 1.0)
	lb.facing = Vector2(0, -1)
	check(main.world.tackle(lb_id), "the linebacker dives at the carrier")

## His frames recorded into the current replay.
func _frames() -> int:
	return main.replay.falls.reduce(func(n, t): return n + (t["at"].size() if t["id"] == carrier_id else 0), 0)

## ReplayFalls listening to his skeleton.
func _recorders() -> int:
	var sk: Skeleton3D = main.views[carrier_id]._skel
	return sk.skeleton_updated.get_connections().filter(func(c): return c["callable"].get_method() == &"_record_drawn").size()

## main.configure's Replay.new() and attach().
func _new_replay() -> void:
	if carrier_id >= 0:
		main.replay = main.Replay.new()
		main.replay.attach(main.world)

func _reconfigure() -> void:
	if carrier_id < 0:
		return
	check(main.views[carrier_id].is_falling(), "he is down after the tackle")
	_check("his fall is recording")
	_new_replay()
	main.replay_motion.on_configure()
	check(_recorders() == 0, "the reconfigure stops it (%d recorders left)" % _recorders())

func _hand_over() -> void:
	_check("his next fall records into the new replay")
	_new_replay()

## A live hit on the way down, as replay_tackle_fall.gd does.
func _fall_again() -> void:
	if carrier_id < 0:
		return
	main._on_world_event("tackle", {"carrier": carrier_id, "by": lb_id})
	check(main.views[carrier_id].is_falling(), "the hit has him falling")

func _check(what: String) -> void:
	if carrier_id >= 0:
		check(_frames() > 0 and _recorders() == 1, "%s (%d frames, %d recorders)" % [what, _frames(), _recorders()])
