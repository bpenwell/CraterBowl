extends "res://tests/visual/harness.gd"
## #29: a season's first 5 ranked games are placements. The FINAL HUD's rating line hides the tier
## and reads `Placement 3/5` after the third, and the win moved the rating by the widened K (64/2).
## Real path: a ranked final whistle with a human rival, match_awards records the host's ranked file.

const Ranked := preload("res://src/sim/ranked.gd")
const MINE := "00112233445566aa"
const RIVAL := "feedfacecafebeef"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.opening_kickoff = false
	game.toss_cutscene = false
	game.ranked_match = true
	game.ranked_path = "user://test_placement_ranked.json"
	game.profile_path = "user://test_placement_profile.json"
	game.leaderboard_path = "user://test_placement_lb.json"
	game.profile.install_id = MINE
	# Two placement games already played this season (1-1); the rival is brand new.
	var rk := Ranked.new()
	rk.season = Ranked.season_id(Time.get_unix_time_from_system())
	rk.get_player(Ranked.id_key(MINE)).merge({"games": 2, "wins": 1}, true)
	check(rk.save(game.ranked_path), "seeded ranked file")
	var series = game.series
	series.start(0, 30.0)
	game.set_controlled(game.my_id)
	var mine: int = game.world.get_athlete(game.my_id).team
	game.lobby.players[99] = {"name": "Rival", "ready": true}
	game.peer_installs[99] = RIVAL
	game.roster.auto_assign_team(99, 1 - mine)
	series.score = [7, 0] if mine == 0 else [0, 7]
	series.clock.quarter = 4
	series.clock.remaining = 0.0
	game.world.phase = game.World.Phase.DEAD
	series.last_result = {"type": "incomplete"}
	series.next_play()   # the real final whistle: ranked result, XP and awards lines
	for frame in 160:   # banners and camera easing settle
		await process_frame
	var text: String = game.hud.text
	check(series.is_final(), "match is final")
	check(text.find("RATING 1032 Placement 3/5 (2-1) (+32)") >= 0, "FINAL HUD shows the placement line (%s)" % text)
	var saved := Ranked.new()
	saved.load_file(game.ranked_path)
	check(int(saved.players[Ranked.id_key(MINE)]["games"]) == 3, "third placement game saved")
	check(saved.label(Ranked.id_key(RIVAL)).find("968 Placement 1/5 (0-1)") == 0, "the rival's first placement loss is -32: %s" % saved.label(Ranked.id_key(RIVAL)))
	await capture("placement-final-hud")
	finish()
