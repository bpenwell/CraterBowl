extends "res://tests/test_case.gd"
## Windows exe icon (#46). Godot 4.3 writes the brand icon and version info into the exported exe
## only while the Windows preset has application/modify_resources on. It builds the .ico itself
## from application/icon at 16, 32, 48, 64, 128 and 256 px, so the icon has to be a square image of
## at least 256 px. scripts/export.sh supplies rcedit; this guards the preset half, which an editor
## save can silently flip off.

func test_windows_preset_embeds_brand_icon() -> void:
	var cfg := ConfigFile.new()
	assert_eq(cfg.load("res://export_presets.cfg"), OK, "export_presets.cfg parses")
	var opts := ""
	for s in cfg.get_sections():
		if cfg.get_value(s, "platform", "") == "Windows Desktop":
			opts = s + ".options"
	assert_true(opts != "", "export_presets.cfg has a Windows Desktop preset")
	assert_eq(cfg.get_value(opts, "application/modify_resources", false), true,
		"Windows preset application/modify_resources (off = default Godot exe icon)")
	var icon: String = cfg.get_value(opts, "application/icon", "")
	var img: Image = null
	if icon != "" and FileAccess.file_exists(icon):
		img = Image.load_from_file(ProjectSettings.globalize_path(icon))
	assert_true(img != null and img.get_width() == img.get_height() and img.get_width() >= 256,
		"Windows preset application/icon '%s' is a square image of at least 256 px" % icon)
