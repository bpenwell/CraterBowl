extends "res://tests/flow/segment.gd"
## #838: a human rusher holds the lateral movement key and the bot center mirrors after its delay.

const Driver := preload("res://tests/flow/bot_blocker_mirror_driver.gd")
const T := preload("res://src/sim/tuning.gd")

var driver := Driver.new()

func setup() -> void:
	check(driver.setup(main), "a Normal bot center grabs the human rusher")

func steps() -> Array:
	return [
		[1, func(): flow._hold(KEY_A, true)],
		[3, func(): check(driver.rusher.mirror_t > 0.0 and is_zero_approx(driver.rusher.leverage),
			"the held movement key starts a juke and the bot waits")],
		[12, func():
			flow._hold(KEY_A, false)
			check(is_equal_approx(driver.rusher.leverage, T.MIRROR_GAIN), "the bot's delayed mirror wins leverage")],
	]
