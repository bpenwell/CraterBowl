extends Control
## A chalkboard drawing of one play (Xs and Os): the offense at the bottom attacking up, the
## defense ghosted (or the other way round for a defensive call), routes and run paths with
## arrowheads, block and pull lines, zone discs. The play-call menu's cards draw small ones;
## the playbook editor draws a big one and clicks on it (`editable`).
## Geometry comes from geometry(): field yards, x across the field, y = yards past the line.
## Redraws only when set_geometry() hands it a new one.

signal slot_clicked(slot: int)
signal field_clicked(at: Vector2, button: int)   # field yards from (field center, line)

const Playbook := preload("res://src/sim/playbook.gd")
const Routes := preload("res://src/sim/routes.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Motion := preload("res://src/sim/motion.gd")
const T := preload("res://src/sim/tuning.gd")

const TURF := Color(0.07, 0.2, 0.12)
const CHALK := Color(1, 1, 1, 0.16)
const ROUTE := Color(1.0, 0.82, 0.25)
const ROUTE_ALT := [Color(1.0, 0.82, 0.25), Color(1.0, 0.45, 0.75), Color(0.55, 0.85, 1.0)]
const RUN := Color(1.0, 0.55, 0.2)
const MOTION := Color(0.85, 0.95, 1.0)
const BLOCK := Color(0.82, 0.86, 0.94)
const MAN := Color(1.0, 0.82, 0.38)
const UNDER := Color(0.24, 0.94, 0.81)
const DEEP := Color(0.5, 0.68, 1.0)
const RUSH := Color(1.0, 0.30, 0.26)
const SPY := Color(0.78, 0.55, 1.0)
const SELECTED := Color(0.35, 1.0, 0.55)
const BACK_DEPTH := 8.0      # yards of backfield shown
const DOWNFIELD := 24.0      # yards past the line shown

var geo := {}                # see geometry()
var editable := false
var selected := -1           # highlighted slot (editor)
var glyph := ""              # drawn instead of a play (Repeat last / Flip play cards)
var _scale := 1.0
var _origin := Vector2.ZERO

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP if editable else Control.MOUSE_FILTER_IGNORE

func set_geometry(g: Dictionary) -> void:
	if g.hash() == geo.hash():
		return
	geo = g
	queue_redraw()

## The drawing for `play` on `side` ("offense"/"defense"), read off `world` (any World with
## both teams; only alignments are used, so it never changes as people move).
static func geometry(world, play: Dictionary, side: String) -> Dictionary:
	var off: int = world.offense_team
	var cx: float = world.field.width * 0.5
	var los: float = world.los_y
	var formation: int = play.get("formation", -1)
	var spots: Dictionary = play.get("spots", {})   # a custom formation (Playbook.resolve)
	var mine_team: int = off if side == "offense" else 1 - off
	var out := {"width": world.field.width, "side": side, "dots": [], "lines": [], "discs": []}
	var at := {}   # athlete id -> field point relative to (0, los)
	for a in world.athletes:
		var p: Vector2 = world.alignment(a, formation, spots) if a.team == mine_team else world.alignment(a, -1 if a.team == off else 0, {})
		at[a.id] = Vector2(p.x, p.y - los)
		var mine: bool = (a.team == off) == (side == "offense")
		out["dots"].append({"p": at[a.id], "slot": world.slot_of(a), "mine": mine, "o": a.team == off, "role": a.role})
	if play.is_empty():
		return out
	if side == "offense":
		# Pre-snap motion (#555): dashed, and his route or run starts where the snap catches him.
		var from := at.duplicate()
		var motion: Dictionary = play.get("motion", {})
		var mover = world.athlete_at_slot(off, motion["slot"]) if not motion.is_empty() else null
		if mover != null:
			var mpts := [at[mover.id]]
			for q in motion["path"]:
				mpts.append(at[mover.id] + q)
			out["lines"].append({"pts": mpts, "c": MOTION, "arrow": false, "dash": true, "slot": motion["slot"]})
			from[mover.id] = at[mover.id] + Motion.cue_offset(motion)
		var k := 0
		for slot in play.get("routes", {}):
			var r = world.athlete_at_slot(off, slot)
			if r == null:
				continue
			var start: Vector2 = from[r.id] + Vector2(0, los)
			var pts := [from[r.id]]
			for q in Routes.path_for(play["routes"][slot], start, world.field.width):
				pts.append(q - Vector2(0, los))
			out["lines"].append({"pts": pts, "c": ROUTE_ALT[k % ROUTE_ALT.size()], "arrow": true, "slot": slot})
			k += 1
		# The carrier (#555: the RB or a WR) meets the QB on the called side, or takes a pitch;
		# on an option the QB's own path runs inside his, a dashed pitch between them.
		var back = world.athlete_at_slot(off, Playbook.carrier(play)) if play.get("kind") == "run" else null
		var qb = world.find_role(off, Athlete.Role.QB)
		if back != null and qb != null:
			var ex: String = play.get("exchange", "handoff")
			var run_pts := []
			for q in Routes.run_path(play["run"], los, world.field.width, false):
				run_pts.append(q - Vector2(0, los))
			var pts := [from[back.id]]
			if ex == "handoff":
				pts.append(at[qb.id] + Vector2({"left": -1.0, "right": 1.0}.get(play.get("side", ""), 0.0) * T.MESH_SIDE, 0.0))
			out["lines"].append({"pts": pts + run_pts, "c": RUN, "arrow": true, "slot": world.slot_of(back)})
			if ex != "handoff":
				out["lines"].append({"pts": [at[qb.id], from[back.id] + Vector2(0, 0.6)], "c": Color(RUN, 0.6), "arrow": false, "dash": true, "slot": -1})
			if ex == "option" and not run_pts.is_empty():
				var inside := -1.0 if run_pts[-1].x >= at[qb.id].x else 1.0
				out["lines"].append({"pts": [at[qb.id]] + run_pts.map(func(q): return q + Vector2(inside * T.OPTION_WIDTH, 0.0)),
					"c": Color(RUN, 0.55), "arrow": true, "slot": 0})
		for a in world.athletes:
			if a.team != off or (a.role != Athlete.Role.C and a.role != Athlete.Role.OL):
				continue
			var slot: int = world.slot_of(a)
			var job: String = play.get("blocks", {}).get(slot, "pass" if play.get("kind") == "pass" else "drive")
			var p: Vector2 = at[a.id]
			if job.begins_with("pull"):
				var side_x := -1.0 if job == "pull_left" else 1.0
				var hole: float = p.x + side_x * 6.0
				var rp: Array = Routes.run_path(play["run"], los, world.field.width, false) if play.get("kind") == "run" else []
				if not rp.is_empty():
					hole = rp[0].x if signf(rp[0].x - p.x) == side_x else hole
				var pts := [p]
				for q in Playbook.pull_points(p + Vector2(0, los), side_x, hole, los, world.field.width):
					pts.append(q - Vector2(0, los))
				out["lines"].append({"pts": pts, "c": BLOCK, "arrow": true, "slot": slot})
			elif job.begins_with("drive"):
				var dx: float = {"drive": 0.0, "drive_left": -1.6, "drive_right": 1.6}[job]
				out["lines"].append({"pts": [p, p + Vector2(dx, 2.0)], "c": BLOCK, "bar": true, "slot": slot})
			else:
				out["lines"].append({"pts": [p, p + Vector2(0, -1.2)], "c": Color(BLOCK, 0.7), "bar": true, "slot": slot})
		return out
	var call = play["call"] if play.has("call") else play
	var man: Dictionary = world.man_assignments(call)
	for a in world.athletes:
		if a.team == off:
			continue
		var slot: int = world.slot_of(a)
		var job: Dictionary = world.defense_assignment(a, call)
		var p: Vector2 = at[a.id]
		match job.get("kind", ""):
			"man":
				if man.has(a.id):
					out["lines"].append({"pts": [p, at[man[a.id]]], "c": MAN, "arrow": false, "slot": slot})
			"zone", "spy":
				var t: Vector2 = job["target"] - Vector2(0, los)
				var c: Color = SPY if job["kind"] == "spy" else (DEEP if job.get("deep", false) else UNDER)
				out["lines"].append({"pts": [p, t], "c": c, "arrow": false, "slot": slot})
				out["discs"].append({"p": t, "c": c, "r": 2.2 if job["kind"] == "zone" else 1.2, "slot": slot})
			"rush":
				out["lines"].append({"pts": [p, p + (Vector2(cx, -4.0) - p).normalized() * 4.0], "c": RUSH, "arrow": true, "slot": slot})
	return out

## ---------------------------------------------------------------- drawing
func _fit() -> void:
	var w: float = geo.get("width", 53.33)
	_scale = minf(size.x / w, size.y / (BACK_DEPTH + DOWNFIELD))
	_origin = Vector2((size.x - w * _scale) * 0.5, (size.y - (BACK_DEPTH + DOWNFIELD) * _scale) * 0.5 + DOWNFIELD * _scale)

## Field yards (x across, y past the line) -> local pixels, downfield up.
func to_px(p: Vector2) -> Vector2:
	return _origin + Vector2(p.x * _scale, -p.y * _scale)

func to_field(px: Vector2) -> Vector2:
	return Vector2((px.x - _origin.x) / _scale, -(px.y - _origin.y) / _scale)

func _draw() -> void:
	_fit()
	var w: float = geo.get("width", 53.33)
	draw_rect(Rect2(to_px(Vector2(0, DOWNFIELD)), Vector2(w, BACK_DEPTH + DOWNFIELD) * _scale), TURF)
	for y in range(5, int(DOWNFIELD) + 1, 5):
		draw_line(to_px(Vector2(0, y)), to_px(Vector2(w, y)), CHALK, 1.0)
	draw_line(to_px(Vector2(0, 0)), to_px(Vector2(w, 0)), Color(0.4, 0.7, 1.0, 0.55), 1.5)
	if glyph != "":
		var f := get_theme_default_font()
		draw_string(f, Vector2(0, size.y * 0.5 + size.y * 0.18), glyph, HORIZONTAL_ALIGNMENT_CENTER, size.x, int(size.y * 0.5), Color(1, 1, 1, 0.8))
		return
	var lw := clampf(_scale * 0.45, 1.5, 4.0)
	var r := clampf(_scale * 0.75, 2.5, 11.0)
	for disc in geo.get("discs", []):
		draw_circle(to_px(disc["p"]), disc["r"] * _scale, Color(disc["c"], 0.25))
	for line in geo.get("lines", []):
		var hot: bool = editable and line["slot"] == selected
		_polyline(line["pts"], SELECTED if hot else line["c"], lw * (1.6 if hot else 1.0), line.get("arrow", false), line.get("bar", false), line.get("dash", false))
	for d in geo.get("dots", []):
		var p := to_px(d["p"])
		var sel: bool = editable and d["mine"] and d["slot"] == selected
		if not d["mine"]:
			draw_circle(p, r * 0.8, Color(1, 1, 1, 0.22))
			continue
		draw_circle(p, r * (1.35 if sel else 1.0), SELECTED if sel else (Color(1, 1, 1) if d["o"] else Color(1.0, 0.6, 0.5)))
		draw_circle(p, r * 0.55, TURF)
		if editable:
			var labels: Array = Playbook.OFF_LABELS if d["o"] else Playbook.DEF_LABELS
			var f := get_theme_default_font()
			draw_string(f, p + Vector2(-30, r + 15), labels[d["slot"]], HORIZONTAL_ALIGNMENT_CENTER, 60, 13, Color(1, 1, 1, 0.85))

func _polyline(pts: Array, c: Color, lw: float, arrow: bool, bar: bool, dash: bool) -> void:
	var px := PackedVector2Array()
	for p in pts:
		px.append(to_px(p))
	if px.size() < 2:
		return
	if dash:
		for i in px.size() - 1:
			draw_dashed_line(px[i], px[i + 1], c, lw * 0.8, 4.0)
	else:
		draw_polyline(px, c, lw, true)
	var tip := px[-1]
	var dir := (tip - px[-2]).normalized()
	if dir == Vector2.ZERO:
		return
	var n := Vector2(-dir.y, dir.x)
	if arrow:
		var s := lw * 2.6
		draw_colored_polygon(PackedVector2Array([tip + dir * s * 0.4, tip - dir * s + n * s * 0.8, tip - dir * s - n * s * 0.8]), c)
	elif bar:
		draw_line(tip + n * lw * 2.2, tip - n * lw * 2.2, c, lw)

## ---------------------------------------------------------------- editor input
func _gui_input(e: InputEvent) -> void:
	if not editable or not (e is InputEventMouseButton) or not e.pressed:
		return
	if e.button_index == MOUSE_BUTTON_LEFT:
		for d in geo.get("dots", []):
			if d["mine"] and to_px(d["p"]).distance_to(e.position) <= maxf(12.0, _scale * 1.2):
				slot_clicked.emit(d["slot"])
				accept_event()
				return
	if e.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		var f := to_field(e.position)
		field_clicked.emit(Vector2(f.x - geo.get("width", 53.33) * 0.5, f.y), e.button_index)
		accept_event()
