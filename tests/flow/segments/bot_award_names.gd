extends "res://tests/flow/segment.gd"
## #262: a match driven through the regular controls shows a bot's name on its spotlight card.

var runner: int

func setup() -> void:
	main.opening_kickoff = false
	main.configure(7)
	main.auto_next = false
	main.pov_enabled = false
	main.series.start(0, 40.0)
	main.world.start_live_with(main.my_id)
	runner = main.roster.slots[3]["athlete_id"]
	main.stats._add(runner, "car", 8)
	main.stats._add(runner, "rush_yds", 100)
	main.stats._add(runner, "rush_td", 2)

func steps() -> Array:
	return [
		[2, func():
			main.aim_point = Vector2(main.world.field.width * 0.5, 52.0)
			flow._key(KEY_J)
			check(main.world.forward_pass_thrown, "J throws the final play through match input")],
		[6, func():
			main.series.score = [14, 7]
			main.series._finish()
			main.start_postgame()
			check(main.postgame != null, "the final whistle opens Players of the Game")
			var enter := InputEventKey.new()
			enter.keycode = KEY_ENTER
			enter.pressed = true
			main.postgame._unhandled_key_input(enter)
			var label: Label = main.postgame.cards[0].find_child("Name", true, false)
			check(main.postgame.entries[0].id == runner and label.text == "SILTRUSH",
				"Enter opens the bot runner's named card")
			main.postgame.get_parent().queue_free()
			main.postgame = null
			main.postgame_done = true],
	]
