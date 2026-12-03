extends RefCounted
## Reading and writing replay files: a zstd-compressed `store_var` of a Dictionary. replay.gd owns
## what is in it and fills itself from what `read` returns.

static func write(path: String, d: Dictionary) -> bool:
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return false
	f.store_var(d)
	return true

## The file's Dictionary, or why it can't be played (a String for the player): unreadable, not a
## replay, or stamped above `newest` (a newer build's, #382).
static func read(path: String, newest: int) -> Variant:
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return "Couldn't open the replay %s." % path.get_file()
	var d = f.get_var(false)   # never decode objects
	if not (d is Dictionary) or not (d.get("frames") is Array) or not (d.get("version", 1) is int):
		return "%s isn't a Crater Bowl replay." % path.get_file()
	var problem := version_problem(d.get("version", 1), newest)
	return problem if problem != "" else d

## Why a build that reads up to `newest` can't play a file stamped `version`, or "" when it can.
## Files saved before the stamp existed have no version key and count as version 1.
static func version_problem(version: int, newest: int) -> String:
	if version > newest:
		return "This replay is from a newer version of Crater Bowl (replay v%d, this build reads up to v%d). Update the game to watch it." % [version, newest]
	return ""
