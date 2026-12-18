extends "res://src/game/component.gd"
## Connected teammates can concede football matches after halftime. The host derives
## each voter's team and sends tallies only to that team's connected players.

const UITheme := preload("res://src/ui/ui_theme.gd")

var _net: Node
var _votes: Array[Dictionary] = [{}, {}]
var _panel: PanelContainer
var _label: Label
var _yes := 0
var _total := 0
var _voted := false
var _final := false
var _conceded := -1

func _ready() -> void:
	name = "Forfeit"
	var layer := CanvasLayer.new()
	layer.layer = 21
	_panel = PanelContainer.new()
	_panel.name = "ForfeitStatus"
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place_banner()
	_panel.add_theme_stylebox_override("panel", UITheme.box(UITheme.PANEL, UITheme.CYAN, 2, 8))
	_label = UITheme.heading("", 20)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_panel.add_child(_label)
	_panel.hide()
	layer.add_child(_panel)
	add_child(layer)

func on_configure() -> void:
	_votes = [{}, {}]
	_final = false
	_conceded = -1
	_place_banner()
	_update_tally(0, 0, false)

func on_frame(_delta: float) -> void:
	if ctx.is_server() and not is_instance_valid(_net):
		_net = ctx.net
		ctx.net.forfeit_vote.connect(_vote_from)
		ctx.net.peer_left.connect(_roster_changed)
		ctx.net.peer_joined.connect(_roster_changed)

func on_render() -> void:
	var final: bool = ctx.series.is_final()
	var conceded: int = ctx.series.forfeited_team
	if _final != final or _conceded != conceded:
		_final = final
		_conceded = conceded
		_place_banner()
		_refresh_banner()

func available() -> bool:
	return (ctx.is_server() or ctx.is_client()) and not ctx.in_lobby() and not ctx.in_drill() \
		and not ctx.series.is_final() and ctx.series.clock.half == 2

func menu_action() -> String:
	return "Withdraw forfeit vote" if _voted else "Vote to forfeit"

func vote_local() -> void:
	if not available():
		return
	if ctx.is_server():
		_vote_from(ctx.local_player, not _voted)
	else:
		ctx.do_action({"a": "forfeit", "yes": not _voted})

func on_world_event(event: String, data: Dictionary) -> void:
	if event == "forfeit_tally" and data.get("yes") is int and data.get("total") is int and data.get("voted") is bool:
		if data["yes"] >= 0 and data["yes"] <= data["total"]:
			_update_tally(data["yes"], data["total"], data["voted"])

func _vote_from(peer_id: int, yes: bool) -> void:
	if not available():
		return
	var aid: int = ctx.my_id if peer_id == ctx.local_player else ctx.net.peer_athlete.get(peer_id, -1)
	var athlete = ctx.world.get_athlete(aid)
	if athlete == null:
		return
	var team: int = athlete.team
	var votes: Dictionary = _votes[team]
	if votes.has(peer_id) == yes:
		return
	if yes:
		votes[peer_id] = true
	else:
		votes.erase(peer_id)
	var members := _members(team)
	_publish(team, members)
	if yes and members.all(func(member): return votes.has(member)):
		ctx.series.forfeit(team)

func _roster_changed(_peer_id: int, aid: int) -> void:
	var athlete = ctx.world.get_athlete(aid)
	if athlete != null and not _votes[athlete.team].is_empty():
		_votes[athlete.team].clear()
		_publish(athlete.team, _members(athlete.team))

func _members(team: int) -> Array[int]:
	var members: Array[int] = []
	var local = ctx.world.get_athlete(ctx.my_id)
	if local != null and local.team == team:
		members.append(ctx.local_player)
	for peer_id in ctx.net.peer_athlete:
		var athlete = ctx.world.get_athlete(ctx.net.peer_athlete[peer_id])
		if athlete != null and athlete.team == team:
			members.append(peer_id)
	return members

func _publish(team: int, members: Array[int]) -> void:
	var votes: Dictionary = _votes[team]
	for peer_id in members:
		var voted := votes.has(peer_id)
		if peer_id == ctx.local_player:
			_update_tally(votes.size(), members.size(), voted)
		else:
			ctx.net.send_event(peer_id, "forfeit_tally", {"yes": votes.size(), "total": members.size(), "voted": voted})

func _update_tally(yes: int, total: int, voted: bool) -> void:
	_yes = yes
	_total = total
	_voted = voted
	_refresh_banner()

func _place_banner() -> void:
	var ended := _conceded >= 0
	_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT if ended else Control.PRESET_TOP_LEFT)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN if ended else Control.GROW_DIRECTION_END
	_panel.offset_left = -16 if ended else 16
	_panel.offset_right = _panel.offset_left
	_panel.offset_top = 16
	_panel.reset_size()

func _refresh_banner() -> void:
	if _conceded >= 0:
		var me = ctx.world.get_athlete(ctx.my_id)   # null for a spectator
		_label.text = "FORFEITED" if me == null else ("YOUR TEAM FORFEITED" if me.team == _conceded else "OPPONENT FORFEITED")
	elif not _final and _yes > 0:
		_label.text = "FORFEIT VOTE %d/%d  ·  OPEN MATCH MENU" % [_yes, _total]
	_panel.visible = _conceded >= 0 or (not _final and _yes > 0)
