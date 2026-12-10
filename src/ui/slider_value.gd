class_name SliderValue
const UITheme := preload("res://src/ui/ui_theme.gd")
## Value readout beside a Settings slider (#802): "65°", "1.25x", "85%". Updates while dragging.

const NAME := "Value"

static func text(kind: String, v: float) -> String:
	match kind:
		"deg": return "%d°" % roundi(v)
		"x": return "%.2fx" % v
	return "%d%%" % roundi(v * 100.0)   # 0..1 fractions: volumes, 3D resolution

## Adds the readout label to `row` and keeps it in step with `s`.
static func attach(row: Control, s: HSlider, kind: String) -> Label:
	var l := Label.new()
	l.name = NAME
	l.custom_minimum_size.x = 64
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.add_theme_font_override("font", UITheme.body_font())
	l.add_theme_font_size_override("font_size", 18)
	l.add_theme_color_override("font_color", UITheme.CREAM)
	l.text = text(kind, s.value)
	s.value_changed.connect(func(v): l.text = text(kind, v))
	row.add_child(l)
	return l
