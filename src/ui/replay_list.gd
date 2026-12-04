extends RefCounted
## The Replays screen's file list (#502): saved replays newest first, each labelled with its replay
## version, so a file a newer build saved (one this build refuses, #382) shows before you pick it.

const Replay := preload("res://src/sim/replay.gd")

static func list(dir_path: String) -> Array:
	var out := []
	var d := DirAccess.open(dir_path)
	if d == null:
		return out
	for f in d.get_files():
		if not f.begins_with("test_"):
			out.append(dir_path.path_join(f))
	out.sort()
	out.reverse()   # newest first (timestamped names)
	return out

## A saved replay's version stamp without decoding the file, or -1 when it can't tell (unreadable,
## not a replay, or a hand-made file without "version" first). Replay.save() has always stored a
## Dictionary whose first key is "version", so in Godot's binary serialization the stamp sits at a
## fixed spot: [var length][Dictionary type][key count]["version" as a String][int type][the int].
## Opening a compressed file decompresses only its first 4 KB block, not the whole (up to ~1 MB) file.
static func peek_version(path: String) -> int:
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return -1
	var b := f.get_buffer(36)
	if b.size() < 36 or b.decode_u32(4) != TYPE_DICTIONARY or b.slice(12, 28) != var_to_bytes("version") \
			or b.decode_u32(28) != TYPE_INT:   # a 64-bit int sets a flag in the type word: not a stamp
		return -1
	return b.decode_s32(32)

## A row's text: the file's timestamp, its version when known, and a tag when this build can't play it.
static func label(path: String, version: int) -> String:
	var t: String = path.get_file().get_basename().replace("_", " ")
	if version > 0:
		t += " · v%d" % version
	return t + (" (newer version)" if version > Replay.VERSION else "")
