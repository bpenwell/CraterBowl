extends "res://tests/visual/harness.gd"
## #235 (part of #132): the team logos beside the team names after the final whistle.
## main.gd's real start_postgame() / finish_postgame() path, fed by the overlay's teams:
## - potg-team-logos-intro:      Players of the Game, both logos flank the FINAL score line
## - potg-team-logos-spotlight:  the first spotlight card, its team's logo on the team line
## - overview-team-logos:        the lobby's game overview, both logos on the scoreline
## The POTG clock is driven by hand (set_process off, fixed steps) and the lobby frozen, so the
## captures repeat. A picked team (overlay.set_teams, #234) reaches both views too.

const GameOverview := preload("res://src/ui/game_overview.gd")
const PotgStage := preload("res://src/ui/potg_stage.gd")
const LOGO := "res://assets/teams/%s.png"
const SAMPLE := [
	{"id": 3, "team": 0, "pos": "QB", "name": "Ace", "number": 12, "title": "PLAYER OF THE GAME", "lines": ["18/24  246 YDS  3 TD"]},
	{"id": 19, "team": 1, "pos": "LB", "name": "Rival", "number": 54, "title": "DEFENSIVE STANDOUT", "lines": ["9 TKL  2 SACK  1 INT"]}]

func _initialize() -> void:
	_run.call_deferred()

## Logo<t> under `view` shows team `id`'s logo.
func _logo_ok(view: Node, t: int, id: String) -> bool:
	var r = view.find_child("Logo%d" % t, true, false) if view else null
	return r is TextureRect and r.texture != null and r.texture.resource_path == LOGO % id and r.is_visible_in_tree()

## Step the POTG beat at a fixed rate, holding it (as tools/potg_capture.gd does).
func _drive(stage) -> void:
	for i in 40:
		stage._process(1.0 / 30.0)
		stage.step_t = minf(stage.step_t, 1.2)
	await process_frame
	await process_frame

func _run() -> void:
	var launch = root.get_node("Launch")
	launch.settings_path = "user://test_team_logos_postgame_settings.cfg"   # never leak the name into later cases
	launch.settings.player_name = "Ace"   # a named player lands on the overview, not the welcome screen
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.opening_kickoff = false
	await process_frame
	game.set_physics_process(false)
	game.profile_path = "user://test_team_logos_postgame_profile.json"
	game.leaderboard_path = "user://test_team_logos_postgame_leaderboard.json"
	game.replay_dir = "user://test_team_logos_postgame_replays"
	game.series.score = [28, 17]
	game.potg = SAMPLE.duplicate(true)
	launch.from_menu = true   # the real finish_postgame() returns to the lobby overview

	game.start_postgame()
	var stage = game.postgame
	check(stage != null, "the final whistle path starts Players of the Game")
	if stage == null:
		finish()
		return
	stage.set_process(false)
	await _drive(stage)
	for t in 2:
		var id: String = ["helios", "nebula"][t]
		check(_logo_ok(stage.find_child("ScoreRow", true, false), t, id), "POTG FINAL line shows the %s logo" % id)
	await capture("potg-team-logos-intro")

	stage.advance()
	await _drive(stage)
	var card: Control = stage.cards[0]
	check(card.visible and _logo_ok(card, 0, "helios"), "the HELIOS spotlight card shows the HELIOS logo")
	var card1 = stage.cards[1].find_child("Logo1", true, false)
	check(card1 is TextureRect and card1.texture.resource_path == LOGO % "nebula", "the NEBULA player's card carries the NEBULA logo")
	await capture("potg-team-logos-spotlight")

	# A picked team (#234 calls overlay.set_teams) reaches both views through main.
	game.pres.overlay.set_teams(["eclipse", "tycho"])
	var ov: Dictionary = game.match_overview()
	check(ov.get("team_ids", []) == ["eclipse", "tycho"] and ov.get("team_names", []) == ["ECLIPSE", "TYCHO"], "the overview carries the overlay's teams (%s)" % str(ov.get("team_ids")))
	var box := VBoxContainer.new()
	GameOverview.build(box, ov)
	root.add_child(box)
	var other = PotgStage.new()
	other.setup(SAMPLE, {"score": [28, 17], "team_ids": ov.get("team_ids", []), "team_names": ov.get("team_names", [])})
	root.add_child(other)
	await process_frame
	for t in 2:
		var id: String = ["eclipse", "tycho"][t]
		check(_logo_ok(box, t, id), "a picked %s shows on the overview scoreline" % id)
		check(_logo_ok(other.find_child("ScoreRow", true, false), t, id), "a picked %s shows on the POTG FINAL line" % id)
	box.queue_free()
	other.queue_free()
	game.pres.overlay.set_teams(["helios", "nebula"])

	stage.skip()   # -> finished -> main.finish_postgame() -> the lobby with the overview
	for frame in 6:
		await process_frame
	var menu = current_scene
	check(menu != null and menu.scene_file_path == launch.MENU_SCENE and menu.current == "overview", "the lobby opens the game overview")
	var view = menu.content.find_child("GameOverview", true, false) if menu else null
	for t in 2:
		var id: String = ["helios", "nebula"][t]
		check(_logo_ok(view, t, id), "the overview scoreline shows the %s logo" % id)
	if view != null:
		var score: Control = view.find_child("Score", true, false)
		var name0: Label = score.get_child(2) if score.get_child_count() > 2 else null
		check(name0 != null and view.find_child("Logo0", true, false).get_global_rect().end.x <= name0.get_global_rect().position.x, "HELIOS's logo sits left of its name")
	# Freeze the lobby's motion and music so the capture is reproducible.
	menu.lobby.set_process(false)
	menu.lobby._t = 0.0
	menu.lobby._shift = menu.lobby._shift_to
	menu.lobby._process(0.0)
	for animation in menu.lobby.find_children("*", "AnimationPlayer", true, false):
		if animation.is_playing():
			animation.seek(0.0, true)
			animation.pause()
	menu.music.set_process(false)
	menu.music.player.stop()
	menu.music._process(0.0)
	await capture("overview-team-logos")
	finish()
