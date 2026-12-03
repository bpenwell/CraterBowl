extends VBoxContainer
## Playbook editor (main menu → PLAYBOOKS). Make offense or defense playbooks for 3v3, 5v5 or
## 7v7; a new one starts as an editable copy of the default plays.
## - Offense, per play: name, pass or run, formation. Click a player on the board, then:
##   receivers (WR, and the RB on a pass) pick a library route or draw one by clicking the board
##   (right-click removes the last point); on a run the carrier's path is drawn the same way (the RB,
##   or a WR given the ball: an end around), with a handoff (meeting the QB at him or to a side),
##   a pitch or an option; C/LG/RG get a block job: pass protect, drive (straight, left, right) or
##   pull. MOTION draws one receiver's pre-snap motion, with a snap cue (#555; play_paths.gd).
## - Defense, per player: rush, man (on which receiver), zone (click the board to place it) or QB spy.
## - Formations (both sides): each play uses a built-in one or one of the playbook's own;
##   "+ New formation" copies the play's alignment, MOVE places players (click one, then his spot).
##   Every play using a formation follows its edits; the center stays on the ball.
## Every change saves to user://playbooks.cfg (src/ui/playbook_store.gd). The board is a
## PlayDiagram drawn off a lined-up World of the playbook's size.
## The pre-match "Offense/Defense playbook" choices are src/ui/playbook_pickers.gd.

signal changed

const UITheme := preload("res://src/ui/ui_theme.gd")
const Playbook := preload("res://src/sim/playbook.gd")
const Store := preload("res://src/ui/playbook_store.gd")
const PlayDiagram := preload("res://src/ui/play_diagram.gd")
const World := preload("res://src/sim/world.gd")
const Roster := preload("res://src/sim/roster.gd")
const Routes := preload("res://src/sim/routes.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const PlayPaths := preload("res://src/ui/play_paths.gd")
const W := preload("res://src/ui/editor_widgets.gd")
const Controls := preload("res://src/ui/controls.gd")
const SIZES := [3, 5, 7]

var store_path := Store.DEFAULT_PATH
var books: Array = []
var book := {}          # the playbook being edited (an element of `books`)
var play_i := 0
var slot := -1          # the selected player's roster slot
var new_size := 7
var _world              # a lined-up World of the book's size: alignments for the board

var book_select: OptionButton
var name_edit: LineEdit
var play_select: OptionButton
var play_name: LineEdit
var kind_select: OptionButton
var formation_select: OptionButton
var exchange_select: OptionButton
var side_select: OptionButton
var cue_select: OptionButton
var motion_on := false  # board clicks draw the selected receiver's motion
var add_pass: Button
var add_run: Button
var move_b: Button
var moving := false     # formation mode: board clicks place the selected player
var board: PlayDiagram
var who: Label
var job_row: HBoxContainer
var hint: Label
var _body: VBoxContainer

func _ready() -> void:
	add_theme_constant_override("separation", 10)
	books = Store.load_books(store_path)
	# Rows stay under ~580 px: the menu panel is about that wide at 1280x720.
	var top := W.row(self)
	book_select = W.option(top, [], func(i): _open(i))
	book_select.name = "BookSelect"
	book_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	book_select.clip_text = true
	W.button(top, "Delete", _delete_book)
	var make := W.row(self)
	W.label(make, "New playbook", 120)
	var size_select := W.option(make, SIZES.map(func(s): return "%dv%d" % [s, s]), func(i): new_size = SIZES[i])
	size_select.select(SIZES.find(new_size))
	W.button(make, "Offense", func(): _new_book("offense")).name = "NewOffense"
	W.button(make, "Defense", func(): _new_book("defense")).name = "NewDefense"
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 8)
	add_child(_body)
	var r1 := W.row(_body)
	W.label(r1, "Name", 60)
	name_edit = LineEdit.new()
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.max_length = Playbook.MAX_NAME
	name_edit.text_changed.connect(func(t):
		book["name"] = Playbook.clean_name(t) if Playbook.clean_name(t) != "" else book["name"]
		_save(false))
	r1.add_child(name_edit)
	var r2 := W.row(_body)
	W.label(r2, "Play", 60)
	play_select = W.option(r2, [], func(i):
		play_i = i
		slot = -1
		motion_on = false
		_refresh())
	play_select.name = "PlaySelect"
	play_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	play_select.clip_text = true
	add_pass = W.button(r2, "+ Pass", func(): _add_play("pass"))
	add_pass.name = "AddPass"
	add_run = W.button(r2, "+ Run", func(): _add_play("run"))
	add_run.name = "AddRun"
	W.button(r2, "Copy", _copy_play)
	W.button(r2, "Del", _remove_play)
	var r3 := W.row(_body)
	play_name = LineEdit.new()
	play_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	play_name.max_length = Playbook.MAX_NAME
	play_name.text_changed.connect(func(t):
		if Playbook.clean_name(t) != "":
			_play()["name"] = Playbook.clean_name(t)
			play_select.set_item_text(play_i, _play()["name"])
			_save(false))
	r3.add_child(play_name)
	kind_select = W.option(r3, ["Pass", "Run"], func(i): _set_kind("run" if i == 1 else "pass"))
	formation_select = W.option(r3, [], func(i):
		if i >= Playbook.formation_names(book).size():
			_new_formation()   # the last item: "+ New formation"
		else:
			_play()["formation"] = i
			_save())
	formation_select.name = "FormationSelect"
	move_b = Button.new()
	move_b.name = "MovePlayers"
	move_b.text = "MOVE"
	move_b.toggle_mode = true
	move_b.tooltip_text = "Edit the formation: click a player, then where he lines up"
	move_b.toggled.connect(_set_moving)
	r3.add_child(move_b)
	var r5 := W.row(_body)   # the run's exchange and the motion's snap cue (#555)
	exchange_select = W.option(r5, Playbook.EXCHANGE_NAMES, func(i): _put("exchange", Playbook.EXCHANGES[i]))
	exchange_select.name = "ExchangeSelect"
	side_select = W.option(r5, Playbook.SIDE_NAMES, func(i): _put("side", Playbook.SIDES[i]))
	side_select.name = "SideSelect"
	cue_select = W.option(r5, Playbook.SNAP_CUE_NAMES, func(i):
		_play()["motion"]["snap"] = Playbook.SNAP_CUES[i]
		_save())
	cue_select.name = "SnapCueSelect"
	board = PlayDiagram.new()
	board.name = "Board"
	board.editable = true
	board.custom_minimum_size = Vector2(540, 300)
	board.slot_clicked.connect(func(s):
		motion_on = motion_on and s == slot
		slot = s
		_refresh())
	board.field_clicked.connect(_on_board_click)
	_body.add_child(board)
	var r4 := W.row(_body)
	who = W.label(r4, "", 60)
	job_row = HBoxContainer.new()
	job_row.add_theme_constant_override("separation", 8)
	r4.add_child(job_row)
	hint = Label.new()
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_override("font", UITheme.body_font())
	hint.add_theme_font_size_override("font_size", 16)
	hint.add_theme_color_override("font_color", Color(UITheme.CREAM, 0.7))
	_body.add_child(hint)
	_fill_books()
	_open(0)

## ---------------------------------------------------------------- playbooks and plays
func _fill_books() -> void:
	book_select.clear()
	for b in books:
		book_select.add_item("%s  (%dv%d %s)" % [b["name"], b["size"], b["size"], b["side"]])
	if books.is_empty():
		book_select.add_item("No playbooks yet")

func _open(i: int) -> void:
	book = books[i] if i >= 0 and i < books.size() else {}
	play_i = 0
	slot = -1
	_world = null
	if not book.is_empty():
		book_select.select(i)
		_world = World.new()
		Roster.new().build(_world, book["size"])
		_world.set_offense(0)
		_world.setup_formation(_world.field.length * 0.35)
		name_edit.text = book["name"]
	_refresh()

## Open playbook `id` on its play named `play`; no such playbook (practicing Default) starts a new
## offense one of `size` (#544).
func open_book(id: String, size: int, play := "") -> void:
	var i := books.map(func(b): return b["id"]).find(id)
	if i < 0:
		new_size = size
		_new_book("offense")
	else:
		_open(i)
	play_i = maxi(0, _plays().map(func(p): return p["name"]).find(play))
	_refresh()

func _new_book(side: String) -> void:
	var w := World.new()
	Roster.new().build(w, new_size)
	w.set_offense(0)
	w.setup_formation(w.field.length * 0.35)
	books.append(Playbook.new_book(Store.new_id(books), side, new_size, w))
	_fill_books()
	_open(books.size() - 1)
	_save()

func _delete_book() -> void:
	var i := books.find(book)
	if i < 0:
		return
	books.remove_at(i)
	_fill_books()
	_open(mini(i, books.size() - 1))
	_save()

func _plays() -> Array:
	return book.get("plays", [])

func _put(key: String, v) -> void:
	_play()[key] = v
	_save()

func _play() -> Dictionary:
	return _plays()[play_i] if play_i < _plays().size() else {}

func _add_play(kind: String) -> void:
	if book.is_empty() or _plays().size() >= Playbook.MAX_PLAYS:
		return
	_plays().append(Playbook.blank_play(book["side"], kind))
	play_i = _plays().size() - 1
	slot = -1
	_save()

func _copy_play() -> void:
	if _play().is_empty() or _plays().size() >= Playbook.MAX_PLAYS:
		return
	var copy := _play().duplicate(true)
	copy["name"] = Playbook.clean_name(copy["name"] + " 2")
	_plays().insert(play_i + 1, copy)
	play_i += 1
	_save()

func _remove_play() -> void:
	if _plays().size() <= 1:
		return
	_plays().remove_at(play_i)
	play_i = mini(play_i, _plays().size() - 1)
	slot = -1
	_save()

func _set_kind(kind: String) -> void:
	var p := _play()
	if p.get("kind") == kind:
		return
	if kind == "run":
		var blank := Playbook.blank_play("offense", "run")
		p["run"] = blank["run"]
		p["exchange"] = "handoff"
		p["routes"] = {}
	else:
		p.erase("run")
		p.erase("exchange")
		p["routes"] = Playbook.blank_play("offense")["routes"]
	p["kind"] = kind
	_save()

## Persist, then redraw. `full` = false while typing a name (keeps the caret in the field).
func _save(full: bool = true) -> void:
	var id: String = book.get("id", "")
	books = books.map(func(b): return Playbook.sanitize_book(b))
	book = {}
	for b in books:
		if b["id"] == id:
			book = b
	Store.save_books(books, store_path)
	changed.emit()
	if full:
		_fill_books()
		if not book.is_empty():
			book_select.select(books.find(book))
		_refresh()

## ---------------------------------------------------------------- the board and the selected player
func _offense() -> bool:
	return book.get("side", "offense") == "offense"

func _start(s: int) -> Vector2:   # where slot `s` of this side lines up, from (field center, line)
	var a = _world.athlete_at_slot(0 if _offense() else 1, s)
	var rp := Playbook.resolve(book, _play())
	var p: Vector2 = _world.alignment(a, rp.get("formation", 0), rp.get("spots", {})) if a != null else Vector2.ZERO
	return Vector2(p.x - _world.field.width * 0.5, p.y - _world.los_y)

## ---------------------------------------------------------------- formations
## The current play's custom formation (an element of book.formations), or {} for a built-in one.
func _formation() -> Dictionary:
	var f: int = _play().get("formation", 0) - Playbook.builtin_formations(book["side"]).size()
	return book["formations"][f] if f >= 0 and f < book["formations"].size() else {}

## A new formation copied from the play's current alignment; the play uses it and MOVE is on.
func _new_formation() -> void:
	var fms: Array = book["formations"]
	if fms.size() >= Playbook.MAX_FORMATIONS:
		hint.text = "A playbook holds up to %d formations." % Playbook.MAX_FORMATIONS
		_refresh()
		return
	var spots := Playbook.spots_of(_world, Playbook.resolve(book, _play()), book["side"])
	fms.append({"name": "Formation %d" % (fms.size() + 1), "spots": spots})
	_play()["formation"] = Playbook.builtin_formations(book["side"]).size() + fms.size() - 1
	moving = true
	_save()

func _set_moving(on: bool) -> void:
	moving = on
	if on and _formation().is_empty():
		_new_formation()   # built-in formations stay as they are: edit a copy
		return
	_refresh()

func _delete_formation() -> void:
	var f: int = _play().get("formation", 0)
	var builtin := Playbook.builtin_formations(book["side"]).size()
	if f < builtin:
		return
	book["formations"].remove_at(f - builtin)
	for p in _plays():
		p["formation"] = 0 if p.get("formation", 0) == f else (p["formation"] - 1 if p.get("formation", 0) > f else p.get("formation", 0))
	moving = false
	_save()

func _on_board_click(at: Vector2, button: int) -> void:
	var p := _play()
	if p.is_empty() or slot < 0:
		return
	var add := button == MOUSE_BUTTON_LEFT
	if moving:   # place the selected player; routes and zones keep their shape around him
		var fm := _formation()
		if fm.is_empty() or not add or (_offense() and slot == Playbook.CENTER_SLOT):
			return
		var depth := -at.y if _offense() else at.y
		fm["spots"][slot] = Vector2(at.x, clampf(depth, Playbook.SPOT_DEPTH.x, Playbook.SPOT_DEPTH.y))
		_save()
		return
	if not _offense():
		var job: Dictionary = p["assign"].get(slot, Playbook.default_assign(slot))
		if job["kind"] == "zone" and add:
			p["assign"][slot] = {"kind": "zone", "spot": Vector2(at.x, maxf(at.y, 0.0))}
			_save()
		return
	if PlayPaths.click(p, slot, at, add, _start(slot), _world.field.width, _world.los_y, motion_on):
		_save()

func _refresh() -> void:
	_body.visible = not book.is_empty()
	if book.is_empty():
		return
	play_select.clear()
	for p in _plays():
		play_select.add_item(p["name"])
	play_i = clampi(play_i, 0, _plays().size() - 1)
	play_select.select(play_i)
	var p := _play()
	var off := _offense()
	play_name.text = p.get("name", "")
	kind_select.visible = off
	exchange_select.visible = off and p.get("kind") == "run"
	side_select.visible = exchange_select.visible and p.get("exchange", "handoff") == "handoff"
	cue_select.visible = off and p.has("motion")
	add_pass.text = "+ PASS" if off else "+ CALL"
	add_run.visible = off
	formation_select.clear()
	for n in Playbook.formation_names(book) + ["+ New formation"]:
		formation_select.add_item(n)
	formation_select.select(p.get("formation", 0))
	if moving and _formation().is_empty():
		moving = false
	move_b.set_pressed_no_signal(moving)
	if off:
		kind_select.select(1 if p.get("kind") == "run" else 0)
		exchange_select.select(Playbook.EXCHANGES.find(p.get("exchange", "handoff")))
		side_select.select(Playbook.SIDES.find(p.get("side", "")))
		cue_select.select(maxi(0, Playbook.SNAP_CUES.find(p.get("motion", {}).get("snap", 1.0))))
	board.selected = slot
	board.set_geometry(PlayDiagram.geometry(_world, Playbook.resolve(book, p), book["side"]))
	board.queue_redraw()
	_job_controls(p)

func _job_controls(p: Dictionary) -> void:
	for c in job_row.get_children():
		job_row.remove_child(c)
		c.queue_free()
	var labels: Array = Playbook.OFF_LABELS if _offense() else Playbook.DEF_LABELS
	who.text = labels[slot] if slot >= 0 else ""
	if moving:
		_formation_controls()
		return
	if slot < 0:
		hint.text = "Click a player on the board to set his assignment."
		return
	if not _offense():
		var job: Dictionary = p["assign"].get(slot, Playbook.default_assign(slot))
		var kind := W.option(job_row, Playbook.DEF_KIND_NAMES, func(i):
			var k: String = Playbook.DEF_KINDS[i]
			p["assign"][slot] = {"kind": k, "man": 1 if slot != 2 else 2, "spot": Vector2(0, 8)}
			_save())
		kind.name = "JobSelect"
		kind.select(Playbook.DEF_KINDS.find(job["kind"]))
		if job["kind"] == "man":
			var man := W.option(job_row, ["Cover WR L", "Cover WR R", "Cover RB"], func(i):
				p["assign"][slot] = {"kind": "man", "man": i + 1}
				_save())
			man.select(job["man"] - 1)
		hint.text = {"rush": "Rushes the passer.", "man": "Covers his receiver wherever he goes.",
			"zone": "Click the board to place his zone.", "spy": "Shadows the QB and attacks if he runs."}[job["kind"]]
		return
	if Playbook.is_line_slot(slot):
		var block := W.option(job_row, Playbook.BLOCK_NAMES, func(i):
			p["blocks"][slot] = Playbook.BLOCKS[i]
			_save())
		block.name = "JobSelect"
		block.select(Playbook.block_index(p["blocks"].get(slot, "pass" if p["kind"] == "pass" else "drive")))
		hint.text = "Pulls step back, run behind the line to the hole and lead-block through it."
	elif motion_on and Playbook.is_receiver_slot(slot):
		_motion_toggle()
		hint.text = "Click the board to draw his motion (never toward the line); right-click removes the last point. " \
			+ "%s sends him in motion; the ball is snapped on the snap cue." % Controls.hint("snap")
	elif p["kind"] == "run" and slot == Playbook.carrier(p):
		W.button(job_row, "Reset path", func(): _put("run", PackedVector2Array())).name = "ResetPath"
		_motion_toggle()
		hint.text = "He carries it. Click the board to draw his path after the exchange, point by point; " \
			+ "right-click removes the last one. RESET PATH clears it. No path: he runs free."
	elif p["kind"] == "run" and Playbook.is_receiver_slot(slot):
		W.button(job_row, "Give him the ball", func():
			p["run"] = PackedVector2Array()   # his own path, drawn from scratch
			_put("carrier", slot)).name = "CarrierButton"
		_motion_toggle()
		hint.text = "On a run he blocks for the carrier. Give him the ball for an end around."
	elif p["kind"] == "pass" and Playbook.is_receiver_slot(slot):
		var route = p["routes"].get(slot, null)
		var names: Array = Routes.ROUTE_NAMES + ["Drawn"]
		var pick := W.option(job_row, names, func(i):
			if i < Routes.ROUTE_NAMES.size():
				p["routes"][slot] = Routes.ROUTE_NAMES[i]
				_save())
		pick.name = "JobSelect"
		pick.select(Routes.ROUTE_NAMES.find(route) if route is String else names.size() - 1)
		W.button(job_row, "Clear", func():
			p["routes"].erase(slot)
			_save())
		_motion_toggle()
		hint.text = "Pick a route, or click the board to draw one; right-click removes the last point."
	else:
		hint.text = "The QB takes the snap and makes the call: throw, hand off or pitch." if slot == 0 \
			else "On a run he blocks for the back."


## MOTION: board clicks draw the selected receiver's pre-snap motion instead of his route or path.
func _motion_toggle() -> void:
	var b := Button.new()
	b.name = "MotionButton"
	b.text = "MOTION"
	b.toggle_mode = true
	b.button_pressed = motion_on
	b.toggled.connect(func(on):
		motion_on = on
		_refresh())
	job_row.add_child(b)

## MOVE mode: rename or delete the formation; board clicks place the selected player.
func _formation_controls() -> void:
	var fm := _formation()
	var edit := LineEdit.new()
	edit.name = "FormationName"
	edit.text = fm["name"]
	edit.max_length = Playbook.MAX_NAME
	edit.custom_minimum_size.x = 200
	edit.text_changed.connect(func(t):
		if Playbook.clean_name(t) != "":
			fm["name"] = Playbook.clean_name(t)
			formation_select.set_item_text(_play()["formation"], fm["name"])
			_save(false))
	job_row.add_child(edit)
	W.button(job_row, "Delete formation", _delete_formation)
	var used := _plays().filter(func(p): return p.get("formation", 0) == _play().get("formation", 0)).size()
	hint.text = ("The center stays on the ball. " if _offense() and slot == Playbook.CENTER_SLOT else "") \
		+ "Click a player, then where he lines up (%s, used by %d play%s). Routes, paths and zones move with him." \
		% [fm["name"], used, "" if used == 1 else "s"]
