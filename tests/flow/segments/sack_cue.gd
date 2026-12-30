extends "res://tests/flow/segment.gd"
## #911: a real sack in the match scene. A linebacker dives into the QB (you) standing behind the line:
## the sim's `tackle` event carries `sack: true`, so the sound cues play the `sack` list (the tackle hit,
## then one whistle), the HUD's dead-ball line says SACK, the replay tags the play SACK and the box score
## counts it. The next down the QB is tackled past the line: no flag, TACKLED, no tag, no new sack.
## Counts are deltas: main (and its Sfx component) lives across segments. The rule's cases: test_sack_event.gd.

const Sfx := preload("res://src/game/components/sfx.gd")

var sfx
var base := {}
var sacks := 0.0
var last_tackle := {}

func setup() -> void:
	main.configure(7)
	main.ai.defense_enabled = false
	main.ai.offense_enabled = false
	main.series.start(0, 30.0)
	main.set_controlled(main.my_id)
	sfx = main.sfx
	main.world.event.connect(func(n, d):
		if n == "tackle": last_tackle = d)

func _n(cue: String) -> int:
	return sfx.played.get(cue, 0) - base.get(cue, 0)

func _cues() -> String:
	var out := []
	for cue in sfx.CUES:
		if _n(cue) != 0:
			out.append("%s=%d" % [cue, _n(cue)])
	return ", ".join(out)

## The QB has the snap; everyone but him and the LB goes to the sideline; the LB dives into him at `y`.
func _dive_at_qb(y: float) -> void:
	var w = main.world
	var qb = w.carrier()
	check(qb != null and qb.id == main.my_id and w.phase == w.Phase.LIVE, "the QB has the snap")
	if qb == null:
		return
	var lb = w.find_role(1, main.Athlete.Role.LB)
	for a in w.athletes:
		if a.id != qb.id and a.id != lb.id:
			a.position = Vector2(1.0 + 1.5 * a.team, w.los_y - 4.0 - a.id)
	qb.position = Vector2(w.field.width / 2.0, y)
	lb.position = qb.position + Vector2(0, 1.0)
	lb.facing = Vector2(0, -1)
	base = sfx.played.duplicate()
	sacks = main.stats.total("sack")
	last_tackle = {}
	check(w.tackle(lb.id), "the LB dives at the QB")

func steps() -> Array:
	return [
		[2, func(): check(main.world.snap(), "the down snaps (sack)")],
		[40, func(): _dive_at_qb(main.world.los_y - 4.0)],
		[70, func():
			var w = main.world
			check(w.phase == w.Phase.DEAD and main.last_whistle == "TACKLE", "the QB is down (%s)" % main.last_whistle)
			check(last_tackle.get("sack", false), "the tackle event says sack (%s)" % last_tackle)
			check(Sfx.cue_event("tackle", last_tackle) == "sack", "the cues play the sack list")
			check(_n("tackle") == 1 and _n("whistle") == 1 and _n("big_hit") == 0, "one hit and one whistle (%s)" % _cues())
			var line: String = main.pres.overlay.status_l.text
			check(line.begins_with("SACK  ·  -"), "the dead-ball line says SACK (%s)" % line)
			var tags: Array = main.replay.plays[-1]["tags"] if not main.replay.plays.is_empty() else []
			check(tags.has("SACK"), "the replay tags it a sack (%s)" % [tags])
			check(main.stats.total("sack") == sacks + 1.0, "the box score counts one sack")
			main.next_play()],
		[72, func(): check(main.world.snap(), "the next down snaps (past the line)")],
		[110, func(): _dive_at_qb(main.world.los_y + 3.0)],
		[140, func():
			var w = main.world
			check(w.phase == w.Phase.DEAD and main.last_whistle == "TACKLE", "the QB is down past the line (%s)" % main.last_whistle)
			check(not last_tackle.is_empty() and not last_tackle.has("sack"), "no sack flag (%s)" % last_tackle)
			check(_n("tackle") == 1 and _n("whistle") == 1, "still one hit and one whistle (%s)" % _cues())
			var line: String = main.pres.overlay.status_l.text
			check(line.begins_with("TACKLED  ·  +"), "the dead-ball line says TACKLED (%s)" % line)
			check(not (main.replay.plays[-1]["tags"] as Array).has("SACK"), "no SACK tag")
			check(main.stats.total("sack") == sacks, "no new sack")],
	]
