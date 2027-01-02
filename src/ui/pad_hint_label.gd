extends Label
## A menu hint that names keys or pad buttons (#1007): `template` ("{menu_play}  PLAY") goes
## through Controls.fill again whenever the player's last press switches between keyboard and pad
## (Launch.pad_last, #309), so the main menu's hints read ENTER / TAB / ESC or A / LB/RB / B.

const Controls := preload("res://src/ui/controls.gd")

var template := ""
var _pad := false

func _init(t: String) -> void:
	template = t
	_pad = Controls.using_pad()
	text = Controls.fill(template)

func _process(_dt: float) -> void:
	if Controls.using_pad() != _pad:
		_pad = not _pad
		text = Controls.fill(template)
