extends "res://src/game/component.gd"
## Show the last recorded play ruling until the next snap.

const Replay := preload("res://src/sim/replay.gd")
const PlaySummary := preload("res://src/sim/play_summary.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const ArtMats := preload("res://src/game/art/materials.gd")
const MAX_LENGTH := 160

var line: Label
var _passer := ""
var _receiver := ""
var _carrier := ""
var _ending := ""
var _recording_play := false

func _ready() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	line = Label.new()
	line.name = "LastPlayResult"
	line.position = Vector2(16, 54)
	line.size.x = 500.0
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.add_theme_font_override("font", ArtMats.ui_font(700))
	line.add_theme_font_size_override("font_size", 22)
	line.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.09))
	line.add_theme_constant_override("outline_size", 7)
	layer.add_child(line)
	on_configure()

func on_configure() -> void:
	_passer = ""
	_receiver = ""
	_carrier = ""
	_ending = ""
	_recording_play = false
	_set_line("")

func on_world_event(event: String, data: Dictionary) -> void:
	if event == "snap":
		on_configure()
		_recording_play = not (ctx.is_client() or ctx.in_drill() or ctx.in_lobby())
		return
	if ctx.is_client():
		if event == "play_feed" and data.get("text") is String:
			_set_line(data["text"])
		return
	if not _recording_play:
		return
	match event:
		"throw":
			_passer = _name_for(data.get("by", -1))
		"catch":
			_receiver = _name_for(data.get("by", -1))
	if event in Replay.END_EVENTS or PlaySummary.KICK_ENDS.has(event):
		_carrier = _name_for(data.get("carrier", -1))
		_ending = event
		_recording_play = false

func on_frame(_delta: float) -> void:
	if not _ending.is_empty():
		# In the host's signal order, replay recording finishes after on_world_event().
		var plays: Array = ctx.replay.plays
		if not plays.is_empty():
			_set_line(describe(plays.back(), _passer, _receiver, _carrier, _ending))
			if ctx.is_server() and not line.text.is_empty():
				ctx.net.broadcast_event("play_feed", {"text": line.text})
		_ending = ""
	var visible := not line.text.is_empty() and _live_hud()
	if line.visible != visible:
		line.visible = visible

func _set_line(value: String) -> void:
	line.text = value.replace("\n", " ").replace("\r", " ").strip_edges().left(MAX_LENGTH)
	line.visible = not line.text.is_empty() and _live_hud()

func _live_hud() -> bool:
	return not (ctx.in_lobby() or ctx.in_drill() or ctx.replay_active or ctx.series.is_final())

func _name_for(id: int) -> String:
	var athlete = ctx.world.get_athlete(id)
	if athlete == null:
		return ""
	var display: String = ctx.owner_name(id)
	return "Bot " + Athlete.Role.keys()[athlete.role] if display == "Bot" else display

static func describe(play: Dictionary, passer: String, receiver: String, carrier: String, ending: String) -> String:
	var summary := str(play.get("summary", ""))
	if summary.is_empty():
		return ""
	if play.has("kick") or not play.get("tags", []).is_empty():
		return summary[0].to_upper() + summary.substr(1)
	var yards := int(roundf(float(play.get("yards", 0.0))))
	var gain := "%d yd" % yards if yards > 0 else ("a loss of %d yd" % -yards if yards < 0 else "no gain")
	var bounds := ", out of bounds" if ending == "out_of_bounds" else ""
	if summary.begins_with("pass for") and not passer.is_empty() and not receiver.is_empty():
		return "%s to %s for %s%s" % [passer, receiver, gain, bounds]
	if summary.begins_with("run for") and not carrier.is_empty():
		return "Run by %s for %s%s" % [carrier, gain, bounds]
	return summary[0].to_upper() + summary.substr(1)
