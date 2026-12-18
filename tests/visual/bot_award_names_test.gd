extends "res://tests/visual/harness.gd"
## #262: the real match-final path names bot award picks and preserves human names.

const Tick := preload("res://src/sim/tick.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.opening_kickoff = false
	game.configure(7)
	game.series.start(0, 40.0)
	game.profile_path = "user://test_bot_awards_profile.json"
	game.leaderboard_path = "user://test_bot_awards_leaderboard.json"
	game.ranked_path = "user://test_bot_awards_ranked.json"
	game.replay_dir = "user://test_bot_awards_replays"
	game.lobby.add(game.LOCAL_PLAYER, "Ann")
	var human: int = game.my_id
	var runner: int = game.roster.slots[3]["athlete_id"]
	var defender: int = game.roster.slots[7]["athlete_id"]
	game.stats._add(human, "att", 15)
	game.stats._add(human, "comp", 12)
	game.stats._add(human, "pass_yds", 180)
	game.stats._add(human, "pass_td", 2)
	game.stats._add(runner, "car", 12)
	game.stats._add(runner, "rush_yds", 114)
	game.stats._add(runner, "rush_td", 2)
	game.stats._add(defender, "tkl", 4)
	game.stats._add(defender, "sack", 3)
	game.lobby.add(7, "LateSeat")
	game.roster.claim(7, game.roster.slot_of_athlete(defender))

	game.series.score = [21, 14]
	game.series._finish()
	game.start_postgame()
	var stage = game.postgame
	check(stage != null and stage.entries.size() == 3, "the final whistle prepares three award cards")
	if stage == null or stage.entries.size() != 3:
		finish()
		return
	stage.set_process(false)
	var names := ["SiltRush", "Ann", "OrbitSweep"]
	var ids := [runner, human, defender]
	var captures := ["bot-award-runner", "bot-award-human", "bot-award-defender"]
	for rank in ids.size():
		var entry: Dictionary = stage.entries[rank]
		check(entry.id == ids[rank], "impact ranking keeps the same athlete at rank %d" % rank)
		check(entry.name == names[rank], "rank %d keeps the recorded bot or human name" % rank)
		check(entry.owner == ("Ann" if rank == 1 else "Bot"), "display naming leaves the recorded owner alone")
		var enter := InputEventKey.new()
		enter.keycode = KEY_ENTER
		enter.pressed = true
		stage._unhandled_key_input(enter)
		for frame in 70:
			stage._process(Tick.DT)
		await process_frame
		var name_label: Label = stage.cards[rank].find_child("Name", true, false)
		check(name_label != null and name_label.is_visible_in_tree() and name_label.text == names[rank].to_upper(),
			"spotlight renders %s" % names[rank])
		await capture(captures[rank])
	finish()
