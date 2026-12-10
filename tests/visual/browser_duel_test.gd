extends "res://tests/visual/harness.gd"
## #734: a live loopback matchmaker lists a Catching advert with two seats. The actual Online
## menu labels it 1V1 CATCHING and disables Join after the second seat fills.
const MMServer := preload("res://src/net/mm_server.gd")
const MMClient := preload("res://src/net/mm_client.gd")

var host := MMClient.new()
var menu

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var mm := MMServer.new()
	root.add_child(mm)
	var port := 30000 + port_rng.randi() % 20000
	var started := mm.start(port) == OK
	check(started, "loopback matchmaker starts")
	if not started:
		finish()
		return
	var launch = root.get_node("Launch")
	launch.settings.player_name = "Ace"
	launch.settings.matchmaker = "127.0.0.1:%d" % port
	launch.settings.upnp = false
	menu = preload("res://scenes/menu.tscn").instantiate()
	menu.set_meta("force_menu", true)
	root.add_child(menu)
	current_scene = menu
	menu.show_screen("online")
	root.add_child(host)
	host.connected.connect(func(): _register(1))
	var opened := host.open("127.0.0.1", port) == OK
	check(opened, "duel host opens the advertising connection")
	if not opened:
		finish()
		return

	await _listed(1)
	await _check_row(1)
	await capture("public-catching-open")
	_register(2)
	await _listed(2)
	await _check_row(2)
	await capture("public-catching-full")
	finish()

func _register(players: int) -> void:
	host.register_lobby({"code": "AAAAA-BBBBB", "name": "Catch and run", "size": 3, "mode": "duel", "players": players})

func _listed(players: int) -> void:
	var browser = menu.browser
	for frame in 150:
		await process_frame
		if browser.last_list.size() == 1 and browser.last_list[0].get("players") == players:
			break
		if browser.state == "online" and frame % 20 == 0:
			browser.client.request_list()
	await process_frame

func _check_row(players: int) -> void:
	var browser = menu.browser
	check(browser.last_list.size() == 1 and browser.last_list[0].get("players") == players, "browser receives %d occupied seats" % players)
	check(browser.rows.get_child_count() == 1, "the public Catching lobby has one row")
	if browser.rows.get_child_count() != 1:
		return
	var row: HBoxContainer = browser.rows.get_child(0)
	var label: Label = row.get_child(0)
	var join: Button = row.get_child(1)
	menu.content_scroll.ensure_control_visible(row)
	await process_frame
	var viewport: Rect2 = menu.content_scroll.get_global_rect()
	check(viewport.encloses(label.get_global_rect()) and viewport.encloses(join.get_global_rect()),
		"the browser row is inside the scroll viewport")
	var expected := "Catch and run   ·   1V1 CATCHING   ·   %d/2" % players
	check(label.text == expected, "row reads %s (shown %s)" % [expected, label.text])
	check(join.disabled == (players == 2), "Join is %s" % ("disabled at 2/2" if players == 2 else "enabled at 1/2"))
