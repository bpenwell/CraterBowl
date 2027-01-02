extends "res://tests/flow/segment.gd"
## #963: in 7v7 the human QB snaps with Space and then holds the ball (no input) against a bot
## defense whose custom call drops all seven into zones, so nobody rushes. The status pill counts
## the throw clock's last seconds down and at THROW_CLOCK_RUSH the play ends anyway: SACK where he
## stood, 2nd down there after Enter.

const T := preload("res://src/sim/tuning.gd")
const Tick := preload("res://src/sim/tick.gd")
const LOS := 40.0

var spot := Vector2.ZERO

func setup() -> void:
	main.opening_kickoff = false
	main.configure(7)
	main.auto_next = false
	main.pov_enabled = false
	main.series.start(0, LOS)
	main.set_controlled(main.my_id)
	var assign := {}
	for slot in 7:
		assign[slot] = {"kind": "zone", "spot": Vector2(-15.0 + 5.0 * slot, 6.0 + 4.0 * (slot % 2))}
	check(main.world.call_custom_defense({"name": "All Zone", "assign": assign}), "the bot defense calls a no-rush custom defense")

func steps() -> Array:
	var clock_frames := int(T.THROW_CLOCK_RUSH * Tick.HZ)
	return [
		[1, func(): flow._key(KEY_SPACE)],
		[60, func():
			var qb = main.world.get_athlete(main.my_id)
			check(main.world.phase == main.World.Phase.LIVE and main.world.ball.is_held_by(qb.id) and qb.role == main.Athlete.Role.QB,
				"Space snaps it to the human 7v7 QB")
			check(main.world.custom_defense.get("name") == "All Zone", "the all-zone call is live")
			check(main.pres.overlay.status_l.text == "", "no count early in the down (%s)" % main.pres.overlay.status_l.text)
			spot = qb.position],
		[clock_frames - 30, func():
			var status: String = main.pres.overlay.status_l.text
			check(status.begins_with("THROW CLOCK ") and float(status.trim_prefix("THROW CLOCK ")) < 2.0, "the status pill counts the throw clock down (%s)" % status)
			check(main.world.phase == main.World.Phase.LIVE, "nobody has rushed the idle QB")
			check(main.world.get_athlete(main.my_id).position.distance_to(spot) < 0.5, "the QB hasn't moved")],
		[clock_frames + 60, func():
			var status: String = main.pres.overlay.status_l.text
			check(main.world.phase == main.World.Phase.DEAD, "the throw clock ends the play")
			check(main.world.dead_ball_spot.distance_to(spot) < 0.5, "sacked where he stood")
			check(status == "SACK  ·  %+d" % roundi(spot.y - LOS), "the dead-ball line says SACK (%s)" % status)
			flow._key(KEY_ENTER)],
		[clock_frames + 62, func():
			var d = main.series.downs
			check(d.down == 2 and is_equal_approx(d.los, spot.y), "2nd down at the sack spot (%d at %.1f)" % [d.down, d.los])],
	]
