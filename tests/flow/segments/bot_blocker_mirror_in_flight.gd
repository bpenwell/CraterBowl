extends "res://tests/flow/segment.gd"
## #938: the bot QB has thrown, and with the pass in the air a human rusher's juke still draws the
## bot center's mirror after its delay. Before #938 the center had no input during the flight, so
## every juke in it landed.

const Driver := preload("res://tests/flow/bot_blocker_mirror_driver.gd")
const T := preload("res://src/sim/tuning.gd")

var driver := Driver.new()

func setup() -> void:
	check(driver.setup(main) and driver.throw(main), "a Normal bot center grabs the human rusher and the bot QB throws")

func steps() -> Array:
	return [
		[1, func(): flow._hold(KEY_A, true)],
		[3, func(): check(driver.rusher.mirror_t > 0.0 and is_zero_approx(driver.rusher.leverage),
			"with the pass in the air the held movement key starts a juke and the bot waits")],
		[12, func():
			flow._hold(KEY_A, false)
			check(main.world.ball.state == main.world.ball.State.IN_FLIGHT and main.world.forward_pass_thrown, "the pass is still in the air")
			check(is_equal_approx(driver.rusher.leverage, T.MIRROR_GAIN), "the bot's delayed mirror wins leverage mid-flight")],
	]
