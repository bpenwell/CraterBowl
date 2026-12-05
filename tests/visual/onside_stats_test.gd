extends "res://tests/visual/harness.gd"
## #628: an onside recovery run back for a touchdown is a return TD, not a rush. Ace's HELIOS
## onside-kicks (C27 mutator), Ace falls on it and takes it to the end zone, all through the sim
## with main's physics tick off. "Your game" shows `1 ret TD` and no carry (it used to read
## `1 car 65yd 1TD`, the kick's travel counted as rushing). Capture: onside-stats-your-game.
const Tick := preload("res://src/sim/tick.gd")

const DT := Tick.DT

var world

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var launch = root.get_node("Launch")
	launch.settings.player_name = "Ace"
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.auto_replay = false
	game.opening_kickoff = false
	game.player_name = "Ace"
	var series = game.series
	series.start(0, 30.0)   # HELIOS (Ace) has the ball
	game.set_controlled(game.my_id)
	await physics_frame
	game.set_physics_process(false)
	world = game.world
	var me = world.get_athlete(game.my_id)
	check(me.team == 0, "Ace plays for HELIOS")
	series.state = series.State.TRY
	series.last_result = {"type": "field_goal", "good": true, "team": 0}
	series.next_play()   # a good HELIOS PAT: HELIOS kicks off
	check(world.kick_play == "kickoff" and world.offense_team == 0, "HELIOS kicks off")
	world.onside = true
	var got := {}
	world.event.connect(func(n: String, d: Dictionary) -> void: got[n] = d)
	check(world.kick(world.kicker().id, Vector2(world.field.width / 2.0, 100.0), 0.0), "onside kick")
	for a in world.athletes:   # out of the way: only Ace plays
		if a != me:
			a.position = Vector2(1.0 + a.id * 0.5, world.field.length * 0.5)
			a.velocity = Vector2.ZERO
	for i in 400:   # Ace falls on it once it has gone 10 yards
		if got.has("recovery") or world.phase == world.Phase.DEAD:
			break
		if got.has("kick_land") and world.ball.state == world.ball.State.LOOSE:
			me.position = Vector2(world.ball.position.x + 0.3, world.ball.position.y)
		_step(1)
	check(world.ball.is_held_by(me.id) and got.get("recovery", {}).get("onside", false), "Ace recovers the onside kick")
	me.position = Vector2(world.field.width / 2.0, world.field.length + 1.0)   # and takes it in
	_step(2)
	check(got.has("touchdown"), "touchdown")

	var line: Dictionary = game.stats.get_line("Ace", game.stats.ROLE[me.role])
	check(int(line.get("ret_td", 0.0)) == 1, "a return TD (%s)" % line.get("ret_td"))
	check(line.get("car", 0.0) + line.get("rush_yds", 0.0) + line.get("rush_td", 0.0) == 0.0, "not a rush (%s car)" % line.get("car"))
	# What the final whistle does in main.gd, then the hand-off to the lobby overview.
	game.summary_lines = game.stats.summary_lines()
	game.potg = game._decorate_potg(game.Potg.pick(game.stats.athletes, series.winner()))
	game.team_totals = game.Potg.team_totals(game.stats.athletes)
	check(game.team_totals[0]["td"] == 1, "the team box score still counts the touchdown")
	var ov: Dictionary = game.match_overview()
	check(ov["my_lines"].any(func(l): return str(l).contains("1 ret TD") and not str(l).contains("car")), "Ace's post-game line: %s" % str(ov["my_lines"]))
	launch.go_to_menu("", ov)
	for frame in 30:
		await process_frame
	var menu = current_scene
	check(menu != null and menu.scene_file_path == launch.MENU_SCENE and menu.current == "overview", "lobby opens the game overview")
	var view = menu.content.find_child("GameOverview", true, false)
	var mine: Control = null
	for l in view.find_children("*", "Label", true, false) if view else []:
		if l.text.contains("1 ret TD"):
			mine = l
	check(mine != null, "'Your game' shows the line")
	if mine:
		menu.content_scroll.ensure_control_visible(mine)
	for frame in 5:
		await process_frame
	check(mine != null and menu.content_scroll.get_global_rect().encloses(mine.get_global_rect()), "'Your game' line is on screen")
	await capture("onside-stats-your-game")
	finish()

func _step(ticks: int) -> void:
	for i in ticks:
		world.step({}, DT)
