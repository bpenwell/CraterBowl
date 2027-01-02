extends Control
## Crater Bowl main menu. Every "start" button calls Launch.start_game(opts) with the
## same keys as the CLI flags (host, join, queue, practice, size, mode, replay...).

const UITheme := preload("res://src/ui/ui_theme.gd")
const Settings := preload("res://src/ui/settings_store.gd")
const Controls := preload("res://src/ui/controls.gd")
const Cosmetics := preload("res://src/sim/cosmetics.gd")
const Leaderboard := preload("res://src/sim/leaderboard.gd")
const Ranked := preload("res://src/sim/ranked.gd")
const RankedGate := preload("res://src/ui/ranked_gate.gd")   # #29: ranked unlocks at level 5 / 10 matches
const Drills := preload("res://src/sim/drills.gd")
const InviteCode := preload("res://src/net/invite_code.gd")
const Browser := preload("res://src/ui/server_browser.gd")
const PortMapper := preload("res://src/net/port_mapper.gd")
const NetSession := preload("res://src/net/net_session.gd")
const Lobby := preload("res://src/ui/lobby_stage.gd")
const Music := preload("res://src/ui/music_player.gd")
const GameOverview := preload("res://src/ui/game_overview.gd")
const DifficultyPicker := preload("res://src/ui/difficulty_picker.gd")
const PlaybookEditor := preload("res://src/ui/playbook_editor.gd")
const PlaybookPickers := preload("res://src/ui/playbook_pickers.gd")
const MenuArt := preload("res://src/ui/menu_art.gd")
const ProfileChip := preload("res://src/ui/profile_chip.gd")
const PadHint := preload("res://src/ui/pad_hint_label.gd")
const ReplayList := preload("res://src/ui/replay_list.gd")
const QUEUE_HOST_PORT := 24566    # fixed so UPnP can map it before queueing
const SIZES := [3, 5, 7]
const TOP_H := 78
const FOOT_H := 60
const BUG_URL := "https://github.com/bpenwell/football-game/issues"
const TABS := [["home", "Play"], ["online", "Online"], ["bots", "Vs bots"], ["practice", "Training"], ["playbooks", "Playbooks"],
	["locker", "Locker room"], ["leaders", "Leaderboard"], ["replays", "Replays"]]
## Home-screen PLAY selector. Keys mirror Launch.start_game options.
const MODES := [
	{"id": "bots5", "label": "5v5 vs bots", "size": 5, "mode": "classic", "hint": "Offline match, bots fill every slot"},
	{"id": "bots3", "label": "3v3 vs bots", "size": 3, "mode": "classic", "hint": "Offline match, bots fill every slot"},
	{"id": "bots7", "label": "7v7 vs bots", "size": 7, "mode": "classic", "hint": "Offline match, bots fill every slot"},
	{"id": "chaos", "label": "Chaosball vs bots", "size": 3, "mode": "chaosball", "hint": "3v3, low gravity"},
	{"id": "quick5", "label": "5v5 quick match", "queue": "casual", "size": 5, "hint": "Online casual matchmaking"},
	{"id": "quick3", "label": "3v3 quick match", "queue": "casual", "size": 3, "hint": "Online casual matchmaking"},
	{"id": "quick7", "label": "7v7 quick match", "queue": "casual", "size": 7, "hint": "Online casual matchmaking"},
	{"id": "ranked5", "label": "5v5 ranked", "queue": "competitive", "size": 5, "hint": "Online ranked matchmaking"},
	{"id": "scrimmage", "label": "Scrimmage practice", "practice": "scrimmage", "hint": "7v7 with bots, no clock"},
]

var launch                    # the Launch autoload (or a stand-in in tests)
var content: VBoxContainer
var content_scroll: ScrollContainer
var lobby
var music
var panel: PanelContainer
var news: Button
var hud_right: HBoxContainer
var level_ring
var play_button: Button
var play_cluster: VBoxContainer
var mode_button: Button
var mode_popup: PopupMenu
var mode_id := "bots5"
var avatar: Button
var profile_name: Label
var profile_sub: Label
var status_label: Label
var status_bar: PanelContainer   # holds status_label above the footer (#221)
var nav_buttons := {}         # screen id -> Button
var current := ""
var profile := Cosmetics.new()
var profile_path := Cosmetics.DEFAULT_PATH
var leaderboard_path := Leaderboard.DEFAULT_PATH
var ranked_path := Ranked.DEFAULT_PATH
var replay_dir := "user://replays"
var pick_size := 5
var pick_mode := "classic"
var _size_buttons: Array[Button] = []   # current screen's Size row (#83: locked to 3v3 under Chaosball)
var _playbook_box: VBoxContainer   # current screen's pre-match playbook pickers
var _capture_action := ""     # controls screen: waiting for a key for this action
var browser: Node
var list_public := true
var host_port := NetSession.DEFAULT_PORT
var party_code := ""
var party_size := 1          # 1 = solo
var _upnp_thread: Thread
var busy := false

func _ready() -> void:
	launch = get_node_or_null("/root/Launch")
	if launch and not launch.menu_visited and launch.should_skip_menu(OS.get_cmdline_user_args(), DisplayServer.get_name()) and not has_meta("force_menu"):
		get_tree().change_scene_to_file.call_deferred(launch.GAME_SCENE)
		return
	build()

func settings() -> Settings:
	return launch.settings

func build() -> void:
	theme = UITheme.build()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	lobby = Lobby.new()
	lobby.name = "Lobby"
	lobby.set_anchors_preset(Control.PRESET_FULL_RECT)
	lobby.invite_pressed.connect(func(): show_screen("online"))
	add_child(lobby)
	var shade := MenuArt.Shade.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	lobby.add_child(shade)
	lobby.move_child(shade, 1)   # over the 3D view, under the name/invite pins
	profile.load_file(profile_path)
	_build_top_bar()
	_build_news()
	_build_play_cluster()
	_build_level_ring()
	_build_panel()
	_build_footer()
	launch.last_status = ""
	for m in MODES:
		if m["id"] == settings().home_mode:
			mode_id = m["id"]
	_set_mode(mode_id)
	if settings().player_name == "":
		show_screen("welcome")
	elif not launch.last_match.is_empty():
		show_screen("overview")   # just back from a match: show how it went
		play_button.grab_focus.call_deferred()
	else:
		show_screen("home")
		play_button.grab_focus.call_deferred()

## Anchor a control: anchors (l, t, r, b) in 0..1, pixel offsets (l, t, r, b).
static func _place(c: Control, a: Array, o: Array) -> void:
	c.anchor_left = a[0]
	c.anchor_top = a[1]
	c.anchor_right = a[2]
	c.anchor_bottom = a[3]
	c.offset_left = o[0]
	c.offset_top = o[1]
	c.offset_right = o[2]
	c.offset_bottom = o[3]

func _build_top_bar() -> void:
	var bar := PanelContainer.new()
	bar.name = "TopBar"
	bar.add_theme_stylebox_override("panel", MenuArt.bar_style(false))
	_place(bar, [0, 0, 1, 0], [0, 0, 0, TOP_H])
	add_child(bar)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	bar.add_child(h)
	var logo := TextureRect.new()
	logo.texture = UITheme.svg_texture("res://assets/brand/icon.svg", 0.25)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = Vector2(46, 46)
	logo.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(logo)
	h.add_child(_gap(12))
	for t in TABS:
		var b := Button.new()
		b.text = t[1].to_upper()
		b.add_theme_font_size_override("font_size", 18)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var id: String = t[0]
		b.pressed.connect(func(): show_screen(id))
		h.add_child(b)
		nav_buttons[id] = b
		MenuArt.style_tab(b, false)
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(fill)
	# Profile chip: avatar initial (opens the locker room), name, level + rating.
	avatar = Button.new()
	avatar.name = "Avatar"
	avatar.custom_minimum_size = Vector2(46, 46)
	avatar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	avatar.tooltip_text = "Profile"
	avatar.add_theme_font_size_override("font_size", 20)
	for st in ["normal", "hover", "pressed", "focus"]:
		var ring := UITheme.box(Color(UITheme.NAVY, 0.9) if st == "normal" else Color(UITheme.CYAN, 0.25), UITheme.CYAN, 2, 23)
		ring.content_margin_left = 0
		ring.content_margin_right = 0
		avatar.add_theme_stylebox_override(st, ring)
	avatar.pressed.connect(func(): show_screen("profile"))
	h.add_child(avatar)
	var who := ProfileChip.build(h)   # elides rather than push the gear off a 1280 px bar (#982)
	profile_name = who.get_child(0)
	profile_sub = who.get_child(1)
	h.add_child(_gap(12))
	var gear := Button.new()
	gear.name = "Settings"
	gear.tooltip_text = "Settings"
	gear.custom_minimum_size = Vector2(44, 44)
	gear.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	MenuArt.style_tab(gear, false)
	gear.draw.connect(func(): MenuArt.draw_gear(gear))
	gear.pressed.connect(func(): show_screen("settings"))
	h.add_child(gear)
	nav_buttons["settings"] = gear

func _build_news() -> void:
	news = Button.new()
	news.name = "News"
	news.focus_mode = Control.FOCUS_NONE
	news.tooltip_text = "Play ranked"
	var card := UITheme.box(Color(UITheme.NAVY, 0.92), Color(UITheme.CYAN, 0.4), 1, 10)
	card.shadow_color = Color(UITheme.CYAN, 0.18)
	card.shadow_size = 14
	news.add_theme_stylebox_override("normal", card)
	var hov := card.duplicate()
	hov.border_color = UITheme.CYAN
	news.add_theme_stylebox_override("hover", hov)
	news.add_theme_stylebox_override("pressed", hov)
	_place(news, [0, 0, 0, 0], [36, TOP_H + 24, 36 + 380, TOP_H + 24 + 200])
	news.pressed.connect(func(): show_screen("online"))
	add_child(news)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 18
	v.offset_right = -18
	v.offset_top = 14
	v.offset_bottom = -14
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	news.add_child(v)
	var art := TextureRect.new()
	art.texture = UITheme.svg_texture("res://assets/brand/logo_wide.svg", 0.5)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(art)
	var sid := Ranked.season_id(Time.get_unix_time_from_system())
	var t := Label.new()
	t.text = "RANKED SEASON %d · Q%d" % [sid / 4, sid % 4 + 1]
	t.add_theme_font_override("font", Lobby.italic_font(700))
	t.add_theme_font_size_override("font_size", 24)
	v.add_child(t)
	var s := Label.new()
	s.text = "QUEUE RANKED TO PLACE · REWARDS AT SEASON END"
	s.add_theme_font_size_override("font_size", 13)
	s.add_theme_color_override("font_color", UITheme.CYAN)
	v.add_child(s)

func _build_play_cluster() -> void:
	var v := VBoxContainer.new()
	play_cluster = v
	v.name = "PlayCluster"
	v.add_theme_constant_override("separation", 10)
	v.alignment = BoxContainer.ALIGNMENT_END
	_place(v, [0, 1, 0, 1], [36, -FOOT_H - 250, 36 + 390, -FOOT_H - 22])
	add_child(v)
	var hint := PadHint.new("{menu_play}  PLAY  ·  {menu_mode}  CHANGE MODE")   # pad names on a pad (#1007)
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(UITheme.CREAM, 0.6))
	v.add_child(hint)
	mode_button = Button.new()
	mode_button.name = "ModeButton"
	mode_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	mode_button.custom_minimum_size = Vector2(0, 52)
	mode_button.add_theme_font_size_override("font_size", 20)
	mode_button.add_theme_stylebox_override("normal", UITheme.box(Color(UITheme.SPACE, 0.85), Color(UITheme.CREAM, 0.25), 1, 6))
	mode_button.pressed.connect(_open_mode_menu)
	v.add_child(mode_button)
	var change := Label.new()
	change.text = "CHANGE"
	change.add_theme_font_size_override("font_size", 13)
	change.add_theme_color_override("font_color", Color(UITheme.CREAM, 0.65))
	change.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	change.offset_left = -84
	change.offset_right = -18
	change.offset_top = -10
	change.offset_bottom = 10
	change.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mode_button.add_child(change)
	mode_popup = PopupMenu.new()
	mode_popup.add_theme_font_size_override("font_size", 19)
	for i in MODES.size():
		mode_popup.add_item(str(MODES[i]["label"]).to_upper(), i)
	mode_popup.id_pressed.connect(func(i): _set_mode(MODES[i]["id"]))
	add_child(mode_popup)
	play_button = Button.new()
	play_button.name = "PlayButton"
	play_button.text = "PLAY"
	play_button.custom_minimum_size = Vector2(0, 96)
	play_button.add_theme_font_override("font", UITheme.display_font(true, 0.8))
	play_button.add_theme_font_size_override("font_size", 58)
	for st in ["normal", "hover", "pressed", "focus"]:
		var c: Color = {"normal": UITheme.CYAN, "hover": UITheme.CYAN.lightened(0.25), "pressed": UITheme.CYAN.darkened(0.2), "focus": Color(0, 0, 0, 0)}[st]
		var sb := UITheme.box(c, UITheme.CREAM if st == "focus" else c.lightened(0.35), 3 if st == "focus" else 1, 8)
		sb.skew = Vector2(0.16, 0)
		if st != "focus":
			sb.shadow_color = Color(UITheme.CYAN, 0.45 if st == "hover" else 0.3)
			sb.shadow_size = 22
		play_button.add_theme_stylebox_override(st, sb)
	for fc in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		play_button.add_theme_color_override(fc, UITheme.SPACE)
	play_button.pressed.connect(play_selected)
	v.add_child(play_button)

func _build_level_ring() -> void:
	hud_right = HBoxContainer.new()
	hud_right.name = "LevelHud"
	hud_right.add_theme_constant_override("separation", 22)
	hud_right.alignment = BoxContainer.ALIGNMENT_END
	_place(hud_right, [1, 1, 1, 1], [-420, -FOOT_H - 210, -36, -FOOT_H - 22])
	add_child(hud_right)
	level_ring = MenuArt.LevelRing.new()
	level_ring.custom_minimum_size = Vector2(160, 188)
	hud_right.add_child(level_ring)
	var keys := VBoxContainer.new()
	keys.alignment = BoxContainer.ALIGNMENT_CENTER
	keys.add_theme_constant_override("separation", 10)
	hud_right.add_child(keys)
	for k in [["{menu_play}", "Play"], ["{menu_mode}", "Mode"], ["{menu_back}", "Back"]]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		keys.add_child(row)
		var cap := PadHint.new(k[0])
		cap.custom_minimum_size = Vector2(64, 0)
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cap.add_theme_font_size_override("font_size", 13)
		cap.add_theme_stylebox_override("normal", UITheme.box(Color(UITheme.SPACE, 0.8), Color(UITheme.CREAM, 0.4), 1, 4))
		row.add_child(cap)
		var l := Label.new()
		l.text = k[1]
		l.add_theme_font_override("font", UITheme.font(400))
		l.add_theme_font_size_override("font_size", 17)
		row.add_child(l)

func _build_panel() -> void:
	panel = PanelContainer.new()
	panel.name = "Panel"
	var ps := UITheme.box(Color(UITheme.SPACE, 0.9), Color(UITheme.CYAN, 0.3), 1, 10)
	ps.content_margin_left = 28
	ps.content_margin_right = 28
	ps.content_margin_top = 20
	ps.content_margin_bottom = 20
	panel.add_theme_stylebox_override("panel", ps)
	_place(panel, [0.46, 0, 1, 1], [0, TOP_H + 22, -32, -FOOT_H - 22])
	add_child(panel)
	content_scroll = ScrollContainer.new()
	content_scroll.name = "PanelScroll"
	content_scroll.follow_focus = true
	panel.add_child(content_scroll)
	content = VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 12)
	content_scroll.add_child(content)

func _build_footer() -> void:
	var bar := PanelContainer.new()
	bar.name = "Footer"
	bar.add_theme_stylebox_override("panel", MenuArt.bar_style(true))
	_place(bar, [0, 1, 1, 1], [0, -FOOT_H, 0, 0])
	add_child(bar)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 26)
	bar.add_child(h)
	var links := [["Replays", func(): show_screen("replays")],
			["Controls", func(): show_screen("settings"); UITheme.scroll_to_heading(content_scroll, "Controls")],
			["Report a bug", func(): OS.shell_open(BUG_URL)], ["Quit", func(): show_screen("quit")]]
	if not launch.last_match.is_empty():
		links.push_front(["Last game", func(): show_screen("overview")])
	for l in links:
		var b := _button(str(l[0]), l[1], h)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 16)
		MenuArt.style_tab(b, false, 14)
	var spacer := Control.new()   # the status used to sit here, clipped at ~190 px (#221)
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(spacer)
	var ver := Label.new()
	ver.text = "BUILD v%s" % launch.version()
	ver.add_theme_font_size_override("font_size", 14)
	ver.add_theme_color_override("font_color", Color(UITheme.REGOLITH, 0.9))
	h.add_child(ver)
	music = Music.new()
	music.name = "Music"
	music.volume = settings().music_volume
	h.add_child(music.build_widget())
	add_child(music)
	_build_status_bar()

## #221: statuses (a refusal reason, an invite-code error) get a tab of their own on top of
## the footer, centered and as wide as the text, wrapping only past the window width. The
## footer slot between the links and the build label is ~190 px, about 22 characters.
func _build_status_bar() -> void:
	status_bar = PanelContainer.new()
	status_bar.name = "StatusBar"
	status_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s := UITheme.box(Color(UITheme.SPACE, 0.86), Color(UITheme.CYAN, 0.22), 1, 0)
	s.border_width_bottom = 0
	s.corner_radius_top_left = 6
	s.corner_radius_top_right = 6
	s.content_margin_left = 16
	s.content_margin_right = 16
	s.content_margin_top = 1
	s.content_margin_bottom = 0
	status_bar.add_theme_stylebox_override("panel", s)
	_place(status_bar, [0.5, 1, 0.5, 1], [0, -FOOT_H, 0, -FOOT_H])
	status_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	status_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(status_bar)
	status_label = Label.new()
	status_label.name = "Status"
	status_label.add_theme_color_override("font_color", UITheme.ORANGE)
	status_label.add_theme_font_size_override("font_size", 16)
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_bar.add_child(status_label)
	_status(launch.last_status)

func _gap(w: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, 0)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

## ------------------------------------------------------------------ home
func _mode() -> Dictionary:
	for m in MODES:
		if m["id"] == mode_id:
			return m
	return MODES[0]

func _set_mode(id: String) -> void:
	mode_id = id
	var m := _mode()
	mode_button.text = "   " + str(m["label"]).to_upper()
	mode_button.tooltip_text = str(m.get("hint", ""))
	if settings().home_mode != id:
		settings().home_mode = id
		launch.save_settings()

func cycle_mode(step: int = 1) -> void:
	var i := 0
	for k in MODES.size():
		if MODES[k]["id"] == mode_id:
			i = k
	_set_mode(MODES[(i + step + MODES.size()) % MODES.size()]["id"])

func _open_mode_menu() -> void:
	var r := mode_button.get_global_rect()
	mode_popup.reset_size()
	mode_popup.popup(Rect2i(Vector2i(r.position.x, r.position.y - mode_popup.size.y - 6), Vector2i(r.size.x, 0)))

## The big PLAY button: launch whatever the mode selector says.
func play_selected() -> void:
	var m := _mode()
	if m.has("queue"):
		pick_size = int(m["size"])
		_queue(str(m["queue"]))
	elif m.has("practice"):
		launch.start_game({"practice": str(m["practice"])})
	else:
		launch.start_game(DifficultyPicker.with_difficulty({"size": str(m["size"]), "mode": str(m["mode"])}, settings().bot_difficulty))

func _refresh_profile() -> void:
	profile.load_file(profile_path)
	var n: String = settings().player_name
	profile_name.text = (n if n != "" else "Rookie").to_upper()
	avatar.text = (n.left(1) if n != "" else "?").to_upper()
	profile_sub.text = "LV %d  ·  %s" % [profile.level(), _rating_line().to_upper()] if n != "" else "NEW PLAYER"
	ProfileChip.fit(profile_sub.get_parent())
	level_ring.level = profile.level()
	level_ring.xp = profile.xp % Cosmetics.XP_PER_LEVEL
	level_ring.need = Cosmetics.XP_PER_LEVEL
	level_ring.queue_redraw()
	lobby.set_player(n if n != "" else "Rookie", profile.equipped)

## ------------------------------------------------------------------ screens
func show_screen(id: String) -> void:
	if id == "quit":
		get_tree().quit()
		return
	if id == current:
		return
	current = id
	_capture_action = ""   # leaving Settings mid-rebind cancels it
	if browser:
		browser.queue_free()
		browser = null
	for c in content.get_children():
		content.remove_child(c)
		c.queue_free()
	for k in nav_buttons:
		MenuArt.style_tab(nav_buttons[k], k == id)
		nav_buttons[k].queue_redraw()
	var home := id == "home"
	panel.visible = not home
	news.visible = home
	hud_right.visible = home
	play_cluster.visible = id != "welcome"   # pick a name before playing
	lobby.set_panel_open(not home)
	_refresh_profile()
	if not home:
		content.add_theme_constant_override("separation", 8 if id == "online" else 12)
		call("_screen_" + id)
		content_scroll.scroll_vertical = 0; content_scroll.scroll_horizontal = 0

## Last match: result, players of the game, team stats, your line (src/ui/game_overview.gd).
func _screen_overview() -> void:
	var ov: Dictionary = launch.last_match
	if ov.is_empty():
		_text("No finished match yet this session.")
		return
	GameOverview.build(content, ov)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	content.add_child(h)
	_button("Play again", play_selected, h).name = "PlayAgain"
	var rp := str(ov.get("replay", ""))
	if rp != "" and FileAccess.file_exists(rp):
		_button("Watch replay", func(): launch.start_game({"replay": rp}), h)
	_button("Close", func(): show_screen("home"), h).name = "CloseOverview"

func _screen_welcome() -> void:
	content.add_child(UITheme.heading("Welcome to the Crater", 40, UITheme.CYAN))
	_text("Pick a name. It shows on scoreboards, leaderboards and your ranked rating. You can change it in Settings.")
	var name_edit := _line("Your name", "")
	name_edit.name = "NameEdit"
	var go := _button("Continue", func():
		var n := Settings.clean_name(name_edit.text)
		if n == "":
			_status("Names need 2-16 characters (and can't be You/Bot/Host).")
			return
		settings().player_name = n
		launch.save_settings()
		preload("res://src/ui/tutorial_offer.gd").open(self))   # #24: first launch offers the tutorial, else home
	name_edit.text_submitted.connect(func(_t): go.pressed.emit())
	name_edit.grab_focus.call_deferred()

func _screen_online() -> void:
	content.add_child(UITheme.heading("Play online"))
	content.add_child(UITheme.heading("Matchmaking", 22, UITheme.CYAN))
	_mode_picker()
	_size_picker(false)
	_playbook_pickers()
	_party_row()
	var q := HBoxContainer.new()
	q.add_theme_constant_override("separation", 10)
	content.add_child(q)
	for b in [["Quick match", "casual"], ["Ranked", "competitive"], ["Co-op vs bots", "coop"]]:   # coop: #263
		RankedGate.lock(self, _button(b[0], _queue.bind(b[1]), q), b[1])
	content.add_child(UITheme.heading("Private match", 22, UITheme.CYAN))
	content.add_child(DifficultyPicker.new(settings(), launch.save_settings))
	var host_row := HBoxContainer.new()
	host_row.add_theme_constant_override("separation", 10)
	content.add_child(host_row)
	var pub := _check("List publicly in the match browser", list_public, func(v): list_public = v)
	pub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pub.reparent(host_row)
	_button("Host a match", func(): host_match(), host_row)
	var j := HBoxContainer.new()
	j.add_theme_constant_override("separation", 10)
	content.add_child(j)
	var code := _line("Invite code (XXXXX-XXXXX) or IP", "", j)
	code.name = "JoinCode"
	code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var join := _button("Join", func(): _join(code.text), j)
	code.text_submitted.connect(func(_t): join.pressed.emit())
	_button("Watch", func(): _join(code.text, {"watch": true}), j)   # #868: as a seatless spectator
	content.add_child(UITheme.heading("Open matches", 22, UITheme.CYAN))
	browser = Browser.new()
	browser.name = "Browser"
	browser.setup(self, settings().matchmaker)
	content.add_child(browser)

func _screen_bots() -> void:
	content.add_child(UITheme.heading("Play vs bots"))
	_text("A full match offline. Bots fill every other slot.")
	_size_picker(true)
	_mode_picker()
	content.add_child(DifficultyPicker.new(settings(), launch.save_settings))
	_playbook_pickers()
	_button("Kick off", func(): launch.start_game(DifficultyPicker.with_difficulty({"size": str(pick_size), "mode": pick_mode}, settings().bot_difficulty)))

## Custom playbooks: the editor (src/ui/playbook_editor.gd), and the pre-match pick per size.
func _screen_playbooks() -> void:
	content.add_child(UITheme.heading("Playbooks"))
	var ed := PlaybookEditor.new()
	ed.name = "PlaybookEditor"
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	content.add_child(row)
	# #544: practice the offense playbook open below (the default plays when it's a defense one or none).
	_button("Practice", func(): launch.start_game({"practice": "plays", "size": str(ed.book.get("size", 7)),
		"book": ed.book["id"] if ed.book.get("side") == "offense" else ""}), row).name = "PracticePlays"
	_text("Run its plays from a yard line you pick, and edit them between reps.", row).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(ed)

func _playbook_pickers() -> void:
	_playbook_box = VBoxContainer.new()
	_playbook_box.name = "PlaybookPickers"
	content.add_child(_playbook_box)
	_sync_playbook_pickers()

func _sync_playbook_pickers() -> void:
	if not is_instance_valid(_playbook_box):
		return
	for c in _playbook_box.get_children():
		_playbook_box.remove_child(c)
		c.queue_free()
	_playbook_box.visible = pick_mode != "chaosball"   # Chaosball has no play calls
	PlaybookPickers.build(_playbook_box, settings(), pick_size, launch.save_settings)

func _screen_practice() -> void:
	content.add_child(UITheme.heading("Training"))
	var desc := {"tutorial": "Five guided steps: move and sprint, catch, throw, tackle, block.", "hub": "Free-roam field with a portal to each station. It's also where you wait while queued online.",
		"blocking": "You're the center. Keep the QB clean against up to 3 rushers.",
		"field": "Throw at 1/2/3-point targets and run a timed 40-yard dash.",
		"catching": "Jugs drill: a new route every rep, tighter coverage as you streak. Race to 15 catches.",
		"passing": "You're the QB. Hit receivers running the playbook.",
		"tackling": "You're the linebacker. Bring down a live runner.",
		"scrimmage": "Full 7v7 with bots. No clock, no pressure.", "duel": "Race a bot to a robot QB's contested throws on a small field. First to 15 catches wins."}
	var names := {"hub": "Training ground", "field": "Practice field", "duel": "1v1 Catching", "tutorial": "Tutorial"}
	var order: Array = ["tutorial", "hub"] + Drills.STATIONS + ["duel", "passing", "tackling", "scrimmage"]   # #24: the tutorial reruns here
	for i in order.size():
		var k: String = order[i]
		if i == 6:
			content.add_child(UITheme.heading("Classic drills", 18, UITheme.CYAN))
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 16)
		content.add_child(h)
		var b := _button(names.get(k, k.capitalize()), func(): launch.start_game({"practice": k}), h)
		b.custom_minimum_size = Vector2(190, 0)
		_text(desc.get(k, ""), h).size_flags_horizontal = Control.SIZE_EXPAND_FILL

func _screen_locker() -> void:
	content.add_child(UITheme.heading("Locker"))
	profile.load_file(profile_path)
	var lvl := profile.level()
	_text("Level %d  ·  %d XP  (%d to next level). Earn XP by playing matches; cosmetics never affect gameplay."
		% [lvl, profile.xp, Cosmetics.XP_PER_LEVEL - profile.xp % Cosmetics.XP_PER_LEVEL])
	for slot in ["trim", "helmet", "celebration", "badge"]:
		var h := HBoxContainer.new()
		content.add_child(h)
		var l := _text(slot.capitalize(), h)
		l.custom_minimum_size = Vector2(160, 0)
		var ob := OptionButton.new()
		ob.name = "Slot_" + slot
		ob.custom_minimum_size = Vector2(260, 0)
		var ids := []
		for id in Cosmetics.CATALOG.get(slot, {}).keys() + (profile.season_rewards if slot == "badge" else []):
			var ok := profile.is_unlocked(slot, id)
			var nm: String = Cosmetics.CATALOG.get(slot, {}).get(id, {}).get("name", str(id))
			var need := int(Cosmetics.CATALOG.get(slot, {}).get(id, {}).get("level", 0))
			ob.add_item(nm if ok else "%s  (level %d)" % [nm, need])
			ob.set_item_disabled(ob.item_count - 1, not ok)
			ids.append(id)
			if profile.equipped.get(slot) == id:
				ob.select(ob.item_count - 1)
		ob.item_selected.connect(func(i): _equip(slot, ids[i]))
		h.add_child(ob)
	var h2 := HBoxContainer.new()
	content.add_child(h2)
	var l2 := _text("Number", h2)
	l2.custom_minimum_size = Vector2(160, 0)
	var sb := SpinBox.new()
	sb.min_value = 0
	sb.max_value = 99
	sb.value = int(profile.equipped.get("number", 1))
	sb.value_changed.connect(func(v): _equip("number", int(v)))
	h2.add_child(sb)

func _screen_profile() -> void: load("res://src/ui/profile_page.gd").build(self)

func _screen_leaders() -> void:
	content.add_child(UITheme.heading("Leaderboards"))
	var lb := Leaderboard.new()
	lb.load_file(leaderboard_path)
	_text("Ranked: %s" % _rating_line())
	var pos: Array = lb.positions()
	if pos.is_empty():
		_text("No matches recorded yet. Finish a match to get on the board.")
		return
	var ob := OptionButton.new()
	for p in pos:
		ob.add_item(p)
	content.add_child(ob)
	var table := RichTextLabel.new()
	table.name = "Table"
	table.fit_content = true
	table.custom_minimum_size = Vector2(0, 300)
	content.add_child(table)
	var fill := func(i):
		table.clear()
		table.push_mono()
		table.add_text(lb.table_text(pos[i], 20))
		table.pop()
	ob.item_selected.connect(fill)
	fill.call(0)

func _screen_replays() -> void:
	content.add_child(UITheme.heading("Replays"))
	var files := ReplayList.list(replay_dir)
	if files.is_empty():
		_text("No saved replays yet. Every finished match is saved here automatically.")
		return
	_text("%s pause · ←/→ previous/next play · [ ] speed · Esc menu" % Controls.hint("snap"))
	for f in files.slice(0, 30):
		var v := ReplayList.peek_version(f)
		var b := _button(ReplayList.label(f, v), func(): _watch_replay(f))
		if v > ReplayList.Replay.VERSION:   # #502: greyed and tagged; picking it still says why (#382)
			b.add_theme_color_override("font_color", UITheme.REGOLITH)

## #382: a file this build can't play (a newer build's) shows why in the status tab, not a match.
func _watch_replay(path: String) -> void:
	var r = load("res://src/sim/replay.gd").new()
	if r.load_file(path): launch.start_game({"replay": path})
	else: _status(r.load_error)

func _screen_settings() -> void:
	var s := settings()
	content.add_child(UITheme.heading("Settings"))
	content.add_child(UITheme.heading("Player", 22, UITheme.CYAN))
	var ne := _line("Name", s.player_name)
	ne.name = "NameEdit"
	ne.text_submitted.connect(func(t): _set_name(t))
	ne.focus_exited.connect(func(): _set_name(ne.text))
	content.add_child(UITheme.heading("Video", 22, UITheme.CYAN))
	var modes := Settings.DISPLAY_MODES.keys()
	_option("Display mode", modes.map(func(id): return Settings.DISPLAY_MODES[id]["label"]), modes.find(s.display_mode), func(i): s.display_mode = modes[i]; launch.save_settings()).name = "DisplayMode"
	_check("V-Sync", s.vsync, func(v): s.vsync = v; launch.save_settings())
	_slider("3D resolution", s.render_scale, 0.5, 1.0, 0.05, func(v): s.render_scale = v; launch.save_settings())
	_option("Frame cap", Settings.FPS_CAPS.map(func(c): return "Unlimited" if c == 0 else str(c)), Settings.FPS_CAPS.find(s.max_fps), func(i): s.max_fps = Settings.FPS_CAPS[i]; launch.save_settings())
	content.add_child(UITheme.heading("Camera", 22, UITheme.CYAN))   # #25; the game reads these when a match loads
	_slider("Field of view", s.camera_fov, Settings.FOV_MIN, Settings.FOV_MAX, 1.0, func(v): s.camera_fov = v; launch.save_settings(), "deg").name = "CameraFov"
	_slider("Mouse sensitivity", s.mouse_sensitivity, Settings.SENS_MIN, Settings.SENS_MAX, 0.05, func(v): s.mouse_sensitivity = v; launch.save_settings(), "x").name = "MouseSensitivity"
	_check("POV passer aiming (the QB aims over the shoulder)", s.pov_aim, func(v): s.pov_aim = v; launch.save_settings()).name = "PovAim"
	content.add_child(UITheme.heading("Audio", 22, UITheme.CYAN))
	for v in Settings.VOLUMES: _slider(v[2], s.get(v[0]), 0.0, 1.0, 0.05, func(x): s.set(v[0], x); launch.save_settings()).name = "Volume_" + v[1]   # #874: apply() sets the bus live
	_slider("Menu music", s.music_volume, 0.0, 1.0, 0.05, func(v): s.music_volume = v; music.set_volume(v); launch.save_settings())
	content.add_child(UITheme.heading("Online", 22, UITheme.CYAN))
	var mm := _line("Matchmaker address", s.matchmaker)
	mm.text_submitted.connect(func(t): s.matchmaker = t.strip_edges(); launch.save_settings(); _status("Matchmaker set"))
	mm.focus_exited.connect(func(): s.matchmaker = mm.text.strip_edges(); launch.save_settings())
	for c in Settings.ONLINE_CHECKS: _check(c[1], s.get(c[0]), func(v): s.set(c[0], v); launch.save_settings()).name = c[2]   # UPnP, #885 tag warnings
	content.add_child(UITheme.heading("Controls", 22, UITheme.CYAN))
	_text("Click an action, then press a key. Gamepads work automatically. Pressing a key that's already used swaps the two actions.")
	for a in Controls.ACTIONS:
		var h := HBoxContainer.new()
		content.add_child(h)
		_text(a[1], h).custom_minimum_size = Vector2(260, 0)
		var b := Button.new()
		b.name = "Bind_" + a[0]
		b.custom_minimum_size = Vector2(160, 0)
		b.text = Controls.key_name(Controls.key_for(a[0], s.bindings))
		var act: String = a[0]
		b.pressed.connect(func(): _capture_action = act; b.text = "PRESS A KEY…")
		h.add_child(b)
	_button("Reset controls to defaults", func(): s.bindings = {}; launch.save_settings(); _label_binds())
	content.add_child(UITheme.heading("Music credits", 22, UITheme.CYAN))
	for t in Music.load_playlist():
		_text(str(t.get("credit", "%s - %s" % [t.get("artist", ""), t.get("title", "")]))).add_theme_font_size_override("font_size", 14)
	content.add_child(UITheme.heading("Font credits", 22, UITheme.CYAN))
	_text("Graduate, Teko and Barlow Semi Condensed, from Google Fonts. SIL Open Font License 1.1.").add_theme_font_size_override("font_size", 14)

func _input(e: InputEvent) -> void:   # steps the home mode before GUI focus stepping takes Tab (#1007)
	var act := Controls.menu_action(e)
	if current == "home" and act in ["next", "prev"]:
		Controls.note_device(e)   # handled here, so Launch (whose _input runs last) won't see it
		get_viewport().set_input_as_handled()
		cycle_mode(1 if act == "next" else -1)

func _unhandled_input(e: InputEvent) -> void:   # Esc / B home, Enter / A plays from home (#1007), or a rebind's key
	var act := Controls.menu_action(e) if _capture_action == "" else ""
	if act == "back" and current not in ["home", "welcome"]:
		get_viewport().set_input_as_handled()
		show_screen("home")
	elif act == "play" and current == "home" and not (get_viewport().gui_get_focus_owner() is BaseButton):
		get_viewport().set_input_as_handled()   # a focused button takes Enter / A itself (it doesn't mark it handled)
		play_selected()
	elif _capture_action != "" and (e is InputEventKey or e is InputEventJoypadButton) and e.pressed:
		get_viewport().set_input_as_handled()
		if e is InputEventKey and e.keycode != KEY_ESCAPE:   # a pad button cancels a rebind, never binds
			capture_binding(_capture_action, e.keycode)
		_capture_action = ""; _label_binds()

## Relabel the rebind buttons in place. Rebuilding Settings would jump its scroll to the top (#646).
func _label_binds() -> void:
	for b in content.find_children("Bind_*", "Button", true, false):
		b.text = Controls.key_name(Controls.key_for(b.name.trim_prefix("Bind_"), settings().bindings))

func capture_binding(action: String, key: int) -> void:   # rebind; tests call this directly too
	_status(Controls.refusal(key))   # #649: a fixed match key (K kick call...) is refused, with why
	settings().bindings = Controls.rebind(settings().bindings, action, key)
	launch.save_settings()

## ------------------------------------------------------------------ actions
func _queue(mode: String) -> void:
	if not RankedGate.refuse(self, mode):   # locked ranked: the footer says why (#29)
		_with_port(QUEUE_HOST_PORT, func(port_options):
			var o := queue_options(mode)
			o.merge(port_options)
			launch.start_game(o))

## Options for a queue launch (party: everyone enters the same code + size).
func queue_options(mode: String) -> Dictionary:
	var o := {"queue": mode, "mm": settings().matchmaker, "size": str(3 if pick_mode == "chaosball" else pick_size),
		"host-port": str(QUEUE_HOST_PORT)}
	if pick_mode == "chaosball":
		o["mode"] = "chaosball"
	var code := party_code.strip_edges().to_upper()
	if party_size >= 2 and code != "":
		o["party"] = "%s:%d" % [code, party_size]
	return o

static func new_party_code() -> String:
	const A := "ABCDEFGHJKMNPQRSTVWXYZ23456789"
	var s := ""
	for i in 5:
		s += A[randi() % A.length()]
	return s

func _party_row() -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	content.add_child(h)
	_text("Party", h).custom_minimum_size = Vector2(120, 0)
	var size_ob := OptionButton.new()
	size_ob.name = "PartySize"
	for n in range(1, 8):
		size_ob.add_item("Solo" if n == 1 else "%d friends" % n)
	size_ob.select(party_size - 1)
	h.add_child(size_ob)
	var code := _line("Party code", party_code, h)
	code.name = "PartyCode"
	code.custom_minimum_size = Vector2(150, 0)
	code.max_length = 8
	code.editable = party_size >= 2
	code.text_changed.connect(func(t): party_code = t)
	var gen := _button("New code", func():
		party_code = new_party_code()
		code.text = party_code, h)
	gen.disabled = party_size < 2
	var hint := _text("Everyone in the party picks the same size + code, then queues.")
	hint.add_theme_color_override("font_color", Color(UITheme.REGOLITH, 0.9))
	hint.visible = party_size >= 2
	size_ob.item_selected.connect(func(i):
		party_size = i + 1
		code.editable = party_size >= 2
		gen.disabled = party_size < 2
		hint.visible = party_size >= 2
		if party_size >= 2 and party_code == "":
			party_code = new_party_code()
			code.text = party_code)

func host_match() -> void:
	_with_port(host_port, func(port_options):
		var o := DifficultyPicker.with_difficulty({"host": true, "size": str(pick_size), "mode": pick_mode}, settings().bot_difficulty)
		if host_port != NetSession.DEFAULT_PORT:
			o["port"] = str(host_port)
		o.merge(port_options)
		if list_public:
			o["public"] = true
		launch.start_game(o))

## Open the router port with UPnP (if enabled), then pass the launch options to cb.
## Without UPnP the invite code carries the LAN address (works on LAN / manual forward).
func _with_port(port: int, cb: Callable) -> void:
	if busy:
		return
	if not settings().upnp:
		cb.call({})
		return
	busy = true
	_status("Opening port %d on your router…" % port)
	_upnp_thread = _open_port_async(port, func(res):
		busy = false
		_upnp_thread.wait_to_finish()
		if res.get("ok", false):
			_status("Port %d open · public address %s" % [port, res["ip"]])
			cb.call({"advertise": str(res["ip"])})
		else:
			var notice := "%s.\nFor remote play, forward UDP port %d to this PC." % [res.get("error", "UPnP failed"), port]
			cb.call({"port-mapping-notice": notice}))

func _open_port_async(port: int, cb: Callable) -> Thread:
	return PortMapper.open_port_async(port, cb)

func _join(target: String, extra := {}) -> void:
	target = target.strip_edges()
	if target == "":
		_status("Enter an invite code or IP address.")
		return
	if not InviteCode.looks_like_code(target) and not target.is_valid_ip_address():
		_status("That doesn't look like an invite code (XXXXX-XXXXX) or an IP.")
		return
	launch.start_game({"join": target.to_upper() if InviteCode.looks_like_code(target) else target}.merged(extra))

func _equip(slot: String, id) -> void:
	if profile.equip(slot, id):
		profile.save(profile_path)

func _set_name(t: String) -> void:
	var n := Settings.clean_name(t)
	if n == "":
		_status("Names need 2-16 characters.")
		return
	if n != settings().player_name:
		settings().player_name = n
		launch.save_settings()
		_status("Name saved")

func _rating_line() -> String:
	return RankedGate.rating_line(ranked_path, profile, settings().player_name)

## ------------------------------------------------------------------ widgets
func _status(t: String) -> void:
	status_label.text = t
	status_bar.visible = t != ""
	# Autowrap labels have no width of their own: size to the text, capped at the window.
	var font := status_label.get_theme_font("font")
	var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, status_label.get_theme_font_size("font_size")).x
	status_label.custom_minimum_size.x = ceilf(minf(w + 1.0, get_viewport_rect().size.x - 72 - 32))
	_place(status_bar, [0.5, 1, 0.5, 1], [0, -FOOT_H, 0, -FOOT_H])   # shrink-wrap again; grows from here

func _text(t: String, parent: Node = null) -> Label:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if parent == null:
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_override("font", UITheme.body_font())
	l.add_theme_font_size_override("font_size", 18)
	(parent if parent else content).add_child(l)
	return l

func _button(t: String, cb: Callable, parent: Node = null) -> Button:
	var b := Button.new()
	b.text = t.to_upper()
	b.pressed.connect(cb)
	(parent if parent else content).add_child(b)
	return b

func _line(placeholder: String, value: String, parent: Node = null) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.text = value
	e.custom_minimum_size = Vector2(320, 0)
	(parent if parent else content).add_child(e)
	return e

func _check(t: String, value: bool, cb: Callable) -> CheckButton:
	var c := CheckButton.new()
	c.text = t
	c.button_pressed = value
	c.toggled.connect(cb)
	content.add_child(c)
	return c

func _option(t: String, items: Array, selected: int, cb: Callable) -> OptionButton:
	var h := HBoxContainer.new()
	content.add_child(h)
	_text(t, h).custom_minimum_size.x = 200
	var o := OptionButton.new()
	for it in items:
		o.add_item(it)
	o.select(selected)
	o.item_selected.connect(cb)
	h.add_child(o)
	return o

func _slider(t: String, value: float, lo: float, hi: float, step: float, cb: Callable, kind: String = "pct") -> HSlider:
	var h := HBoxContainer.new()
	content.add_child(h)
	_text(t, h).custom_minimum_size = Vector2(200, 0)
	var s := HSlider.new()
	s.min_value = lo; s.max_value = hi
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(260, 24)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(cb)
	h.add_child(s)
	SliderValue.attach(h, s, kind)
	return s

func _size_picker(include_label: bool) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	content.add_child(h)
	_text("Team size" if include_label else "Size", h).custom_minimum_size = Vector2(120, 0)
	var group := ButtonGroup.new()
	_size_buttons.clear()
	for s in SIZES:
		var b := Button.new()
		b.text = "%dv%d" % [s, s]
		b.toggle_mode = true
		b.button_group = group
		b.set_meta("size", s)
		b.pressed.connect(func():
			pick_size = s
			_sync_playbook_pickers())
		h.add_child(b)
		_size_buttons.append(b)
	_sync_size_picker()

## Chaosball is always 3v3: show 3v3 and lock the row. pick_size is left alone, so
## switching back to Classic restores the earlier pick (#83).
func _sync_size_picker() -> void:
	var chaos := pick_mode == "chaosball"
	for b in _size_buttons:
		if not is_instance_valid(b):
			continue
		var s: int = b.get_meta("size")
		b.button_pressed = s == (3 if chaos else pick_size)
		b.disabled = chaos
		# The theme's disabled box hides "pressed": keep the forced 3v3 reading as the pick, dimmed.
		if chaos and s == 3:
			b.add_theme_stylebox_override("disabled", UITheme.box(Color(UITheme.CYAN, 0.15), Color(UITheme.CYAN, 0.55)))
			b.add_theme_color_override("font_disabled_color", Color(UITheme.CREAM, 0.75))
		else:
			b.remove_theme_stylebox_override("disabled")
			b.remove_theme_color_override("font_disabled_color")
		b.tooltip_text = "Chaosball is always 3v3" if chaos else ""

func _mode_picker() -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	content.add_child(h)
	_text("Rules", h).custom_minimum_size = Vector2(120, 0)
	var group := ButtonGroup.new()
	for m in [["classic", "Classic"], ["chaosball", "Chaosball (3v3, low-g)"]]:
		var b := Button.new()
		b.text = m[1].to_upper()
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = m[0] == pick_mode
		var id: String = m[0]
		b.pressed.connect(func():
			pick_mode = id
			_sync_size_picker()
			_sync_playbook_pickers())
		h.add_child(b)
