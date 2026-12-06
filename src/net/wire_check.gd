extends RefCounted
## Type and range checks for values read off the wire (protocol.gd), split out of protocol.gd
## to keep it under the 500-line cap. Untrusted input: every check rejects rather than coerces.

static func float_fields(values, count: int, max_count := -1) -> bool:
	if not (values is PackedFloat32Array) or values.size() < count or values.size() > maxi(count, max_count):
		return false
	for value in values:
		if not is_finite(value):
			return false
	return true

static func int_fields(values, count: int) -> bool:
	return values is PackedInt32Array and values.size() == count

static func finite_number(value) -> bool:
	return (value is float or value is int) and is_finite(float(value))

static func finite_v(v) -> bool:
	return v is Vector2 and is_finite(v.x) and is_finite(v.y)

## Typed reads off an untrusted Dictionary (#696): the value when it has the expected type, else
## `default`. `==` between mismatched types (`1 == "x"`, `"yes" == true`) and `int()` of an Array or
## null raise a script error that aborts the handler, so peer fields are read through these first.
static func get_str(d: Dictionary, key: String, default := "") -> String:
	var v = d.get(key)
	return v if v is String else default

static func get_int(d: Dictionary, key: String, default := 0) -> int:
	var v = d.get(key)
	return v if v is int else default

static func get_num(d: Dictionary, key: String, default := 0.0) -> float:
	var v = d.get(key)
	return float(v) if finite_number(v) else default

## True only for a real bool `true`.
static func get_flag(d: Dictionary, key: String) -> bool:
	var v = d.get(key)
	return v is bool and v
