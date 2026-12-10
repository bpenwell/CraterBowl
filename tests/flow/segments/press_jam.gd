extends "res://tests/flow/segment.gd"
## #35 press / jam through the real input. (1) You are a CB pressing a WR at the line (offense
## bots off, so he holds his spot): holding Grab (the pad's LT key that main.gd reads every
## tick, like right mouse) winds you up and jams him:
## the `jam` event names you both, he stumbles and the line HUD pops JAM. (2) You are a WR against a
## bot CB who always jams: as his hands go up you press R (the real dash key) and release through
## it: the event says release and the CB stumbles instead.
const Athlete := preload("res://src/sim/athlete.gd")
const Controls := preload("res://src/ui/controls.gd")
const Press := preload("res://src/sim/press.gd")

var jams: Array = []
var loser_stumbling: Array = []   # per jam event: did the side that lost it stumble on that tick
var saved_profile := {}
var cb = null
var wr = null
var windup_seen := false
var dashed := false

func setup() -> void:
	main.configure(7)
	main.series.huddles = false
	main.series.start(1, 40.0)   # the bots have the ball: you defend
	main.world.event.connect(func(n, d):
		if n == "jam":
			if cb == null or d["by"] != cb.id:
				return   # the other CB's tries on the second play
			jams.append(d)
			var loser = main.world.get_athlete(d["by"] if d["outcome"] != "jam" else d["id"])
			loser_stumbling.append(loser != null and loser.is_stumbling()))

func steps() -> Array:
	var out := [
		[2, func():
			var w = main.world
			cb = w.find_role(w.offense_team ^ 1, Athlete.Role.CB)
			main.set_controlled(cb.id)
			main.ai.offense_enabled = false
			check(w.snap(), "press: the bots snap")],
		[14, func():
			var w = main.world
			wr = _nearest_wr(w, cb)
			cb.position = wr.position + Vector2(0.0, 1.0)   # in his face, inside JAM_REACH
			flow._hold(Controls.PAD_ONLY_KEYS["grab"], true)],
		[16, func():
			check(cb.jam_ticks > 0 and cb.blocking, "press: Grab winds the CB up, hands up")],
		[34, func():
			flow._hold(Controls.PAD_ONLY_KEYS["grab"], false)
			check(jams.size() == 1, "press: one jam (%d)" % jams.size())
			if jams.size() == 1:
				check(jams[0] == {"by": cb.id, "id": wr.id, "outcome": "jam"}, "press: you jam the WR: %s" % str(jams[0]))
			check(wr.is_stumbling(), "press: the jammed WR stumbles")
			check(main.line_hud.cue_log.has("JAM"), "press: the line HUD pops JAM")
			main.ai.offense_enabled = true
			flow._force_dead_if_live()],
		[40, func():
			jams.clear()
			loser_stumbling.clear()
			var w = main.world
			main.series.start(0, 40.0)   # now you have the ball
			wr = w.find_role(w.offense_team, Athlete.Role.WR)
			main.set_controlled(wr.id)
			saved_profile = main.ai.profiles[w.offense_team ^ 1]
			main.ai.profiles[w.offense_team ^ 1] = saved_profile.merged({"jam": 1.0}, true)   # this CB always jams
			cb = _nearest_cb(w, wr)
			main.input_override = Vector2(0, 1)
			check(w.snap(), "release: you snap")],
		[100, func():
			check(windup_seen, "release: the bot CB wound up on you")
			check(dashed, "release: R dashed during the windup")
			check(jams.size() == 1 and jams[0]["outcome"] == "release" and jams[0]["id"] == wr.id,
				"release: your dash beat the jam: %s" % str(jams))
			check(loser_stumbling == [true], "release: the beaten CB stumbled")
			check(main.line_hud.cue_log.has("RELEASE"), "release: the line HUD pops RELEASE")
			main.input_override = null
			main.ai.profiles[main.world.offense_team ^ 1] = saved_profile
			flow._force_dead_if_live()],
	]
	for f in range(41, 100):
		out.append([f, _watch])
	return out

## Per frame of the second play: once the bot CB's windup on you shows, press R 5 ticks into it,
## so the dash (DASH_TIME) is still going when his hands come down.
func _watch() -> void:
	if cb == null or dashed or cb.jam_ticks <= 0:
		return
	windup_seen = true
	if cb.jam_ticks > Press.windup_ticks() - 5:
		return
	flow._key(KEY_R)
	dashed = wr.move_t > 0.0

func _nearest_wr(w, a):
	var best = null
	for r in w.athletes:
		if r.team == w.offense_team and r.role == Athlete.Role.WR and (best == null or r.position.distance_to(a.position) < best.position.distance_to(a.position)):
			best = r
	return best

func _nearest_cb(w, a):
	var best = null
	for r in w.athletes:
		if r.team != w.offense_team and r.role == Athlete.Role.CB and (best == null or r.position.distance_to(a.position) < best.position.distance_to(a.position)):
			best = r
	return best
