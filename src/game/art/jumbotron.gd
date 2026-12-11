extends SubViewport
## A single 2D scoreboard texture drives the two stadium screens (#135).

const Mats := preload("res://src/game/art/materials.gd")
const Teams := preload("res://src/sim/teams.gd")
const TeamLogos := preload("res://src/game/art/team_logos.gd")
const BRAND := preload("res://assets/brand/logo_wide.svg")
const DISPLAY_SIZE := Vector2i(1024, 416)   # same aspect ratio as the 32 x 13 yd screen quad

var brand: TextureRect
var match_rows: Control
var message: Label
var columns: Array[ColorRect] = []
var team_logos: Array[TextureRect] = []
var team_codes: Array[Label] = []
var scores: Array[Label] = []
var clock: Label
var situation: Label
var _teams: Array = []

func _ready() -> void:
	size = DISPLAY_SIZE
	disable_3d = true
	render_target_update_mode = UPDATE_ONCE
	var content := Control.new()
	_place(self, content, Rect2(Vector2.ZERO, Vector2(DISPLAY_SIZE)))
	var background := ColorRect.new()
	background.color = Color("101a2d")
	_place(content, background, Rect2(Vector2.ZERO, Vector2(DISPLAY_SIZE)))
	brand = _texture(content, BRAND, Rect2(318, 16, 388, 72))
	match_rows = Control.new()
	_place(content, match_rows, Rect2(Vector2.ZERO, Vector2(DISPLAY_SIZE)))
	for side in 2:
		var panel := ColorRect.new()
		_place(match_rows, panel, Rect2(40 + side * 480, 104, 464, 208))
		columns.append(panel)
		team_logos.append(_texture(panel, null, Rect2(20, 22, 154, 154)))
		team_codes.append(_label(panel, 65, Rect2(178, 24, 258, 62)))
		scores.append(_label(panel, 118, Rect2(178, 86, 258, 112)))
	clock = _label(match_rows, 61, Rect2(50, 323, 438, 77))
	situation = _label(match_rows, 48, Rect2(536, 323, 438, 77))
	message = _label(content, 78, Rect2(40, 104, 944, 280))
	show_message("")

func show_match(teams: Array, score: Array, clock_text: String, situation_text: String) -> void:
	var changed := not match_rows.visible
	match_rows.show()
	message.hide()
	if _teams != teams:
		_teams = teams.duplicate()
		for side in 2:
			var id: String = teams[side]
			var team := Teams.team(id)
			team_logos[side].texture = TeamLogos.logo(id)
			team_codes[side].text = team.get("code", "")
			columns[side].color = Color("1b2a43").lerp(team.get("primary", Color.WHITE), 0.18)
		changed = true
	for side in 2:
		changed = _set_text(scores[side], str(score[side])) or changed
	changed = _set_text(clock, clock_text) or changed
	changed = _set_text(situation, situation_text) or changed
	if changed:
		render_target_update_mode = UPDATE_ONCE

func show_message(text: String) -> void:
	var changed := _set_text(message, text) or match_rows.visible
	match_rows.hide()
	message.show()
	if changed:
		render_target_update_mode = UPDATE_ONCE

static func _set_text(label: Label, text: String) -> bool:
	if label.text == text:
		return false
	label.text = text
	return true

static func _place(parent: Node, control: Control, bounds: Rect2) -> void:
	control.position = bounds.position
	control.size = bounds.size
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(control)

static func _texture(parent: Node, value: Texture2D, bounds: Rect2) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = value
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_place(parent, rect, bounds)
	return rect

static func _label(parent: Node, font_size: int, bounds: Rect2) -> Label:
	var label := Label.new()
	label.add_theme_font_override("font", Mats.ui_font(700))
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color("f6f8ff"))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_place(parent, label, bounds)
	return label
