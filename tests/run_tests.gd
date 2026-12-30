extends SceneTree
## Minimal headless test runner. Loads every tests/test_*.gd, runs each
## method starting with "test_", and exits non-zero on any failure.
## Test scripts extend res://tests/test_case.gd.
## User args after `--` pick files instead (#900): `test_bots.gd`, `test_bots` or `tests/test_bots.gd`,
## run in the given order; an unknown name fails before anything runs. tests/unit_filter_test.sh checks it.

func _init() -> void:
	var failures := 0
	var passed := 0
	var dir := DirAccess.open("res://tests")
	var files: Array[String] = []
	for f in dir.get_files():
		if f.begins_with("test_") and f.ends_with(".gd") and f != "test_case.gd":
			files.append(f)
	files.sort()
	var picked: Array[String] = []
	for a in OS.get_cmdline_user_args():
		picked.append(a.get_file() if a.ends_with(".gd") else a.get_file() + ".gd")
	var unknown := picked.filter(func(p: String) -> bool: return p not in files)
	if not unknown.is_empty():
		print("UNIT FAIL: unknown test file(s): %s. Names are tests/test_*.gd files, e.g. test_bots.gd" % ", ".join(PackedStringArray(unknown)))
		quit(1)
		return
	if not picked.is_empty():
		files = picked
	for f in files:
		var script: GDScript = load("res://tests/" + f)
		if script == null or not script.can_instantiate():
			failures += 1
			print("  FAIL %s (script failed to load/compile)" % f)
			continue
		for m in script.get_script_method_list():
			var name: String = m["name"]
			if not name.begins_with("test_"):
				continue
			var inst = script.new()
			inst.call(name)
			if inst.errors.is_empty():
				passed += 1
				print("  PASS %s::%s" % [f, name])
			else:
				failures += 1
				print("  FAIL %s::%s" % [f, name])
				for e in inst.errors:
					print("       - " + e)
	print("\n%d passed, %d failed" % [passed, failures])
	quit(1 if failures > 0 else 0)
