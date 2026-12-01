extends RefCounted
## Small widget builders for the playbook editor's rows (src/ui/playbook_editor.gd).

const UITheme := preload("res://src/ui/ui_theme.gd")

static func row(parent: Node) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	parent.add_child(h)
	return h

static func label(parent: Node, t: String, w: float = 0.0) -> Label:
	var l := Label.new()
	l.text = t
	l.custom_minimum_size.x = w
	l.add_theme_font_override("font", UITheme.body_font())
	l.add_theme_font_size_override("font_size", 18)
	parent.add_child(l)
	return l

static func button(parent: Node, t: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = t.to_upper()
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

static func option(parent: Node, items: Array, cb: Callable) -> OptionButton:
	var ob := OptionButton.new()
	for it in items:
		ob.add_item(str(it))
	ob.item_selected.connect(cb)
	parent.add_child(ob)
	return ob
