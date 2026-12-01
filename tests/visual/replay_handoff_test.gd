extends "res://tests/visual/harness.gd"
## #569: opening and closing a replay hands the views over at once. A receiver lies prone
## after a dive and a teammate taunts; V opens the replay (paused on its first frame): the
## receiver stands at his recorded spot with no blend up from the turf and no live taunt
## bubble. V again: he is straight back prone, the bubble back. Captures `replay-handoff-open`
## and `replay-handoff-live`. Checks per frame live in tests/flow/segments/replay_pose_handoff.gd.

const PlayerNode := preload("res://src/game/player.gd")

var game
var world
var cam: Camera3D
var wr
var taunter

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.auto_next = false
	game.auto_replay = false
	game.pov_enabled = false
	game.ai.offense_enabled = false
	game.ai.defense_enabled = false
	game.series.start(0)
	game.set_controlled(game.my_id)
	game.input_override = Vector2.ZERO
	cam = Camera3D.new()
	cam.fov = 50.0
	root.add_child(cam)
	await physics_frame
	world = game.world
	_key(KEY_SPACE)
	check(world.phase == game.World.Phase.LIVE, "Space snaps")
	wr = world.find_role(0, game.Athlete.Role.WR)
	taunter = _nearest_teammate(wr)
	await _ticks(12)   # the replay opens on him standing
	game.set_controlled(wr.id)
	_key(KEY_F)
	check(wr.is_diving(), "F: the receiver dives")
	await _ticks(25)
	var qb = world.carrier()
	var lb = world.find_role(1, game.Athlete.Role.LB)
	lb.position = qb.position + Vector2(0, 1.0)
	lb.facing = Vector2(0, -1)
	check(world.tackle(lb.id), "the QB is tackled: dead ball")
	check(world.emote(taunter.id, "nod"), "a teammate taunts")
	await _ticks(3)
	var v = game.views[wr.id]
	var t = game.views[taunter.id]
	check(v._cur == PlayerNode.PRONE_CLIP and t.bubble.visible, "live: the receiver lies prone, the taunt bubble is up")

	_key(KEY_V)
	game.replay.paused = true   # held on the replay's first frame
	await _frames(3)
	check(v.replay_flags >= 0 and v._cur != PlayerNode.PRONE_CLIP, "replay: the receiver stands (%s)" % v._cur)
	check(_head_y(v) > 1.2, "with no blend up from prone (head %.2f m)" % _head_y(v))
	check(not t.bubble.visible, "replay: no live taunt bubble")
	_aim()
	await capture("replay-handoff-open")

	_key(KEY_V)
	await _ticks(2)
	await _frames(1)
	check(v.replay_flags < 0 and v._dove and v._cur == PlayerNode.PRONE_CLIP, "back live: prone again (%s)" % v._cur)
	check(_head_y(v) < 0.8, "on the turf at once (head %.2f m)" % _head_y(v))
	check(t.bubble.visible, "back live: the taunt bubble is back")
	_aim()
	await capture("replay-handoff-live")
	finish()

func _key(code: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	game._unhandled_key_input(ev)

func _ticks(n: int) -> void:
	for i in n:
		await physics_frame

func _frames(n: int) -> void:
	for i in n:
		await process_frame

## From behind the offense, framing the receiver and the taunter.
func _aim() -> void:
	var a: Vector3 = game.views[wr.id].global_position
	var b: Vector3 = game.views[taunter.id].global_position
	var mid := (a + b) * 0.5 + Vector3.UP
	cam.global_position = mid + Vector3(0.0, 4.0, 6.0 + a.distance_to(b) * 0.9)
	cam.look_at(mid)
	cam.make_current()

func _nearest_teammate(a):
	var best = null
	for o in world.athletes:
		if o.team == a.team and o.id != a.id and o.role != game.Athlete.Role.QB \
				and (best == null or o.position.distance_to(a.position) < best.position.distance_to(a.position)):
			best = o
	return best

func _head_y(v) -> float:
	var sk: Skeleton3D = v._skel
	return (sk.global_transform * sk.get_bone_global_pose(sk.find_bone("Head")).origin).y - v.global_position.y
