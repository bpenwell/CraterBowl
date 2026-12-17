extends RefCounted
## Read and write the compressed replay container without decoding objects.

static func write(path: String, data: Dictionary) -> bool:
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return false
	f.store_var(data)
	return true

static func read(path: String, max_version: int) -> Dictionary:
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return {"error": "Couldn't open the replay %s." % path.get_file()}
	var data = f.get_var(false)
	if not data is Dictionary or not data.get("frames") is Array or not data.get("version", 1) is int:
		return {"error": "%s isn't a Crater Bowl replay." % path.get_file()}
	var problem := version_problem(data.get("version", 1), max_version)
	return {"data": data} if problem.is_empty() else {"error": problem}

## Files saved before the version stamp count as version 1.
static func version_problem(version: int, max_version: int) -> String:
	if version > max_version:
		return "This replay is from a newer version of Crater Bowl (replay v%d, this build reads up to v%d). Update the game to watch it." % [version, max_version]
	return ""

## Files saved before #130 carry "H1 4:12"/"H2 0:30" in context and label; those games were halves (#192).
static func modernize_clock(p: Dictionary) -> void:
	for k in ["context", "label"]:
		if p.has(k):
			var t := str(p[k]).replace("(H1 ", "(1ST HALF ").replace("(H2 ", "(2ND HALF ")
			p[k] = ("1ST HALF " + t.substr(3)) if t.begins_with("H1 ") else (("2ND HALF " + t.substr(3)) if t.begins_with("H2 ") else t)
