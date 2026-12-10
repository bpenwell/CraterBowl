extends "res://tests/flow/segment.gd"
## #620: a real Grab and an adjacent pancake both produce visible cue labels.

const Driver := preload("res://tests/flow/contact_cue_driver.gd")

func steps() -> Array:
	return [[2, _show_cues]]

func _show_cues() -> void:
	var scenario := Driver.pop_pair(main)
	check(scenario.grabbed, "RMB engages the nearby rusher")
	var cues: Array = main.line_hud.live_cues()
	check("TIE" in cues and "PANCAKE" in cues, "both blocking pairs keep their contact cue")
