extends RefCounted
## Point editing on the playbook editor's board (src/ui/playbook_editor.gd): a left click adds a
## point to the selected player's drawn path, a right click drops the last one. Routes and
## motion are offsets from his spot (`start`, yards from the middle of the line); a run is points
## from the middle of the line. Pure (tests/test_playbook.gd).

const Playbook := preload("res://src/sim/playbook.gd")
const Routes := preload("res://src/sim/routes.gd")
const Motion := preload("res://src/sim/motion.gd")

## Edit offense play `p` for a click at `at` with `slot` selected. `motion`: the click draws his
## pre-snap motion (#555; the sanitizer keeps it from moving toward the line). A man in motion's
## route is drawn from where the snap catches him, so each point lands where it is clicked.
## A run's carrier path can be cleared to nothing and drawn from scratch. True = changed.
static func click(p: Dictionary, slot: int, at: Vector2, add: bool, start: Vector2, width: float, los: float, motion: bool) -> bool:
	if motion and Playbook.is_receiver_slot(slot):
		var m: Dictionary = p.get("motion", {})
		var pts := edit(PackedVector2Array(m.get("path", [])) if m.get("slot") == slot else PackedVector2Array(), at - start, add)
		if pts.is_empty():
			p.erase("motion")
		else:
			p["motion"] = {"slot": slot, "path": pts, "snap": m.get("snap", 1.0)}
		return true
	if p["kind"] == "run" and slot == Playbook.carrier(p):
		var run := PackedVector2Array(Routes.RUN_PLAYS[p["run"]]) if p["run"] is String else PackedVector2Array(p["run"])
		p["run"] = edit(run, at, add)
		return true
	if p["kind"] == "pass" and Playbook.is_receiver_slot(slot):
		if p.get("motion", {}).get("slot") == slot:
			start += Motion.cue_offset(p["motion"])
		var route = p["routes"].get(slot, PackedVector2Array())
		var pts := PackedVector2Array()
		if route is String:   # a library route becomes points to edit
			var abs_start := start + Vector2(width * 0.5, los)
			for q in Routes.path_for(route, abs_start, width):
				pts.append(q - abs_start)
		else:
			pts = route
		pts = edit(pts, at - start, add)
		if pts.is_empty():
			p["routes"].erase(slot)
		else:
			p["routes"][slot] = pts
		return true
	return false

static func edit(pts: PackedVector2Array, q: Vector2, add: bool) -> PackedVector2Array:
	var out := PackedVector2Array(pts)
	if add and out.size() < Playbook.MAX_POINTS:
		out.append(q)
	elif not add and not out.is_empty():
		out.remove_at(out.size() - 1)
	return out
