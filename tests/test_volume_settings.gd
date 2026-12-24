extends "res://tests/test_case.gd"
## #874: Master, Effects, Crowd and UI volume. Each Settings volume drives its own bus, the new
## buses send to Master (default_bus_layout.tres), the values survive a save/load (clamped when
## corrupt), a file from before #874 (audio/master and music only) loads the new volumes at their
## defaults, and apply() (startup and every Settings change) sets each bus's volume and mute.

const Settings := preload("res://src/ui/settings_store.gd")
const PATH := "user://test_volume_settings.cfg"

func test_every_volume_has_its_own_bus_under_master() -> void:
	var buses: Array = Settings.VOLUMES.map(func(v): return v[1])
	assert_eq(buses, ["Master", "SFX", "Crowd", "UI"], "one slider per bus")
	for b in buses.slice(1):
		var i := AudioServer.get_bus_index(b)
		assert_true(i > 0, "%s bus exists" % b)
		assert_eq(AudioServer.get_bus_send(i), &"Master", "%s sends to Master" % b)

func test_volumes_roundtrip_legacy_defaults_and_clamp() -> void:
	var d := Settings.new()
	assert_eq([d.master_volume, d.sfx_volume, d.crowd_volume, d.ui_volume], [0.8, 1.0, 1.0, 1.0], "defaults (SFX 1.0 = its bus at 0 dB, as before)")
	d.master_volume = 0.6
	d.sfx_volume = 0.25
	d.crowd_volume = 0.5
	d.ui_volume = 0.0
	assert_true(d.save(PATH), "saved")
	var t := Settings.new()
	t.load_file(PATH)
	assert_eq([t.master_volume, t.sfx_volume, t.crowd_volume, t.ui_volume], [0.6, 0.25, 0.5, 0.0], "roundtrip")
	var cf := ConfigFile.new()   # what builds before #874 wrote
	cf.set_value("audio", "master", 0.3)
	cf.set_value("audio", "music", 0.4)
	cf.save(PATH)
	var old := Settings.new()
	old.load_file(PATH)
	assert_eq([old.master_volume, old.music_volume, old.sfx_volume, old.crowd_volume, old.ui_volume],
		[0.3, 0.4, 1.0, 1.0, 1.0], "an old file keeps its master and music, the new volumes load at their defaults")
	cf.set_value("audio", "sfx", 7.0)
	cf.set_value("audio", "crowd", -1.0)
	cf.set_value("audio", "ui", "junk")
	cf.save(PATH)
	var u := Settings.new()
	u.load_file(PATH)
	assert_eq([u.sfx_volume, u.crowd_volume, u.ui_volume], [1.0, 0.0, 0.0], "clamped to 0..1")
	DirAccess.remove_absolute(PATH)

func test_apply_sets_each_bus() -> void:
	var s := Settings.new()
	s.sfx_volume = 0.5
	s.crowd_volume = 0.0
	s.ui_volume = 0.25
	s.apply(null)
	var db := func(b: String) -> float: return AudioServer.get_bus_volume_db(AudioServer.get_bus_index(b))
	var muted := func(b: String) -> bool: return AudioServer.is_bus_mute(AudioServer.get_bus_index(b))
	assert_near(db.call("Master"), linear_to_db(0.8), 0.001, "Master at 80%")
	assert_near(db.call("SFX"), linear_to_db(0.5), 0.001, "SFX at 50%")
	assert_near(db.call("UI"), linear_to_db(0.25), 0.001, "UI at 25%")
	assert_eq([muted.call("Master"), muted.call("SFX"), muted.call("Crowd"), muted.call("UI")], [false, false, true, false], "only the 0% Crowd bus is muted")
	for v in Settings.VOLUMES:   # leave the buses as the other tests found them
		AudioServer.set_bus_volume_db(AudioServer.get_bus_index(v[1]), 0.0)
		AudioServer.set_bus_mute(AudioServer.get_bus_index(v[1]), false)
