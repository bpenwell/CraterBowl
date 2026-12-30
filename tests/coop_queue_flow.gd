extends SceneTree
## #263 co-op vs bots, end to end through the real menu: Play online -> "Co-op vs bots" button ->
## Launch -> game scene queues `coop` on an in-process matchmaker -> warms up on the training
## ground -> the matchmaker forms a solo coop match after COOP_WAIT -> this client hosts, starts
## alone, sits on team 0 with team 1 all AI, and the match is not ranked.
## The button's options are recorded first (so the test sees exactly what the UI sends), then
## launched for real with a random host port instead of the fixed UPnP one, so parallel runs
## don't collide.
## Run: godot --headless --path . --fixed-fps 60 -s res://tests/coop_queue_flow.gd -- --settings-file=user://test_coop_settings.cfg

const MMServer := preload("res://src/net/mm_server.gd")
const MM := preload("res://src/net/matchmaker.gd")

var MM_PORT := preload("res://tests/port_pick.gd").free_port(28000, 30998, 2)   # and HOST_PORT free (#947)
var HOST_PORT := MM_PORT + 1

class Rec:
	var opts := {}
	var real
	var settings:
		get: return real.settings
	func start_game(o: Dictionary) -> void: opts = o
	func save_settings() -> void: real.save_settings()
	func version() -> String: return real.version()

var launch
var menu
var mms
var rec := Rec.new()
var frame := 0
var ok := true
var steps: Array = []
var wait_until := Callable()   # while set and false (and before the deadline), steps pause
var wait_deadline_ms := 0

func check(cond: bool, msg: String) -> void:
	print(("  COOP OK   " if cond else "  COOP FAIL ") + msg)
	if not cond:
		ok = false

func _btn(root_node: Node, text: String) -> Button:
	for n in root_node.find_children("*", "Button", true, false):
		if n.text.to_upper() == text.to_upper():
			return n
	return null

func _initialize() -> void:
	steps = [[1, _setup]]

func _setup() -> void:
	launch = root.get_node("Launch")
	rec.real = launch
	check(launch.settings_path == "user://test_coop_settings.cfg", "test settings file in use")
	launch.settings = launch.SettingsStore.new()
	launch.settings.player_name = "Ace"
	launch.settings.matchmaker = "127.0.0.1:%d" % MM_PORT
	launch.settings.upnp = false   # never touch a real router from tests
	mms = MMServer.new()
	mms.name = "TestMM"
	root.add_child(mms)
	check(mms.start(MM_PORT) == OK, "matchmaker up on %d" % MM_PORT)
	menu = load("res://scenes/menu.tscn").instantiate()
	menu.set_meta("force_menu", true)
	menu.profile_path = "user://test_coop_profile.json"
	menu.leaderboard_path = "user://test_coop_lb.json"
	menu.ranked_path = "user://test_coop_ranked.json"
	menu.replay_dir = "user://test_coop_replays"
	root.add_child(menu)
	current_scene = menu
	steps += [
		[4, func():
			menu.show_screen("online")
			var b := _btn(menu.content, "Co-op vs bots")
			check(b != null and b.visible, "Play online shows a Co-op vs bots queue button")
			menu.launch = rec
			menu.pick_mode = "classic"
			menu.pick_size = 3
			if b:
				b.pressed.emit()
			check(rec.opts.get("queue") == "coop" and rec.opts.get("size") == "3" and rec.opts.get("mm") == "127.0.0.1:%d" % MM_PORT,
				"button queues coop 3v3 on the configured matchmaker %s" % str(rec.opts))
			var o: Dictionary = rec.opts.duplicate()
			o["host-port"] = str(HOST_PORT)
			o["advertise"] = "127.0.0.1"
			o["profile-file"] = "user://test_coop_profile.json"
			o["ranked-file"] = "user://test_coop_ranked.json"
			o["leaderboard-file"] = "user://test_coop_lb.json"
			menu.launch = launch
			launch.start_game(o)],
		[40, func():
			var g = current_scene
			check(g != null and g.scene_file_path == launch.GAME_SCENE, "coop queue -> game scene")
			check(g.searching() and g.drill != null, "queued: warming up on the training ground")
			check(mms.mm.queue.size() == 1 and mms.mm.queue[0]["mode"] == "coop", "matchmaker holds one coop queuer %s" % str(mms.mm.queue))],
		[41, func():
			# --fixed-fps runs frames faster than real time; the matchmaker's COOP_WAIT is wall
			# clock, so wait on the condition with a wall-clock deadline instead of a frame count.
			wait_until = func(): return current_scene.is_server() and not current_scene.in_lobby()
			wait_deadline_ms = Time.get_ticks_msec() + int((MM.COOP_WAIT + 25.0) * 1000)],
		[42, func():
			var g = current_scene
			check(g.is_server() and not g.in_lobby(), "solo coop match formed and started without a second human")
			check(g.drill == null and g.match_size == 3, "warm-up over, playing the queued 3v3")
			check(not g.ranked_match, "coop vs bots is never ranked")
			var humans := [0, 0]
			var bots := [0, 0]
			for s in g.roster.slots:
				if s["owner"] >= 0:
					humans[s["team"]] += 1
				else:
					bots[s["team"]] += 1
			check(g.world.get_athlete(g.my_id).team == 0 and humans[0] == 1, "the human is seated on team 0 %s" % str(humans))
			check(humans[1] == 0 and bots[1] == 3, "the other side is all AI athletes (humans %s, bots %s)" % [str(humans), str(bots)])
			check(mms.mm.queue.is_empty() and mms.pending.is_empty(), "matchmaker queue drained")
			launch.go_to_menu()],
	]

func _physics_process(_dt: float) -> bool:
	if wait_until.is_valid():
		if not wait_until.call() and Time.get_ticks_msec() < wait_deadline_ms:
			return false
		wait_until = Callable()
		frame = steps[0][0] - 1 if not steps.is_empty() else frame
	frame += 1
	while not steps.is_empty() and frame >= steps[0][0]:
		var s = steps.pop_front()
		s[1].call()
	if steps.is_empty() or frame > 600:
		DirAccess.remove_absolute("user://test_coop_settings.cfg")
		print("COOP FLOW %s" % ("PASS" if ok and steps.is_empty() else "FAIL"))
		quit(0 if ok and steps.is_empty() else 1)
	return false
