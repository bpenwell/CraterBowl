extends "res://tests/flow/segment.gd"
## 1v1 Catching (#23) through the real UI: menu → Training → 1v1 Catching launches
## `practice=duel` on the 3v3 field with the rival dressed as the opponent. You run (movement
## override) to the bot QB's throw, Space jumps through main's key handler, and the catch
## scores YOU 1 – 0 and whistles the rep dead. From 14 the next catch wins the race: the
## result screen comes up with REMATCH focused, and Enter (a real key event) starts a new race.

class Rec:   # stands in for Launch on the menu: records start_game instead of changing scene
	var opts := {}
	var real
	var settings:
		get: return real.settings
	func start_game(o: Dictionary) -> void: opts = o
	func save_settings() -> void: pass
	func version() -> String: return real.version()

const SETTINGS := "user://test_flow_duel_settings.cfg"   # the menu saves its home mode while it builds
var rec := Rec.new()
var menu
var settings_path := ""
var jump_rep := -1   # the rep we last pressed Space in
var jumps := 0       # your athlete's jump events (world.event)

func setup() -> void:
	rec.real = main.get_node("/root/Launch")
	settings_path = rec.real.settings_path
	rec.real.settings_path = SETTINGS
	menu = preload("res://scenes/menu.tscn").instantiate()
	menu.set_meta("force_menu", true)
	main.get_tree().root.add_child(menu)   # its first screen grabs focus deferred: switch screens next frame

## Per physics frame: run to just short of where the throw comes down (on the QB's side of
## the spot, so the ball reaches you first) and jump as it drops into reach.
func _steer() -> void:
	var d = main.drill
	if d == null or d.kind != "duel" or d.winner >= 0:
		return
	var w = main.world
	var me = w.get_athlete(main.my_id)
	if d.spot == Vector2.INF or d.rep_over:
		main.input_override = Vector2.ZERO
		return
	var qb: Vector2 = w.get_athlete(d._qb).position
	var to: Vector2 = d.spot + (qb - d.spot).normalized() * 1.0 - me.position
	main.input_override = to.normalized() if to.length() > 0.3 else Vector2.ZERO
	main.sprint_override = true
	var b = w.ball
	if jump_rep != d.reps and b.velocity.z < 0.0 and b.position.z < 4.2 and Vector2(b.position.x, b.position.y).distance_to(me.position) < 3.0:
		jump_rep = d.reps
		flow._key(KEY_SPACE)   # live: jump to catch it higher

func steps() -> Array:
	return [
		[1, func():
			menu.show_screen("practice")
			menu.launch = rec
			var b: Button = null
			for n in menu.content.find_children("*", "Button", true, false):
				if n.text.to_upper() == "1V1 CATCHING":
					b = n
			check(b != null, "Training lists 1v1 Catching")
			if b:
				b.pressed.emit()
			check(rec.opts == {"practice": "duel"}, "it launches practice=duel %s" % str(rec.opts))
			menu.queue_free()
			rec.real.settings_path = settings_path
			DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS))
			main.start_practice(rec.opts.get("practice", "duel"))   # what Launch.start_game does
			var d = main.drill
			check(d != null and d.kind == "duel" and d.get_script() == main.CatchDuel, "1v1 Catching is on")
			check(main.field.width == 30.0 and main.field.length == 60.0, "on the scaled (3v3) field")
			check(main.views[d.rival].is_opponent and not main.views[main.my_id].is_opponent, "the rival is dressed as the opponent")
			main.world.event.connect(func(n, e): jumps += 1 if n == "jump" and e.get("by") == main.my_id else 0)
			main.get_tree().physics_frame.connect(_steer)],
		[12, func():
			var o = main.pres.overlay
			check(o.mode_l.text == "1V1 CATCHING", "HUD title (%s)" % o.mode_l.text)
			check(o.picker_title.text == "1V1 CATCHING", "coaching card (%s)" % o.picker_title.text)
			check(o.down_l.text.begins_with("YOU 0 – 0 BOT"), "scorebug line (%s)" % o.down_l.text)],
		[200, func():
			var d = main.drill
			check(d.score == [1, 0], "you beat the bot to the first throw (%s, %s)" % [str(d.score), d.last_result])
			check(jumps == 1, "Space jumped for it (%d jumps)" % jumps)
			check(main.world.phase == main.World.Phase.DEAD, "the catch whistled the rep dead")
			check(main.pres.overlay.banner.text == "YOU CAUGHT IT", "catch banner (%s)" % main.pres.overlay.banner.text)
			d.score = [main.CatchDuel.WIN - 1, 0]],   # one catch from the win
		[480, func():
			var d = main.drill
			var r = main.find_child("DuelResult", false, false)
			check(d.winner == 0 and d.score[0] == main.CatchDuel.WIN, "the 15th catch wins the race (%s)" % str(d.score))
			check(r != null and r.panel.visible, "the result screen is up")
			check(r != null and r.headline.text == "YOU WIN" and r.line.text.begins_with("15 – 0"), "it names the winner and score (%s / %s)" % [r.headline.text, r.line.text])
			check(r != null and r.rematch.has_focus(), "REMATCH has focus")
			flow._hold(KEY_ENTER, true)   # a real key event: the focused REMATCH takes it
			flow._hold(KEY_ENTER, false)],
		[484, func():
			var d = main.drill
			var r = main.find_child("DuelResult", false, false)
			check(d.kind == "duel" and d.winner == -1 and d.score == [0, 0], "Enter started a rematch (%s)" % str(d.score))
			check(not r.panel.visible, "the result screen is gone")
			main.get_tree().physics_frame.disconnect(_steer)
			main.input_override = null
			main.sprint_override = null],
	]
