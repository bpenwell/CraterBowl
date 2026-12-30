extends "res://tests/flow/segment.gd"
## #839: you are the center holding Grab on a Normal bot rusher. He squares up, then jukes on his
## beat (AI_JUKE_EVERY into the grab); you see the juke open the mirror window and answer it with
## the movement key on his side, through the real input handler, and the bar moves your way.

const Driver := preload("res://tests/flow/bot_rusher_juke_driver.gd")
const LinePlay := preload("res://src/sim/line_play.gd")
const T := preload("res://src/sim/tuning.gd")

var driver := Driver.new()

func setup() -> void:
	check(driver.setup(main), "you hold Grab on a Normal bot rusher in pass pro")

func steps() -> Array:
	return [
		[12, func(): check(driver.rusher.engaged_with == driver.blocker.id and driver.rusher.mirror_t == 0.0
			and is_zero_approx(driver.rusher.leverage), "he squares up until his beat")],
		[22, func():
			check(driver.rusher.mirror_t > 0.0 and driver.rusher.mirror_side == driver.side and is_zero_approx(driver.rusher.leverage),
				"the bot jukes on his beat and opens the mirror window")
			flow._hold(driver.key, true)],
		[28, func():
			flow._hold(driver.key, false)
			Driver.grab(false)
			check(is_equal_approx(driver.rusher.leverage, T.MIRROR_GAIN), "your mirror wins the window: %.2f" % driver.rusher.leverage)],
	]
