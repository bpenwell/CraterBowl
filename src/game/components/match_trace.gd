extends "res://src/game/component.gd"
## `-- --quit-after-match` (#933): scripts/export_boot.sh runs a whole bot match on the exported
## release build. With the flag, this prints the first tackle fall and the first instant replay, so
## the check can tell they ran, and quits once the players-of-the-game presentation is over.
## Without it, nothing.

var _on := false
var _fall := false
var _replay := false

func _ready() -> void:
	_on = ctx.arg("quit-after-match") != ""

func on_frame(_delta: float) -> void:
	if not _on:
		return
	if not _fall:
		for v in ctx.views:
			if v.is_falling():
				_fall = true
				print("MATCH TRACE: tackle fall")
				break
	if not _replay and ctx.replay_active:
		_replay = true
		print("MATCH TRACE: instant replay")
	if ctx.postgame_done:
		_on = false
		print("MATCH TRACE: postgame over, quitting")
		get_tree().quit()
