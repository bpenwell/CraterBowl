extends SceneTree
## #698 net test, client side (scripts/net_test.sh, against tests/net_duel_host.gd): join a 1v1
## Catching lobby, ready up with main's lobby key, and play the rival: run to every throw (the
## host's `throw` event target) through main's movement override. Checks that the lobby says
## 1v1 Catching, that we're seated on the rival of a duel built here too, that our first catch
## scores on our side of the scorebug ("YOU 1 – 0 RIVAL", from the host's `duel` event), and that
## our winning catch puts the result card up here (YOU WIN, REMATCH focused). #735: Enter (a real
## key event) on that REMATCH asks the host for a rematch; the host restarts the race, and its
## `duel` event clears our card with the score back to 0–0, seats kept.
## Run: -- --join=127.0.0.1 --port=N

const LIMIT := 3600   # physics frames (60 s): a few reps after joining

var main
var f := 0
var ok := true
var readied := false
var seated := false
var scored := false
var target := Vector2.INF   # where the current throw comes down
var final_whistle := false   # the whistle after the winning catch came in (its sound stops before we quit)
var asked := false   # we pressed REMATCH on our result card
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
	if not main.net.event_received.is_connected(_on_event):
		main.net.event_received.connect(_on_event)
	if f > LIMIT:
		check(false, "the race and our rematch finished within %d frames (seated %s, scored %s, asked %s)" % [LIMIT, seated, scored, asked])
		_finish()
		return false
	if main.in_lobby():
		if not readied and main.lobby.code != "":   # the host's lobby state arrived
			readied = true
			check(main.lobby.settings["mode"] == "duel" and main.lobby.summary().begins_with("1v1 Catching"),
				"the lobby is 1v1 Catching: %s" % main.lobby.summary())
			main.lobby_key(KEY_ENTER)
		return false
	var d = main.drill
	if not seated:
		seated = true
		check(d != null and d.kind == "duel" and main.match_mode == "duel", "the client built the duel (%s)" % main.match_mode)
		if d == null:
			_finish()
			return false
		check(main.my_id == d.rival and main.world.athletes.size() == 3, "seated on the rival (athlete %d of %d)" % [main.my_id, main.world.athletes.size()])
		check(d.you == 1 and d.rival_name == "RIVAL", "the client sees the race from the rival's side")
	_chase(d)
	var card = main.find_child("DuelResult", false, false)
	if not asked and d.winner >= 0 and card.panel.visible and final_whistle:
		asked = true
		check(scored and d.winner == 1 and card.headline.text == "YOU WIN" and d.label().begins_with("YOU %d – 0 RIVAL" % d.WIN),
			"our winning catch: %s, %s" % [card.headline.text, d.label()])
		check(card.rematch.visible and card.rematch.has_focus() and not card.training.visible, "our card has REMATCH, focused (#735)")
		for pressed in [true, false]:   # a real key event: the focused REMATCH takes it
			var ev := InputEventKey.new()
			ev.keycode = KEY_ENTER
			ev.physical_keycode = KEY_ENTER
			ev.pressed = pressed
			Input.parse_input_event(ev)
			Input.flush_buffered_events()
	elif asked and d.winner < 0 and not card.panel.visible:
		check(d.score == [0, 0] and main.my_id == d.rival, "our REMATCH restarted the race, seats kept: %s" % d.label())
		_finish()
	return false

## main's handler (connected first) has applied a `duel` event by now; the host jumps the race
## right after our first catch, so that score is checked here, not on a later frame.
func _on_event(n: String, data: Dictionary) -> void:
	if n == "throw" and data.get("target") is Vector2:
		target = data["target"]
	var d = main.drill
	final_whistle = final_whistle or (n == "whistle" and d != null and d.winner >= 0)
	if n == "duel" and not scored and d != null and d.score[1] >= 1:
		scored = true
		check(d.score == [0, 1] and d.label().begins_with("YOU 1 – 0 RIVAL"), "our first catch scores on our side: %s" % d.label())

## Run for the ball while it's in the air; stand still between reps.
func _chase(d) -> void:
	if d.rep_over or main.world.phase != main.World.Phase.LIVE:
		target = Vector2.INF
	var to: Vector2 = Vector2.ZERO if target == Vector2.INF else target - main.world.get_athlete(main.my_id).position
	main.input_override = to.normalized() if to.length() > 0.3 else Vector2.ZERO
	main.sprint_override = true

func _finish() -> void:
	print("NET DUEL CLIENT " + ("PASS" if ok else "FAIL"))
	_quitting = true
	main.input_override = Vector2.ZERO
	await load("res://tests/audio_drain.gd").quiet(self)
	quit(0 if ok else 1)
