extends PanelContainer
## The pre-snap play-call menu: your playbook's name, the formation (the QB picks it) and
## play-type tabs, then a page of play cards with a chalkboard diagram of each play
## (src/ui/play_diagram.gd), plus Repeat last / Flip play. The plays come from your custom
## playbook for the side you're on (components/playbook_caller.gd), else the default ones.
## Custom plays show under their own formation; default plays fit every formation.
## Picking a call closes the menu (Q reopens it to audible); Flip play keeps it open.
## Built once with a fixed pool of cards (#169: no node churn mid-match). Card i is entry i of
## the full list (tests press cards by index); tabs and pages only hide cards. Pinned top-right
## over the sky, five cards across and two rows a page, so it stays off the field.
## overlay.gd owns it and forwards picker/picker_grid/formation_select/route_select to it.

const UITheme := preload("res://src/ui/ui_theme.gd")
const PlayDiagram := preload("res://src/ui/play_diagram.gd")
const Playbook := preload("res://src/sim/playbook.gd")
const World := preload("res://src/sim/world.gd")
const Routes := preload("res://src/sim/routes.gd")
const Caller := preload("res://src/game/components/playbook_caller.gd")
const Controls := preload("res://src/ui/controls.gd")
const COLUMNS := 5
const PAGE := 10                       # cards on a page, the action cards included
const POOL := Playbook.MAX_PLAYS + 2   # longest list: a full playbook + Repeat last + Flip play
const CARD := Vector2(122, 78)
const FILTERS := {"offense": [["all", "ALL"], ["pass", "PASS"], ["run", "RUN"]],
	"defense": [["all", "ALL"], ["man", "MAN"], ["zone", "ZONE"], ["blitz", "BLITZ"]]}
const ACTIONS := {"offense": [["Repeat last", "recall_call", "↺"], ["Flip play", "flip_play", "⇄"]],
	"defense": [["Repeat last", "recall_call", "↺"]]}

var title: Label
var book_l: Label
var coaching_text: Label
var formation_select: OptionButton
var tabs: Array[Button] = []
var prev_b: Button
var next_b: Button
var page_l: Label
var grid: GridContainer
var route_select: OptionButton
var filter := "all"
var page := 0
var form_filter := 0    # formation picker: plays drawn for this formation show (default plays always)
var _form_names: Array = []
var _world_form := -1   # the formation in effect last refresh
var _main               # set on refresh; cards call its do_action
var _side := ""
var _world              # the match last refresh; a new one (main.configure) opens on ALL, page 1 (#551)
var _plays: Array = []  # the plays behind the first cards
var _shown_key := 0     # what the cards show now (plays, side, filter, page, formation)
var _huddled := false   # my team was in its huddle last refresh (a break without our pick closes the menu)

func _init() -> void:
	name = "PlayPicker"
	var pst := UITheme.box(Color(0.055, 0.078, 0.14, 0.92), Color(0.36, 0.88, 1.0).darkened(0.5), 1, 8)
	pst.content_margin_left = 12
	pst.content_margin_right = 12
	pst.content_margin_top = 8
	pst.content_margin_bottom = 10
	add_theme_stylebox_override("panel", pst)
	theme = menu_theme()
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	add_child(column)
	var head := HBoxContainer.new()
	column.add_child(head)
	title = _label(17, UITheme.CYAN)
	head.add_child(title)
	book_l = _label(13, Color(UITheme.CREAM, 0.6))
	book_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	book_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(book_l)
	coaching_text = _label(16)
	column.add_child(coaching_text)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 4)
	column.add_child(bar)
	formation_select = OptionButton.new()
	formation_select.focus_mode = Control.FOCUS_NONE
	formation_select.item_selected.connect(func(index: int):
		form_filter = index
		page = 0
		if _main != null and _side == "offense" and index < World.FORMATION_NAMES.size():
			_main.do_action({"a": "formation", "f": index}))
	formation_select.hide()
	bar.add_child(formation_select)
	for i in 4:
		var t := Button.new()
		t.theme_type_variation = "PlayTab"
		t.toggle_mode = true
		t.focus_mode = Control.FOCUS_NONE
		t.pressed.connect(func():
			filter = t.get_meta("filter", "all")
			page = 0)
		bar.add_child(t)
		tabs.append(t)
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(fill)
	prev_b = _pager("◀", -1, bar)
	page_l = _label(14, Color(UITheme.CREAM, 0.7))
	bar.add_child(page_l)
	next_b = _pager("▶", 1, bar)
	grid = GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	column.add_child(grid)
	for i in POOL:
		_add_card()
	route_select = OptionButton.new()
	route_select.focus_mode = Control.FOCUS_NONE
	for route in Routes.ROUTE_NAMES:
		route_select.add_item(route)
	route_select.item_selected.connect(func(index: int):
		if _main != null:
			_main.do_action({"a": "route", "r": route_select.get_item_text(index)}))
	column.add_child(route_select)

func _label(size: int, c: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", c)
	return l

func _pager(text: String, step: int, parent: Node) -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = "PlayTab"
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func(): page += step)
	parent.add_child(b)
	return b

func _add_card() -> void:
	var b := Button.new()
	b.theme_type_variation = "PlayCard"
	b.custom_minimum_size = CARD
	b.focus_mode = Control.FOCUS_NONE
	b.visible = false
	b.clip_text = true
	b.pressed.connect(func():
		if _main != null and b.has_meta("action"):
			var act: Dictionary = b.get_meta("action")
			_main.do_action(act)
			if act["a"] != "flip_play":
				_main.play_picker_open = false   # the call is in: the menu goes (Q brings it back to audible)
				_huddled = false)   # our pick broke the huddle: a Q right after it keeps the menu up
	var d := PlayDiagram.new()
	d.name = "Diagram"
	d.position = Vector2(5, 5)
	d.size = Vector2(CARD.x - 10, CARD.y - 28)
	b.add_child(d)
	grid.add_child(b)

## UITheme's menu look, compacted for the in-game menu. Cards ("PlayCard") keep their label
## under the diagram; the selected call reads as solid cyan with dark text.
static func menu_theme() -> Theme:
	var t: Theme = UITheme.build()
	t.default_font_size = 17
	for cls in ["Button", "OptionButton"]:
		for state in ["normal", "hover", "pressed", "disabled"]:
			var sb: StyleBoxFlat = (t.get_stylebox(state, cls) as StyleBoxFlat).duplicate()
			sb.content_margin_left = 12
			sb.content_margin_right = 12
			sb.content_margin_top = 3
			sb.content_margin_bottom = 3
			t.set_stylebox(state, cls, sb)
	var on := UITheme.box(UITheme.CYAN, UITheme.CYAN, 2)
	on.content_margin_top = 3
	on.content_margin_bottom = 3
	on.content_margin_left = 12
	on.content_margin_right = 12
	t.set_stylebox("pressed", "Button", on)
	t.set_color("font_pressed_color", "Button", UITheme.SPACE)
	t.set_color("font_hover_pressed_color", "Button", UITheme.SPACE)
	t.set_type_variation("PlayCard", "Button")
	t.set_type_variation("PlayTab", "Button")
	for state in ["normal", "hover", "pressed", "disabled"]:
		var card: StyleBoxFlat = (t.get_stylebox(state, "Button") as StyleBoxFlat).duplicate()
		card.content_margin_left = 4
		card.content_margin_right = 4
		card.content_margin_top = CARD.y - 24
		card.content_margin_bottom = 2
		t.set_stylebox(state, "PlayCard", card)
		var tab: StyleBoxFlat = (t.get_stylebox(state, "Button") as StyleBoxFlat).duplicate()
		tab.content_margin_left = 8
		tab.content_margin_right = 8
		tab.content_margin_top = 1
		tab.content_margin_bottom = 1
		t.set_stylebox(state, "PlayTab", tab)
	t.set_font_size("font_size", "PlayCard", 15)
	t.set_font_size("font_size", "PlayTab", 14)
	return t

## Per overlay refresh. Cards, tabs and diagrams are rebuilt only when what they show changes.
func refresh(main, final: bool) -> void:
	var w = main.world
	if w != _world:
		_world = w
		_side = ""   # the side-change reset below puts the tab, page and formation back
	var training: bool = main.drill != null and main.drill.kind != "plays"   # #544: play practice calls plays
	coaching_text.visible = training
	grid.visible = not training
	if training:
		for t in tabs:
			t.hide()
		visible = not main.scoreboard_held
		var card: Array = main.drill.card()
		title.text = card[0]
		coaching_text.text = Controls.fill(card[1])   # sim text: {sprint} -> the bound key or pad input (#24)
		book_l.text = ""
		route_select.hide()
		formation_select.hide()
		prev_b.hide()
		next_b.hide()
		page_l.hide()
		return
	var me = w.get_athlete(main.my_id)
	var huddled: bool = me != null and (w.huddle if me.team == w.offense_team else w.def_huddle) == World.Huddle.IN
	if _huddled and not huddled and w.phase == w.Phase.PRESNAP:
		main.play_picker_open = false   # #542: the huddle broke without our pick (the defense's time ran out)
	_huddled = huddled
	visible = not final and w.phase == w.Phase.PRESNAP and w.kick_play != "kickoff" and main.play_picker_open \
		and not main.scoreboard_held and not main.replay_active \
		and not (w.is_chaos() and me.team != w.offense_team)   # #643: Chaosball has no defensive calls
	if not visible:
		return
	_main = main
	var athlete = w.get_athlete(main.my_id)
	var side := "offense" if athlete.team == w.offense_team else "defense"
	# Formations: the built-in ones and your playbook's own. The picker filters the cards; the QB's
	# built-in pick also moves the team. It follows the formation in effect when that changes.
	var names: Array = main.playbooks.formation_names(side)
	if names != _form_names:
		_form_names = names
		formation_select.clear()
		for n in names:
			formation_select.add_item("Formation · " + n)
	var current: int = w.current_formation() if side == "offense" else int(w.custom_defense.get("formation", 0))
	if current != _world_form or side != _side:
		_world_form = current
		form_filter = current
		page = 0
	formation_select.visible = (side == "offense" and w.can_choose_formation(athlete)) \
		or names.size() > Playbook.builtin_formations(side).size()
	if formation_select.selected != form_filter:
		formation_select.select(form_filter)
	var plays: Array = main.playbooks.plays(side)
	if side != _side:
		filter = "all"
		page = 0
	var formation := form_filter
	var key := hash([side, plays, filter, page, formation, w.field.width, w.has_run_back()])
	if key != _shown_key:
		_shown_key = key
		_show(w, side, plays, formation)
	title.text = "Call an offensive play" if side == "offense" else "Call a defense"
	for i in _plays.size():
		grid.get_child(i).set_pressed_no_signal(Caller.is_called(w, _plays[i], side))
	route_select.visible = side == "offense" and w.route_of.has(main.my_id) and w.route_of[main.my_id] is String
	if route_select.visible:
		route_select.select(Routes.ROUTE_NAMES.find(w.route_of[main.my_id]))

func _show(w, side: String, plays: Array, formation: int) -> void:
	_side = side
	_plays = plays
	book_l.text = _main.playbooks.book_name(side).to_upper()
	# A tab with no plays behind it is hidden (#643: no runs in Chaosball or a 3v3 without a back).
	var filters: Array = FILTERS[side].filter(func(f): return f[0] == "all" or plays.any(func(p): return Playbook.family(p) == f[0]))
	if not filters.any(func(f): return f[0] == filter):
		filter = "all"
	for i in tabs.size():
		tabs[i].visible = i < filters.size()
		if tabs[i].visible:
			tabs[i].text = filters[i][1]
			tabs[i].set_meta("filter", filters[i][0])
			tabs[i].set_pressed_no_signal(filters[i][0] == filter)
	# Which plays pass the tabs, then which of those are on this page.
	var actions: Array = ACTIONS[side]
	var per_page: int = PAGE - actions.size()
	var passing := []
	for i in plays.size():
		var p: Dictionary = plays[i]
		var f: int = p.get("formation", -1)
		if (filter == "all" or Playbook.family(p) == filter) and (f < 0 or f == formation):
			passing.append(i)
	var pages := maxi(1, ceili(passing.size() / float(per_page)))
	page = clampi(page, 0, pages - 1)
	var on_page := passing.slice(page * per_page, (page + 1) * per_page)
	prev_b.visible = pages > 1
	next_b.visible = pages > 1
	page_l.visible = pages > 1
	page_l.text = "%d/%d" % [page + 1, pages]
	prev_b.disabled = page == 0
	next_b.disabled = page == pages - 1
	while grid.get_child_count() < plays.size() + actions.size():   # safety net; POOL covers a full playbook
		_add_card()
	for i in grid.get_child_count():
		var b: Button = grid.get_child(i)
		var d: PlayDiagram = b.get_node("Diagram")
		if i < plays.size():
			b.visible = on_page.has(i)
			b.text = plays[i]["name"]
			b.toggle_mode = true
			b.set_meta("action", Caller.action_for(plays[i], side))
			d.glyph = ""
			if b.visible:
				d.set_geometry(PlayDiagram.geometry(w, plays[i], side))
		elif i < plays.size() + actions.size():
			var act: Array = actions[i - plays.size()]
			b.visible = true
			b.text = act[0]
			b.toggle_mode = false
			b.set_meta("action", {"a": act[1]})
			d.glyph = act[2]
			d.set_geometry({"width": w.field.width})
			d.queue_redraw()
		else:
			b.visible = false
		b.set_pressed_no_signal(false)
