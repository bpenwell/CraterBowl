extends "res://tests/flow/segment.gd"
## Playbook practice (#544) through the real UI: menu → PLAYBOOKS → NEW OFFENSE → PRACTICE
## launches `practice=plays` with that playbook. The bar moves the line to the opponent 35; a card
## and Space run Slants, the QB keeps it and runs until the play dies; the next rep is 1st and 10
## on the chosen line, not where the ball died, with Slants called again. EDIT PLAYBOOK pauses the
## field and opens the editor on that playbook and play; a new WR L route and a rename save to
## disk; BACK TO PRACTICE lands on the same line with the edited play in the menu, and calling it
## runs the new route.

const Store := preload("res://src/ui/playbook_store.gd")
const PATH := "user://test_flow_practice_playbooks.cfg"   # never the player's playbooks
const SETTINGS := "user://test_flow_practice_settings.cfg"   # the menu saves its home mode while it builds
const PLAY := "Slants"
const ROUTE := "CORNER"   # Slants' WR L runs a SLANT

class Rec:   # stands in for Launch on the menu: records start_game instead of changing scene
	var opts := {}
	var real
	var settings:
		get: return real.settings
	func start_game(o: Dictionary) -> void: opts = o
	func save_settings() -> void: pass
	func version() -> String: return real.version()

var rec := Rec.new()
var menu
var settings_path := ""   # Launch's, put back once the menu is gone
var book_id := ""
var died_at := INF   # where the ball was when the first rep ended
var edit_i := -1

func setup() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	rec.real = main.get_node("/root/Launch")
	settings_path = rec.real.settings_path
	rec.real.settings_path = SETTINGS
	menu = preload("res://scenes/menu.tscn").instantiate()
	menu.set_meta("force_menu", true)
	main.get_tree().root.add_child(menu)   # its first screen grabs focus deferred: switch screens next frame
	main.play_practice.store_path = PATH

func _bar(n: String) -> Button:
	return main.play_practice.bar.find_child(n, true, false)

func _card(play_name: String) -> Button:
	for b in main.pres.overlay.picker_grid.get_children():
		if b.visible and b.text == play_name:
			return b
	return null

func _on_event(n: String, _d: Dictionary) -> void:
	if n in ["tackle", "out_of_bounds", "touchdown", "fumble"] and died_at == INF:
		died_at = main.world.ball.position.y
		main.input_override = null

func steps() -> Array:
	return [
		[1, func():
			menu.show_screen("playbooks")
			var ed = menu.content.get_node("PlaybookEditor")
			ed.store_path = PATH
			ed.books = []
			ed.find_child("NewOffense", true, false).pressed.emit()
			book_id = ed.book.get("id", "")
			check(ed.book.get("side") == "offense" and ed.book.get("size") == 7, "NEW OFFENSE opens a 7v7 offense playbook")
			menu.launch = rec
			menu.content.find_child("PracticePlays", true, false).pressed.emit()
			check(rec.opts == {"practice": "plays", "size": "7", "book": book_id}, "PRACTICE launches it in play practice %s" % str(rec.opts))
			menu.queue_free()
			rec.real.settings_path = settings_path
			DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS))
			# What Launch.start_game does: main boots with these options merged into its args.
			rec.real.options = rec.opts
			main.start_practice(rec.opts["practice"], int(rec.opts["size"]))
			rec.real.options = {}
			main.auto_next = true
			main.world.event.connect(_on_event)
			check(main.drill.kind == "plays" and main.playbooks.book_name("offense") == "My offense 7v7", "practicing the playbook (%s)" % main.playbooks.book_name("offense"))
			check(main.world.los_y == 30.0 and main.series.downs.down == 1, "the first rep spots on the own 30")
			check(main.world.play_name == "Verticals" and not main.world.custom_play.is_empty(), "it opens on the playbook's first play (%s)" % main.world.play_name)],
		[6, func():
			check(main.picking_play() and main.play_practice.bar.visible, "the line bar shows with the play-call menu")
			check(main.pres.overlay.picker.book_l.text == "MY OFFENSE 7V7", "the menu shows the playbook (%s)" % main.pres.overlay.picker.book_l.text)],
		[7, func():
			check(_card(PLAY) != null, "the menu lists the playbook's plays")
			for n in ["LineUp10", "LineUp10", "LineUp10", "LineDown1", "LineUp1", "LineUp1", "LineUp1", "LineUp1", "LineUp1", "LineUp1"]:
				_bar(n).pressed.emit()
			check(main.world.los_y == 65.0 and main.series.downs.los == 65.0, "the bar moves the line to 65 (%s)" % main.world.los_y)
			check(main.play_practice.line_text() == "OPP 35" and main.play_practice.line_l.text == "OPP 35", "it reads OPP 35")],
		[8, func():
			_card(PLAY).pressed.emit()
			check(main.world.play_name == PLAY and not main.world.custom_play.is_empty(), "the card calls the playbook's %s" % PLAY)
			_bar("LineDown1").pressed.emit()
			_bar("LineUp1").pressed.emit()
			check(main.world.los_y == 65.0 and main.world.play_name == PLAY and not main.world.custom_play.is_empty(),
				"moving the line before the snap keeps the call (%s)" % main.world.play_name)
			flow._key(KEY_SPACE)],
		[10, func():
			check(main.world.phase == main.World.Phase.LIVE, "Space snaps")
			main.input_override = Vector2(0, 1)],   # the QB keeps it and runs until he's brought down
		[900, func():
			check(died_at != INF and absf(died_at - 65.0) > 0.5, "the rep ended away from the line (%.1f)" % died_at)
			check(main.world.phase == main.World.Phase.PRESNAP and main.world.los_y == 65.0, "the next rep is back on the chosen line (%s)" % main.world.los_y)
			check(main.series.downs.down == 1 and main.series.downs.distance() == 10.0 and main.series.score == [0, 0], "1st and 10, no score")
			check(main.play_picker_open and main.play_practice.bar.visible, "the play-call menu opens again")
			var last = main.world.last_offensive_calls[0]
			check(last is Dictionary and last.get("name") == PLAY, "Repeat last still has %s" % PLAY)
			check(main.world.play_name == PLAY and not main.world.custom_play.is_empty(), "the rep lines up on the last call (%s): Space re-runs it" % main.world.play_name)
			_bar("EditPlaybook").pressed.emit()
			var e = main.play_practice.editor
			check(e != null and e.book.get("id") == book_id and main.get_tree().paused, "EDIT PLAYBOOK opens the practiced playbook over the paused field")
			check(not main.play_practice.bar.visible, "the bar hides under the editor")
			edit_i = e._plays().map(func(p): return p["name"]).find(PLAY)
			check(e.play_i == edit_i and e.play_select.selected == edit_i, "the editor opens on the called play")
			e.board.slot_clicked.emit(1)   # WR L
			var job: OptionButton = e.job_row.get_node("JobSelect")
			var r: int = main.Routes.ROUTE_NAMES.find(ROUTE)
			job.select(r)
			job.item_selected.emit(r)
			e.play_name.text = "Slant Corner"
			e.play_name.text_changed.emit("Slant Corner")],
		[904, func():
			var saved: Dictionary = Store.load_books(PATH)[0]["plays"][edit_i]
			check(saved["name"] == "Slant Corner" and saved["routes"][1] == ROUTE, "the edit is saved to disk (%s)" % str(saved["routes"]))
			main.play_practice.find_child("BackToPractice", true, false).pressed.emit()
			check(main.play_practice.editor == null and not main.get_tree().paused, "BACK TO PRACTICE closes the editor and unpauses")
			check(main.world.phase == main.World.Phase.PRESNAP and main.world.los_y == 65.0, "same line after the edit")],
		[908, func():
			var card := _card("Slant Corner")
			check(card != null and _card(PLAY) == null, "the edited play is in the menu")
			if card:
				card.pressed.emit()
			var wr = main.world.athlete_at_slot(0, 1)
			check(main.world.route_of.get(wr.id) == ROUTE, "calling it gives WR L the new route (%s)" % str(main.world.route_of.get(wr.id)))
			flow._key(KEY_SPACE)],
		[910, func():
			check(main.world.phase == main.World.Phase.LIVE, "the edited play snaps")
			main.auto_next = false
			main.play_practice.store_path = Store.DEFAULT_PATH
			DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))],
	]
