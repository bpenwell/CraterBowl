extends RefCounted
## What a finished play was: its yards, tags, summary and label, and whether it's a highlight.
## replay.gd calls it when a play ends.

## How a kick that nobody runs back ends its play (world.gd _kick_dead), and what the summary says (#565).
const KICK_ENDS := {"field_goal": "", "touchback": "touchback", "kick_out_of_bounds": "out of bounds",
	"kick_downed": "downed", "fair_catch": "fair catch"}
const BIG_PLAY_YARDS := 20.0     # gains (or losses) this long are highlights

## Fill summary/yards/highlight/label for `p`, play number `i` (from 0), which just ended with event `n`.
## `field` clamps the end spot to the goal lines; null = don't.
## Offense always attacks +y, so yards = end spot - line of scrimmage. A kick's returner runs
## toward -y, so its yards = where he fielded it - end spot. They alone don't make a highlight.
static func finish(p: Dictionary, i: int, n: String, d: Dictionary, field) -> void:
	var tags: Array = p["tags"]
	var returned: bool = str(p["kind"]).ends_with(" return")
	var turnover: bool = tags.has("INTERCEPTION") or tags.has("FUMBLE LOST") \
		or (not returned and int(d.get("team", p["off"])) != int(p["off"]))
	if turnover and not (tags.has("INTERCEPTION") or tags.has("FUMBLE LOST")):
		tags.append("TURNOVER")
	var spot = d.get("spot", d.get("at", null))
	var yards := 0.0
	if spot is Vector2 and n != "incomplete" and n != "explode" and not turnover and not KICK_ENDS.has(n):
		var y: float = spot.y
		if field:
			y = clampf(y, field.goal_line_a(), field.goal_line_b())
		yards = float(p.get("return_from", y)) - y if returned else y - float(p["los"])
	if n == "touchdown":
		tags.append("TOUCHDOWN")
	if n == "tackle" and p["kind"] == "run" and not p.has("kick") and int(d.get("carrier", -2)) == int(p["qb"]) and yards < 0.0 and not d.has("clock_play"):   # a kneel (#91) is no sack
		tags.append("SACK")
	var what: String
	if n == "incomplete":
		what = "pass incomplete"
	elif n == "explode":
		what = "ball exploded"
	elif n == "field_goal":   # or an extra point: the event doesn't say which
		what = "kick %s from %d yd" % ["good" if d.get("good", false) else "no good", int(round(float(d.get("distance", 0.0))))]
	elif KICK_ENDS.has(n):
		what = "%s, %s" % [p.get("kick", "kick"), KICK_ENDS[n]]
	elif turnover:
		what = "change of possession"
	else:
		var yd := int(round(yards))
		what = "%s for %s" % [p["kind"], "no gain" if yd == 0 else ("%d yd" % yd if yd > 0 else "a loss of %d" % -yd)]
		if n == "out_of_bounds":
			what += ", out of bounds"
	if tags.has("SACK"):
		what = "loss of %d" % int(round(-yards))
	p["yards"] = yards
	p["summary"] = what if tags.is_empty() else ("%s: %s" % [" + ".join(tags), what])
	p["highlight"] = not tags.is_empty() or (not returned and absf(yards) >= BIG_PLAY_YARDS)
	p["label"] = "Play %d%s: %s" % [i + 1, (" (%s)" % p["context"]) if p["context"] != "" else "", p["summary"]]
