extends RefCounted
## Custom playbooks as data (docs/features/playbooks.md). Pure: no engine, files or time.
## A play assigns each roster slot (Roster.PAIRS index) a job, so one playbook works for
## any match size up to the one it was drawn for (missing slots fall back to defaults).
##
## Offense play: {"name", "kind": "pass"|"run", "formation": int,
##   "routes": {slot: library name | PackedVector2Array},   pass: WR L/WR R/RB routes
##   "run": RUN_PLAYS name | PackedVector2Array, "exchange": "handoff"|"pitch"|"option",
##   "carrier": receiver slot (3 = the RB, 1/2 = a WR: an end around), "side": "left"|"right"
##   (where a handoff meets the QB; absent = straight at him),          run: the carrier's path
##   after the exchange ([] = none drawn: he runs free)
##   "motion": {"slot", "path": PackedVector2Array, "snap": 0.25..1}   both kinds, #555: one
##   receiver jogs `path` (offsets from his spot, never toward the line) before the snap, which
##   comes when he has run `snap` of it
##   "blocks": {slot: BLOCKS id}}                             C/LG/RG (both kinds)
## Defense play: {"name", "formation": int, "assign": {slot: {"kind": DEF_KINDS id, "man": offense slot, "spot": Vector2}}}
## Formations: "formation" indexes builtin_formations(side) and then the playbook's own
## "formations": [{"name", "spots": {slot: Vector2(yards from the middle, yards off the ball)}}].
## resolve() copies a custom formation's "spots" (and "formation_name") into a play before it is
## drawn or called, so a call over the wire carries its own alignment.
## Coordinates are yards. Route points are offsets from the receiver's alignment, +x = field
## right (world +x), +y = downfield, never mirrored (library names keep their inside/outside
## mirroring). Run points and zone spots are offsets from the middle of the line of scrimmage.
## A playbook: {"id", "name", "side": "offense"|"defense", "size": 3|5|7, "plays": [play], "formations": [...]}.

const Routes := preload("res://src/sim/routes.gd")
const DefensivePlaybook := preload("res://src/sim/defensive_playbook.gd")

const FORMATION_NAMES := ["Balanced", "Twins Right"]
const DEF_FORMATION_NAMES := ["Base"]
const MAX_FORMATIONS := 8
const SPOT_DEPTH := Vector2(0.6, 20.0)   # how far off the ball a custom spot may be
const SIZES := [3, 5, 7]
const MAX_PLAYS := 16
const MAX_POINTS := 10
const MAX_NAME := 18
const COORD_LIMIT := 40.0
const OFF_LABELS := ["QB", "WR L", "WR R", "RB", "C", "LG", "RG"]
const DEF_LABELS := ["LB", "CB L", "CB R", "S L", "DL L", "DL R", "S R"]
const RECEIVER_SLOTS := [1, 2, 3]
const LINE_SLOTS := [4, 5, 6]
const CENTER_SLOT := 4        # the center stays on the ball in every formation
const BLOCKS := ["pass", "drive", "drive_left", "drive_right", "pull_left", "pull_right"]
const BLOCK_NAMES := ["Pass protect", "Drive block", "Drive left", "Drive right", "Pull left", "Pull right"]
const EXCHANGES := ["handoff", "pitch", "option"]
const EXCHANGE_NAMES := ["Handoff", "Pitch", "Option"]
const SIDES := ["", "left", "right"]
const SIDE_NAMES := ["Mesh: at QB", "Mesh: QB's left", "Mesh: QB's right"]
const SNAP_CUES := [1.0, 0.75, 0.5, 0.25]
const SNAP_CUE_NAMES := ["Snap: motion ends", "Snap: 3/4 of it", "Snap: halfway", "Snap: 1/4 of it"]
const RB_SLOT := 3
const DEF_KINDS := ["rush", "man", "zone", "spy"]
const DEF_KIND_NAMES := ["Rush", "Man", "Zone", "QB spy"]
const DEEP_DEPTH := 14.0   # a zone this far past the line reads (and is drawn) as deep

## ---------------------------------------------------------------- validation (trust boundary)
## Every play that comes off the wire or out of a save goes through here. Returns the
## canonical play, or {} when it can't be used.
static func sanitize_play(d, side: String) -> Dictionary:
	if not d is Dictionary:
		return {}
	var name := clean_name(d.get("name"))
	if name == "":
		return {}
	if side == "defense":
		var assign := {}
		var raw = d.get("assign", {})
		if raw is Dictionary:
			for slot in raw:
				var a := _sanitize_assign(raw[slot])
				if slot is int and slot >= 0 and slot < DEF_LABELS.size() and not a.is_empty():
					assign[slot] = a
		return _with_formation({"name": name, "assign": assign}, d, side)
	var kind = d.get("kind", "pass")
	if not kind is String or kind not in ["pass", "run"]:
		return {}
	var out := _with_formation({"name": name, "kind": kind, "routes": {}, "blocks": {}}, d, side)
	var routes = d.get("routes", {})
	if kind == "pass" and routes is Dictionary:
		for slot in routes:
			var r = _sanitize_route(routes[slot])
			if slot is int and slot in RECEIVER_SLOTS and r != null:
				out["routes"][slot] = r
	if kind == "run":
		var run = d.get("run")
		out["run"] = run if run is String and Routes.RUN_PLAYS.has(run) else _points(run)
		if out["run"] == null:   # an empty drawn path is fine (#555): he runs free from the exchange
			return {}
		var ex = d.get("exchange", "handoff")
		out["exchange"] = ex if ex is String and ex in EXCHANGES else "handoff"
		var c = d.get("carrier", RB_SLOT)
		out["carrier"] = c if c is int and c in RECEIVER_SLOTS else RB_SLOT
		var sd = d.get("side", "")
		if sd is String and sd in ["left", "right"]:
			out["side"] = sd
	var m := _sanitize_motion(d.get("motion"))
	if not m.is_empty():
		out["motion"] = m
	var blocks = d.get("blocks", {})
	if blocks is Dictionary:
		for slot in blocks:
			var b = blocks[slot]
			if slot is int and slot in LINE_SLOTS and b is String and b in BLOCKS:
				out["blocks"][slot] = b
	return out

## The formation index, and a resolved custom formation's spots and name when present.
static func _with_formation(out: Dictionary, d: Dictionary, side: String) -> Dictionary:
	var f = d.get("formation", 0)
	out["formation"] = f if f is int and f >= 0 and f < builtin_formations(side).size() + MAX_FORMATIONS else 0
	var spots := sanitize_spots(d.get("spots"), side)
	if not spots.is_empty():
		out["spots"] = spots
		var n := clean_name(d.get("formation_name"))
		out["formation_name"] = n if n != "" else "Custom"
	return out

## slot -> Vector2(yards from the middle, yards off the ball on the team's own side), finite,
## clamped; the offense's center is never moved off the ball.
static func sanitize_spots(raw, side: String) -> Dictionary:
	var out := {}
	if not raw is Dictionary:
		return out
	for slot in raw:
		var s = raw[slot]
		if not slot is int or slot < 0 or slot >= OFF_LABELS.size() or not s is Vector2 or not is_finite(s.x) or not is_finite(s.y):
			continue
		if side == "offense" and slot == CENTER_SLOT:
			continue
		out[slot] = Vector2(clampf(s.x, -COORD_LIMIT, COORD_LIMIT), clampf(s.y, SPOT_DEPTH.x, SPOT_DEPTH.y))
	return out

static func clean_name(n) -> String:
	if not n is String:
		return ""
	var out := ""
	for c in n.strip_edges():
		if c.unicode_at(0) >= 32:
			out += c
	return out.strip_edges().left(MAX_NAME)

static func _sanitize_route(r):
	if r is String:
		return r if Routes.ROUTES.has(r) else null
	var pts = _points(r)
	return pts if pts != null and not pts.is_empty() else null

## Up to MAX_POINTS finite points, clamped to COORD_LIMIT. null = not a point list.
static func _points(v):
	if not (v is PackedVector2Array or v is Array):
		return null
	var out := PackedVector2Array()
	for p in v:
		if not p is Vector2 or not is_finite(p.x) or not is_finite(p.y):
			return null
		if out.size() < MAX_POINTS:
			out.append(p.clamp(Vector2(-COORD_LIMIT, -COORD_LIMIT), Vector2(COORD_LIMIT, COORD_LIMIT)))
	return out

## Pre-snap motion (#555): a receiver slot, a drawn path that never moves toward the line, and
## how much of it he runs before the snap. {} = no motion.
static func _sanitize_motion(m) -> Dictionary:
	if not m is Dictionary:
		return {}
	var slot = m.get("slot")
	var path = _points(m.get("path"))
	var snap = m.get("snap", 1.0)
	if not slot is int or slot not in RECEIVER_SLOTS or path == null or path.is_empty():
		return {}
	for i in path.size():
		path[i] = Vector2(path[i].x, minf(path[i].y, 0.0))
	var cue := clampf(float(snap), 0.25, 1.0) if (snap is float or snap is int) and is_finite(float(snap)) else 1.0
	return {"slot": slot, "path": path, "snap": cue}

## The run's ball carrier slot (#555): the RB unless the play hands it to a WR.
static func carrier(play: Dictionary) -> int:
	return play.get("carrier", RB_SLOT)

## Flip play mirrors a play across the formation: WR L and WR R trade jobs.
static func flip_slot(slot: int, flipped: bool) -> int:
	return {1: 2, 2: 1}.get(slot, slot) if flipped else slot

static func _sanitize_assign(a) -> Dictionary:
	if not a is Dictionary or not a.get("kind") is String or a["kind"] not in DEF_KINDS:
		return {}
	match a["kind"]:
		"man":
			var m = a.get("man", 1)
			return {"kind": "man", "man": m if m is int and m in RECEIVER_SLOTS else 1}
		"zone":
			var s = a.get("spot", Vector2(0, 8))
			if not s is Vector2 or not is_finite(s.x) or not is_finite(s.y):
				s = Vector2(0, 8)
			return {"kind": "zone", "spot": Vector2(clampf(s.x, -COORD_LIMIT, COORD_LIMIT), clampf(s.y, 0.0, COORD_LIMIT))}
	return {"kind": a["kind"]}

static func sanitize_book(b) -> Dictionary:
	if not b is Dictionary:
		return {}
	var side = b.get("side")
	var size = b.get("size")
	var id = b.get("id")
	if not side is String or side not in ["offense", "defense"] or not size is int or size not in SIZES or not id is String or id == "":
		return {}
	var formations := []
	var raw_f = b.get("formations", [])
	if raw_f is Array:
		for fm in raw_f:
			if fm is Dictionary and formations.size() < MAX_FORMATIONS:
				var n := clean_name(fm.get("name"))
				formations.append({"name": n if n != "" else "Formation %d" % (formations.size() + 1),
					"spots": sanitize_spots(fm.get("spots"), side)})
	var count := builtin_formations(side).size() + formations.size()
	var plays := []
	var raw = b.get("plays", [])
	if raw is Array:
		for p in raw:
			var play := sanitize_play(p, side)
			if play.is_empty() or plays.size() >= MAX_PLAYS:
				continue
			play.erase("spots")            # stored plays point at a formation; resolve() fills these in
			play.erase("formation_name")
			if play["formation"] >= count:
				play["formation"] = 0
			plays.append(play)
	var name := clean_name(b.get("name"))
	return {"id": id.left(32), "name": name if name != "" else "Playbook", "side": side, "size": size, "plays": plays,
		"formations": formations}

## ---------------------------------------------------------------- formations
static func builtin_formations(side: String) -> Array:
	return FORMATION_NAMES if side == "offense" else DEF_FORMATION_NAMES

## Every formation a play in `book` can use: the built-in ones, then the playbook's own.
static func formation_names(book: Dictionary) -> Array:
	var side: String = book.get("side", "offense")
	return builtin_formations(side) + book.get("formations", []).map(func(fm): return fm["name"])

## `play` ready to draw or call: a custom formation's spots and name copied in.
static func resolve(book: Dictionary, play: Dictionary) -> Dictionary:
	var side: String = book.get("side", "offense")
	var builtin := builtin_formations(side)
	var out := play.duplicate()
	out.erase("spots")
	out.erase("formation_name")
	var f: int = play.get("formation", 0)
	var custom: Array = book.get("formations", [])
	if f >= builtin.size() and f - builtin.size() < custom.size():
		out["spots"] = custom[f - builtin.size()]["spots"]
		out["formation_name"] = custom[f - builtin.size()]["name"]
	return out

## The spots of `side` lined up in `play`'s formation on `world` (a World with both teams):
## the start of a new custom formation copied from it.
static func spots_of(world, play: Dictionary, side: String) -> Dictionary:
	var team: int = world.offense_team if side == "offense" else 1 - world.offense_team
	var cx: float = world.field.width * 0.5
	var out := {}
	for a in world.athletes:
		if a.team == team and not (side == "offense" and world.slot_of(a) == CENTER_SLOT):
			var p: Vector2 = world.alignment(a, play.get("formation", 0), play.get("spots", {}))
			out[world.slot_of(a)] = Vector2(p.x - cx, absf(p.y - world.los_y))
	return out

## ---------------------------------------------------------------- slots and defaults
static func slots_for(size: int) -> int:
	return clampi(size, 3, 7)

static func is_receiver_slot(slot: int) -> bool:
	return slot in RECEIVER_SLOTS

static func is_line_slot(slot: int) -> bool:
	return slot in LINE_SLOTS

## What a defender with no explicit job in a custom call does.
static func default_assign(slot: int) -> Dictionary:
	match slot:
		1, 2:
			return {"kind": "man", "man": slot}
		3, 6:
			return {"kind": "zone", "spot": Vector2(-12.0 if slot == 3 else 12.0, 18.0)}
		4, 5:
			return {"kind": "rush"}
	return {"kind": "spy"}

static func block_index(b: String) -> int:
	return maxi(0, BLOCKS.find(b))

## A pull from `start`: a step back, along the line toward `side` to the hole, then up into it.
static func pull_points(start: Vector2, side: float, hole_x: float, los: float, width: float) -> Array:
	var hole := clampf(hole_x, 1.0, width - 1.0)
	var back := start.y - 0.8
	return [Vector2(start.x + side * 0.6, back), Vector2(hole, back), Vector2(hole, los + 2.5)]

## Pass/run for offense, man/zone/blitz for defense: what the play menu filters on.
static func family(play: Dictionary) -> String:
	if play.has("call"):
		return ["man", "zone", "blitz"][DefensivePlaybook.CALLS[play["call"]].family]
	if play.has("kind"):
		return play["kind"]
	var rushers := 0
	var man := false
	for slot in play.get("assign", {}):
		var k: String = play["assign"][slot]["kind"]
		rushers += 1 if k == "rush" and slot not in [4, 5] else 0
		man = man or k == "man"
	return "blitz" if rushers > 0 else ("man" if man else "zone")

## ---------------------------------------------------------------- the default playbook as data
## Built-in plays keep their name-based wire action ("play" / "defense"); `builtin` marks them.
static func default_offense(has_back: bool = true) -> Array:
	var out := []
	for n in Routes.PLAY_NAMES:
		var r: Array = Routes.PLAYBOOK[n]
		out.append({"name": n, "kind": "pass", "formation": -1, "builtin": true,
			"routes": {1: r[0], 2: r[1], 3: r[2]}, "blocks": {}})
	if has_back:
		for n in Routes.RUN_NAMES:
			out.append({"name": n, "kind": "run", "formation": -1, "builtin": true, "run": n, "exchange": "handoff", "blocks": {}})
	return out

static func default_defense() -> Array:
	var out := []
	for id in DefensivePlaybook.CALLS:
		out.append({"name": DefensivePlaybook.CALLS[id].name, "call": id, "builtin": true})
	return out

## An editable copy of a built-in defensive call, as explicit per-slot jobs read off `world`
## (a World with both teams lined up). Untyped: playbook.gd can't preload world.gd (cycle).
static func defense_from_call(world, call_id: String) -> Dictionary:
	var assign := {}
	var man: Dictionary = world.man_assignments(call_id)
	var cx: float = world.field.width * 0.5
	for a in world.athletes:
		if a.team == world.offense_team:
			continue
		var slot: int = world.slot_of(a)
		var job: Dictionary = world.defense_assignment(a, call_id)
		match job.get("kind", ""):
			"rush":
				assign[slot] = {"kind": "rush"}
			"zone":
				assign[slot] = {"kind": "zone", "spot": Vector2(job["target"].x - cx, job["target"].y - world.los_y)}
			_:
				if man.has(a.id):
					assign[slot] = {"kind": "man", "man": world.slot_of(world.get_athlete(man[a.id]))}
				else:
					assign[slot] = {"kind": "spy"}
	return {"name": DefensivePlaybook.CALLS[call_id].name, "assign": assign}

## A new playbook seeded with the default plays (as editable copies).
static func new_book(id: String, side: String, size: int, world = null) -> Dictionary:
	var plays := []
	if side == "offense":
		for p in default_offense(size >= 5):
			var copy: Dictionary = p.duplicate(true)
			copy.erase("builtin")
			copy["formation"] = 0
			plays.append(sanitize_play(copy, "offense"))
	elif world != null:
		for id2 in DefensivePlaybook.CALLS:
			plays.append(sanitize_play(defense_from_call(world, id2), "defense"))
	return {"id": id, "name": "My %s %dv%d" % [side, size, size], "side": side, "size": size, "plays": plays, "formations": []}

## A blank play for the editor.
static func blank_play(side: String, kind: String = "pass") -> Dictionary:
	if side == "defense":
		var assign := {}
		for slot in DEF_LABELS.size():
			assign[slot] = default_assign(slot)
		return {"name": "New call", "assign": assign}
	if kind == "run":
		return {"name": "New run", "kind": "run", "formation": 0, "routes": {}, "blocks": {},
			"run": PackedVector2Array([Vector2(2, 1), Vector2(3, 8)]), "exchange": "handoff"}
	return {"name": "New pass", "kind": "pass", "formation": 0, "routes": {1: "GO", 2: "GO", 3: "FLAT"}, "blocks": {}}
