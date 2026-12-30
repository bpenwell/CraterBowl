extends "res://tests/flow/segment.gd"
## #887: you rush a bot punt as the DL. Once the punter has the snap you press F (the real dive key,
## through main's input handler) at him 0.15 s before the bot punts (`SNAP_TIME` + `AI_KICK_HOLD`, #914) and the ball hits you
## mid-dive: it's blocked, the same live ball as a standing block.
const Athlete := preload("res://src/sim/athlete.gd")
const T := preload("res://src/sim/tuning.gd")

var dl = null
var punter = null
var dove_at_frame := false
var kicked_while_diving := false
var blocked := {}
var diving_at_block := false

func setup() -> void:
	main.configure(7)
	main.series.huddles = false
	main.ai.defense_enabled = false   # your teammates stand; only you rush
	var mine: int = main.world.get_athlete(main.my_id).team
	main.series.start(1 - mine, 30.0)
	main.series.downs.down = 4
	check(main.series.call_kick("punt"), "the bots line up to punt")
	dl = main.world.find_role(mine, Athlete.Role.DL)
	main.set_controlled(dl.id)
	main.world.event.connect(func(n, d):
		if n == "kick":
			kicked_while_diving = dl.is_diving()
		elif n == "kick_blocked":
			blocked = d
			diving_at_block = dl.is_diving())

func steps() -> Array:
	var out := [[2, func(): check(main.world.snap(), "the bots snap the punt")]]
	for frame in range(3, 40):
		out.append([frame, _dive_once_the_punter_has_it])
	out.append([70, _blocked])
	return out

func _dive_once_the_punter_has_it() -> void:
	var w = main.world
	punter = w.kicker()
	if dove_at_frame or not w.ball.is_held_by(punter.id) or w.play_time < T.SNAP_TIME + T.AI_KICK_HOLD["punt"] - 0.15:
		return
	dove_at_frame = true
	for a in w.athletes:   # out of the way: only the punter and you play (#914: the line blocks from the snap, so unblock too)
		a.engaged_with = -1
		if a != punter and a != dl:
			a.position = Vector2(1.0 + a.id * 0.5, w.field.length * 0.5)
			a.velocity = Vector2.ZERO
	dl.position = punter.position + Vector2(0, 4.0)
	dl.facing = Vector2(0, -1)
	flow._key(KEY_F)
	check(dl.is_diving(), "F dives at the punter")

func _blocked() -> void:
	check(dove_at_frame, "the punter got the snap")
	check(kicked_while_diving, "the bot punts while you are mid-dive")
	check(blocked.get("by", -1) == dl.id, "the diving DL blocks the punt (%s)" % [blocked])
	check(diving_at_block, "blocked mid-dive")
	check(main.world.kick_blocked and main.world.phase == main.World.Phase.LIVE, "a blocked punt is a live ball")
