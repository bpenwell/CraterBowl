extends "res://tests/visual/harness.gd"
## #603: scooping a blocked punt isn't a fumble recovery. Ace (on defense) picks up a real blocked
## punt and runs it back (the snap, the block, the scoop and the return run through the sim with
## main's physics tick off), then recovers a real fumble on the next play. The post-game lines
## count one FR and only that fumble's return yards. Capture: blocked-kick-stats-your-game.
const Tick := preload("res://src/sim/tick.gd")

const Athlete := preload("res://src/sim/athlete.gd")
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
	series.start(1, 30.0)   # NEBULA has the ball; Ace's HELIOS defends
	game.set_controlled(game.my_id)
	await physics_frame
	game.set_physics_process(false)
	world = game.world
	var me = world.get_athlete(game.my_id)
	check(me.team == 0 and world.offense_team == 1, "Ace is on defense")
	series.downs.reset(1, 30.0)
	series.downs.down = 4
	series._setup_formation()
	check(series.call_kick("punt"), "NEBULA punts")
	var got := {}
	world.event.connect(func(n: String, d: Dictionary) -> void: got[n] = d)
	check(world.snap(), "snapped")
	var punter = world.kicker()
	for i in 120:
		if world.ball.is_held_by(punter.id):
			break
		_step(1)
	check(world.ball.is_held_by(punter.id), "the punter has it")
	var dl = world.find_role(0, Athlete.Role.DL)
	check(dl != me, "a bot DL blocks it")
	for a in world.athletes:   # out of the way: only the punter, the blocker and Ace play
		if a != punter and a != dl:
			a.position = Vector2(1.0 + a.id * 0.5, world.field.length * 0.5)
			a.velocity = Vector2.ZERO
	dl.position = punter.position + Vector2(0, 1.5)
	check(world.kick(punter.id, Vector2(world.field.width / 2.0, 70.0), 0.8), "punted")
	_step(3)
	check(got.has("kick_blocked"), "and it's blocked")
	punter.position = Vector2(1.0, world.field.length * 0.5 - 4.0)
	dl.position = Vector2(2.0, world.field.length * 0.5 - 4.0)
	for i in 200:   # Ace scoops it
		if world.ball.state == world.ball.State.HELD:
			break
		me.position = Vector2(world.ball.position.x, world.ball.position.y)
		_step(1)
	check(world.ball.is_held_by(me.id) and got.has("recovery"), "Ace picks it up")
	check(got["recovery"].get("blocked_kick", false), "the sim marks the blocked-kick pickup")
	me.position.y -= 8.0   # runs it back toward NEBULA's goal
	check(world.tackle(me.id), "he dives")   # down where he lands
	_step(60)
	check(got.has("tackle"), "and he's down")
	# Next play: a real fumble Ace recovers at the 33 and returns to the 24 (9 yards).
	var rb = world.find_role(1, Athlete.Role.RB)
	world.event.emit("snap", {"qb": world.find_role(1, Athlete.Role.QB).id})
	world.event.emit("handoff", {"to": rb.id})
	world.event.emit("fumble", {"carrier": rb.id, "by": dl.id, "at": Vector2(20, 32)})
	me.position = Vector2(20, 33)
	world.event.emit("recovery", {"by": me.id, "team": 0, "turnover": true})
	world.event.emit("tackle", {"by": rb.id, "carrier": me.id, "spot": Vector2(18, 24), "team": 0})

	var line: Dictionary = game.stats.get_line("Ace", game.stats.ROLE[me.role])
	check(int(line.get("fr", 0.0)) == 1, "one FR: the fumble, not the scoop (%s)" % line.get("fr"))
	check(is_equal_approx(line.get("fr_ret_yds", 0.0), 9.0), "fumble return yards are the fumble's 9 only (%s)" % line.get("fr_ret_yds"))
	# What the final whistle does in main.gd, then the hand-off to the lobby overview.
	game.summary_lines = game.stats.summary_lines()
	game.potg = game._decorate_potg(game.Potg.pick(game.stats.athletes, series.winner()))
	game.team_totals = game.Potg.team_totals(game.stats.athletes)
	var ov: Dictionary = game.match_overview()
	check(ov["my_lines"].any(func(l): return str(l).contains("1 fr, 9yd fum ret")), "Ace's post-game line: %s" % str(ov["my_lines"]))
	check(not ov["potg"].any(func(e): return "   ".join(e["lines"]).contains("2 FR")), "no card counts the scoop as an FR")
	launch.go_to_menu("", ov)
	for frame in 30:
		await process_frame
	var menu = current_scene
	check(menu != null and menu.scene_file_path == launch.MENU_SCENE and menu.current == "overview", "lobby opens the game overview")
	var view = menu.content.find_child("GameOverview", true, false)
	var mine: Control = null
	for l in view.find_children("*", "Label", true, false) if view else []:
		if l.text.contains("9yd fum ret"):
			mine = l
	check(mine != null, "'Your game' shows the line")
	if mine:
		menu.content_scroll.ensure_control_visible(mine)
	for frame in 5:
		await process_frame
	check(mine != null and menu.content_scroll.get_global_rect().encloses(mine.get_global_rect()), "'Your game' line is on screen")
	await capture("blocked-kick-stats-your-game")
	finish()

func _step(ticks: int) -> void:
	for i in ticks:
		world.step({}, DT)
