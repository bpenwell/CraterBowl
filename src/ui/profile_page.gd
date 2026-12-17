extends RefCounted
## Profile screen (#751): your career line per position from the leaderboard store, plus a QBR for
## the QB line, filtered All / Casual / Ranked (#791). Opened from the top bar's profile chip.
## Docs: docs/features/progression.md "Profile".

const UITheme := preload("res://src/ui/ui_theme.gd")
const Leaderboard := preload("res://src/sim/leaderboard.gd")

## NFL passer rating (0 to 158.3) on the career passing line; 0 with no attempts.
static func qbr(l: Dictionary) -> float:
	var att := float(l.get("att", 0.0))
	if att <= 0.0:
		return 0.0
	var c := clampf((float(l.get("comp", 0.0)) / att - 0.3) * 5.0, 0.0, 2.375)
	var y := clampf((float(l.get("pass_yds", 0.0)) / att - 3.0) * 0.25, 0.0, 2.375)
	var t := clampf(float(l.get("pass_td", 0.0)) / att * 20.0, 0.0, 2.375)
	var i := clampf(2.375 - float(l.get("int_thrown", 0.0)) / att * 25.0, 0.0, 2.375)
	return (c + y + t + i) / 6.0 * 100.0

static func _stat_text(pos: String, l: Dictionary) -> String:
	var n := func(f): return int(l.get(f, 0))
	match pos:
		"QB":
			return "%d/%d  %d yd  %d TD  %d INT  |  rush %d yd %d TD  |  QBR %s" % [n.call("comp"), n.call("att"),
				n.call("pass_yds"), n.call("pass_td"), n.call("int_thrown"), n.call("rush_yds"), n.call("rush_td"),
				"%.1f" % qbr(l) if n.call("att") > 0 else "-"]   # no passes: no rating, not a 0.0
		"WR", "RB":
			return "%d rec  %d yd  %d TD  |  %d car  %d yd  %d TD" % [n.call("rec"), n.call("rec_yds"), n.call("rec_td"),
				n.call("car"), n.call("rush_yds"), n.call("rush_td")]
		"C", "OL":
			return "%d blocks" % n.call("blk")
		_:
			return "%d tkl  %d sack  %d INT  %d PBU  %d FF  %d FR" % [n.call("tkl"), n.call("sack"), n.call("int"),
				n.call("pbu"), n.call("ff"), n.call("fr")]

## One row per position this player has a career line at, most games first:
## [{pos, games, rank, text}].
static func rows(lb: Leaderboard, player: String, queue: String = "all") -> Array:
	var v := Leaderboard.new()   # ranks are within the filtered view
	v.careers = lb.view(queue)
	var out := []
	for pos in v.positions():
		var l: Dictionary = v.careers.get(player + "|" + pos, {})
		if l.is_empty():
			continue
		out.append({"pos": pos, "games": int(l["games"]), "rank": v.rank_of(player, pos), "text": _stat_text(pos, l)})
	out.sort_custom(func(a, b): return a["games"] > b["games"] or (a["games"] == b["games"] and a["pos"] < b["pos"]))
	return out

static func header(r: Dictionary) -> String:
	var h := "%s  ·  %d %s" % [r["pos"], r["games"], "game" if r["games"] == 1 else "games"]
	return h + ("  ·  #%d" % r["rank"] if r["rank"] >= 0 else "")   # -1: outside the top Leaderboard.MAX_ROWS

static func build(menu) -> void:
	var player: String = menu.settings().player_name
	menu.content.add_child(UITheme.heading("Profile"))
	menu._text("%s  ·  LV %d  ·  %s" % [player if player != "" else "Rookie", menu.profile.level(), menu._rating_line()])
	var lb := Leaderboard.new()
	lb.load_file(menu.leaderboard_path)
	if rows(lb, player).is_empty():
		menu._text("No career stats yet. Finish a match to start your career.")
		return
	var ob := OptionButton.new()
	ob.name = "QueueFilter"
	for q in ["All matches", "Casual", "Ranked"]:
		ob.add_item(q)
	menu.content.add_child(ob)
	var box := VBoxContainer.new()
	box.name = "CareerRows"
	menu.content.add_child(box)
	var fill := func(i):
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
		var rs := rows(lb, player, ["all", "casual", "ranked"][i])
		if rs.is_empty():
			menu._text("No %s matches yet." % ["", "casual", "ranked"][i], box)
			return
		for r in rs:
			box.add_child(UITheme.heading(header(r), 22, UITheme.CYAN))
			var t: Label = menu._text(r["text"], box)
			t.name = "Career_" + r["pos"]
	ob.item_selected.connect(fill)
	fill.call(0)
