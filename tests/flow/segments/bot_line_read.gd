extends "res://tests/flow/segment.gd"
## #840: the human rusher holds Low and runs at a Normal bot center that has seen him dip; the
## center goes HIGH over the dip and wins the opening read through the real keyboard path.

const Driver := preload("res://tests/flow/bot_line_read_driver.gd")
const LinePlay := preload("res://src/sim/line_play.gd")
const T := preload("res://src/sim/tuning.gd")

var driver := Driver.new()

func setup() -> void:
	check(driver.setup(main), "a Normal bot center faces the human rusher in pass pro")

func steps() -> Array:
	return [
		[1, func():
			flow._hold(KEY_C, true)
			flow._hold(KEY_W, true)],
		[40, func():
			flow._hold(KEY_W, false)
			flow._hold(KEY_C, false)
			check(driver.reads == [LinePlay.Outcome.WIN], "the bot goes HIGH over the dip: %s" % [driver.reads])
			check(driver.rusher.engaged_with == driver.blocker.id, "a won read grabs the rusher")
			check(is_equal_approx(driver.rusher.leverage, T.READ_WIN_LEVERAGE), "the bar starts the bot's way")
			check("WIN" in main.line_hud.live_cues(), "the WIN cue pops over the pair")],
	]
