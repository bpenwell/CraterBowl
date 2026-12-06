extends RefCounted
## Populate the match scorebug exclusively from the displayed replay frame.

const Downs := preload("res://src/sim/downs.gd")
const Column := preload("res://src/sim/replay_scoreboard.gd").Column

var active := false
var _shown := PackedFloat64Array()

func refresh(overlay, row: PackedFloat64Array, team_colors: Array) -> void:
	if active and _shown == row:
		return
	_shown = row
	active = true
	overlay.bug.visible = not row.is_empty()
	overlay.scoreboard.hide()
	overlay.me_panel.hide()
	overlay.status_pill.hide()
	if row.is_empty():
		return
	for team in 2:
		overlay.team_tab[team].color = team_colors[team]
		overlay.team_score[team].text = str(int(row[Column.HOME + team]))
		overlay.poss[team].modulate.a = 1.0 if row[Column.POSSESSION] == team else 0.0
		overlay.timeout_meters[team].hide()
	overlay.clock_l.hide()
	overlay.clock_end_div.hide()
	overlay.play_clock_l.hide()
	overlay.play_clock_div.hide()
	overlay.mode_l.hide()
	var down := int(row[Column.DOWN])
	overlay.clock_start_div.visible = down > 0
	overlay.down_l.text = Downs.distance_label(down, row[Column.LOS], row[Column.FIRST_DOWN], row[Column.GOAL]).to_upper() if down > 0 else ""
	overlay.spot_l.visible = down > 0
	overlay.field_strip.visible = down > 0
	if down > 0:
		overlay.set_field_position(row[Column.LOS], row[Column.GOAL], int(row[Column.OFFENSE]), row[Column.FIRST_DOWN])

func restore(overlay) -> void:
	active = false
	_shown = PackedFloat64Array()
	for meter in overlay.timeout_meters:
		meter.show()
