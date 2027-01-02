extends RefCounted
## Player settings persisted to user://settings.cfg (ConfigFile). Pure data + an
## apply() that pushes video/audio values into the engine. Tests pass a temp path.

const Controls := preload("res://src/ui/controls.gd")
const CameraZoom := preload("res://src/game/camera_zoom.gd")

const DEFAULT_PATH := "user://settings.cfg"
const DEFAULT_MM := "127.0.0.1:24600"   # matchmaker; point at the hosted one once deployed
const FPS_CAPS := [0, 30, 60, 120, 144, 240]
const DEFAULT_FOV := 65.0        # = main.gd CAMERA_FOV (tests/test_out_of_game.gd checks)
const FOV_MIN := 50.0
const FOV_MAX := 90.0
const SENS_MIN := 0.25
const SENS_MAX := 3.0
const DEFAULT_DISPLAY_MODE := "borderless"
const DISPLAY_MODES := {
	"borderless": {"label": "Borderless fullscreen", "mode": Window.MODE_FULLSCREEN},
	"exclusive": {"label": "Exclusive fullscreen", "mode": Window.MODE_EXCLUSIVE_FULLSCREEN},
	"windowed": {"label": "Windowed", "mode": Window.MODE_WINDOWED},
}
## #874: one Settings slider per audio bus (default_bus_layout.tres): [var, bus, label].
## The var saves as audio/<var minus "_volume">; a file without the key keeps the default.
## Settings → Online switches: [var, label, node name] (#885 added the name-tag warnings).
const ONLINE_CHECKS := [
	["upnp", "Open my router port automatically when hosting (UPnP)", "Upnp"],
	["net_tag_icons", "Show connection warnings on teammates' name tags", "NetTagIcons"],
]
## Settings → Camera switches, like ONLINE_CHECKS: POV aiming (#25), screen shake and hit-stop (#38).
const CAMERA_CHECKS := [
	["pov_aim", "POV passer aiming (the QB aims over the shoulder)", "PovAim"],
	["screen_shake", "Screen shake and hit-stop on big hits, touchdowns and turnovers", "ScreenShake"],
]
const VOLUMES := [
	["master_volume", "Master", "Master volume"],
	["sfx_volume", "SFX", "Effects volume"],
	["crowd_volume", "Crowd", "Crowd volume"],
	["ui_volume", "UI", "UI volume"],
]

var player_name := ""            # "" = ask on first launch
var tutorial_done := false       # #24: the first-launch tutorial offer was answered (play or skip)
var display_mode := DEFAULT_DISPLAY_MODE
var vsync := true
var render_scale := 1.0          # 3D resolution scale (0.5..1.0)
var max_fps := 0                 # 0 = unlimited
var master_volume := 0.8         # 0..1 linear, like every bus volume (VOLUMES)
var sfx_volume := 1.0            # in-match cues (sfx.gd); 1.0 = the SFX bus at 0 dB, as before #874
var crowd_volume := 1.0          # crowd reactions (#875)
var ui_volume := 1.0             # menu and HUD sounds
var music_volume := 0.7          # 0..1 linear, menu soundtrack
var home_mode := ""              # last mode picked on the home screen's PLAY selector
var bot_difficulty := "normal"   # #264: easy | normal | hard (difficulty_picker.gd)
var matchmaker := DEFAULT_MM     # host[:port]
var upnp := true                 # try to open the port on the router when hosting
var net_tag_icons := true        # #885: connection warnings on teammates' name tags
var bindings := {}               # action -> keycode overrides (see controls.gd)
var camera_zoom := CameraZoom.DEFAULT   # mouse-wheel follow-camera zoom (#140), MIN..MAX
var camera_fov := DEFAULT_FOV    # #25: match camera vertical FOV (deg), FOV_MIN..FOV_MAX
var mouse_sensitivity := 1.0     # #25: mouse-look multiplier (POV aim + follow-camera turn), SENS_MIN..SENS_MAX
var pov_aim := true              # #25: the QB aims a pass from the over-the-shoulder POV (off = follow camera + reticle)
var screen_shake := true         # #38: camera shake and hit-stop on big moments (off = a steady camera, no freeze)
var playbook_pick := {}         # "offense7" -> custom playbook id (src/ui/playbook_store.gd); missing = Default

func load_file(path: String = DEFAULT_PATH) -> void:
	var cf := ConfigFile.new()
	if cf.load(path) != OK:
		return
	player_name = clean_name(str(cf.get_value("player", "name", player_name)))
	# Older settings wrote the windowed default even when the player had never
	# changed it. Use the new default until an explicit display mode is saved.
	display_mode = str(cf.get_value("video", "display_mode", DEFAULT_DISPLAY_MODE))
	if not DISPLAY_MODES.has(display_mode):
		display_mode = DEFAULT_DISPLAY_MODE
	vsync = bool(cf.get_value("video", "vsync", vsync))
	render_scale = clampf(float(cf.get_value("video", "render_scale", render_scale)), 0.5, 1.0)
	max_fps = int(cf.get_value("video", "max_fps", max_fps))
	if not FPS_CAPS.has(max_fps):
		max_fps = 0
	for v in VOLUMES:
		set(v[0], clampf(float(cf.get_value("audio", v[0].trim_suffix("_volume"), get(v[0]))), 0.0, 1.0))
	music_volume = clampf(float(cf.get_value("audio", "music", music_volume)), 0.0, 1.0)
	home_mode = str(cf.get_value("player", "home_mode", home_mode))
	tutorial_done = bool(cf.get_value("player", "tutorial_done", tutorial_done))
	bot_difficulty = str(cf.get_value("player", "bot_difficulty", bot_difficulty))
	matchmaker = str(cf.get_value("online", "matchmaker", matchmaker)).strip_edges()
	if matchmaker == "":
		matchmaker = DEFAULT_MM
	upnp = bool(cf.get_value("online", "upnp", upnp))
	net_tag_icons = bool(cf.get_value("online", "net_tag_icons", net_tag_icons))
	camera_zoom = CameraZoom.clamp_zoom(float(cf.get_value("camera", "zoom", camera_zoom)))
	camera_fov = clampf(float(cf.get_value("camera", "fov", camera_fov)), FOV_MIN, FOV_MAX)
	mouse_sensitivity = clampf(float(cf.get_value("camera", "mouse_sensitivity", mouse_sensitivity)), SENS_MIN, SENS_MAX)
	pov_aim = bool(cf.get_value("camera", "pov_aim", pov_aim))
	screen_shake = bool(cf.get_value("camera", "shake", screen_shake))
	var pick = cf.get_value("playbooks", "pick", {})
	playbook_pick = {}
	if pick is Dictionary:
		for k in pick:
			if k is String and pick[k] is String:
				playbook_pick[k] = pick[k]
	var b = cf.get_value("controls", "bindings", {})
	bindings = b if b is Dictionary else {}
	# Files without a version predate #138's Gridiron key layout.
	bindings = Controls.migrate_bindings(bindings, int(cf.get_value("controls", "bindings_version", 1)))

func save(path: String = DEFAULT_PATH) -> bool:
	var cf := ConfigFile.new()
	cf.set_value("player", "name", player_name)
	cf.set_value("video", "display_mode", display_mode)
	cf.set_value("video", "vsync", vsync)
	cf.set_value("video", "render_scale", render_scale)
	cf.set_value("video", "max_fps", max_fps)
	for v in VOLUMES:
		cf.set_value("audio", v[0].trim_suffix("_volume"), get(v[0]))
	cf.set_value("audio", "music", music_volume)
	cf.set_value("player", "home_mode", home_mode)
	cf.set_value("player", "tutorial_done", tutorial_done)
	cf.set_value("player", "bot_difficulty", bot_difficulty)
	cf.set_value("online", "matchmaker", matchmaker)
	cf.set_value("online", "upnp", upnp)
	cf.set_value("online", "net_tag_icons", net_tag_icons)
	cf.set_value("camera", "zoom", camera_zoom)
	cf.set_value("camera", "fov", camera_fov)
	cf.set_value("camera", "mouse_sensitivity", mouse_sensitivity)
	cf.set_value("camera", "pov_aim", pov_aim)
	cf.set_value("camera", "shake", screen_shake)
	cf.set_value("playbooks", "pick", playbook_pick)
	cf.set_value("controls", "bindings", bindings)
	cf.set_value("controls", "bindings_version", Controls.BINDINGS_VERSION)
	return cf.save(path) == OK

## Names: 2..16 printable chars, no "|" (leaderboard key separator), not reserved.
static func clean_name(s: String) -> String:
	var out := ""
	for c in s.strip_edges():
		if c != "|" and c.unicode_at(0) >= 32:
			out += c
	out = out.strip_edges().left(16)
	if out.length() < 2 or out.to_lower() in ["you", "bot", "host"]:
		return ""
	return out

## Split "host[:port]" with a default port.
static func split_address(addr: String, default_port: int) -> Array:
	addr = addr.strip_edges()
	var i := addr.rfind(":")
	if i > 0 and addr.substr(i + 1).is_valid_int():
		return [addr.substr(0, i), int(addr.substr(i + 1))]
	return [addr, default_port]

## Pushes the camera settings into a match scene (src/game/main.gd) when it loads.
func apply_camera(game) -> void:
	game.cam_zoom = CameraZoom.clamp_zoom(camera_zoom)
	game.cam_zoom_shown = game.cam_zoom
	game.camera_fov = clampf(camera_fov, FOV_MIN, FOV_MAX)
	game.mouse_sens = clampf(mouse_sensitivity, SENS_MIN, SENS_MAX)
	game.pov_enabled = pov_aim
	game.ctx.screen_shake = screen_shake   # components/juice.gd and the coin toss read it (#38)

func apply(window: Window) -> void:
	if DisplayServer.get_name() != "headless" and window != null:
		var mode: Window.Mode = DISPLAY_MODES.get(display_mode, DISPLAY_MODES[DEFAULT_DISPLAY_MODE])["mode"]
		if window.mode != mode:
			window.mode = mode
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	if window != null:
		window.scaling_3d_scale = render_scale
	Engine.max_fps = max_fps
	for v in VOLUMES:
		var bus := AudioServer.get_bus_index(v[1])
		var lin: float = get(v[0])
		AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(lin, 0.0001)))
		AudioServer.set_bus_mute(bus, lin <= 0.001)
