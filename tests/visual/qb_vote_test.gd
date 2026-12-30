extends "res://tests/visual/harness.gd"
## #857: the public QB election panel. An offline main gets the host's rounds through the client's
## real event path (_on_world_event) and the vote keys (1 next, 2 vote) through the viewport:
## - qb-vote-open:     VOTE FOR YOUR QB with each teammate's career QBR (Ann has no passes: "-"),
##                     the highlight moved to Ben by one press of 1
## - qb-vote-voted:    after 2, "You voted Ben" and the host's echo with Ben's two votes
## - qb-vote-elected:  the result, QB: BEN, 2 of 3 votes
## - qb-revote-halftime: the halftime re-vote, a fresh round (nobody has voted in it yet)
## The match runs at --fixed-fps, so the countdown reads the same seconds on every run.

const ROUND := [[0, "Ann", -1.0, 0], [1, "Ben", 119.8, 1], [2, "Cid", 74.2, 0]]

func _initialize() -> void:
	_run.call_deferred()

func _key(code: int) -> void:
	var k := InputEventKey.new()
	k.keycode = code
	k.pressed = true
	root.push_input(k)

func _run() -> void:
	var launch = root.get_node("Launch")
	launch.settings_path = "user://test_qb_vote_settings.cfg"
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.opening_kickoff = false
	game.toss_cutscene = false
	game.series.start(0, 30.0)   # a scrimmage down: no toss or try owns the 1 / 2 keys
	await process_frame
	game.set_physics_process(false)
	game.profile_path = "user://test_qb_vote_profile.json"
	game.leaderboard_path = "user://test_qb_vote_leaderboard.json"
	game.replay_dir = "user://test_qb_vote_replays"
	var vote = game.ctx.qb_election
	check(game.world.get_athlete(game.my_id).team == 0, "we play for team 0, the team the rounds are for")
	check(not vote.layer.visible, "no panel before the host opens a round")
	game._on_world_event("qb_vote", {"team": 1, "r": 1, "t": 12.5, "c": ROUND.duplicate(true)})
	check(not vote.layer.visible, "the other team's round stays off our screen")
	game._on_world_event("qb_vote", {"team": 0, "r": 1, "t": 12.5, "c": ROUND.duplicate(true)})
	_key(KEY_1)
	await process_frame
	var panel: Control = vote.layer.get_child(0)
	check(vote.layer.visible and vote.title.text == "VOTE FOR YOUR QB  13" and vote.body.text == "   Ann   QBR -   0 votes
> Ben   QBR 119.8   1 vote
   Cid   QBR 74.2   0 votes
1: next  ·  2: vote", "the open round lists each QBR, 1 moved the highlight to Ben (%s / %s)" % [vote.title.text, vote.body.text])
	check(root.get_visible_rect().encloses(panel.get_global_rect()), "the panel fits the viewport")
	await capture("qb-vote-open")

	_key(KEY_2)
	await process_frame
	check(vote.voted == 1, "2 votes for the highlighted candidate")
	var echo := ROUND.duplicate(true)
	echo[1][3] = 2
	game._on_world_event("qb_vote", {"team": 0, "r": 1, "t": 9.5, "c": echo})   # the host's echo
	await process_frame
	check(vote.body.text.ends_with("Ben   QBR 119.8   2 votes\n   Cid   QBR 74.2   0 votes\nYou voted Ben"),
		"the panel shows our vote and the host's count (%s)" % vote.body.text)
	await capture("qb-vote-voted")

	game._on_world_event("qb_elect", {"team": 0, "r": 1, "qb": 0, "n": "Ben", "votes": 2, "of": 3, "moves": {1: 0, 0: 1}})
	await process_frame
	check(vote.shown.is_empty() and vote.title.text == "QB: BEN" and vote.body.text == "2 of 3 votes",
		"the result names the new QB (%s / %s)" % [vote.title.text, vote.body.text])
	check(game.my_id == 0, "offline, a move in the result never re-seats us (only a connected client follows it)")
	await capture("qb-vote-elected")

	game._on_world_event("qb_vote", {"team": 0, "r": 2, "t": 15.0, "c": ROUND.duplicate(true)})
	await process_frame
	check(vote.voted == -1 and vote.title.text == "HALFTIME QB RE-VOTE  15" and vote.body.text.begins_with("> Ann"),
		"halftime opens a fresh round (%s / %s)" % [vote.title.text, vote.body.text])
	await capture("qb-revote-halftime")
	finish()
