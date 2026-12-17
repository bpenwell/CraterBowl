extends RefCounted
## The stamina bar and two dash/spin charge circles left of the scorebug (overlay.gd owns the
## layout). Split out of overlay.gd for the size budget (#783).

const ACCENT := Color(0.36, 0.88, 1.0)
const ALERT := Color(1.0, 0.42, 0.12)

var panel: PanelContainer
var stamina_bar: ProgressBar
var stamina_fill: StyleBoxFlat
var circles: Array[Control] = []
var charge := 2.0

## `box` is overlay.gd's `_box` (bg, radius, border, border width) so the panels match.
func build(root: Control, box: Callable, navy: Color) -> void:
	panel = PanelContainer.new()
	panel.name = "MovementMeters"
	panel.add_theme_stylebox_override("panel", box.call(navy, 8, Color(1, 1, 1, 0.08), 1))
	# Beside the scorebug (left), not stacked above it on the player's ring. Placed in
	# _layout_stack once the bug has its size.
	panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	root.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	panel.add_child(row)
	stamina_bar = ProgressBar.new()
	stamina_bar.show_percentage = false
	stamina_bar.custom_minimum_size = Vector2(175, 10)
	stamina_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stamina_bar.max_value = 1.0
	stamina_bar.add_theme_stylebox_override("background", box.call(Color(1, 1, 1, 0.15), 4, Color(0, 0, 0, 0), 0))
	stamina_fill = box.call(ACCENT, 4, Color(0, 0, 0, 0), 0)
	stamina_fill.content_margin_top = 0
	stamina_fill.content_margin_bottom = 0
	stamina_bar.add_theme_stylebox_override("fill", stamina_fill)
	row.add_child(stamina_bar)
	for i in 2:
		var circle := Control.new()
		circle.custom_minimum_size = Vector2(21, 21)
		circle.mouse_filter = Control.MOUSE_FILTER_IGNORE
		circle.draw.connect(_draw_circle.bind(circle, i))
		row.add_child(circle)
		circles.append(circle)

func _draw_circle(circle: Control, index: int) -> void:
	var center := circle.size * 0.5
	var fraction := clampf(charge - index, 0.0, 1.0)
	circle.draw_circle(center, 8.0, Color(1, 1, 1, 0.12), true, -1.0, true)
	circle.draw_arc(center, 8.0, -PI / 2.0, TAU - PI / 2.0, 32, Color(1, 1, 1, 0.25), 2.0, true)
	if fraction > 0.0:
		circle.draw_arc(center, 8.0, -PI / 2.0, fraction * TAU - PI / 2.0, 32, ACCENT, 4.0, true)

func refresh(a) -> void:
	stamina_bar.value = a.stamina
	var low: bool = a.sprint_locked or a.stamina < 0.25
	stamina_fill.bg_color = ALERT if low else ACCENT.lerp(Color(0.4, 1.0, 0.55), a.stamina)
	if not is_equal_approx(charge, a.move_charge):
		charge = a.move_charge
		for circle in circles:
			circle.queue_redraw()
