extends RefCounted
## Main menu art (src/ui/main_menu.gd): the top/footer bar and tab styles, and the custom-drawn
## shade, settings gear and level ring. Stateless; the menu owns layout and state (#548).

const UITheme := preload("res://src/ui/ui_theme.gd")

static func bar_style(top_edge: bool) -> StyleBoxFlat:
	var s := UITheme.box(Color(UITheme.SPACE, 0.86), Color(UITheme.CYAN, 0.22), 0, 0)
	if top_edge:
		s.border_width_top = 1
	else:
		s.border_width_bottom = 1
	s.content_margin_left = 28
	s.content_margin_right = 28
	return s

## Tabs are flat text; the selected one is a filled cyan pill. `pad` is the text's side inset: the
## top bar's is tight so its eight tabs, profile chip and gear fit 1280 px (#982).
static func style_tab(b: Button, selected: bool, pad := 8) -> void:
	var clear := UITheme.box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 6)
	var pill := UITheme.box(UITheme.CYAN, UITheme.CYAN.lightened(0.3), 1, 6)
	pill.shadow_color = Color(UITheme.CYAN, 0.35)
	pill.shadow_size = 10
	var hover := UITheme.box(Color(UITheme.CYAN, 0.12), Color(0, 0, 0, 0), 0, 6)
	var focus := UITheme.box(Color(0, 0, 0, 0), Color(UITheme.CYAN, 0.8), 1, 6)
	for s in [clear, pill, hover, focus]:
		s.content_margin_left = pad
		s.content_margin_right = pad
	b.add_theme_stylebox_override("normal", pill if selected else clear)
	b.add_theme_stylebox_override("hover", pill if selected else hover)
	b.add_theme_stylebox_override("pressed", pill)
	b.add_theme_stylebox_override("focus", focus)
	var fc := UITheme.SPACE if selected else Color(UITheme.CREAM, 0.88)
	b.add_theme_color_override("font_color", fc)
	b.add_theme_color_override("font_hover_color", UITheme.SPACE if selected else UITheme.CYAN)
	b.add_theme_color_override("font_focus_color", UITheme.SPACE if selected else UITheme.CYAN)
	b.add_theme_color_override("font_pressed_color", UITheme.SPACE)
	b.set_meta("selected", selected)

static func draw_gear(b: Button) -> void:
	var c := b.size / 2.0
	var col := UITheme.SPACE if b.get_meta("selected", false) else (UITheme.CYAN if b.is_hovered() else UITheme.CREAM)
	for i in 8:
		var d := Vector2.from_angle(TAU * i / 8.0)
		b.draw_line(c + d * 7.0, c + d * 12.0, col, 4.0)
	b.draw_arc(c, 8.0, 0, TAU, 24, col, 4.0, true)
	b.draw_arc(c, 3.0, 0, TAU, 12, col, 2.0, true)

## Top/bottom darkening so the bars and HUD read over the 3D lobby.
class Shade extends Control:
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var s := size
		var dark := Color(0.0, 0.0, 0.02, 0.75)
		var clear := Color(0.0, 0.0, 0.02, 0.0)
		draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(s.x, 0), Vector2(s.x, 190), Vector2(0, 190)]),
			PackedColorArray([dark, dark, clear, clear]))
		var y := s.y - 300.0
		draw_polygon(PackedVector2Array([Vector2(0, y), Vector2(s.x, y), Vector2(s.x, s.y), Vector2(0, s.y)]),
			PackedColorArray([clear, clear, dark, dark]))
	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			queue_redraw()

## Level badge: XP progress arc around the level number.
class LevelRing extends Control:
	const C := preload("res://src/ui/ui_theme.gd")
	var level := 1
	var xp := 0
	var need := 500
	func _draw() -> void:
		var r := minf(size.x, size.y - 30.0) / 2.0 - 8.0
		var c := Vector2(size.x / 2.0, r + 8.0)
		draw_circle(c, r, Color(C.SPACE, 0.7))
		draw_arc(c, r, 0, TAU, 64, Color(C.CREAM, 0.12), 9.0, true)
		var f := clampf(float(xp) / maxf(need, 1), 0.0, 1.0)
		if f > 0.0:
			draw_arc(c, r, -PI / 2, -PI / 2 + TAU * f, 64, C.CYAN, 9.0, true)
		var small := C.font(600)
		var big := C.font(700)
		draw_string(small, c + Vector2(-r, -r * 0.3), "LEVEL", HORIZONTAL_ALIGNMENT_CENTER, r * 2, 16, Color(C.CREAM, 0.75))
		draw_string(big, c + Vector2(-r, r * 0.42), str(level), HORIZONTAL_ALIGNMENT_CENTER, r * 2, 58, C.CREAM)
		draw_string(small, Vector2(0, size.y - 4), "XP  %d / %d" % [xp, need], HORIZONTAL_ALIGNMENT_CENTER, size.x, 20, C.CYAN)
