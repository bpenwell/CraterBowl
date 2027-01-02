extends SceneTree
## #152 net test, client side (scripts/net_test.sh, against tests/net_hurry_up_host.gd): join the
## private lobby, check it shows the host's hurry-up preset, ready up, then follow the host's two
## downs from snapshots alone. After the in-bounds tackle the next down must line up
## HURRY_UP_NEXT_PLAY_DELAY of host ticks after the dead ball with PLAY :12 and the next down shown;
## after the out-of-bounds whistle, NEXT_PLAY_DELAY with PLAY :20. Run: -- --join=127.0.0.1 --port=N

const T := preload("res://src/sim/tuning.gd")
const LIMIT := 1800   # physics frames (30 s): lobby, kickoff and two short downs
const WANT := [["tackle", T.HURRY_UP_NEXT_PLAY_DELAY, 12, 2], ["out_of_bounds", T.NEXT_PLAY_DELAY, 20, 3]]

var main
var f := 0
var ok := true
var readied := false
var whistle := ""      # the last whistle event from the host
var dead_tick := -1    # host tick of the first DEAD snapshot after it
var last_phase := -1
var seen := []         # [whistle, s to the lineup, PLAY shown, down] per lined-up down
var _quitting := false

func check(cond: bool, msg: String) -> void:
	print(("  NET OK   " if cond else "  NET FAIL ") + msg)
	if not cond:
		ok = false

func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)

func _physics_process(_dt: float) -> bool:
	f += 1
	if _quitting or main.net == null:
		return false
	if not main.net.snapshot_received.is_connected(_on_snapshot):   # after main's own handler: its state is applied
		main.net.snapshot_received.connect(_on_snapshot)
		main.net.event_received.connect(func(n, _d): if n in ["tackle", "out_of_bounds"]: whistle = n)
	if f > LIMIT:
		check(false, "both downs lined up within %d frames (saw %s)" % [LIMIT, str(seen)])
		_finish()
	elif main.in_lobby():
		if not readied and main.lobby.settings.get("hurry_up", false):   # the host's U arrived
			readied = true
			check(main.lobby.summary().contains("Hurry-up on"), "the lobby shows the host's preset: %s" % main.lobby.summary())
			main.lobby_key(KEY_ENTER)
	elif seen.size() == WANT.size():
		for i in WANT.size():
			var want: Array = WANT[i]
			var got: Array = seen[i]
			check(got[0] == want[0] and absf(got[1] - want[1]) < 0.1 and got[2] == want[2] and got[3] == want[3],
				"after the %s: lined up %.2f s later (host ticks), PLAY :%02d, down %d (want %.1f s, :%02d, down %d)" % [
				got[0], got[1], got[2], got[3], want[1], want[2], want[3]])
		_finish()
	return false

func _on_snapshot(snap: Dictionary) -> void:
	var phase: int = main.world.phase
	if phase == main.World.Phase.DEAD and last_phase != phase:
		dead_tick = int(snap["t"])
	elif phase == main.World.Phase.PRESNAP and last_phase == main.World.Phase.DEAD and dead_tick >= 0:
		seen.append([whistle, float(int(snap["t"]) - dead_tick) / Engine.physics_ticks_per_second,
			main.series.play_clock_shown(), main.series.downs.down])
		dead_tick = -1
	last_phase = phase

func _finish() -> void:
	print("NET HURRY CLIENT " + ("PASS" if ok else "FAIL"))
	_quitting = true
	await load("res://tests/audio_drain.gd").quiet(self)
	quit(0 if ok else 1)
