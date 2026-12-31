extends SceneTree
## #152 net test, host side (scripts/net_test.sh, with tests/net_hurry_up_client.gd): a private 3v3
## Classic lobby where the host's P turns the hurry-up preset on. In the match the host's QB snaps and
## is whistled down in bounds (an ordinary dead ball: the next down lines up HURRY_UP_NEXT_PLAY_DELAY
## later with PLAY :12), then snaps again and is whistled out of bounds (NEXT_PLAY_DELAY, PLAY :20).
## The client checks it sees the same preset, clocks and transitions. Prints "NET HURRY HOST PASS"
## (net_test.sh greps it); the host is killed afterwards.

const DOWNS := [["tackle", 12, 1.0], ["out_of_bounds", 20, 2.0]]   # whistle, PLAY :NN, s to the lineup

var main
var down := -1     # index into DOWNS; -1 until the match starts
var presnap := 0   # host ticks in the current presnap
var whistled_at := -1
var ok := true

func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)

func _physics_process(_dt: float) -> bool:
	if not main.is_server() or down >= DOWNS.size():
		return false
	if main.in_lobby():
		if not main.lobby.settings["hurry_up"]:
			_key(KEY_P)
			print("NET HURRY host lobby: %s" % main.lobby.summary())
		return false
	var w = main.world
	if down < 0:
		down = 0
		main.series.start(w.get_athlete(main.my_id).team, 20.0)   # the host's QB on offense, 1st & 10
		return false
	if w.phase != w.Phase.PRESNAP:
		return false
	presnap += 1
	if whistled_at >= 0:   # the down after a whistle just lined up
		var s = main.series
		var wait := float(main.net_tick - whistled_at) / Engine.physics_ticks_per_second
		var want: Array = DOWNS[down]
		var good: bool = s.play_clock_shown() == want[1] and absf(wait - want[2]) < 0.05
		ok = ok and good
		print("NET HURRY host: after the %s the next down lined up %.2f s later with PLAY :%02d (%s)" % [
			want[0], wait, s.play_clock_shown(), "ok" if good else "WANTED %.1f s, :%02d" % [want[2], want[1]]])
		whistled_at = -1
		presnap = 0
		down += 1
		if down >= DOWNS.size():
			print("NET HURRY HOST " + ("PASS" if ok else "FAIL"))
		return false
	if presnap < 30 or not w.ball.is_held_by(main.my_id):
		return false   # half a second of presnap the client can see first
	main.do_action({"a": "snap"})
	w._whistle(DOWNS[down][0], {"by": -1, "carrier": main.my_id, "team": w.get_athlete(main.my_id).team})
	whistled_at = main.net_tick
	return false

func _key(code: int) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	main._unhandled_key_input(event)
