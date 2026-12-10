extends "res://tests/visual/harness.gd"
## #25 camera settings, from the Settings screen into a match:
## - `settings-camera`: Settings scrolled to the Camera rows (Field of view, Mouse sensitivity,
##   POV passer aiming) at their defaults, which are the built-in camera (FOV 65, 1.0x, POV on).
## - `camera-settings-fov80`: the rows are moved to FOV 80 and 2.0x and saved; a 3v3 match loads
##   them. The QB's pre-snap POV rests at FOV 80 and a 40 px mouse move through the real input
##   handler turns the aim twice as far as the 1.0x default would.
## Both captures wait for the menu / camera to stop moving (reproducible, #124).

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var launch = root.get_node("Launch")
	launch.settings.player_name = "Ace"   # home screen, not first-run
	launch.settings.upnp = false          # never touch a real router from tests
	var menu = preload("res://scenes/menu.tscn").instantiate()
	menu.set_meta("force_menu", true)
	root.add_child(menu)
	current_scene = menu
	await _frames(3)
	menu.show_screen("settings")
	await _frames(3)
	var fov: HSlider = menu.content.find_child("CameraFov", true, false)
	var sens: HSlider = menu.content.find_child("MouseSensitivity", true, false)
	var pov: CheckButton = menu.content.find_child("PovAim", true, false)
	check(fov != null and sens != null and pov != null, "Settings has the FOV, mouse sensitivity and POV aiming rows")
	if fov == null or sens == null or pov == null:
		finish()
		return
	check(fov.value == 65.0 and sens.value == 1.0 and pov.button_pressed, "defaults: FOV %.0f, sensitivity %.2f, POV %s" % [fov.value, sens.value, pov.button_pressed])
	menu.content_scroll.ensure_control_visible(pov)
	await _frames(3)
	var view: Rect2 = menu.content_scroll.get_global_rect()
	check(view.encloses(fov.get_global_rect()) and view.encloses(pov.get_global_rect()), "the Camera rows are in the panel's view")
	# #802: every slider shows its value, live
	var fov_label: Label = fov.get_parent().get_node(SliderValue.NAME)
	var sens_label: Label = sens.get_parent().get_node(SliderValue.NAME)
	check(fov_label.text == "65°" and sens_label.text == "1.00x", "value readouts at the defaults: '%s', '%s'" % [fov_label.text, sens_label.text])
	for row in menu.content.find_children("*", "HSlider", true, false):
		check(row.get_parent().has_node(SliderValue.NAME), "slider row has a value readout")
	await capture("settings-camera")

	fov.value = 80.0   # what dragging the sliders does (value_changed -> save)
	sens.value = 2.0
	check(launch.settings.camera_fov == 80.0 and launch.settings.mouse_sensitivity == 2.0 and launch.settings.pov_aim,
		"the rows saved FOV 80, sensitivity 2.0, POV on")
	check(fov_label.text == "80°" and sens_label.text == "2.00x", "readouts follow the sliders: '%s', '%s'" % [fov_label.text, sens_label.text])
	await capture("settings-camera-values")
	menu.queue_free()
	await _frames(2)

	var game = preload("res://scenes/main.tscn").instantiate()
	game.toss_cutscene = false
	root.add_child(game)
	current_scene = game
	check(game.camera_fov == 80.0 and game.mouse_sens == 2.0 and game.pov_enabled, "the match loads the saved camera settings")
	game.auto_next = false
	game.opening_kickoff = false
	game.configure(3)
	game.ai.defense_enabled = false
	game.ai.offense_enabled = false   # everyone holds still: the capture is the same every run
	game.series.start(0)
	game.set_controlled(game.my_id)
	game.play_picker_open = false
	await _settle(game)
	check(game.pov_active(), "QB pre-snap POV")
	check(absf(game.camera.fov - 80.0) < 0.01, "the camera rests at the saved FOV (%.2f)" % game.camera.fov)
	game.mouse_captured_override = true   # headless-safe: the real handler only mouse-looks while captured
	var yaw0: float = game.aim_yaw
	var ev := InputEventMouseMotion.new()
	ev.relative = Vector2(40, 0)
	game._unhandled_input(ev)
	var turned: float = game.aim_yaw - yaw0
	check(absf(turned - 40.0 * game.POV_SENS * 2.0) < 0.0001, "a 40 px mouse move turns the aim %.3f rad (2.0x the default %.3f)" % [turned, 40.0 * game.POV_SENS])
	await _settle(game)
	await capture("camera-settings-fov80")
	finish()

## Wait until the camera stops moving and its FOV stops easing.
func _settle(game) -> void:
	var last: Vector3 = game.camera.global_position
	var last_fov: float = game.camera.fov
	for frame in 240:
		await process_frame
		if frame > 10 and game.camera.global_position.distance_to(last) < 0.0001 and absf(game.camera.fov - last_fov) < 0.0001:
			return
		last = game.camera.global_position
		last_fov = game.camera.fov

func _frames(n: int) -> void:
	for i in n:
		await process_frame
