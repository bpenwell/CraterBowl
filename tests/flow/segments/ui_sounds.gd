extends "res://tests/flow/segment.gd"
## #893: HUD button sounds on the UI bus through the real input path, in the play-call menu. Lifts the
## --headless silence (game_flow drains audio before it quits), checks both cues have a stream on the
## UI bus, which sends to Master, then moves the mouse onto the Slants card (one tick, really playing)
## and clicks it (one click, really playing; the click calls the play). With the UI volume at 0% the
## UI bus is muted, and Master's volume reaches the cues through the send. Audio isn't visible, so there's
## no capture. Counts are deltas: Launch (and its UiSounds) lives for the whole run.

var ui
var launch
var base := {}

func setup() -> void:
	main.opening_kickoff = false
	main.configure(7)
	main.ai.defense_enabled = false
	main.series.start(0, 30.0)
	main.set_controlled(main.my_id)
	launch = main.get_tree().root.get_node("Launch")
	ui = launch.get_node("UiSounds")
	ui.silent = false
	base = ui.played.duplicate()

func _n(cue: String) -> int:
	return ui.played.get(cue, 0) - base.get(cue, 0)

func _bus() -> int:
	return AudioServer.get_bus_index(&"UI")

func steps() -> Array:
	return [
		[2, func():
			check(_bus() > 0 and AudioServer.get_bus_send(_bus()) == &"Master", "the UI bus sends to Master (so the Master volume covers UI sounds)")
			check(ui.players.size() == 2 and ui.players.values().all(func(p): return p.stream != null and p.bus == &"UI"),
				"tick and click have streams on the UI bus")
			check(main.picking_play(), "the down opens with the play-call menu up (ui sounds)")
			var slants: Button = null
			for b in main.pres.overlay.picker_grid.get_children():
				if b.visible and b.text == "Slants":
					slants = b
			check(slants != null, "the Slants card is on the page (ui sounds)")
			if slants == null:
				return
			var at: Vector2 = slants.get_global_transform_with_canvas() * (slants.size * 0.5)
			var move := InputEventMouseMotion.new()
			move.position = at
			move.global_position = at
			flow.root.push_input(move, true)
			check(_n("tick") == 1 and _n("click") == 0 and ui.players["tick"].playing, "the mouse onto a card ticks once on the UI bus (tick %d)" % _n("tick"))
			flow._click(slants)
			check(_n("click") == 1 and _n("tick") == 1 and ui.players["click"].playing, "clicking the card clicks once on the UI bus (click %d, tick %d)" % [_n("click"), _n("tick")])
			check(main.world.play_name == "Slants", "the click called Slants (ui sounds)")],
		[3, func():
			var s = launch.settings
			s.ui_volume = 0.0
			s.apply(null)
			check(AudioServer.is_bus_mute(_bus()), "UI volume 0% mutes the UI bus the cues play on")
			s.ui_volume = 1.0
			s.apply(null)
			check(not AudioServer.is_bus_mute(_bus()) and AudioServer.get_bus_volume_db(_bus()) == 0.0, "UI volume 100% puts it back at 0 dB")
			ui.silent = true],
	]
