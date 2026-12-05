extends "res://tests/visual/harness.gd"
## #26: the Rematch vote over Players of the Game at the final whistle of an online match.
## An offline main gets the host's tally through the client's real event path (_on_world_event),
## R through the viewport's real key path, and main's real start_postgame() / finish_postgame():
## - rematch-vote-open:     REMATCH? with both choices (#695: R same teams, F shuffle teams by
##                          rating), 1 of 3 in (1 shuffle), 2 needed
## - rematch-vote-waiting:  after R, REMATCH: YOU'RE IN; the presentation ended and the voter
##                          holds on the stage (no menu, the stage's continue hint gone)
## - rematch-vote-shuffle:  a new vote, F: SHUFFLE: YOU'RE IN, and the host's echo 2 of 4 in (1 shuffle)
## The POTG clock is driven by hand and held on the intro beat (no confetti), so the captures repeat.

const SAMPLE := [
	{"id": 3, "team": 0, "pos": "QB", "name": "Ace", "number": 12, "title": "PLAYER OF THE GAME", "lines": ["18/24  246 YDS  3 TD"]},
	{"id": 19, "team": 1, "pos": "LB", "name": "Rival", "number": 54, "title": "DEFENSIVE STANDOUT", "lines": ["9 TKL  2 SACK  1 INT"]}]

func _initialize() -> void:
	_run.call_deferred()

## Step the POTG beat at a fixed rate, holding it (as team_logos_postgame_test.gd does).
func _drive(stage) -> void:
	for i in 40:
		stage._process(1.0 / 30.0)
		stage.step_t = minf(stage.step_t, 1.2)
	await process_frame
	await process_frame

func _run() -> void:
	var launch = root.get_node("Launch")
	launch.settings_path = "user://test_rematch_vote_settings.cfg"
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.opening_kickoff = false
	await process_frame
	game.set_physics_process(false)
	game.profile_path = "user://test_rematch_vote_profile.json"
	game.leaderboard_path = "user://test_rematch_vote_leaderboard.json"
	game.replay_dir = "user://test_rematch_vote_replays"
	game.series.score = [28, 17]
	game.potg = SAMPLE.duplicate(true)
	launch.from_menu = true   # without the hold, finish_postgame() would return to the menu

	game.start_postgame()
	var stage = game.postgame
	check(stage != null, "the final whistle path starts Players of the Game")
	if stage == null:
		finish()
		return
	stage.set_process(false)
	await _drive(stage)
	var vote = game.rematch
	check(not vote.layer.visible, "no vote shows before the host opens one")
	game._on_world_event("rematch_vote", {"yes": 1, "of": 3, "shuffle": 1})
	await process_frame
	var panel: Control = vote.layer.get_child(0)
	check(vote.layer.visible and vote.title.text == "REMATCH?"
		and vote.sub.text == "R: same teams  ·  F: shuffle teams by rating
1 of 3 in (1 shuffle), 2 needed",
		"the open vote names the key and the tally (%s / %s)" % [vote.title.text, vote.sub.text])
	check(root.get_visible_rect().encloses(panel.get_global_rect()), "the vote panel fits the viewport")
	check(not panel.get_global_rect().intersects(stage.hint_box.get_global_rect()), "the vote panel clears the stage's hint")
	await capture("rematch-vote-open")

	var r := InputEventKey.new()
	r.keycode = KEY_R
	r.pressed = true
	root.push_input(r)
	await process_frame
	check(vote.voted and not vote.shuffle and vote.holds() and vote.title.text == "REMATCH: YOU'RE IN"
		and vote.sub.text == "Waiting for 1 more vote  ·  1 of 3 in (1 shuffle)",
		"R votes; the panel waits for the rest (%s / %s)" % [vote.title.text, vote.sub.text])
	stage.skip()   # the presentation ends -> finished -> main.finish_postgame()
	for frame in 4:
		await process_frame
	check(current_scene == game and game.postgame == stage and not game.postgame_done, "the voter holds on the stage instead of leaving for the menu")
	check(not stage.hint_box.visible, "the stage's continue hint is gone while the voter holds")
	await capture("rematch-vote-waiting")

	vote.on_configure()   # a fresh vote (the next match's whistle): this time F votes Shuffle
	game._on_world_event("rematch_vote", {"yes": 1, "of": 4, "shuffle": 0})
	var f := InputEventKey.new()
	f.keycode = KEY_F
	f.pressed = true
	root.push_input(f)
	await process_frame
	game._on_world_event("rematch_vote", {"yes": 2, "of": 4, "shuffle": 1})   # the host's echo
	await process_frame
	check(vote.voted and vote.shuffle and vote.title.text == "SHUFFLE: YOU'RE IN"
		and vote.sub.text == "Waiting for 1 more vote  ·  2 of 4 in (1 shuffle)",
		"F votes Shuffle; the host's echo counts it (%s / %s)" % [vote.title.text, vote.sub.text])
	check(root.get_visible_rect().encloses(panel.get_global_rect()), "the Shuffle panel fits the viewport")
	await capture("rematch-vote-shuffle")
	finish()
