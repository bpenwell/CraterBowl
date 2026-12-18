extends "res://tests/flow/segment.gd"
## #821: while a Classic pass is in flight, mouse and RT use the same held reach.

const Driver := preload("res://tests/flow/catch_reach_driver.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Controls := preload("res://src/ui/controls.gd")

var receiver: Athlete
var previous_scene: Node
var previous_pad_last := false
var previous_translation: Dictionary

func setup() -> void:
	previous_scene = flow.current_scene
	flow.current_scene = main
	var launch: Node = flow.root.get_node("Launch")
	previous_pad_last = launch.pad_last
	previous_translation = launch._xlate
	receiver = Driver.setup(main)

func steps() -> Array:
	return [
		[1, func():
			flow._key(KEY_J)
			check(main.world.forward_pass_thrown, "J still throws the pass")
			main.set_controlled(receiver.id)
			Driver.place_pass(main.world, receiver, 2.5)
			Driver.mouse(true)],
		[3, func():
			check(receiver.reaching, "holding left click reaches for a pass")
			Driver.mouse(false)
			Driver.place_pass(main.world, receiver, 1.5)],
		[5, func():
			check(not receiver.reaching and not main.world.ball.is_held_by(receiver.id),
				"releasing left click restores automatic reach")
			Driver.place_pass(main.world, receiver, 2.5)
			flow.root.get_node("Launch")._xlate = Controls.translation(Controls.rebind({}, "throw", KEY_U))
			flow._hold(KEY_J, true)],
		[7, func():
			check(not receiver.reaching, "the old Throw key stops reaching after a rebind")
			flow._hold(KEY_J, false)
			flow._hold(KEY_U, true)],
		[9, func():
			check(receiver.reaching, "the rebound Throw key holds reach")
			flow._hold(KEY_U, false)],
		[11, func():
			check(not receiver.reaching, "the rebound Throw key releases reach")
			Driver.trigger(1.0)],
		[13, func():
			check(receiver.reaching, "holding the real RT input reaches through the pad mapper")
			Driver.place_pass(main.world, receiver, 1.5)],
		[15, func():
			check(main.world.ball.is_held_by(receiver.id), "the held trigger catches the wider pass")
			Driver.trigger(0.0)
			var launch: Node = flow.root.get_node("Launch")
			launch._xlate = previous_translation
			launch.pad_last = previous_pad_last
			flow.current_scene = previous_scene],
	]
