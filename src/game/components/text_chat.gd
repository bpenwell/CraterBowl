extends "res://src/game/component.gd"
## Team and all text chat (#863). The chat key (Y) opens the box on the team channel, Tab switches
## team / all, Enter sends, Esc closes. While the box has focus it owns the keyboard: Launch stops
## translating keys and MatchInput reads no held controls, so typing never drives the athlete.
## The host routes every line (team lines only to the sender's team), drops a host-muted sender for
## everyone and echoes to the sender. A local mute hides a player on this machine only.
## Commands: /mute NAME, /unmute NAME and, on the host, /hostmute NAME. Mutes key on the display
## name (the host names every sender), so they hold when a player rejoins (#843).
## Packets: src/net/text_chat_net.gd.

const Net := preload("res://src/net/text_chat_net.gd")
const UiTheme := preload("res://src/ui/ui_theme.gd")
const KEEP := 6              # lines kept in the log
const SHOW_SECONDS := 10.0   # a line leaves the closed log after this; an open box shows all KEEP
const TEAM_COLOR := Color(0.68, 0.95, 1.0)   # the quick-chat line's cyan
const NOTE_COLOR := Color(1.0, 0.85, 0.45)
const HELP := "Commands: /mute NAME (hide here), /unmute NAME, /hostmute NAME (host: silence for everyone)"

var to_all := false
var local_muted := {}   # lower-case name -> true: hidden on this machine
var host_muted := {}    # host: lower-case name -> true: dropped for everyone
var lines: Array = []   # [text, color, seconds left]
var log_view: RichTextLabel
var box: LineEdit
var channel: Label
var _entry: Control

func _ready() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 20   # over the match HUD (5), under the Esc menu (90)
	add_child(layer)
	var panel := VBoxContainer.new()
	panel.name = "TextChat"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.alignment = BoxContainer.ALIGNMENT_END
	layer.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	panel.offset_left = 16.0
	panel.offset_right = 536.0
	panel.offset_top = -330.0
	panel.offset_bottom = -150.0
	log_view = RichTextLabel.new()
	log_view.fit_content = true
	log_view.scroll_active = false
	log_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	log_view.add_theme_font_override("normal_font", UiTheme.body_font(600))
	log_view.add_theme_font_size_override("normal_font_size", 18)
	log_view.add_theme_color_override("font_outline_color", UiTheme.SPACE)
	log_view.add_theme_constant_override("outline_size", 6)
	# A dim backdrop the size of the lines (fit_content, bottom-aligned), so field lines don't cut the text.
	log_view.add_theme_stylebox_override("normal", UiTheme.box(Color(UiTheme.SPACE, 0.55), Color.TRANSPARENT, 0))
	panel.add_child(log_view)
	_entry = HBoxContainer.new()
	channel = Label.new()
	channel.add_theme_font_override("font", UiTheme.body_font(600))
	channel.add_theme_color_override("font_outline_color", UiTheme.SPACE)
	channel.add_theme_constant_override("outline_size", 6)
	_entry.add_child(channel)
	box = LineEdit.new()
	box.name = "ChatBox"
	box.max_length = Net.MAX_LEN
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.placeholder_text = "Enter sends, Tab: team / all, Esc closes"
	box.text_submitted.connect(_submit)
	box.focus_exited.connect(close)
	_entry.add_child(box)
	_entry.hide()
	panel.add_child(_entry)

func attach(session) -> void:
	session.text_chat.requested.connect(relay)
	session.text_chat.received.connect(receive)

func typing() -> bool:
	return box.has_focus()

## The chat key: before main.gd's key handler (a child's callback runs first), never while typing.
func _unhandled_key_input(e: InputEvent) -> void:
	var k := e as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode == KEY_Y and not typing() and open():
		get_viewport().set_input_as_handled()

## While typing, Tab and Esc belong to the box: this runs before main.gd's Tab (scoreboard) and
## Launch's Esc (pause menu), which are later in input order.
func _input(e: InputEvent) -> void:
	var k := e as InputEventKey
	if k == null or not k.pressed or not typing() or not k.keycode in [KEY_TAB, KEY_ESCAPE]:
		return
	get_viewport().set_input_as_handled()
	if k.keycode == KEY_ESCAPE:
		close()
	elif not k.echo:
		to_all = not to_all
		_show_channel()

func open() -> bool:
	var launch := get_node_or_null("/root/Launch")
	if ctx.in_lobby() or ctx.replay_active or (launch != null and launch.menu_open()) \
			or ctx.world.get_athlete(ctx.my_id) == null:
		return false
	to_all = false
	_show_channel()
	box.clear()
	_entry.show()
	box.grab_focus()
	_render()
	return true

func close() -> void:
	if not _entry.visible:
		return
	_entry.hide()
	box.release_focus()
	_render()

func _submit(text: String) -> void:
	close()
	text = Net.clean(text)
	if text.begins_with("/"):
		_command(text)
	elif text != "":
		say(text, to_all)

## The local player speaks: a client asks the host, the host (or an offline match) relays directly.
func say(text: String, all: bool) -> void:
	if ctx.is_client():
		ctx.net.text_chat.send(text, all)
	else:
		relay(ctx.my_id, text, all)

## Host: route one line. Team lines go to the sender's team only, and the sender gets the echo
## that confirms it; a host-muted sender reaches nobody.
func relay(athlete_id: int, text: String, all: bool) -> bool:
	var sender = ctx.world.get_athlete(athlete_id)
	text = Net.clean(text)
	var who: String = ctx.owner_name(athlete_id)
	if sender == null or text == "" or host_muted.has(who.to_lower()):
		return false
	if ctx.is_server():
		for peer in ctx.net.peer_athlete:
			var listener = ctx.world.get_athlete(ctx.net.peer_athlete[peer])
			if listener != null and (all or listener.team == sender.team):
				ctx.net.text_chat.send_line(peer, athlete_id, who, text, all)
	var me = ctx.world.get_athlete(ctx.my_id)
	if me != null and (all or me.team == sender.team):
		receive(athlete_id, who, text, all)
	return true

## A delivered line; `who` is the host's name for the sender (a client's roster doesn't know other seats).
func receive(_athlete_id: int, who: String, text: String, all: bool) -> void:
	if not local_muted.has(who.to_lower()):
		_add("%s · %s: %s" % ["ALL" if all else "TEAM", who, text], Color.WHITE if all else TEAM_COLOR)

func _command(text: String) -> void:
	var verb := text.get_slice(" ", 0).to_lower()
	var who := text.substr(verb.length()).strip_edges()
	var key := who.to_lower()
	if not verb in ["/mute", "/unmute", "/hostmute"] or who == "":
		_add(HELP, NOTE_COLOR)
	elif verb == "/mute":
		local_muted[key] = true
		_add("Muted %s (only for you)" % who, NOTE_COLOR)
	elif verb == "/unmute":
		local_muted.erase(key)
		if not ctx.is_client():
			host_muted.erase(key)
		_add("Unmuted %s" % who, NOTE_COLOR)
	elif ctx.is_client():
		_add("Only the host can silence a player for everyone", NOTE_COLOR)
	elif not _seated(key):
		_add("No player named %s" % who, NOTE_COLOR)
	else:
		host_muted[key] = true
		_add("Host-muted %s for everyone" % who, NOTE_COLOR)

## Host: a seated human goes by this (lower-case) name. Bots never talk.
func _seated(key: String) -> bool:
	for a in ctx.world.athletes:
		if ctx.player_on_athlete(a.id) >= 0 and ctx.owner_name(a.id).to_lower() == key:
			return true
	return false

func _add(text: String, color: Color) -> void:
	lines.append([text, color, SHOW_SECONDS])
	if lines.size() > KEEP:
		lines.pop_front()
	_render()

func on_frame(delta: float) -> void:
	var expired := false
	for line in lines:
		if line[2] > 0.0:
			line[2] -= delta
			expired = expired or line[2] <= 0.0
	if expired:
		_render()

func _render() -> void:
	log_view.clear()
	var first := true
	for line in lines:
		if line[2] > 0.0 or typing():
			if not first:
				log_view.newline()
			first = false
			log_view.push_color(line[1])
			log_view.add_text(line[0])   # add_text, not BBCode: a player's "[b]" stays text
			log_view.pop()
	log_view.visible = not first   # no empty backdrop

func _show_channel() -> void:
	channel.text = "ALL:" if to_all else "TEAM:"
	channel.add_theme_color_override("font_color", Color.WHITE if to_all else TEAM_COLOR)
