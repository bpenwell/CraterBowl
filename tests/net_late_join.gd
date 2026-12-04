extends SceneTree
## #513, one process: the real main scene hosts a match with no lobby and calls a custom play and
## a custom defense; then a bare NetSession joins mid-down. Snapshots only say "*" for a custom
## call, so the host must catch the joiner up with one custom_call event, and the joiner's first
## snapshots must resolve the same drawn play, routes and defense as the host's.
## Run: godot --headless -s res://tests/net_late_join.gd -- --port=N --no-kickoff

const NetSession := preload("res://src/net/net_session.gd")
const Protocol := preload("res://src/net/protocol.gd")
const PLAY := {"name": "Late Drawn", "kind": "pass", "formation": 1,
	"routes": {1: [Vector2(0, 6), Vector2(5, 9)], 2: "GO"}}
const DEFENSE := {"name": "Late Zone", "assign": {0: {"kind": "rush"}, 4: {"kind": "zone", "spot": Vector2(-5, 6)}}}

var main
var client
var series   # the joiner's copy of the match, fed only by what came over the wire
var calls := []   # custom_call payloads the joiner received
var snaps_after_call := 0
var welcomed := false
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
	elif f > 2 and (snaps_after_call >= 2 or f > 600):
		_verify()
	return false

func _host_and_call() -> void:
	var port := 26000 + randi() % 3000
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--port="):
			port = int(a.get_slice("=", 1))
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
	client.welcomed.connect(func(_aid): welcomed = true)
	client.event_received.connect(func(n, d):
		if n == "custom_call":   # what components/playbook_caller.gd does on a real client
			calls.append(d)
			Protocol.receive_custom_call(cw, d))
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
	print("NET LATE JOIN " + ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
