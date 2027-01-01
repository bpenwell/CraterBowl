extends SceneTree
## #857 connected QB election, run by scripts/mm_coop_test.sh for both queued coop players (one
## ends up hosting, the other joins; both play team 0, so they share a public team). Runs the real
## main with the queue flags, writes a career QB line for Ben into this player's leaderboard first
## (the host reads candidates' QBR from its own), then votes through the panel's real keys
## (1 cycles, 2 votes): --qb-pick=<name> in the opening round, --qb-repick=<name> at halftime.
## The host jumps the clock to the second half once round 1 is decided, so the halftime re-vote
## runs without playing a half. Prints `QB VOTE seen round N: ...` with what the panel showed.
## #916: once seated, prints `SEATS: 0 Ann, 1 Ben, 2 Bot, ...` (main.owner_name for every athlete)
## each time this machine's names change, so the joiner's view can be checked against the host's.

const Leaderboard := preload("res://src/sim/leaderboard.gd")

var main
var picks := {}       # round -> candidate name to vote for
var voted_round := 0
var jumped := false
var seats_line := ""

func _initialize() -> void:
	var lb_path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--qb-pick="):
			picks[1] = a.trim_prefix("--qb-pick=")
		elif a.begins_with("--qb-repick="):
			picks[2] = a.trim_prefix("--qb-repick=")
		elif a.begins_with("--leaderboard-file="):
			lb_path = a.trim_prefix("--leaderboard-file=")
	if lb_path == "":   # never touch the player's own leaderboard
		printerr("QB VOTE TEST FAIL: pass --leaderboard-file")
		quit(1)
		return
	var lb := Leaderboard.new()
	lb.careers = {"Ben|QB": {"games": 2, "att": 40.0, "comp": 28.0, "pass_yds": 350.0, "pass_td": 4.0, "int_thrown": 1.0}}
	lb.save(lb_path)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main

func _key(code: int) -> void:
	var k := InputEventKey.new()
	k.keycode = code
	k.pressed = true
	main.ctx.qb_election._unhandled_key_input(k)   # the panel's own handler, as net_client.gd presses rematch keys

func _physics_process(_dt: float) -> bool:
	if main == null:
		return false
	_print_seats()
	var vote = main.ctx.qb_election
	var shown: Dictionary = vote.shown
	var r: int = shown.get("r", 0)
	if r > voted_round and picks.has(r) and vote.voted < 0 and main.series.state not in [main.Match.State.TOSS, main.Match.State.TRY]:
		voted_round = r
		print("QB VOTE seen round %d: %s" % [r, ", ".join(shown["c"].map(func(e): return "%s QBR %s" % [e[1], vote._qbr_text(e[2])]))])
		for i in shown["c"].size():
			if shown["c"][vote.pick][1] == picks[r]:
				break
			_key(KEY_1)
		_key(KEY_2)
	if main.is_server() and not jumped and vote.held == 1 and vote.tallies.is_empty() and voted_round == 1:
		jumped = true
		main.series.clock.half = 2   # straight to halftime: the re-vote's trigger is the second half
	return false

func _print_seats() -> void:
	if main.in_lobby() or main.world == null or (main.is_client() and main.net.my_athlete < 0):
		return
	var line := "SEATS: " + ", ".join(main.world.athletes.map(func(a): return "%d %s" % [a.id, main.owner_name(a.id)]))
	if line != seats_line:
		seats_line = line
		print(line)
