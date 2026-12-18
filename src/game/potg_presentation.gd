extends RefCounted
## Display-only details for Players of the Game and the match overview.

const BOT_NAMES := [
	"DustRelay", "CraterStep", "MoonPivot", "SiltRush", "RimBrake", "HaloCut", "GlintDrive",
	"OrbitSweep", "CometSnap", "SlateRead", "TurfVector", "IronRoute", "FrostSnap", "NightDash",
]

static func bot_name(athlete_id: int) -> String:
	return BOT_NAMES[athlete_id] if athlete_id >= 0 and athlete_id < BOT_NAMES.size() else "CPU"

static func decorate(picks: Array, looks: Dictionary, athletes: Dictionary) -> Array:
	for entry in picks:
		var id: int = entry["id"]
		var look: Dictionary = looks.get(id, {})
		var line: Dictionary = athletes.get(id, {})
		var bot: bool = entry["owner"] == "Bot" and not line.get("human_owner", false)
		entry["name"] = bot_name(id) if bot else entry["owner"]
		entry["number"] = int(look.get("number", (id % 90) + 10))
		entry["look"] = look.duplicate()
	return picks
