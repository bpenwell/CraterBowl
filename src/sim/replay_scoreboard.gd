extends RefCounted
## Match scorebug samples keyed to the recorded frame. Store a row only when its state changes.

const Match := preload("res://src/sim/match.gd")

enum Column { FRAME, HOME, AWAY, POSSESSION, DOWN, LOS, FIRST_DOWN, GOAL, OFFENSE, COUNT }

var samples: Array = []   # PackedFloat64Array rows in ascending frame order
var _row := PackedFloat64Array()

func capture(frame: int, match_game: Match) -> void:
	if match_game == null:
		return
	var world := match_game.world
	var final := match_game.is_final()
	var scrimmage := match_game.state == Match.State.SCRIMMAGE and not world.is_chaos() and not final
	var d := match_game.downs
	_row.resize(Column.COUNT)
	_row[Column.HOME] = match_game.score[0]
	_row[Column.AWAY] = match_game.score[1]
	_row[Column.POSSESSION] = -1 if final else world.possession_team()
	_row[Column.DOWN] = d.down if scrimmage else 0
	_row[Column.LOS] = d.los if scrimmage else 0.0
	_row[Column.FIRST_DOWN] = d.first_down_y if scrimmage else 0.0
	_row[Column.GOAL] = d.goal if scrimmage else 0.0
	_row[Column.OFFENSE] = d.offense_team if scrimmage else -1
	if not samples.is_empty():
		_row[Column.FRAME] = samples.back()[Column.FRAME]
		if _row == samples.back():
			return
	_row[Column.FRAME] = frame
	samples.append(_row.duplicate())

## Use the same discrete timestamp as Replay.phase(), even between two recorded frames.
func at(time: float) -> PackedFloat64Array:
	var frame := maxi(0, floori(time))
	var low := 0
	var high := samples.size()
	while low < high:
		var middle := (low + high) >> 1
		if samples[middle][Column.FRAME] <= frame:
			low = middle + 1
		else:
			high = middle
	return samples[low - 1] if low > 0 else PackedFloat64Array()

## Missing or invalid optional data leaves the clip playable with an empty scorebug timeline.
func load_samples(data: Variant, frame_count: int) -> void:
	samples = []
	if not data is Array:
		return
	var last := -1.0
	for row in data:
		if not row is PackedFloat64Array or row.size() != Column.COUNT:
			return
		for value in row:
			if not is_finite(value):
				return
		var frame: float = row[Column.FRAME]
		if frame <= last or frame >= frame_count or frame != floorf(frame):
			return
		if row[Column.DOWN] > 0 and row[Column.GOAL] <= 0.0:
			return
		last = frame
	samples = data
