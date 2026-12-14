extends "res://tests/visual/harness.gd"
## #844: Esc and a hit-tested vote button on a real host, two seats over ENet,
## teammate-only tally, cancellation on roster change, and the same ruling on every client.

const NetSession := preload("res://src/net/net_session.gd")
const Protocol := preload("res://src/net/protocol.gd")
const Match := preload("res://src/sim/match.gd")
const World := preload("res://src/sim/world.gd")
const Roster := preload("res://src/sim/roster.gd")

var game
var launch: Node
var port: int
var snapshot_tick := 0
var views := {}
var tallies := {}
var finals := []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	launch = root.get_node("Launch")
	launch.options["size"] = 3
	game = preload("res://scenes/main.tscn").instantiate()
	game.opening_kickoff = false
	root.add_child(game)
	game.ranked_match = true   # keep the separate Rematch panel out of these comparisons
	current_scene = game
	game.set_physics_process(false)
	game.play_picker_open = false
	game.series.score = [21, 7]
	game.series.match_event.connect(func(n, data):
		if n == "final":
			finals.append(data))
	port = 30000 + port_rng.randi() % 8000
	game._host_game(port, {"no_lobby": true})
	if not game.is_server():
		check(false, "host starts")
		finish()
		return

	var opponent := _join("Opponent")
	await _frames(20)
	var ally := _join("Teammate")
	await _frames(20)
	check(opponent.my_athlete == 3 and ally.my_athlete == 1, "both clients have the expected teams")
	ally.send_action({"a": "forfeit", "yes": true})
	await _frames(12)
	check(tallies.is_empty() and not game.series.is_final(), "first-half client vote is ignored")

	game.series.clock.start_next_half()
	game.pres._period = game.series.clock.period()   # capture settled Q3, after "SWITCH ENDS"
	game._render()
	await _frames(30)
	_escape()
	await _frames(2)
	var button := _vote_button()
	check(button != null and button.text == "VOTE TO FORFEIT", "Esc offers a vote in Q3")
	await capture("forfeit-menu")
	if button != null:
		_click(button)
	else:
		_escape()
	await _frames(12)
	check(tallies.get("Teammate") == {"yes": 1, "total": 2, "voted": false}, "teammate gets the partial tally")
	check(not tallies.has("Opponent") and not game.series.is_final(), "opponent sees no tally and one vote leaves the match running")
	game.play_picker_open = true
	await _frames(4)
	var tally := game.find_child("ForfeitStatus", true, false) as Control
	var picker: Control = game.pres.overlay.picker
	check(tally != null and tally.visible and picker.visible and not tally.get_global_rect().intersects(picker.get_global_rect()),
		"the private tally stays clear of the open play picker")
	await capture("forfeit-partial")
	game.play_picker_open = false

	_escape()
	await _frames(2)
	button = _vote_button()
	check(button != null and button.text == "WITHDRAW FORFEIT VOTE", "Esc lets the host withdraw their vote")
	if button != null:
		_click(button)
	else:
		_escape()
	await _frames(12)
	check(tallies.get("Teammate") == {"yes": 0, "total": 2, "voted": false}, "withdrawal clears the teammate's tally")

	_escape()
	await _frames(2)
	button = _vote_button()
	if button != null:
		_click(button)
	else:
		_escape()
	var ally_id := ally.api.get_unique_id()
	ally.peer.close()
	for i in 40:
		if not game.net.peer_athlete.has(ally_id):
			break
		await process_frame
	check(not game.net.peer_athlete.has(ally_id), "the host releases the disconnected teammate")
	check(not game.series.is_final(), "a teammate disconnecting never completes a vote")
	var replacement := _join("Replacement")
	await _frames(20)
	check(replacement.my_athlete == 1, "replacement takes the vacant teammate seat")
	replacement.send_action({"a": "forfeit", "yes": true})
	await _frames(12)
	check(tallies.get("Replacement") == {"yes": 1, "total": 2, "voted": true} and not game.series.is_final(),
		"after a roster change the connected teammates start a fresh vote")
	_escape()
	await _frames(2)
	button = _vote_button()
	if button != null:
		_click(button)
	else:
		_escape()
	await _frames(12)
	check(finals.size() == 1 and game.series.is_final() and game.series.winner() == 1, "unanimous votes award the win to the opponent once")
	check(game.series.score == [21, 7], "host keeps the played score")
	await _frames(12)
	for name in ["Opponent", "Replacement"]:
		var series: Match = views[name]
		check(series.is_final() and series.winner() == 1 and series.score == [21, 7] and series.get("forfeited_team") == 0,
			"%s receives the final ruling and played score" % name)
	check(not tallies.has("Opponent"), "opponent never receives the other team's tally")
	# The carried test still fails on main. Photograph its normal final score for comparison.
	if not game.series.is_final():
		game.series._finish()
	game._render()
	game.pov_w = 0.0
	game._update_camera(10.0)
	await capture("forfeit-final")
	game.net.peer.close()
	finish()

func _join(peer_name: String) -> NetSession:
	var peer := NetSession.new()
	peer.name = peer_name
	root.add_child(peer)
	var world := World.new()
	Roster.new().build(world, 3)
	views[peer_name] = Match.new(world)
	peer.snapshot_received.connect(func(snapshot): Protocol.apply_snapshot(views[peer_name], snapshot))
	peer.event_received.connect(func(event, data):
		if event == "forfeit_tally":
			tallies[peer_name] = data)
	check(peer.join("127.0.0.1", port) == OK, "%s dials the host" % peer_name)
	return peer

func _frames(count: int) -> void:
	for i in count:
		if i % 4 == 0:
			snapshot_tick += 1
			game.net.broadcast_snapshot(Protocol.encode_snapshot(game.series, snapshot_tick))
		await process_frame

func _escape() -> void:
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.pressed = true
	root.push_input(ev)

func _vote_button() -> Button:
	return launch._overlay.find_child("ForfeitVote", true, false) if launch.menu_open() else null

func _click(button: Button) -> void:
	for down: bool in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.position = button.get_global_rect().get_center()
		ev.pressed = down
		root.push_input(ev)
