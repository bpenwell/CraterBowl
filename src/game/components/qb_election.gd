extends "res://src/game/component.gd"
## #857 Public QB election. In a matchmade classic match (casual, ranked or co-op queue; private
## lobbies keep free choice), each team with two or more humans votes for its quarterback once the
## coin toss is over and again at halftime. The host runs each round (src/net/qb_vote.gd: rules,
## tie-break, timeout) and sends the `qb_vote` event on open and every vote: per candidate their
## athlete id, name, career QBR from the host's leaderboard (`-1` = no passes) and votes, plus the
## seconds left. A teammate votes with the action {"a": "qb_vote", "c": athlete id}. When the round
## closes the host waits for a dead ball, swaps the winner into the QB slot (the old QB takes the
## winner's athlete; no `welcome`, so input acks carry over: NetSession.move_athletes) and sends
## `qb_elect` {team, r, qb, n, votes, of, moves}; each client finds its own move. Keys: try1 (1 /
## D-Left) cycles the candidates, try2 (2 / D-Right) votes; idle while the toss or a try owns them.

const QbVote := preload("res://src/net/qb_vote.gd")
const Leaderboard := preload("res://src/sim/leaderboard.gd")
const ProfilePage := preload("res://src/ui/profile_page.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const UITheme := preload("res://src/ui/ui_theme.gd")
const Controls := preload("res://src/ui/controls.gd")
const NEXT_ACTION := "try1"   # cycles the highlighted candidate (1 by default, D-Left on a pad)
const VOTE_ACTION := "try2"   # votes for them (2 by default, D-Right on a pad)
const RESULT_SECONDS := 4.0

var held := 0          # host: rounds opened this match (1 = the opening vote, 2 = the halftime re-vote)
var tallies := {}      # host: team -> its open QbVote
var shown := {}        # the round on screen: {"r", "t", "c"}; {} = none
var pick := 0          # highlighted candidate (index into shown.c)
var voted := -1        # athlete id we voted for this round, -1 = not yet
var result_t := 0.0    # s the election result stays up
var _secs := -1        # whole seconds on screen: the text refreshes when this changes
var layer: CanvasLayer
var title: Label
var body: Label

func _init() -> void:
	layer = CanvasLayer.new()
	layer.name = "QbElection"
	layer.layer = 61   # with the rematch panel: over the HUD, under the link banner (70) and the Esc menu (90)
	layer.visible = false
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", UITheme.box(UITheme.PANEL, UITheme.CYAN, 2, 10))
	panel.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.offset_left = 20
	var box := VBoxContainer.new()
	panel.add_child(box)
	title = UITheme.heading("", 26, UITheme.CYAN)
	box.add_child(title)
	body = Label.new()
	body.add_theme_font_size_override("font_size", 18)
	body.add_theme_color_override("font_color", UITheme.CREAM)
	box.add_child(body)
	layer.add_child(panel)
	add_child(layer)

## Career QBR on `careers` (Leaderboard.careers, keyed by display name), or NO_QBR without a pass.
static func career_qbr(careers: Dictionary, player: String) -> float:
	var line = careers.get(player + "|QB", {})
	return ProfilePage.qbr(line) if line is Dictionary and float(line.get("att", 0.0)) > 0.0 else QbVote.NO_QBR

## A new match (a rematch too): nothing held, nothing open.
func on_configure() -> void:
	held = 0
	tallies = {}
	shown = {}
	voted = -1
	result_t = 0.0
	layer.visible = false

func on_frame(delta: float) -> void:
	_host_tick(delta)
	if not shown.is_empty():
		shown["t"] -= delta
		if ceili(maxf(shown["t"], 0.0)) != _secs:
			_render()
	elif result_t > 0.0:
		result_t -= delta
		if result_t <= 0.0:
			layer.visible = false

## Host: open a round when the match reaches it, count its clock, elect at the first dead ball after it closes.
func _host_tick(delta: float) -> void:
	if not ctx.is_server() or ctx.in_drill() or ctx.in_lobby() or not ctx.queue_match() or ctx.match_mode != "classic" \
			or ctx.series.is_final():
		return
	var r := mini(ctx.series.clock.half, QbVote.ROUNDS)
	if r > held and ctx.series.state != Match.State.TOSS:
		held = r
		_open(r)
	for team in tallies.keys():
		var v = tallies[team]
		v.tick(delta)
		if v.closed() and ctx.world.phase != World.Phase.LIVE:
			tallies.erase(team)
			_elect(v)

func _open(r: int) -> void:
	var lb := Leaderboard.new()
	lb.load_file(ctx.leaderboard_path)
	for team in 2:
		var ids := []
		var qb := -1
		for s in ctx.roster.slots:
			if s["team"] == team:
				if s["owner"] >= 0:
					ids.append(s["athlete_id"])
				if s["off_role"] == Athlete.Role.QB:
					qb = s["athlete_id"]
		if ids.size() < 2:
			continue   # a lone human already plays QB (seating fills the QB slot first)
		var qbr := {}
		for aid in ids:
			qbr[aid] = career_qbr(lb.careers, ctx.owner_name(aid))
		tallies[team] = QbVote.new(team, r, ids, qbr, qb)
		var d := _publish(tallies[team])
		print("QB VOTE team %d round %d open: %s" % [team, r, ", ".join(d["c"].map(func(e): return "%s QBR %s" % [e[1], _qbr_text(e[2])]))])
	if not tallies.is_empty() and not ctx.net.peer_left.is_connected(_on_peer_left):
		ctx.net.peer_left.connect(_on_peer_left)

func _on_peer_left(_peer: int, aid: int) -> void:
	for v in tallies.values():
		if v.candidates.has(aid):
			v.leave(aid)
			_publish(v)

## Host: a vote from athlete `voter` (the host's own, or a seated peer's qb_vote action).
func vote_from(voter: int, choice) -> void:
	for v in tallies.values():
		if v.vote(voter, choice):
			_publish(v)
			return

func _publish(v) -> Dictionary:
	var names := {}
	for aid in v.candidates:
		names[aid] = ctx.owner_name(aid)
	var d: Dictionary = v.to_dict(names)
	ctx.net.broadcast_event("qb_vote", d)
	_show(d)
	return d

## Host: the winner takes the QB slot; whoever held it takes the winner's athlete.
func _elect(v) -> void:
	var w: int = v.winner()
	var qb: int = v.incumbent
	var moves := {}
	if w >= 0 and w != qb:
		moves = {w: qb, qb: w}
		var slots: Array = ctx.roster.slots
		var a: int = ctx.roster.slot_of_athlete(w)
		var b: int = ctx.roster.slot_of_athlete(qb)
		var owner = slots[a]["owner"]
		slots[a]["owner"] = slots[b]["owner"]
		slots[b]["owner"] = owner
		ctx.net.move_athletes(moves)
	var d := {"team": v.team, "r": v.round_n, "qb": qb, "n": ctx.owner_name(qb), "votes": v.count(w), "of": v.candidates.size(), "moves": moves}
	ctx.net.broadcast_event("qb_elect", d)
	print("QB ELECTED team %d round %d: %s (%d of %d votes) moves %s" % [v.team, v.round_n, d["n"], d["votes"], d["of"], str(moves)])
	if not moves.is_empty():
		_reseat(moves.get(ctx.my_id, -1))
	_result(d)

## Client: the host's round (the first one opens the panel), then its result.
func on_world_event(n: String, d: Dictionary) -> void:
	if n == "qb_vote":
		_show(d)
	elif n == "qb_elect":
		var moves = d.get("moves")
		var to = moves.get(ctx.my_id) if moves is Dictionary else null
		if ctx.is_client() and ctx.net.my_athlete >= 0 and to is int and ctx.world.get_athlete(to) != null:
			ctx.net.my_athlete = to
			_reseat(to)
		_result(d)

func _reseat(aid: int) -> void:
	ctx.reseat(aid)
	if aid >= 0:
		print("QB VOTE: you now play athlete %d (%s)" % [aid, ctx.roster.label(ctx.roster.slot_of_athlete(aid))])

## Our team, or -1 (a spectator, or nobody seated yet).
func _my_team() -> int:
	if ctx.is_client() and ctx.net.my_athlete < 0:
		return -1
	var me = ctx.world.get_athlete(ctx.my_id)
	return me.team if me != null else -1

func _show(d: Dictionary) -> void:
	var c = d.get("c")
	var t = d.get("t")
	if not (d.get("team") is int and d.get("r") is int and c is Array and (t is float or t is int)) or d["team"] != _my_team():
		return
	var cands := []
	for e in c:
		if e is Array and e.size() == 4 and e[0] is int and e[1] is String and (e[2] is float or e[2] is int) and e[3] is int:
			cands.append([e[0], e[1].left(16), float(e[2]), e[3]])
	if cands.is_empty():
		return
	if shown.get("r") != d["r"]:   # a new round: a fresh vote
		voted = -1
		pick = 0
	shown = {"r": d["r"], "t": float(t), "c": cands}
	pick = mini(pick, cands.size() - 1)
	result_t = 0.0
	_render()

func _result(d: Dictionary) -> void:
	if d.get("team") != _my_team() or not (d.get("n") is String):
		return
	shown = {}
	title.text = "QB: %s" % d["n"].left(16).to_upper()
	var votes = d.get("votes")
	var of = d.get("of")
	body.text = "%d of %d votes" % [votes, of] if votes is int and of is int and votes > 0 else "No votes: the QB stays"
	result_t = RESULT_SECONDS
	layer.visible = true

static func _qbr_text(q: float) -> String:
	return "%.1f" % q if q >= 0.0 else "-"

func _render() -> void:
	var c: Array = shown["c"]
	_secs = ceili(maxf(shown["t"], 0.0))
	title.text = "%s  %d" % ["HALFTIME QB RE-VOTE" if shown["r"] > 1 else "VOTE FOR YOUR QB", _secs]
	var lines := []
	var voted_name := ""
	for i in c.size():
		var e: Array = c[i]
		if e[0] == voted:
			voted_name = e[1]
		lines.append("%s%s   QBR %s   %d vote%s" % ["> " if i == pick and voted < 0 else "   ", e[1], _qbr_text(e[2]), e[3], "" if e[3] == 1 else "s"])
	if voted >= 0:
		lines.append("You voted %s" % voted_name)
	else:
		lines.append("%s: next  ·  %s: vote" % [Controls.hint(NEXT_ACTION).to_upper(), Controls.hint(VOTE_ACTION).to_upper()])
	body.text = "\n".join(lines)
	layer.visible = true

func _unhandled_key_input(e: InputEvent) -> void:
	if shown.is_empty() or voted >= 0 or not (e is InputEventKey and e.pressed and not e.echo):
		return
	if ctx.in_lobby() or ctx.series.state in [Match.State.TOSS, Match.State.TRY]:
		return   # 1 / 2 belong to the toss and the try
	var next: bool = e.keycode == Controls.default_key(NEXT_ACTION)   # Launch hands the match each action's default key
	if not next and e.keycode != Controls.default_key(VOTE_ACTION):
		return
	get_viewport().set_input_as_handled()
	var c: Array = shown["c"]
	if next:
		pick = (pick + 1) % c.size()
	else:
		voted = c[pick][0]
		if ctx.is_server():
			vote_from(ctx.my_id, voted)
		else:
			ctx.do_action({"a": "qb_vote", "c": voted})
	_render()
