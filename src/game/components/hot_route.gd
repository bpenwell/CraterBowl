extends "res://src/game/component.gd"
## #347: the QB's pre-snap hot route. H (Y on a pad, #662) cycles which eligible receiver the QB points at
## (left WR, right WR, RB, none; kept on this client only, for one pre-snap), and F sends the host a `hot`
## action moving that receiver to their next route. A pill at the top of the screen tells
## the QB the target and route, and tells the hot-routed receiver the QB's call. Route art
## draws the hot route in its own color (route_art.gd). Rules live in World.hot_route.

const World := preload("res://src/sim/world.gd")
const Routes := preload("res://src/sim/routes.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Mats := preload("res://src/game/art/materials.gd")
const Controls := preload("res://src/ui/controls.gd")

const HOT_COLOR := Color(1.0, 0.22, 0.22)
const TOP := 14.0
var target_id := -1     # the QB's selected receiver, -1 = none
var pill: PanelContainer
var label: Label
var _text := ""
var _was_replaying := false

func _ready() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	pill = PanelContainer.new()
	pill.name = "HotRoutePill"
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.05, 0.07, 0.16, 0.88)
	box.border_color = HOT_COLOR
	box.set_border_width_all(2)
	box.set_corner_radius_all(6)
	box.content_margin_left = 12
	box.content_margin_right = 12
	box.content_margin_top = 4
	box.content_margin_bottom = 4
	pill.add_theme_stylebox_override("panel", box)
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.set_anchors_preset(Control.PRESET_CENTER_TOP)
	pill.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pill.visible = false
	layer.add_child(pill)
	label = Label.new()
	var ls := LabelSettings.new()
	ls.font = Mats.ui_font(800)
	ls.font_size = 18
	ls.font_color = Color(1, 0.95, 0.9)
	label.label_settings = ls
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(label)

func on_configure() -> void:
	target_id = -1   # a new match: the old world's receiver ids mean nothing here (#743)

## The local QB can hot-route right now.
func active() -> bool:
	var w: World = ctx.world
	return w != null and w.can_hot_route(w.get_athlete(ctx.my_id))

## H: point at the next eligible receiver (then none). Returns whether H was used.
func cycle_target() -> bool:
	if not active():
		return false
	var ids: Array = ctx.world.receivers_in_order().filter(func(a): return ctx.world.route_of.has(a.id)).map(func(a): return a.id)
	ids.append(-1)
	target_id = ids[(ids.find(target_id) + 1) % ids.size()]
	return true

## F (QB): the action that moves the selected receiver to their next route, or {}.
func next_route_action() -> Dictionary:
	if not active() or not ctx.world.route_of.has(target_id):
		return {}
	var j := (Routes.ROUTE_NAMES.find(ctx.world.route_of[target_id]) + 1) % Routes.ROUTE_NAMES.size()
	return {"a": "hot", "t": target_id, "r": Routes.ROUTE_NAMES[j]}

## "L WR" / "R WR" / "RB": the receiver's playbook slot.
func slot_name(id: int) -> String:
	var a = ctx.world.get_athlete(id)
	if a == null:
		return "?"
	if a.role == Athlete.Role.RB:
		return "RB"
	return "L WR" if ctx.world.receivers_in_order().find(a) == 0 else "R WR"

func pill_text() -> String:
	var w: World = ctx.world
	if w != null and w.phase != World.Phase.PRESNAP:
		target_id = -1   # each down starts with nobody picked (#348: Z sends the pick in motion)
	if w == null or w.phase != World.Phase.PRESNAP or ctx.in_lobby() or ctx.replay_active:
		return ""
	if not w.route_of.has(target_id):
		target_id = -1   # new play or a run call: drop a stale selection
	if active():
		if target_id < 0:
			return "HOT ROUTE: %s picks a receiver" % Controls.hint("pitch")
		var tag := "HOT " if target_id == w.hot_route_id else ""
		return "%s%s: %s   ·   %s route  ·  %s next" % [tag, slot_name(target_id), w.route_of[target_id], Controls.hint("tackle"), Controls.hint("pitch")]
	var me = w.get_athlete(ctx.my_id)
	if me != null and me.team == w.offense_team and w.route_of.has(w.hot_route_id):
		if w.hot_route_id == ctx.my_id:
			return "QB HOT ROUTE: %s" % w.route_of[ctx.my_id]
		return "QB HOT ROUTE: %s %s" % [slot_name(w.hot_route_id), w.route_of[w.hot_route_id]]
	return ""

func on_frame(_delta: float) -> void:
	if _was_replaying == ctx.replay_active:
		return
	_was_replaying = ctx.replay_active
	on_render()  # Offline replay pauses the normal live-world render hook.

func on_render() -> void:
	var t := pill_text()
	if t == _text:
		return
	_text = t
	label.text = t
	pill.visible = t != ""
	pill.reset_size()
	var half := pill.get_combined_minimum_size().x * 0.5
	pill.offset_left = -half
	pill.offset_right = half
	pill.offset_top = TOP
