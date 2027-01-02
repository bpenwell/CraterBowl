extends "res://tests/visual/harness.gd"
## #885: connection quality with fixed, injected numbers (no real network, so the pixels don't
## depend on this machine's ping). A joiner whose own link lags and drops packets sees the
## top-left amber pill (`PING 176 ms · LOSS 4%`, all three flags in the Tab capture); a lagging teammate's name tag names the flag (and doesn't with the
## Settings switch off); holding Tab hangs the PING table under the scoreboard, each team on its
## own side, no rows for bots. Back offline, none of it shows.
## Captures `net-quality-warning` and `net-quality-tab-board`.

const NetSession := preload("res://src/net/net_session.gd")

var game: Node3D
var tags: Node

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.configure(3)
	game.pov_enabled = false
	game.auto_next = false
	game.set_physics_process(false)
	game.series.start(0, 40.0)
	var me: int = game.my_id
	game.lobby.add(game.LOCAL_PLAYER, "Orion")
	game.lobby.add(7, "Hal")
	var host_aid: int = game.roster.auto_assign_team(7, 1)
	game.lobby.add(8, "Mia")
	var mate: int = game.roster.auto_assign_team(8, 0)
	var center: float = game.world.field.width * 0.5
	_place(me, center, 41.0)
	_place(mate, center - 5.5, 43.0)
	_place(host_aid, center + 5.5, 44.0)
	game._render()
	game._render()
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.global_position = Vector3(center, 7.0, -22.0)
	camera.look_at(Vector3(center, 0.0, -55.0))
	camera.make_current()

	# A joiner: welcomed onto `me`, the host's seat and ping tables in (through the real trust-boundary checks),
	# and our own ENet link pinned. No peer, so step() never overwrites the numbers.
	game._ensure_net()
	var net = game.net
	net.set_process(false)   # no host-silence watchdog: nobody is on the other end
	net.mode = NetSession.Mode.CLIENT
	net.my_athlete = me
	net.host_athletes = game.world.athletes.size()
	game._on_world_event("seats", {"s": {me: "Orion", mate: "Mia", host_aid: "Hal"}})   # the host's seat table (#916)
	var q = net.quality
	q.receive(1, {"k": "nq", "q": {host_aid: [0, 0, 0], me: [182, 12, 4], mate: [214, 9, 0]}})
	q.mine = [176, 14, 4]
	q.my_flags = q.grade(q.mine, 0)
	var hud = game.ctx.net_hud
	for frame in 12:
		await process_frame
	tags = game.get_node_or_null("AthleteNameplates/Overlay")
	check(q.table.size() == 3 and q.flags[mate] == q.LAG and q.flags[host_aid] == 0, "the host's table landed: %s" % [q.table])
	check(hud.warn.visible and hud.warn_label.text == "PING 176 ms · LOSS 4%",
		"our lagging, lossy link shows the warning pill: '%s'" % hud.warn_label.text)
	var pill: Rect2 = hud.warn.get_global_rect()
	check(root.get_visible_rect().encloses(pill) and pill.position == Vector2(16, 16), "the pill sits in the top-left corner %s" % [pill])
	check(not pill.intersects(game.ctx.scorebug_rect()), "the pill clears the scorebug")
	check(_tag(mate) != null and _tag(mate).text == "Mia  · LAG", "the lagging teammate's tag names it: '%s'" % _tag(mate).text)
	check(_tag(host_aid) != null and _tag(host_aid).text == "Hal", "an opponent's tag never does")
	check(_tag(me) != null and _tag(me).text == "Orion", "our own tag doesn't (the pill does)")
	check(not hud.board.visible, "no ping table until Tab is held")
	var hot: Rect2 = game.hot_route.pill.get_global_rect()
	check(game.hot_route.pill.visible and not hot.intersects(game.ctx.play_picker_rect()) and not hot.intersects(pill),
		"#983: the QB's hot-route prompt %s clears the play-call menu and the warning pill" % [hot])
	await capture("net-quality-warning")

	hud.tag_icons = false
	for frame in 8:
		await process_frame
	check(_tag(mate).text == "Mia", "Settings off: the teammate's tag drops the warning")
	hud.tag_icons = true

	# All three flags at once still clear the QB's centered hot-route pill.
	q.mine = [176, 55, 4]
	q.my_flags = q.grade(q.mine, q.my_flags)
	hud._refresh(q)
	for frame in 4:
		await process_frame
	pill = hud.warn.get_global_rect()
	check(hud.warn_label.text == "PING 176 ms · JITTER 55 ms · LOSS 4%", "every flag named: '%s'" % hud.warn_label.text)
	check(game.hot_route.pill.visible and not pill.intersects(game.hot_route.pill.get_global_rect()),
		"the widest pill %s clears the hot-route pill %s" % [pill, game.hot_route.pill.get_global_rect()])

	game.scoreboard_held = true
	for frame in 12:
		await process_frame
	var board: Rect2 = hud.board.get_global_rect()
	var tab: Rect2 = game.ctx.scoreboard_rect()
	var shown: PackedStringArray = hud.lines()
	check(hud.board.visible and shown == PackedStringArray(["Orion 182 ms", "Mia 214 ms", "Hal HOST"]),
		"Tab: one ping row per human, each team on its side, no bots: %s" % [shown])
	check(hud._cells[5].label_settings.font_color == hud.WARN and hud._cells[3].label_settings.font_color == hud.GOOD,
		"a flagged ping (Mia's) is amber, a fine one (the host's) green")
	check(tab.has_area() and board.position.y >= tab.end.y and absf(board.get_center().x - tab.get_center().x) <= 1.0,
		"the table hangs centered under the scoreboard (%s under %s)" % [board, tab])
	check(root.get_visible_rect().encloses(board), "the table fits the viewport")
	await capture("net-quality-tab-board")

	net.mode = NetSession.Mode.OFFLINE
	for frame in 3:
		await process_frame
	check(not hud.warn.visible and not hud.board.visible, "offline: no pill and no ping table")
	game.scoreboard_held = false
	finish()

func _place(id: int, x: float, yards: float) -> void:
	game.world.get_athlete(id).position = Vector2(x, yards)

func _tag(id: int) -> Label:
	return tags.get_node_or_null("Name%d" % id) as Label if tags != null else null
