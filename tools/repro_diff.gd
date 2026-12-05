extends SceneTree
## #320 (#124 part 3, the #121 noise gate): are two renders of the visual suite the same pixels?
##   godot --headless --path . -s res://tools/repro_diff.gd -- --a=DIR --b=DIR [--heatmap=DIR]
## scripts/repro_check.sh renders twice and runs this. Pairs every PNG under the two dirs by
## `<case>/<capture>.png`: visual_test.sh's per-case mktemp suffix (`kick_meter_test.Ab12Cd`) is dropped.
## A pixel changed when any RGB channel moved more than 8/255; a capture changed when 0.1 % or more
## of its pixels did. Prints, then `REPRO n/m under 0.1%`, and exits 1 if anything failed:
##   REPRO_CHANGED <key> <pct>% <heatmap>   fails; the heatmap is the changed pixels in magenta over a dim A
##   REPRO_ONLY_A <key> / REPRO_ONLY_B <key>  fails: a capture one render made and the other didn't
##   REPRO_NOISE <key> <pct>%                some pixels moved, under the threshold (passes)
const CHANNEL := 8         # out of 255
const THRESHOLD := 0.1     # percent of pixels. Don't raise it to go green: make the capture repeat.

func _initialize() -> void:
	var opts := {}
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=", true, 1)
		opts[kv[0]] = kv[1] if kv.size() > 1 else ""
	if str(opts.get("a", "")) == "" or str(opts.get("b", "")) == "":
		printerr("usage: -- --a=DIR --b=DIR [--heatmap=DIR]")
		quit(2)
		return
	var result := compare_dirs(opts.a, opts.b, str(opts.get("heatmap", "")))
	for line in result.lines:
		print(line)
	quit(1 if result.failed else 0)

## {lines, failed}. No captures at all fails too: a wrong path must not pass as "0/0".
static func compare_dirs(a_dir: String, b_dir: String, heatmap_dir := "") -> Dictionary:
	var a := pngs(a_dir)
	var b := pngs(b_dir)
	var keys := a.keys()
	for k in b:
		if not a.has(k):
			keys.append(k)
	keys.sort()
	var lines := PackedStringArray()
	var under := 0
	for k in keys:
		if not b.has(k):
			lines.append("REPRO_ONLY_A " + k)
		elif not a.has(k):
			lines.append("REPRO_ONLY_B " + k)
		else:
			var heat: String = heatmap_dir.path_join(k.get_basename() + ".diff.png") if heatmap_dir != "" else ""
			var pct := changed_percent(Image.load_from_file(a[k]), Image.load_from_file(b[k]), heat)
			if pct >= THRESHOLD:
				lines.append("REPRO_CHANGED %s %.2f%% %s" % [k, pct, heat])
				continue
			under += 1
			if pct > 0.0:
				lines.append("REPRO_NOISE %s %.3f%%" % [k, pct])
	lines.append("REPRO %d/%d under %s%%" % [under, keys.size(), THRESHOLD])
	return {lines = lines, failed = keys.is_empty() or under != keys.size()}

## Capture key -> path for every PNG under `dir`; a directory keys by its name up to the first dot.
static func pngs(dir: String, prefix := "", out := {}) -> Dictionary:
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".png"):
			out[prefix + f] = dir.path_join(f)
	for d in DirAccess.get_directories_at(dir):
		pngs(dir.path_join(d), prefix + d.get_slice(".", 0) + "/", out)
	return out

## Percent of pixels where any RGB channel moved more than CHANNEL (100 if either is missing or the
## sizes differ). Writes `heatmap` when it's set and the capture changed.
static func changed_percent(a: Image, b: Image, heatmap := "") -> float:
	if a == null or b == null or a.is_empty() or a.get_size() != b.get_size():
		return 100.0
	a.convert(Image.FORMAT_RGBA8)
	b.convert(Image.FORMAT_RGBA8)
	var da := a.get_data()
	var db := b.get_data()
	if da == db:
		return 0.0
	var heat := PackedByteArray()
	if heatmap != "":
		heat.resize(da.size())
	var changed := 0
	for i in range(0, da.size(), 4):
		var moved := absi(da[i] - db[i]) > CHANNEL or absi(da[i + 1] - db[i + 1]) > CHANNEL \
			or absi(da[i + 2] - db[i + 2]) > CHANNEL
		if moved:
			changed += 1
		if heatmap != "":
			heat[i] = 255 if moved else da[i] / 4
			heat[i + 1] = 0 if moved else da[i + 1] / 4
			heat[i + 2] = 255 if moved else da[i + 2] / 4
			heat[i + 3] = 255
	var pct := 100.0 * changed / (da.size() / 4)
	if pct >= THRESHOLD and heatmap != "":
		DirAccess.make_dir_recursive_absolute(heatmap.get_base_dir())
		Image.create_from_data(a.get_width(), a.get_height(), false, Image.FORMAT_RGBA8, heat).save_png(heatmap)
	return pct
