extends "res://tests/test_case.gd"
## #751: QBR math (NFL passer rating) and the profile's per-position career rows.

const Page := preload("res://src/ui/profile_page.gd")
const LB := preload("res://src/sim/leaderboard.gd")

func test_qbr() -> void:
	assert_near(Page.qbr({}), 0.0)
	# Perfect line: 25/30, 400 yds, 4 TD, 0 INT caps every term at 2.375 = 158.3.
	assert_near(Page.qbr({"att": 30, "comp": 25, "pass_yds": 400, "pass_td": 4}), 158.3, 0.05)
	# 20/30, 250 yds, 2 TD, 1 INT: (1.8333+1.3333+1.3333+1.5417)/6*100 = 100.69
	assert_near(Page.qbr({"att": 30, "comp": 20, "pass_yds": 250, "pass_td": 2, "int_thrown": 1}), 100.69, 0.05)
	assert_near(Page.qbr({"att": 10, "comp": 0, "int_thrown": 10}), 0.0)

func test_rows_per_position() -> void:
	var lb := LB.new()
	lb.record_match({"Ann|QB": {"att": 10.0, "comp": 5.0, "pass_yds": 60.0}, "Ann|WR": {"rec": 3.0, "rec_yds": 40.0}, "Bo|QB": {"att": 1.0}})
	lb.record_match({"Ann|WR": {"rec": 2.0, "rec_yds": 10.0}})
	var rows := Page.rows(lb, "Ann")
	assert_eq(rows.size(), 2, "one row per position, not Bo's")
	assert_eq(rows[0]["pos"], "WR", "most games first")
	assert_eq(int(rows[0]["games"]), 2)
	assert_true(rows[0]["text"].begins_with("5 rec  50 yd"), "WR sums across matches: " + rows[0]["text"])
	assert_true(rows[1]["text"].contains("QBR"), "QB row shows QBR")
	assert_eq(Page.rows(lb, "Nobody").size(), 0)

func test_header_pluralizes_games() -> void:
	assert_true(Page.header({"pos": "WR", "games": 1, "rank": 1}).contains("1 game  "), "singular")
	assert_true(Page.header({"pos": "QB", "games": 2, "rank": 1}).contains("2 games"), "plural")
	assert_eq(Page.header({"pos": "QB", "games": 2, "rank": -1}), "QB  ·  2 games", "no #-1 outside the top rows")

func test_qb_line_without_passes_has_no_rating() -> void:
	var lb := LB.new()
	lb.record_match({"Ann|QB": {"car": 3.0, "rush_yds": 12.0}})
	var text: String = Page.rows(lb, "Ann")[0]["text"]
	assert_true(text.ends_with("QBR -"), "no attempts shows QBR -, not 0.0: " + text)

func test_queue_split() -> void:
	var lb := LB.new()
	lb.record_match({"Ann|WR": {"rec": 3.0}}, true)
	lb.record_match({"Ann|WR": {"rec": 2.0}, "Ann|CB": {"tkl": 4.0}})
	assert_eq(Page.rows(lb, "Ann").size(), 2, "all")
	assert_eq(Page.rows(lb, "Ann", "ranked").size(), 1, "ranked has WR only")
	assert_true(Page.rows(lb, "Ann", "ranked")[0]["text"].begins_with("3 rec"), "ranked excludes casual rec")
	var wr := func(rows: Array) -> String:
		for r in rows:
			if r["pos"] == "WR":
				return r["text"]
		return ""
	assert_true(wr.call(Page.rows(lb, "Ann", "casual")).begins_with("2 rec"), "casual excludes ranked rec")
	assert_true(wr.call(Page.rows(lb, "Ann", "all")).begins_with("5 rec"), "all sums both")

func test_old_save_loads_as_casual() -> void:
	var path := "user://old_lb_791.json"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 1, "careers": {"Ann|WR": {"games": 2, "rec": 5.0}}}))
	f.close()
	var lb := LB.new()
	lb.load_file(path)
	assert_eq(Page.rows(lb, "Ann", "casual").size(), 1, "pre-split records are casual")
	assert_eq(Page.rows(lb, "Ann", "ranked").size(), 0, "none ranked")
