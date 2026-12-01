extends "res://tests/flow/segment.gd"
## #569: opening and closing a replay (V) hands the view over at once. A diver lying prone
## stands for the replay's first frame without blending up from the turf, lies prone again
## (not the face-up get-up) when the replay closes, a live taunt bubble stays out of the
## replay, and a player standing still live doesn't jog off the replay's last movement.

const PlayerNode := preload("res://src/game/player.gd")

var wr = null      # dives with F, lies prone through the replay
var taunter = null
var stander = null # nudged off his recorded spot during the replay: must not jog back live

func setup() -> void:
	main.configure(7)
	main.pov_enabled = false
	main.ai.offense_enabled = false
	main.ai.defense_enabled = false
	main.series.start(0, 40.0)
	main.set_controlled(main.my_id)

func steps() -> Array:
	return [
		[3, _snap],
		[15, _dive],
		[40, _tackle_qb],
		[42, func(): check(main.world.emote(taunter.id, "nod"), "a lineman taunts after the whistle")],
		[44, _open_replay],
		[47, _check_replay_start],
		[50, _nudge_stander],
		[52, func(): flow._key(KEY_V); check(not main.replay_active, "V again: back to the game")],
		[55, _check_back_live],
	]

func _snap() -> void:
	flow._key(KEY_SPACE)
	var w = main.world
	check(w.phase == main.World.Phase.LIVE, "Space snaps (replay hand-over)")
	wr = w.find_role(0, main.Athlete.Role.WR)
	var ols: Array = w.athletes.filter(func(a): return a.team == 0 and a.role == main.Athlete.Role.OL)
	taunter = ols[0]
	stander = ols[1]

## A beat after the snap, so the replay opens on him still standing.
func _dive() -> void:
	main.set_controlled(wr.id)
	flow._key(KEY_F)
	check(wr.is_diving(), "F: the receiver dives")

func _tackle_qb() -> void:
	var w = main.world
	var qb = w.carrier()
	var lb = w.find_role(1, main.Athlete.Role.LB)
	lb.position = qb.position + Vector2(0, 1.0)
	lb.facing = Vector2(0, -1)
	check(w.tackle(lb.id), "the QB is tackled: dead ball")

func _open_replay() -> void:
	var v = main.views[wr.id]
	check(wr.is_grounded() and v._dove and v._cur == PlayerNode.PRONE_CLIP, "the diver lies prone (%s)" % v._cur)
	flow._key(KEY_V)
	check(main.replay_active, "V opens the replay")

func _check_replay_start() -> void:
	var v = main.views[wr.id]
	check(v.replay_flags >= 0 and not v._dove, "the replay drives the diver's view, not his live dive")
	check(_head_y(v) > 1.2, "first replay frames: the diver stands, no blend up from prone (head %.2f m)" % _head_y(v))
	var t = main.views[taunter.id]
	check(t.emote_t > 0.0 and not t.bubble.visible, "the live taunt bubble is hidden in the replay")

## Offline the match is paused under the replay: put the stander 0.3 yd off his recorded spot.
func _nudge_stander() -> void:
	var at: Vector2 = main.replay.sample()["pos"][stander.id]
	stander.position = at + Vector2(0.3, 0.0)
	stander.velocity = Vector2.ZERO

func _check_back_live() -> void:
	var v = main.views[wr.id]
	check(wr.is_grounded() and wr.recover_t > PlayerNode.GETUP_AT, "live, the diver is still down (%.2f s)" % wr.recover_t)
	check(v._dove and v._cur == PlayerNode.PRONE_CLIP, "back live, the diver lies prone again (%s), not the face-up get-up" % v._cur)
	check(_head_y(v) < 0.8, "and is on the turf at once, no blend down from the replay (head %.2f m)" % _head_y(v))
	var t = main.views[taunter.id]
	check(t.emote_t > 0.0 and t.bubble.visible, "the live taunt bubble is back")
	var s = main.views[stander.id]
	check(s._vel.length() < 0.5 and s._cur != "Jog_Fwd", "a still player doesn't jog on the spot (%s, %.2f yd/s)" % [s._cur, s._vel.length()])

func _head_y(v) -> float:
	var sk: Skeleton3D = v._skel
	if sk == null:
		return NAN
	return (sk.global_transform * sk.get_bone_global_pose(sk.find_bone("Head")).origin).y - v.global_position.y
