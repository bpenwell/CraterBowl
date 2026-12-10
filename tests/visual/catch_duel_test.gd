extends "res://tests/visual/harness.gd"
## 1v1 Catching (#23, src/sim/catch_duel.gd): the race mid-throw and its result screen.
## `catch-duel`: the 3v3 field, the bot QB's throw coming down between you (home jersey) and
## the bot rival (opponent's uniform), the scorebug's race line, the coaching card.
## `catch-duel-result`: the result card (src/game/components/duel_result.gd) over the field,
## YOU WIN, the final score and race time, REMATCH focused.
## `catch-duel-online-result` (#698): the same card on a private-lobby joiner, who has the rival:
## built through main's real client path (welcome -> _on_assigned) and fed the host's `duel`
## events; YOU WIN from the rival's side, REMATCH focused (#735: it asks the host to restart), no
## TRAINING GROUND. Enter (a real key event) on it sends the {"a": "rematch"} action to the host.
## Reproducible: the sim runs at the fixed 60 Hz until the ball drops below DROP_Z (a sim
## condition), then the main scene stops processing and the camera is placed by hand.

const DROP_Z := 4.0

## A client NetSession with no host: sends go nowhere (main's client path sends a look and inputs);
## the actions are kept for checks.
class OfflineClient extends "res://src/net/net_session.gd":
	var acts := []
	func _send(_target: int, msg: Dictionary, _reliable: bool) -> void:
		if msg.get("k") == "act":
			acts.append(msg["act"])

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.pov_enabled = false
	game.start_practice("duel")
	var d = game.drill
	check(d != null and d.kind == "duel", "1v1 Catching loaded")
	for i in 600:   # the QB throws THROW_AT into the rep; both catchers run for it
		await physics_frame
		if d.spot != Vector2.INF:
			var to: Vector2 = d.spot - game.world.get_athlete(game.my_id).position
			game.input_override = to.normalized()
			game.sprint_override = true
		var b = game.world.ball
		if d.spot != Vector2.INF and b.velocity.z < 0.0 and b.position.z < DROP_Z:
			break
	check(game.world.ball.state == game.world.ball.State.IN_FLIGHT, "the throw is coming down")
	game.set_physics_process(false)
	game.set_process(false)
	d.score = [9, 7]
	d.session_t = 52.3
	await _settle(game)
	var o = game.pres.overlay
	check(o.mode_l.text == "1V1 CATCHING", "HUD title (%s)" % o.mode_l.text)
	check(o.down_l.text == "YOU 9 – 7 BOT  FIRST TO 15  0:52.3", "scorebug race line (%s)" % o.down_l.text)
	check(game.views[d.rival].is_opponent and not game.views[game.my_id].is_opponent, "the rival wears the opponent's uniform")
	await capture("catch-duel")

	d.score = [15, 12]
	d.winner = 0
	d.last_result = "YOU WIN"
	d.session_t = 98.7
	await _settle(game)
	var r = game.find_child("DuelResult", false, false)
	check(r != null and r.panel.visible, "the result screen is up")
	check(r.headline.text == "YOU WIN" and r.line.text == "15 – 12  ·  1:38.7", "winner, score and time (%s / %s)" % [r.headline.text, r.line.text])
	check(r.rematch.has_focus(), "REMATCH has focus")
	var rect: Rect2 = r.panel.get_global_rect()
	check(root.get_visible_rect().encloses(rect) and absf(rect.get_center().x - 640.0) < 2.0, "the card is centered on screen (%s)" % rect)
	await capture("catch-duel-result")

	var net := OfflineClient.new()
	net.name = "Net"
	game.add_child(net)
	net.set_process(false)   # no host here: keep the silence watchdog out of it
	net.mode = net.Mode.CLIENT
	net.host_size = 3
	net.host_mode = "duel"
	net.my_athlete = 2
	game.net = net
	game._on_assigned(2)   # the welcome for a 1v1 Catching lobby: rebuilds as the duel, on the rival
	d = game.drill
	check(d != null and d.kind == "duel" and game.my_id == d.rival and d.you == 1, "the joiner has the rival")
	game._on_world_event("duel", {"s": [12, 14], "w": -1, "o": false, "th": true, "t": 97.2})
	game._on_world_event("duel", {"s": [12, 15], "w": 1, "o": true, "th": true, "t": 98.7})
	await _settle(game)
	check(o.down_l.text == "YOU 15 – 12 RIVAL  FIRST TO 15  1:38.7", "joiner's scorebug (%s)" % o.down_l.text)
	check(r.panel.visible and r.headline.text == "YOU WIN" and r.line.text == "15 – 12  ·  1:38.7",
		"joiner's result card (%s / %s)" % [r.headline.text, r.line.text])
	check(r.rematch.visible and r.rematch.has_focus() and not r.training.visible, "the joiner's card has REMATCH, focused (#735)")
	await capture("catch-duel-online-result")
	for pressed in [true, false]:   # a real key event: the focused REMATCH takes it
		var ev := InputEventKey.new()
		ev.keycode = KEY_ENTER
		ev.physical_keycode = KEY_ENTER
		ev.pressed = pressed
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
		await process_frame
	check(net.acts.has({"a": "rematch"}), "Enter on the joiner's REMATCH asks the host (%s)" % str(net.acts))
	finish()

## Place the camera behind the QB, sync the views and HUD once, freeze idle animations.
func _settle(game) -> void:
	var cx: float = game.world.field.width / 2.0
	var los: float = game.drill.DUEL_LOS
	game.camera.global_position = Vector3(cx, 15, -(los - 14.0))
	game.camera.look_at(Vector3(cx, 0, -(los + 12.0)))
	for i in 2:
		game._render()   # views + components (the result card shows on_render)
		for view in game.views:
			view.interpolate(1.0)
			view.set_process(false)
			view.anim.pause()
		game.pres.overlay._text_t = 0.0
		game.pres.overlay.banner_t = 0.0
		game.pres.overlay.refresh(game, 0.0)
		await process_frame
