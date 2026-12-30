extends "res://tests/flow/segment.gd"
## #950: keys 1 / 2 pick the coin toss only once the coin lands. Real keys (flow._key) on the
## opening toss (seed 0: we win). While the coin is in the air the cutscene lets 1 / 2 fall
## through to main's handler, which sends the toss action, and the sim (Match.choose_toss)
## refuses it: still TOSS, nothing chosen, the cutscene keeps flying. After the reveal, 1 receives.
## No capture here (headless): tests/visual/coin_toss_test.gd presses 1 / 2 just before its
## coin-toss-coin-in-air capture.

const LAND := 180   # 60 Hz: the coin lands TOSS_REVEAL (3 s) in

var air_t := 0.0

func setup() -> void:
	main.opening_kickoff = true
	main.toss_seed = 0   # HELIOS, the local team, wins
	main.configure(7)

func steps() -> Array:
	return [[10, _early], [LAND - 15, _late], [LAND + 20, _landed]]

func _tossing() -> bool:
	return main.series.state == main.Match.State.TOSS and main.series.toss_choice == "" and main.coin_toss != null

func _early() -> void:
	var ct = main.coin_toss
	check(ct != null and not ct.revealed() and main.series.state == main.Match.State.TOSS, "toss reveal: the coin is in the air")
	air_t = ct.t if ct else 0.0
	flow._key(KEY_1)
	flow._key(KEY_2)
	check(_tossing(), "1 / 2 while the coin is in the air do nothing (#950, %s)" % main.series.toss_choice)

func _late() -> void:
	var ct = main.coin_toss
	check(ct != null and not ct.revealed() and ct.t > air_t + 2.0, "the coin keeps flying (cutscene at %.2f s)" % (ct.t if ct else -1.0))
	flow._key(KEY_1)
	check(_tossing(), "1 just before the coin lands still does nothing (sim at %.2f s)" % main.series.toss_elapsed())

func _landed() -> void:
	var ct = main.coin_toss
	check(ct != null and ct.revealed() and main.series.state == main.Match.State.TOSS, "the coin has landed, the toss is open")
	flow._key(KEY_1)
	var mine: int = main.world.get_athlete(main.my_id).team
	check(main.series.state == main.Match.State.KICKOFF and main.series.toss_choice == "receive" and main.world.offense_team != mine, "key 1 after the reveal: you receive (toss reveal)")
