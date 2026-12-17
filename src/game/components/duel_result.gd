extends "res://src/game/component.gd"
## 1v1 Catching's result screen (#23). When the race is won (src/sim/catch_duel.gd `winner`),
## a centered card names the winner over the final score and race time, with REMATCH (a fresh
## race) and TRAINING GROUND. REMATCH takes focus, so Enter / Space / pad A press it before
## main's key handler sees them.
## Online (#698, private-lobby mode "duel"): the host runs the race and sends its state() as the
## `duel` event whenever it changes; a client applies it to its own copy, seen from the rival's
## side. Either side's REMATCH restarts the race for both, seats kept: the joiner's sends the
## {"a": "rematch"} action, which the host takes as its own press while the result is up (#735,
## components/rematch.gd vote_from). No TRAINING GROUND.

const UITheme := preload("res://src/ui/ui_theme.gd")
const PlayCallMenu := preload("res://src/game/play_call_menu.gd")

var panel: PanelContainer
var headline: Label
var line: Label
var rematch: Button
var training: Button
var _sent := {}   # host: the last state() sent as the `duel` event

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
	rematch = _button(row, "Rematch", "REMATCH", _rematch)
	training = _button(row, "TrainingGround", "TRAINING GROUND", func(): ctx.start_practice("hub"))

func _button(parent: Node, n: String, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.name = n
	b.text = text
	b.custom_minimum_size = Vector2(200, 44)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

func _rematch() -> void:
	if ctx.net == null:
		ctx.start_practice("duel")
	elif ctx.is_client():
		ctx.do_action({"a": "rematch"})   # the host restarts; its next `duel` event clears this card
	else:
		ctx.drill.restart(ctx.world)   # host: both stay seated; the next `duel` event clears the client's card

func _duel():
	return ctx.drill if ctx.practice_kind() == "duel" else null

func on_configure() -> void:
	panel.visible = false
	_sent = {}
	var d = _duel()
	if d != null and ctx.net != null:   # online: a human has the other side
		d.rival_name = "RIVAL"
		d.you = 1 if ctx.is_client() else 0
	training.visible = ctx.net == null

## Client: the host's race state.
func on_world_event(n: String, data: Dictionary) -> void:
	if n == "duel" and ctx.is_client() and _duel() != null:
		_duel().apply_state(data)

## Client: the race clock runs on between the host's events.
func on_frame(delta: float) -> void:
	var d = _duel()
	if d != null and ctx.is_client() and d.winner < 0:
		d.session_t += delta

func on_render() -> void:
	var d = _duel()
	if d != null and ctx.is_server():
		var st: Dictionary = d.state()
		if st != _sent:
			_sent = st
			ctx.net.broadcast_event("duel", st.merged({"t": d.session_t}))
	var done: bool = d != null and d.winner >= 0
	if done == panel.visible:
		return
	panel.visible = done
	if done:
		var r: Array = d.result()
		headline.text = r[0]
		headline.add_theme_color_override("font_color", Color(0.45, 1.0, 0.6) if d.winner == d.you else Color(1.0, 0.42, 0.36))
		line.text = r[1]
		rematch.grab_focus()
