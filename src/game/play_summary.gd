extends RefCounted
## The overlay's dead-ball line (#116, out of overlay.gd for #704): what the current play did,
## tracked from the world events, turned into "TACKLED · +3", "SACK · -5", "INCOMPLETE".

var play := {}

## Remember what the current play did. `w` is the world the overlay last drew (may be null).
func track(n: String, d: Dictionary, w) -> void:
	match n:
		"snap":
			play = {"los": w.los_y if w else 0.0, "off": w.offense_team if w else 0,
				"qb": int(d.get("qb", -1)), "kick": w.kick_play if w else "", "pass": false, "tags": []}
		"throw":
			play["pass"] = true
		"interception":
			play["tags"] = ["INTERCEPTION"]
		"kick_blocked":
			play["tags"] = [blocked_kick()]
		"recovery":
			if d.get("turnover", false) and not d.get("blocked_kick", false):
				play["tags"] = ["FUMBLE LOST"]
		"tackle", "out_of_bounds":
			play["end"] = n
			play["carrier"] = int(d.get("carrier", -1))
			play["team"] = int(d.get("team", -1))
			play["spot"] = d.get("spot", null)
	if d.has("clock_play"):   # #91: the dead-ball line says SPIKE / KNEEL, not INCOMPLETE / SACK
		play["tags"] = [str(d["clock_play"]).to_upper()]

## The replay's words for a block (#578): BLOCKED PUNT, or BLOCKED KICK for a field goal or PAT.
func blocked_kick() -> String:
	return "BLOCKED PUNT" if play.get("kick", "") == "punt" else "BLOCKED KICK"

## Short player-facing dead-ball line instead of the raw whistle code (#116). Offense attacks
## +y, so yards = spot - line of scrimmage.
func line(code: String, w) -> String:
	if code == "":
		return ""
	var tags: Array = play.get("tags", [])
	if not tags.is_empty():
		return str(tags[0])
	match code:
		"INCOMPLETE", "BREAKUP":
			return "INCOMPLETE" if code == "INCOMPLETE" else "PASS BROKEN UP"
		"EXPLODE":
			return "BALL EXPLODED"
		"TOUCHBACK":
			return "TOUCHBACK"
		"DOWNED":
			return "KICK DOWNED"
		"FIELD GOAL GOOD":
			return "FIELD GOAL IS GOOD"
		"FIELD GOAL NO GOOD":
			return "FIELD GOAL MISSED"
	var label: String = {"TACKLE": "TACKLED", "OUT OF BOUNDS": "OUT OF BOUNDS"}.get(code, code)
	var spot = play.get("spot", null)
	var scrimmage: bool = str(play.get("kick", "")) == "" and play.has("los")
	if code not in ["TACKLE", "OUT OF BOUNDS"] or not scrimmage or not spot is Vector2 or int(play.get("team", -1)) != int(play.get("off", -2)):
		return label
	var y: float = spot.y
	if w != null:
		y = clampf(y, w.field.goal_line_a(), w.field.goal_line_b())
	var yd := roundi(y - float(play["los"]))
	if code == "TACKLE" and yd < 0 and not play.get("pass", false) and int(play.get("carrier", -1)) == int(play.get("qb", -2)):
		label = "SACK"
	return "%s  ·  %s" % [label, "NO GAIN" if yd == 0 else ("%+d" % yd)]
