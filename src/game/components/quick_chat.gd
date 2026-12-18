extends "res://src/game/component.gd"
## Owns the team's callout, using the same radial input as the cosmetic taunt wheel.

const Presets := preload("res://src/net/quick_chat_presets.gd")

const COOLDOWN_MS := 1500
const SHOW_SECONDS := 3.0

var _last_send := {}
var _show_for := 0.0
var line: Label

func _ready() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	line = Label.new()
	line.name = "TeamCallout"
	layer.add_child(line)
	line.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	line.offset_left = -260.0
	line.offset_right = 260.0
	line.offset_top = 96.0
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.add_theme_color_override("font_color", Color(0.68, 0.95, 1.0))
	line.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.09))
	line.add_theme_constant_override("outline_size", 8)
	line.hide()

func attach(session) -> void:
	session.quick_chat.requested.connect(relay)
	session.quick_chat.received.connect(receive)

func on_configure() -> void:
	_last_send.clear()
	_show_for = 0.0
	line.text = ""
	line.hide()

func on_frame(delta: float) -> void:
	if ctx.taunt_wheel.is_quick_chat() and (ctx.picking_play() or ctx.series.is_final()):
		ctx.taunt_wheel.close()
	if _show_for > 0.0:
		_show_for -= delta
		if _show_for <= 0.0 or ctx.in_lobby() or ctx.replay_active:
			_show_for = 0.0
			line.hide()

func open_wheel(chat: bool) -> void:
	if ctx.in_lobby() or ctx.replay_active or ctx.taunt_wheel.open:
		return
	if not chat:
		ctx.taunt_wheel.open_wheel()
		return
	var me = ctx.world.get_athlete(ctx.controlled_id)
	if me == null or ctx.picking_play() or ctx.series.is_final():
		return
	var labels := {}
	for choice in Presets.CHOICES:
		var preset := Presets.resolve(choice, me.role, me.team == ctx.world.offense_team)
		labels[choice] = Presets.LINES[preset]
	ctx.taunt_wheel.open_wheel(labels)

func release_wheel(chat: bool) -> void:
	if ctx.taunt_wheel.is_quick_chat() != chat:
		return
	var choice: String = ctx.taunt_wheel.release()
	if choice == "" or ctx.in_lobby() or ctx.replay_active:
		return
	if not chat:
		ctx.do_action({"a": "emote", "e": choice})
	elif not ctx.picking_play() and not ctx.series.is_final():
		if ctx.is_client():
			ctx.net.quick_chat.send(choice)
		else:
			relay(ctx.controlled_id, choice)

## The host resolves the actual athlete's role and sends only to their team.
func relay(athlete_id: int, choice: String) -> bool:
	var sender = ctx.world.get_athlete(athlete_id)
	if sender == null or ctx.in_lobby() or ctx.series.is_final():
		return false
	var preset := Presets.resolve(choice, sender.role, sender.team == ctx.world.offense_team)
	if preset == "":
		return false
	var now := Time.get_ticks_msec()
	if now - int(_last_send.get(athlete_id, -COOLDOWN_MS)) < COOLDOWN_MS:
		return false
	_last_send[athlete_id] = now
	if ctx.is_server():
		for peer in ctx.net.peer_athlete:
			var teammate = ctx.world.get_athlete(ctx.net.peer_athlete[peer])
			if teammate != null and teammate.team == sender.team:
				ctx.net.quick_chat.send_line(peer, athlete_id, preset)
	var local = ctx.world.get_athlete(ctx.my_id)
	if local != null and local.team == sender.team:
		receive(athlete_id, preset)
	return true

func receive(athlete_id: int, preset: String) -> void:
	if ctx.in_lobby() or ctx.replay_active or not Presets.LINES.has(preset):
		return
	line.text = "TEAM · %s: %s" % [ctx.owner_name(athlete_id), Presets.LINES[preset]]
	line.show()
	_show_for = SHOW_SECONDS
