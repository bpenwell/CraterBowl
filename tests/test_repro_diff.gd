extends "res://tests/test_case.gd"
## tools/repro_diff.gd, the rule behind scripts/repro_check.sh (#320): a pixel changed when a channel
## moved more than 8/255, a capture changed at 0.1 % of its pixels, captures pair by case and name.

const ReproDiff := preload("res://tools/repro_diff.gd")
const DIR := "user://test_repro_diff"

func _img(w := 100, h := 100) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color8(40, 80, 120))
	return img

func test_channel_and_capture_thresholds() -> void:
	var a := _img()
	assert_eq(ReproDiff.changed_percent(a, _img()), 0.0, "identical")
	var b := _img()
	b.set_pixel(0, 0, Color8(48, 80, 120))   # 8/255: llvmpipe dithering, not a change
	assert_eq(ReproDiff.changed_percent(_img(), b), 0.0, "a channel moved by exactly 8 is unchanged")
	b.set_pixel(1, 0, Color8(40, 89, 120))   # 9/255 on one pixel of 10,000
	assert_near(ReproDiff.changed_percent(_img(), b), 0.01, 0.0001, "one pixel past 8/255 counts")
	assert_eq(ReproDiff.changed_percent(_img(), _img(100, 99)), 100.0, "a size change is a full change")
	assert_eq(ReproDiff.changed_percent(_img(), null), 100.0, "a missing image is a full change")

func test_dirs_pair_by_case_and_fail_on_any_changed_or_missing_capture() -> void:
	# visual_test.sh writes <out>/<case>.<mktemp suffix>/<capture>.png: the suffix differs per run.
	for p in ["a/kick_meter_test.Ab12Cd", "b/kick_meter_test.Zz99Yy", "a/dash_test.q1", "b/dash_test.q2"]:
		DirAccess.make_dir_recursive_absolute(DIR.path_join(p))
	_img().save_png(DIR.path_join("a/kick_meter_test.Ab12Cd/meter.png"))
	_img().save_png(DIR.path_join("b/kick_meter_test.Zz99Yy/meter.png"))
	_img().save_png(DIR.path_join("a/dash_test.q1/dash.png"))
	var moved := _img()
	moved.fill_rect(Rect2i(0, 0, 10, 1), Color8(200, 80, 120))   # 10 px of 10,000 = 0.1 %
	moved.save_png(DIR.path_join("b/dash_test.q2/dash.png"))
	var r := ReproDiff.compare_dirs(DIR.path_join("a"), DIR.path_join("b"), DIR.path_join("heat"))
	assert_true(r.failed, "0.1 % fails")
	assert_true(r.lines[0].begins_with("REPRO_CHANGED dash_test/dash.png 0.10% "), str(r.lines))
	assert_true(FileAccess.file_exists(DIR.path_join("heat/dash_test/dash.diff.png")), "heatmap written")
	assert_eq(r.lines[-1], "REPRO 1/2 under 0.1%", "summary")

	_img().save_png(DIR.path_join("b/dash_test.q2/dash.png"))
	_img().save_png(DIR.path_join("b/dash_test.q2/extra.png"))
	r = ReproDiff.compare_dirs(DIR.path_join("a"), DIR.path_join("b"))
	assert_eq(r.lines, PackedStringArray(["REPRO_ONLY_B dash_test/extra.png", "REPRO 2/3 under 0.1%"]),
		"a capture only one render made fails")
	DirAccess.remove_absolute(DIR.path_join("b/dash_test.q2/extra.png"))
	r = ReproDiff.compare_dirs(DIR.path_join("a"), DIR.path_join("b"))
	assert_true(not r.failed and r.lines[-1] == "REPRO 2/2 under 0.1%", str(r.lines))
	DirAccess.make_dir_recursive_absolute(DIR.path_join("empty"))
	assert_true(ReproDiff.compare_dirs(DIR.path_join("empty"), DIR.path_join("empty")).failed,
		"no captures at all fails, so a wrong path can't pass")
	_rm(DIR)

func _rm(dir: String) -> void:
	for d in DirAccess.get_directories_at(dir):
		_rm(dir.path_join(d))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
