extends RefCounted
## The menu top bar's profile chip text (src/ui/main_menu.gd): the player's name over their level
## and rating line. #982: the bar must fit its window (1280 px at the smallest), so the text box is
## as wide as its text while the bar has room, and narrower, ending in an ellipsis, once it doesn't.
## The Settings gear right of it then never leaves the screen.

const UITheme := preload("res://src/ui/ui_theme.gd")

## Adds the name + rating box to `row` (the bar's HBox) and returns it: child 0 is the name, 1 the rating line.
static func build(row: HBoxContainer) -> VBoxContainer:
	var who := VBoxContainer.new()
	who.name = "ProfileText"
	who.add_theme_constant_override("separation", -4)
	who.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(who)
	var nm := Label.new()
	nm.add_theme_font_override("font", UITheme.font(700))
	nm.add_theme_font_size_override("font_size", 21)
	var sub := Label.new()
	sub.add_theme_font_size_override("font_size", 13)
	sub.add_theme_color_override("font_color", UITheme.REGOLITH)
	for l in [nm, sub]:
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS   # no minimum width of its own: fit() sets the box's
		who.add_child(l)
	row.get_parent().resized.connect(func(): fit(who))
	return who

## Sizes `who` to its widest label or to the room the rest of the bar leaves, whichever is less.
## Call after changing the text; the bar calls it when it resizes.
static func fit(who: VBoxContainer) -> void:
	var need := 0.0
	for l: Label in who.get_children():
		need = maxf(need, l.get_theme_font("font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x)
	var row := who.get_parent() as HBoxContainer
	var bar := row.get_parent() as Control
	var room := bar.get_parent_area_size().x - bar.get_theme_stylebox("panel").get_minimum_size().x
	var shown := 0
	for c in row.get_children():
		if c is Control and c.visible:
			shown += 1
			if c != who:
				room -= c.get_combined_minimum_size().x
	room -= row.get_theme_constant("separation") * (shown - 1)
	who.custom_minimum_size.x = ceilf(clampf(need, 0.0, room))
