extends "res://tests/test_case.gd"
## #61: one tick rate. src/sim/tick.gd is the source; project.godot, the running engine and every
## tick <-> seconds conversion must agree with it. Changing the physics rate in one place only
## used to silently break interpolation and replay timing.

const Interp := preload("res://src/net/interpolator.gd")
const Replay := preload("res://src/sim/replay.gd")
const PHYSICS_RATE := "physics/common/physics_ticks_per_second"

const NON_TIME_COMMENT := "tick-rate: non-time "
var _harness_arithmetic := RegEx.create_from_string("\\b1\\.0 ?/ ?60\\b|[*/] ?60\\.0\\b")
var _harness_fixed_fps := RegEx.create_from_string("fixed-fps\\\"?,? \\\"?60\\b")

## Files that convert ticks to seconds. They must read Tick, not spell the rate out.
const DERIVED := ["res://src/net/interpolator.gd", "res://src/sim/replay.gd",
	"res://src/sim/world.gd", "res://src/sim/ball_flight.gd", "res://src/sim/tackling.gd", "res://src/game/player.gd"]

func test_project_sets_physics_rate_explicitly() -> void:
	assert_configured_rates("res://project.godot")

func test_project_save_preserves_physics_rates() -> void:
	var path := "user://test_tick_project.godot"
	var result := ProjectSettings.save_custom(path)
	assert_eq(result, OK, "Godot saves a copy of the project settings")
	if result == OK:
		assert_configured_rates(path)
		DirAccess.remove_absolute(path)

func assert_configured_rates(path: String) -> void:
	var cf := ConfigFile.new()
	assert_eq(cf.load(path), OK, "%s loads" % path)
	for feature: String in ["editor", "template"]:
		var key := "common/physics_ticks_per_second." + feature
		assert_eq(cf.get_value("physics", key, -1), Tick.RATE, "%s sets %s explicitly" % [path, key])

func test_engine_runs_at_tick_rate() -> void:
	assert_eq(ProjectSettings.get_setting_with_override(PHYSICS_RATE), Tick.RATE,
		"effective ProjectSettings physics rate == Tick.RATE")
	assert_eq(Engine.physics_ticks_per_second, Tick.RATE, "Engine.physics_ticks_per_second == Tick.RATE")

func test_derived_rates_follow_tick() -> void:
	assert_eq(Tick.HZ, float(Tick.RATE), "Tick.HZ")
	assert_near(Tick.DT * Tick.RATE, 1.0, 1e-9, "Tick.DT is one tick")
	assert_eq(Interp.TICK_RATE, Tick.HZ, "interpolator converts snapshot ticks at Tick.HZ")
	assert_eq(Replay.FPS * Replay.FRAME_EVERY, Tick.HZ, "replay frames are FRAME_EVERY ticks")
	var it := Interp.new()
	it.push(Tick.RATE, PackedFloat32Array(), Vector3.ZERO)
	assert_near(it.latest_time(), 1.0, 1e-9, "Tick.RATE ticks of snapshots = 1 s of server time")

func test_no_hardcoded_rate_in_derived_sites() -> void:
	var re := RegEx.create_from_string("\\b60(\\.0*)?\\b|\\b0\\.016")
	for path in DERIVED:
		var src := FileAccess.get_file_as_string(path)
		assert_true(src.contains("tick.gd"), "%s reads src/sim/tick.gd" % path)
		var n := 0
		for line in src.split("\n"):
			n += 1
			var code: String = line.split("#")[0]
			if re.search(code):
				errors.append("%s:%d spells the tick rate out (%s); use Tick.RATE/HZ/DT" % [path, n, line.strip_edges()])

## #301: test harnesses, tools and scripts read the rate too (Tick in GDScript, scripts/tick_rate.sh
## in shell), so a rate change can't leave them stepping or forcing 60 Hz. Comments may say 60.
func test_harnesses_read_the_rate() -> void:
	for path in _files("res://tests") + _files("res://tools") + _files("res://scripts"):
		var n := 0
		for line in FileAccess.get_file_as_string(path).split("\n"):
			n += 1
			if _spells_harness_rate(line):
				errors.append("%s:%d spells the tick rate out (%s); use Tick.DT/HZ/RATE or $TICK_RATE" % [path, n, line.strip_edges()])

func test_harness_arithmetic_requires_a_non_time_reason() -> void:
	var field_fraction := "Vector2(20.0, 26.0) / %s" % "60.0"
	assert_true(_spells_harness_rate(field_fraction), "ambiguous division is still checked")
	assert_true(_spells_harness_rate(field_fraction + " # " + NON_TIME_COMMENT), "a bare annotation is rejected")
	assert_true(not _spells_harness_rate(field_fraction + " # " + NON_TIME_COMMENT + "field length in yards"),
		"the annotation identifies field geometry")
	assert_true(_spells_harness_rate("var seconds := ticks / %s" % "60.0"), "time division is rejected")
	assert_true(_spells_harness_rate("var ticks := seconds * %s" % "60.0"), "time multiplication is rejected")

func test_harness_fixed_fps_checks_annotated_lines() -> void:
	var literal_command := "godot --fixed-fps %d" % 60
	assert_true(_spells_harness_rate(literal_command), "literal engine rate is rejected")
	assert_true(_spells_harness_rate(literal_command + " # " + NON_TIME_COMMENT + "example reason"),
		"the annotation applies only to arithmetic")

func _spells_harness_rate(line: String) -> bool:
	var parts := line.split("#", true, 1)
	var code := parts[0]
	var non_time := parts.size() == 2 and parts[1].strip_edges().begins_with(NON_TIME_COMMENT)
	return _harness_fixed_fps.search(code) != null or (not non_time and _harness_arithmetic.search(code) != null)

func _files(dir: String) -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd") or f.ends_with(".sh"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_files(dir.path_join(d)))
	return out
