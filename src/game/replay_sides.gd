extends RefCounted
## The recorded play supplies its offense and the score clock's period token. A pre-snap frame takes
## them from the play lining up, the next one (#991).

var offense := -1
var field_end := -1
var _recording := 0
var _play := -2

func update(replay) -> void:
	var index: int = replay.current_play()
	var presnap: bool = replay.phase() == 0
	if presnap and index < replay.plays.size() and replay.time >= replay.plays[index]["start"]:
		index += 1
	if index >= replay.plays.size() or (replay.time < replay.plays[index]["start"]) != presnap:
		index = -1
	var recording: int = replay.get_instance_id()
	if recording == _recording and index == _play:
		return
	_recording = recording
	_play = index
	offense = -1
	field_end = -1
	if index < 0:
		return
	var play: Dictionary = replay.plays[index]
	var team = play.get("off")
	if team != 0 and team != 1:
		return
	offense = team
	var period := str(play.get("context", "")).get_slice(" ", 0)
	match period:
		"Q1", "Q3", "OT", "H1":
			field_end = offense
		"Q2", "Q4", "H2":
			field_end = 1 - offense
