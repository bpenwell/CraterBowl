extends "res://tests/flow/segment.gd"
## #956: in 3v3 the human QB snaps with Space and then holds the ball (no input) against the bot
## defense's suggested Cover 2, where nobody rushes. The status pill counts the throw clock's last
## seconds down and at THROW_CLOCK the play ends anyway: SACK where he stood, 2nd down there after Enter.

const T := preload("res://src/sim/tuning.gd")
const Tick := preload("res://src/sim/tick.gd")
const LOS := 40.0

var spot := Vector2.ZERO

func setup() -> void:
	main.opening_kickoff = false
	main.configure(3)
	main.auto_next = false
	main.pov_enabled = false
	main.series.start(0, LOS)
	main.set_controlled(main.my_id)

func steps() -> Array:
	var clock_frames := int(T.THROW_CLOCK * Tick.HZ)
	return [
		[1, func(): flow._key(KEY_SPACE)],
		[3, func():
			var qb = main.world.get_athlete(main.my_id)
			check(main.world.phase == main.World.Phase.LIVE and main.world.ball.is_held_by(qb.id) and qb.role == main.Athlete.Role.QB,
				"Space snaps it to the human 3v3 QB")
			spot = qb.position],
		[60, func():
			check(main.pres.overlay.status_l.text == "", "no count early in the down (%s)" % main.pres.overlay.status_l.text)],
		[clock_frames - 60, func():
			var status: String = main.pres.overlay.status_l.text
			check(status.begins_with("THROW CLOCK ") and float(status.trim_prefix("THROW CLOCK ")) < 1.5, "the status pill counts the throw clock down (%s)" % status)
			check(main.world.phase == main.World.Phase.LIVE, "nobody has rushed the idle QB")],
		[clock_frames + 20, func():
			var status: String = main.pres.overlay.status_l.text
			check(main.world.phase == main.World.Phase.DEAD, "the throw clock ends the play")
			check(main.world.dead_ball_spot.distance_to(spot) < 0.5, "sacked where he stood")
			check(status == "SACK  ·  %+d" % roundi(spot.y - LOS), "the dead-ball line says SACK (%s)" % status)
			flow._key(KEY_ENTER)],
		[clock_frames + 22, func():
			var d = main.series.downs
			check(d.down == 2 and is_equal_approx(d.los, spot.y), "2nd down at the sack spot (%d at %.1f)" % [d.down, d.los])],
	]
