extends "res://src/game/component.gd"
## 1v1 Catching's result screen (#23). When the race is won (src/sim/catch_duel.gd `winner`),
## a centered card names the winner over the final score and race time, with REMATCH (a fresh
## race) and TRAINING GROUND. REMATCH takes focus, so Enter / Space / pad A press it before
## main's key handler sees them.

const UITheme := preload("res://src/ui/ui_theme.gd")
const PlayCallMenu := preload("res://src/game/play_call_menu.gd")

var panel: PanelContainer
var headline: Label
var line: Label
var rematch: Button

func _ready() -> void:
	name = "DuelResult"
	var layer := CanvasLayer.new()
	layer.layer = 45   # over the match HUD (5), under the Esc menu (90)
	add_child(layer)
	panel = PanelContainer.new()
	panel.name = "ResultCard"
	panel.theme = PlayCallMenu.menu_theme()
	var st := UITheme.box(Color(0.055, 0.078, 0.14, 0.94), UITheme.CYAN.darkened(0.4), 2, 10)
	st.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel", st)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.visible = false
	layer.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	panel.add_child(col)
	col.add_child(UITheme.heading("1V1 CATCHING", 18, UITheme.CYAN))
	headline = UITheme.heading("", 64)
	line = UITheme.heading("", 28, UITheme.GOLD)
	col.add_child(headline)
	col.add_child(line)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	col.add_child(row)
	rematch = _button(row, "Rematch", "REMATCH", func(): ctx.start_practice("duel"))
	_button(row, "TrainingGround", "TRAINING GROUND", func(): ctx.start_practice("hub"))

func _button(parent: Node, n: String, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.name = n
	b.text = text
	b.custom_minimum_size = Vector2(200, 44)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

func on_configure() -> void:
	panel.visible = false

func on_render() -> void:
	var d = ctx.drill
	var done: bool = d != null and d.kind == "duel" and d.winner >= 0
	if done == panel.visible:
		return
	panel.visible = done
	if done:
		var r: Array = d.result()
		headline.text = r[0]
		headline.add_theme_color_override("font_color", Color(0.45, 1.0, 0.6) if d.winner == 0 else Color(1.0, 0.42, 0.36))
		line.text = r[1]
		rematch.grab_focus()
