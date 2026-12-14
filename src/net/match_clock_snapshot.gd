extends RefCounted
## Fixed-width clock fields. Field 3 is 0 while playing, 1 at a normal final,
## and 2 + the conceding team at a forfeit final.

const Wire := preload("res://src/net/wire_check.gd")

static func encode(match_state) -> PackedFloat32Array:
	var clock = match_state.clock
	var finish := 1 if clock.final else 0
	if match_state.forfeited_team >= 0:
		finish = 2 + match_state.forfeited_team
	return PackedFloat32Array([clock.half, clock.remaining, clock.play_clock, finish,
		clock.quarter, clock.quarter_length])

static func valid(fields) -> bool:
	return Wire.float_fields(fields, 4, 6) and fields[3] in [0.0, 1.0, 2.0, 3.0]

static func apply(match_state, fields: PackedFloat32Array) -> void:
	var clock = match_state.clock
	clock.remaining = fields[1]
	clock.play_clock = fields[2]
	var finish := int(fields[3])
	clock.final = finish > 0
	match_state.forfeited_team = finish - 2 if finish >= 2 else -1
	# Old four-field snapshots use halves and the default period length (#130).
	if fields.size() > 4:
		clock.quarter = int(fields[4])
	else:
		clock.half = int(fields[0])
	clock.quarter_length = fields[5] if fields.size() > 5 else 0.0
