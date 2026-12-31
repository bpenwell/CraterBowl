extends "res://tests/flow/segment.gd"
## Guided tutorial (#24) through the real UI and real input. The menu: a first launch's Continue
## offers the tutorial and "Play the tutorial" launches practice=tutorial; Training → Tutorial
## reruns it the same way. Then all five steps, driven like a player: held WASD, Shift and right
## mouse go through Input (what main polls), Space, J and F through main's key handler.
## 1 move: jogging (W alone) earns nothing; W + Shift sprints the 10 yd and the catch step loads.
## 2 catch: steer to the ring; the lob comes down on you.
## 3 throw: Space snaps; hold J until the landing reticle is past your receiver, let go.
## 4 tackle: steer in front of the runner, F dives.
## 5 block: a snap without Grab gets the QB sacked and the step stays; holding right mouse wins it
##   and the tutorial ends. Every step's card names the bound keys.

const Grab := preload("res://tests/flow/blocking_station_driver.gd")   # hold_grab: right mouse through Input
const END := 1800   # the run ends near frame 1400

class Rec:   # stands in for Launch on the menu: records start_game instead of changing scene
	var opts := {}
	var real
	var settings:
		get: return real.settings
	func start_game(o: Dictionary) -> void: opts = o
	func save_settings() -> void: pass
	func version() -> String: return real.version()

var rec := Rec.new()
var menu
var settings_path := ""
var name0 := ""
var done0 := false
var held := {}           # keys we hold down through Input
var seen := []           # steps as they loaded
var step_t := 0          # frames on the current step
var snapped_rep := -1    # throw / block: the rep we pressed Space in
var charging := false
var dives := 0
var grabbing := false
var block_misses := -1   # block: misses before the Grab rep
var done_at := -1      # segment frame the tutorial ended on
var t0 := 0

func setup() -> void:
	rec.real = main.get_node("/root/Launch")
	settings_path = rec.real.settings_path
	rec.real.settings_path = "user://test_flow_tutorial_settings.cfg"   # the menu saves its home mode while it builds
	name0 = rec.real.settings.player_name
	done0 = rec.real.settings.tutorial_done
	rec.real.settings.player_name = ""   # a first launch
	rec.real.settings.tutorial_done = false
	t0 = Engine.get_physics_frames()
	menu = preload("res://scenes/menu.tscn").instantiate()
	menu.set_meta("force_menu", true)
	main.get_tree().root.add_child(menu)

func steps() -> Array:
	return [
		[2, func():
			menu.launch = rec
			check(menu.current == "welcome", "a first launch asks for a name")
			menu.content.find_child("NameEdit", true, false).text = "Ace"
			_button("Continue").pressed.emit()
			check(_button("Play the tutorial") != null and _button("Skip") != null, "Continue offers the tutorial")
			check(menu.current == "welcome" and not menu.play_cluster.visible, "the offer stays in the welcome panel")
			check(menu.profile_name.text == "ACE", "the header shows the name just picked (%s)" % menu.profile_name.text)],
		[3, func():
			check(_button("Play the tutorial").has_focus(), "Play the tutorial has focus")
			_button("Play the tutorial").pressed.emit()
			check(rec.opts == {"practice": "tutorial"}, "Play the tutorial launches practice=tutorial %s" % str(rec.opts))
			check(rec.real.settings.tutorial_done, "answering the offer sets the first-launch flag")
			rec.opts = {}
			menu.show_screen("practice")],
		[4, func():
			var b := _button("Tutorial")
			check(b != null, "Training lists the tutorial")
			if b:
				b.pressed.emit()
			check(rec.opts == {"practice": "tutorial"}, "Training → Tutorial reruns it %s" % str(rec.opts))
			menu.queue_free()
			rec.real.settings_path = settings_path
			rec.real.settings.player_name = name0
			rec.real.settings.tutorial_done = done0
			DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_flow_tutorial_settings.cfg"))
			main.start_practice(rec.opts.get("practice", "tutorial"))   # what Launch.start_game does
			check(main.drill != null and main.drill.kind == "tutorial" and main.drill.step == 0, "the tutorial starts at step 1")
			main.get_tree().physics_frame.connect(_drive)],
		[12, func():
			var o = main.pres.overlay
			check(o.mode_l.text == "TUTORIAL", "HUD title (%s)" % o.mode_l.text)
			check(o.down_l.text == "TUTORIAL  STEP 1 / 5  MOVE AND SPRINT", "scorebug line (%s)" % o.down_l.text)
			check(o.picker_title.text == "STEP 1 OF 5 · MOVE AND SPRINT", "coaching card title (%s)" % o.picker_title.text)
			check(o.coaching_text.text.contains("MOVE WITH W A S D") and o.coaching_text.text.contains("HOLD SHIFT"),
				"the card names the bound keys (%s)" % o.coaching_text.text.replace("\n", " / "))
			check(o.status_l.text.begins_with("SPRINTED 0 / 10 YD"), "status (%s)" % o.status_l.text)],
		[END, func():
			main.get_tree().physics_frame.disconnect(_drive)
			_release_all()
			var d = main.drill
			check(seen == [0, 1, 2, 3, 4], "every step loaded once, in order (%s)" % str(seen))
			check(d != null and d.kind == "tutorial" and d.done, "the tutorial is complete (done at frame %d)" % done_at)
			check(block_misses >= 1, "a snap without Grab was a miss that kept the block step (%d)" % block_misses)
			check(dives >= 1, "F dove for the tackle (%d)" % dives)
			var o = main.pres.overlay
			check(o.picker_title.text == "TUTORIAL COMPLETE" and o.status_l.text == "TUTORIAL COMPLETE",
				"the card and status say so (%s / %s)" % [o.picker_title.text, o.status_l.text])],
	]

func _button(text: String) -> Button:
	for n in menu.content.find_children("*", "Button", true, false):
		if n.text.to_upper() == text.to_upper():
			return n
	return null

## Per physics frame: play the current step with real input.
func _drive() -> void:
	var d = main.drill
	if d == null or d.kind != "tutorial":
		return
	if seen.is_empty() or seen[-1] != d.step:
		seen.append(d.step)
		step_t = 0
		snapped_rep = -1
		_release_all()
	step_t += 1
	if step_t == 10:
		var card: String = main.pres.overlay.coaching_text.text
		check(main.pres.overlay.picker_title.text.begins_with("STEP %d OF 5" % (d.step + 1)) and not card.contains("{"),
			"step %d's card is up with its keys filled in (%s)" % [d.step + 1, card.replace("\n", " / ")])
	if d.done and done_at < 0:
		done_at = Engine.get_physics_frames() - t0
	if d.won or d.done:
		_release_all()
		return
	var w = main.world
	var me = w.get_athlete(main.my_id)
	match d.step_name():
		"move":
			if step_t == 60:
				check(d.sprinted == 0.0 and d.step == 0 and not d.won, "jogging without Shift doesn't count (%.1f yd)" % d.sprinted)
			_move(Vector2(0, 1), step_t > 60)
		"catch":
			var to: Vector2 = d.target - me.position
			_move(to if to.length() > 0.6 else Vector2.ZERO, true)
		"throw":
			_snap(d)
			if w.phase == w.Phase.LIVE and w.ball.is_held_by(me.id) and w.play_time > 0.5 and not charging:
				flow._key(KEY_J)   # press: the passer starts charging
				charging = true
			elif charging and main.aim_point.y >= w.get_athlete(d._carrier).position.y + 5.0:
				flow._key_up(KEY_J)   # release: throw
				charging = false
		"tackle":
			var c = w.get_athlete(d._carrier)
			var to: Vector2 = c.position + c.velocity * 0.3 - me.position
			_move(to, true)
			var at: Vector2 = c.position - me.position
			if at.length() < 2.2 and me.facing.dot(at.normalized()) > 0.8 and me.can_act() and w.phase == w.Phase.LIVE:
				flow._key(KEY_F)   # dive: it runs along your facing, which is where you're running
				dives += 1
		"block":
			if w.phase == w.Phase.PRESNAP and snapped_rep != d.reps and d.reps >= 1 and not grabbing:
				block_misses = d.reps
				Grab.hold_grab(true)   # second rep on: hold Grab before the snap
				grabbing = true
			_snap(d)

func _snap(d) -> void:
	if main.world.phase == main.world.Phase.PRESNAP and snapped_rep != d.reps and step_t > 20:
		snapped_rep = d.reps
		flow._key(KEY_SPACE)

## Hold the WASD keys that move along field direction `dir` (screen-relative, like main reads them).
func _move(dir: Vector2, sprint: bool) -> void:
	var s: Vector2 = dir.normalized().rotated(-main.cam_yaw) if dir.length() > 0.01 else Vector2.ZERO
	_press(KEY_W, s.y > 0.38)
	_press(KEY_S, s.y < -0.38)
	_press(KEY_D, s.x > 0.38)
	_press(KEY_A, s.x < -0.38)
	_press(KEY_SHIFT, sprint and s != Vector2.ZERO)

func _press(k: int, down: bool) -> void:
	if held.get(k, false) != down:
		held[k] = down
		flow._hold(k, down)

func _release_all() -> void:
	for k in held:
		_press(k, false)
	if charging:
		flow._key_up(KEY_J)
		charging = false
	if grabbing:
		Grab.hold_grab(false)
		grabbing = false
