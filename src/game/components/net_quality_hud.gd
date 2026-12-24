extends "res://src/game/component.gd"
## Connection quality on screen (#885), online only. An amber pill in the top-left corner while your
## own link to the host crosses a threshold (lag, jitter or loss: src/net/net_quality.gd has the numbers
## and the hysteresis), and a PING table with the hold-Tab scoreboard: one row per human, each team
## on its own side like the board's logos, the host first on its side (HOST), bots left out.
## Teammates' name tags name the worst flag (badge(), read by components/nameplates.gd through
## GameContext.link_badge) unless Settings turned that off.
## The text changes only when a sample or the host's table lands, about once a second.

const Quality := preload("res://src/net/net_quality.gd")
const Mats := preload("res://src/game/art/materials.gd")
const UITheme := preload("res://src/ui/ui_theme.gd")
const WARN := Color(1.0, 0.72, 0.3)
const GOOD := Color(0.6, 0.92, 0.66)
const MARGIN := 16.0
const GAP := 8.0

var tag_icons := true   # Settings "Show connection warnings on teammates' name tags" (#885), default on
var warn: PanelContainer
var warn_label: Label
var board: PanelContainer
var grid: GridContainer   # per row: team 0 name | ping | team 1 name | ping
var _cells: Array[Label] = []
var _shown := {}   # the table the rows were built from

func _ready() -> void:
	name = "NetQualityHud"
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	warn = _panel("LinkWarning", WARN)
	warn.position = Vector2(MARGIN, MARGIN)   # clear of the centered pills and banners at the top
	layer.add_child(warn)
	warn_label = _label(WARN, 16)   # small: all three flags must stay clear of the centered top pills
	warn.add_child(warn_label)
	board = _panel("PingBoard", UITheme.CYAN.darkened(0.4))
	layer.add_child(board)
	var col := VBoxContainer.new()
	board.add_child(col)
	var title := _label(UITheme.CYAN)
	title.text = "PING"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	grid = GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 0)
	col.add_child(grid)
	var launch := get_node_or_null("/root/Launch")
	if launch != null:
		tag_icons = launch.settings.net_tag_icons

func on_frame(delta: float) -> void:
	var net = ctx.net
	var online: bool = net != null and net.mode != net.Mode.OFFLINE
	var live: bool = online and not ctx.in_lobby() and not ctx.replay_active
	if online and (net.quality.step(delta, ctx.my_id if net.mode == net.Mode.SERVER else -1)
			or not is_same(net.quality.table, _shown)):   # a client's table lands between its own samples
		_shown = net.quality.table
		_refresh(net.quality)
	var show_warn: bool = live and net.quality.my_flags != 0 and not ctx.spectating()   # a viewer's lag hurts no play (#868)
	if warn.visible != show_warn:
		warn.visible = show_warn
	var show_board: bool = live and ctx.scoreboard_held and not net.quality.table.is_empty()
	if board.visible != show_board:
		board.visible = show_board
	if show_board:
		_place_board()

## Under the Tab scoreboard, or above it when a full 7v7 table would run into the scorebug.
func _place_board() -> void:
	var tab: Rect2 = ctx.scoreboard_rect()
	if not tab.has_area():
		return
	var at := Vector2(roundf(tab.get_center().x - board.size.x * 0.5), tab.end.y + GAP)
	var bug: Rect2 = ctx.scorebug_rect()
	if bug.has_area() and at.y + board.size.y > bug.position.y - GAP:
		at.y = maxf(MARGIN, tab.position.y - GAP - board.size.y)
	if board.position != at:
		board.position = at

## A new sample or table: the warning text and the board's cells.
func _refresh(q) -> void:
	var parts := PackedStringArray()
	if not q.mine.is_empty():
		if q.my_flags & Quality.LAG:
			parts.append("PING %d ms" % q.mine[0])
		if q.my_flags & Quality.JITTER:
			parts.append("JITTER %d ms" % q.mine[1])
		if q.my_flags & Quality.LOSS:
			parts.append("LOSS %d%%" % q.mine[2])
	warn_label.text = " · ".join(parts)
	warn.reset_size()
	var sides := [[], []]
	for aid in q.table:
		var a = ctx.world.get_athlete(aid) if ctx.world != null else null
		sides[a.team if a != null else 0].append(aid)
	for side in sides:
		side.sort_custom(func(x, y): return _rank(x, q) < _rank(y, q))
	var rows: int = maxi(sides[0].size(), sides[1].size())
	while _cells.size() < rows * 4:
		var cell := _label(Color.WHITE)
		if _cells.size() % 2 == 1:
			cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		grid.add_child(cell)
		_cells.append(cell)
	for i in _cells.size():
		var row := i / 4
		var side: Array = sides[(i / 2) % 2]
		_cells[i].visible = row < rows   # a short side keeps blank cells, so the grid stays aligned
		var aid: int = side[row] if row < side.size() else -1
		if i % 2 == 0:
			_cells[i].text = ctx.owner_name(aid) if aid >= 0 else ""
			_cells[i].label_settings.font_color = ctx.team_colors[(i / 2) % 2].lightened(0.35)
		else:
			_cells[i].text = "" if aid < 0 else ("HOST" if q.table[aid][0] == 0 else "%d ms" % q.table[aid][0])
			_cells[i].label_settings.font_color = WARN if q.flags.get(aid, 0) != 0 else GOOD
	board.reset_size()

static func _rank(aid: int, q) -> int:
	return aid if q.table[aid][0] == 0 else 100 + aid   # the host first, then by seat

## What the board shows, team 0's rows then team 1's: "name ping" each (tests read it).
func lines() -> PackedStringArray:
	var out := PackedStringArray()
	for side in 2:
		for i in range(side * 2, _cells.size(), 4):
			if _cells[i].visible and _cells[i].text != "":
				out.append("%s %s" % [_cells[i].text, _cells[i + 1].text])
	return out

## " · LAG" (or JITTER, LOSS: the worst flag) after a teammate's name while their link is over a
## threshold. "" offline, with the setting off, for yourself, opponents and bots.
func badge(id: int) -> String:
	var net = ctx.net
	if not tag_icons or net == null or net.mode == net.Mode.OFFLINE or id == ctx.my_id:
		return ""
	var bits: int = net.quality.flags.get(id, 0)
	if bits == 0:
		return ""
	var a = ctx.world.get_athlete(id)
	var me = ctx.world.get_athlete(ctx.my_id)
	return "  · " + Quality.worst(bits) if a != null and me != null and a.team == me.team else ""

func _panel(id: String, border: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.name = id
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.05, 0.07, 0.16, 0.88)
	box.border_color = border
	box.set_border_width_all(2)
	box.set_corner_radius_all(6)
	box.content_margin_left = 12
	box.content_margin_right = 12
	box.content_margin_top = 4
	box.content_margin_bottom = 4
	p.add_theme_stylebox_override("panel", box)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.visible = false
	return p

func _label(c: Color, size := 18) -> Label:
	var l := Label.new()
	var ls := LabelSettings.new()
	ls.font = Mats.ui_font(700)
	ls.font_size = size
	ls.font_color = c
	l.label_settings = ls
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l
