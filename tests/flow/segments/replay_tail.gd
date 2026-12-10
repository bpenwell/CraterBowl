extends "res://tests/flow/segment.gd"
## #561: a highlight replays itself only once the tackled carrier is back on his feet, and its clip
## shows him go down and get up. A V replay opened mid-fall ends the clip there: the live fall is
## cut short, so later frames would show him pop up.

const AUTO_AT := 170     # the auto replay has started (tackle at 33, a beat to contact, then 1.96 s)
const OVER_AT := 520     # and has ended
const EARLY := 600       # the V replay's play starts here

var view = null
var head := 0.0          # yd up, as drawn
var low := INF           # the lowest and the last of the auto replay
var last := 0.0
var cut_end := -1

func setup() -> void:
	_line_up()
	main.auto_replay = true

func _line_up() -> void:
	main.configure(7)
	main.auto_next = false
	main.auto_replay = false
	main.opening_kickoff = false
	main.pov_enabled = false
	main.ai.offense_enabled = false
	main.ai.defense_enabled = false
	main.series.start(0, 30.0)
	main.set_controlled(main.my_id)

func steps() -> Array:
	var out := [
		[3, func(): flow._key(KEY_SPACE)],
		[29, _run.bind(25.0)],
		[33, _tackle],
		[140, func(): check(main.world.phase == main.World.Phase.DEAD and not main.replay_active, "no replay while he gets up")],
		[AUTO_AT, _check_auto],
		[OVER_AT, _check_shown],
		[EARLY, _line_up],
		[EARLY + 3, func(): flow._key(KEY_SPACE)],
		[EARLY + 29, _run.bind(3.0)],
		[EARLY + 33, _tackle],
		[EARLY + 60, _open_early],
		[EARLY + 70, func(): flow._key(KEY_V)],
		[EARLY + 200, _check_cut],
	]
	for f in range(AUTO_AT + 1, OVER_AT):
		out.append([f, _watch])
	out.sort_custom(func(a, b): return a[0] < b[0])
	return out

func _run(yards: float) -> void:
	var c = main.world.carrier()
	check(c != null, "he has the snap")
	if c == null:
		return
	c.position.y += yards
	view = main.views[c.id]
	view._skel.skeleton_updated.connect(func(): head = _head_y())

func _head_y() -> float:
	var sk: Skeleton3D = view._skel
	return (sk.global_transform * sk.get_bone_global_pose(sk.find_bone("Head")).origin).y

func _tackle() -> void:
	var w = main.world
	var c = w.carrier()
	var lb = w.find_role(1, main.Athlete.Role.LB)
	lb.position = c.position + Vector2(0, 1.0)
	lb.facing = Vector2(0, -1)
	check(w.tackle(lb.id), "the linebacker dives at him")

func _check_auto() -> void:
	var p: Dictionary = main.replay.last_play()
	check(main.replay_active and main.replay_auto, "the highlight replays itself (%s)" % p.get("summary", ""))
	check(p["end"] - p["whistle"] >= 58, "its clip runs on until he is up (%d frames)" % (p["end"] - p["whistle"]))

func _watch() -> void:
	if main.replay_active and main.replay.time > main.replay.last_play()["whistle"] + 5:
		low = minf(low, head)
		last = head

func _check_shown() -> void:
	check(not main.replay_active, "the replay ends on its own")
	check(low < 0.7, "it showed him on the turf (head %.2f yd up)" % low)
	check(last > 1.3 and last < 2.0, "and then back on his feet (head %.2f yd up)" % last)

func _open_early() -> void:
	check(view.is_falling(), "V while he is still down")
	flow._key(KEY_V)
	check(main.replay_active, "V opens the replay")
	var p: Dictionary = main.replay.last_play()
	cut_end = p["end"]
	check(cut_end > p["whistle"] + 5, "with the fall so far (%d frames)" % (cut_end - p["whistle"]))

func _check_cut() -> void:
	var r = main.replay
	check(not main.replay_active and r.frames.size() > cut_end + 30, "back live, recording goes on")
	check(r.last_play()["end"] == cut_end, "the clip still ends where V cut the fall (%d, was %d)" % [r.last_play()["end"], cut_end])
	check(r.falls.size() == 1 and r.falls_at(cut_end).has(view.athlete.id), "and he is still down on its last frame")
