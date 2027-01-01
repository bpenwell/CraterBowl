extends SceneTree
## #513, one process: the real main scene hosts a match with no lobby and calls a custom play and
## a custom defense; then a bare NetSession joins mid-down. Snapshots only say "*" for a custom
## call, so the host must catch the joiner up with one custom_call event, and the joiner's first
## snapshots must resolve the same drawn play, routes and defense as the host's.
## #916: the joiner's copy of the host's seat table (the `seats` event, cleaned as
## components/seat_names.gd cleans it) names the host's athlete and its own; a second joiner shows
## up in it, and drops out of it again when it disconnects mid-match.
## #973: both joiners announce a display name in their hello and every machine shows it (the host's
## owner_name and the first joiner's table), the second one's junk (a control character, a direction
## mark, the leaderboard's `|`, past 16 characters) cleaned by the host; the host forgets it on leaving.
## Run: godot --headless -s res://tests/net_late_join.gd -- --port=N --no-kickoff

const NetSession := preload("res://src/net/net_session.gd")
const SeatNames := preload("res://src/game/components/seat_names.gd")
const Protocol := preload("res://src/net/protocol.gd")
const PLAY := {"name": "Late Drawn", "kind": "pass", "formation": 1,
	"routes": {1: [Vector2(0, 6), Vector2(5, 9)], 2: "GO"}}
const FIRST_NAME := "Rookie"
const SECOND_SENT := " Se\u0007cond|Joiner\u202e Extra Long "   # what the second joiner's hello says
const SECOND_SHOWN := "SecondJoiner Ext"                          # what every machine shows (Lobby.clean_name)
const DEFENSE := {"name": "Late Zone", "assign": {0: {"kind": "rush"}, 4: {"kind": "zone", "spot": Vector2(-5, 6)}}}

var main
var client
var series   # the joiner's copy of the match, fed only by what came over the wire
var calls := []   # custom_call payloads the joiner received
var snaps_after_call := 0
var welcomed := false
var seats := {}   # the joiner's latest seat table (#916)
var second        # a second joiner, seated and then gone (#916)
var second_id := 0
var stage := 0    # 0: first joiner catching up, 1: second joiner seated, 2: second joiner gone
var stage_f := 0
var port_used := 0
var ok := true
var f := 0

func check(cond: bool, msg: String) -> void:
	print(("  NET OK   " if cond else "  NET FAIL ") + msg)
	if not cond:
		ok = false

func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)

func _physics_process(_dt: float) -> bool:
	f += 1
	if f == 2:
		_host_and_call()
	elif stage == 0 and f > 2 and ((snaps_after_call >= 2 and not seats.is_empty()) or f > 600):
		_verify()
		stage_f = f
		stage = 1
		second = NetSession.new()
		root.add_child(second)
		second.names.mine = SECOND_SENT
		second.join("127.0.0.1", port_used)
	elif stage == 1 and ((seats.size() == 3 and second.my_athlete >= 0) or f > stage_f + 600):
		check(seats.size() == 3 and seats.get(second.my_athlete) == SECOND_SHOWN,
			"a second joiner mid-match shows up in the first one's seat table under its cleaned name: %s" % [seats])
		check(second.my_athlete >= 0 and main.owner_name(second.my_athlete) == SECOND_SHOWN,
			"the host names it the same: '%s'" % (main.owner_name(second.my_athlete) if second.my_athlete >= 0 else "unseated"))
		second_id = second.api.get_unique_id()
		stage_f = f
		stage = 2
		second.peer.close()
	elif stage == 2 and (seats.size() == 2 or f > stage_f + 600):
		check(seats.size() == 2 and seats.has(client.my_athlete) and seats.has(main.my_id),
			"its leaving drops it from the table again: %s" % [seats])
		check(main.net.names.name_of(second_id, "gone") == "gone", "and the host forgets its name")
		print("NET LATE JOIN " + ("PASS" if ok else "FAIL"))
		quit(0 if ok else 1)
	return false

func _host_and_call() -> void:
	var port := 26000 + randi() % 3000
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--port="):
			port = int(a.get_slice("=", 1))
	port_used = port
	main._host_game(port, {"no_lobby": true})
	var w = main.world
	check(w.phase == w.Phase.PRESNAP and w.call_custom_play(PLAY) and w.call_custom_defense(DEFENSE),
		"host calls a drawn play and a custom defense before anyone joins")
	var cw = main.World.new()
	main.Roster.new().build(cw, main.match_size)
	series = main.Match.new(cw)
	series.start(0, 30.0)
	client = NetSession.new()
	root.add_child(client)
	client.names.mine = FIRST_NAME
	client.welcomed.connect(func(_aid): welcomed = true)
	client.event_received.connect(func(n, d):
		if n == "custom_call":   # what components/playbook_caller.gd does on a real client
			calls.append(d)
			Protocol.receive_custom_call(cw, d)
		elif n == "seats":
			seats = SeatNames.clean(d.get("s"), cw.athletes.size()))
	client.snapshot_received.connect(func(s):
		Protocol.apply_snapshot(series, s)
		if not calls.is_empty():
			snaps_after_call += 1)
	client.join("127.0.0.1", port)

func _verify() -> void:
	var w = main.world
	var cw = series.world
	check(welcomed, "the joiner was seated mid-match")
	check(calls.size() == 1 and calls[0].has("o") and calls[0].has("d"),
		"the host sent the joiner one custom_call with the play and the defense in effect (%d events)" % calls.size())
	check(not w.custom_play.is_empty() and w.play_name == "Late Drawn", "the host's call held while the joiner arrived")
	check(cw.play_name == w.play_name, "the joiner shows the called play's name: '%s'" % cw.play_name)
	check(cw.route_of == w.route_of and cw.route_of.values().any(func(r): return r is PackedVector2Array),
		"the joiner has the host's routes, the drawn one included")
	check(cw.defense_name() == "Late Zone" and cw.defensive_call == "", "the joiner shows the custom defense: '%s'" % cw.defense_name())
	check(seats == {main.my_id: main.player_name, client.my_athlete: FIRST_NAME},
		"the joiner's seat table names the host's athlete and its own, by the name in its hello: %s" % [seats])
	check(main.owner_name(client.my_athlete) == FIRST_NAME, "the host names the joiner the same: '%s'" % main.owner_name(client.my_athlete))
