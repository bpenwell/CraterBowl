extends "res://tests/visual/harness.gd"
## #874 Settings -> Audio: Master, Effects, Crowd and UI volume sliders (one per bus), then Menu music.
## The Effects, Crowd and UI rows are moved to 50%, 0% and 25% the way dragging does (value_changed ->
## save). Each bus takes its own volume (0% mutes it), Master is untouched and the saved file holds
## the values. `settings-audio` is the Audio rows after the moves; nothing on screen animates.

const Settings := preload("res://src/ui/settings_store.gd")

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
	var rows := {}
	for b in ["Master", "SFX", "Crowd", "UI"]:
		rows[b] = menu.content.find_child("Volume_" + b, true, false)
	var missing: Array = rows.keys().filter(func(k): return rows[k] == null)
	check(missing.is_empty(), "Settings has a volume slider per bus (missing: %s)" % [missing])
	if not missing.is_empty():
		finish()
		return
	var labels: Array = rows.values().map(func(r): return r.get_parent().get_child(0).text)
	check(labels == ["Master volume", "Effects volume", "Crowd volume", "UI volume"], "rows in order: %s" % [labels])
	var vals: Array = rows.values().map(func(r): return r.value)
	check(vals == [0.8, 1.0, 1.0, 1.0], "defaults: %s" % [vals])

	rows["SFX"].value = 0.5
	rows["Crowd"].value = 0.0
	rows["UI"].value = 0.25
	var s = launch.settings
	check([s.master_volume, s.sfx_volume, s.crowd_volume, s.ui_volume] == [0.8, 0.5, 0.0, 0.25], "the rows set each volume on its own")
	var readouts: Array = rows.values().map(func(r): return r.get_parent().get_node(SliderValue.NAME).text)
	check(readouts == ["80%", "50%", "0%", "25%"], "readouts follow the sliders: %s" % [readouts])
	for b in ["SFX", "Crowd", "UI"]:   # save_settings() -> apply() sets the bus live
		var i := AudioServer.get_bus_index(b)
		var want: float = s.get(b.to_lower() + "_volume")
		check(AudioServer.is_bus_mute(i) == (want == 0.0) and (want == 0.0 or absf(AudioServer.get_bus_volume_db(i) - linear_to_db(want)) < 0.001),
			"%s bus at %.0f%% (%.2f dB, mute %s)" % [b, want * 100.0, AudioServer.get_bus_volume_db(i), AudioServer.is_bus_mute(i)])
	check(absf(AudioServer.get_bus_volume_db(0) - linear_to_db(0.8)) < 0.001, "Master stays at 80%")
	var saved := Settings.new()
	saved.load_file(launch.settings_path)
	check([saved.sfx_volume, saved.crowd_volume, saved.ui_volume] == [0.5, 0.0, 0.25], "the settings file holds the new volumes")

	var music: HSlider = null
	for r in menu.content.find_children("*", "HSlider", true, false):
		if r.get_parent().get_child(0).text == "Menu music":
			music = r
	check(music != null, "Menu music row follows the bus volumes")
	menu.content_scroll.ensure_control_visible(music if music else rows["UI"])
	await _frames(3)
	var view: Rect2 = menu.content_scroll.get_global_rect()
	check(rows.values().all(func(r): return view.encloses(r.get_global_rect())), "the Audio rows are in the panel's view")
	await capture("settings-audio")
	finish()

func _frames(n: int) -> void:
	for i in n:
		await process_frame
