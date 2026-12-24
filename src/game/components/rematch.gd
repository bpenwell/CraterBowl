extends "res://src/game/component.gd"
## #26 Rematch: at the final whistle of an online match every human can vote to run it back with
## the same teams, or (#695) to Shuffle them: re-drafted by rating. The host counts
## (src/net/rematch_vote.gd: a strict majority of the humans still here; more Shuffle than Rematch
## votes re-drafts) and starts the new match in this session (main.start_rematch). A client votes
## with the action {"a": "rematch", "s": shuffle} and shows the tally the host sends as the
## `rematch_vote` event; the `rematch` event tells it to rebuild, with `moves` (old athlete -> new)
## when a Shuffle moved it. Whoever voted stays on the post-game (main.finish_postgame asks holds())
## instead of leaving for the menu, so finishing the presentation first can't lose the vote.
## Not offered in ranked matches (#695 follow-up).

const RematchVote := preload("res://src/net/rematch_vote.gd")
const UITheme := preload("res://src/ui/ui_theme.gd")
const Controls := preload("res://src/ui/controls.gd")
const HOST := 1   # main.LOCAL_PLAYER: the host's player id is its peer id
const VOTE_ACTION := "dash"   # its key votes: dash does nothing after the whistle (R by default)
const SHUFFLE_ACTION := "tackle"   # its key votes Shuffle: no dive after the whistle (F by default)
const BOTTOM_MARGIN := 18.0
const SCOREBUG_GAP := 12.0

var tally            # host: the open RematchVote, null otherwise
var shown := {}      # the tally on screen, {"yes", "of", "shuffle"}; {} = no vote open
var voted := false   # the local player voted
var shuffle := false # ... and their vote was Shuffle
var layer: CanvasLayer
var panel: PanelContainer
var title: Label
var sub: Label

func _ready() -> void:
	layer = CanvasLayer.new()
	layer.name = "Rematch"
	layer.layer = 61   # over Players of the Game (60), under the link banner (70) and the Esc menu (90)
	layer.visible = false
	panel = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", UITheme.box(UITheme.PANEL, UITheme.CYAN, 2, 10))
	panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_left = 20
	panel.offset_bottom = -BOTTOM_MARGIN   # mirrors the POTG stage's hint pill in the bottom-right corner
	var box := VBoxContainer.new()
	panel.add_child(box)
	title = UITheme.heading("", 28, UITheme.CYAN)
	box.add_child(title)
	sub = Label.new()
	sub.add_theme_font_size_override("font_size", 18)
	sub.add_theme_color_override("font_color", UITheme.CREAM)
	box.add_child(sub)
	layer.add_child(panel)
	add_child(layer)

## A new match (the rematch itself, too): no vote open.
func on_configure() -> void:
	tally = null
	shown = {}
	voted = false
	shuffle = false
	layer.visible = false

## Keep the score and vote clear of each other during the final hold (#815).
func on_frame(_delta: float) -> void:
	if not layer.visible:
		return
	var offset := -BOTTOM_MARGIN
	if not ctx.postgame_active:
		var scorebug: Rect2 = ctx.scorebug_rect()
		var resting_panel := panel.get_global_rect()
		var viewport_bottom := get_viewport().get_visible_rect().end.y
		resting_panel.position.y = viewport_bottom + offset - resting_panel.size.y
		if resting_panel.intersects(scorebug):
			offset = scorebug.position.y - viewport_bottom - SCOREBUG_GAP
	if panel.offset_bottom != offset:
		panel.offset_bottom = offset

## Host: the final whistle opens the vote to the humans here now.
func on_match_event(n: String, _d: Dictionary) -> void:
	if n != "final" or not ctx.is_server() or ctx.ranked:
		return
	tally = RematchVote.new(ctx.net.peer_athlete.keys() + [HOST])
	if not ctx.net.peer_left.is_connected(_on_peer_left):
		ctx.net.peer_left.connect(_on_peer_left)
	_publish()

func _on_peer_left(peer: int, _aid: int) -> void:
	if tally != null:
		tally.leave(peer)
		_publish()

## Client: the host's tally (the first one opens the vote), then its go.
func on_world_event(n: String, d: Dictionary) -> void:
	if n == "rematch_vote" and d.get("yes") is int and d.get("of") is int and not ctx.spectating():   # #868: no vote
		_show(d)
	elif n == "rematch" and ctx.is_client():
		var moves = d.get("moves")
		var to = moves.get(ctx.my_id) if moves is Dictionary else null
		if to is int and ctx.world.get_athlete(to) != null:   # a Shuffle moved us
			ctx.net.my_athlete = to
			ctx.start_rematch({ctx.my_id: to})
		else:
			ctx.start_rematch()   # now, not deferred: the host's next event (looks) is for the new match

## Host: a vote from `player` (HOST = this machine, else a seated peer's rematch action).
## 1v1 Catching (#735) has no vote: the joiner's action restarts the race like the host's REMATCH
## (components/duel_result.gd), only while the result is up, so a late repeat can't wipe a fresh race.
func vote_from(player: int, for_shuffle := false) -> void:
	if ctx.practice_kind() == "duel":
		if ctx.drill.winner >= 0:
			ctx.drill.restart(ctx.world)
	elif tally != null and tally.vote(player, for_shuffle):
		_publish()

func _unhandled_key_input(e: InputEvent) -> void:
	if shown.is_empty() or voted or not (e is InputEventKey and e.pressed and not e.echo):
		return
	if not (e.keycode in [Controls.default_key(VOTE_ACTION), Controls.default_key(SHUFFLE_ACTION)]):   # Launch hands the match each action's default key
		return
	get_viewport().set_input_as_handled()
	voted = true
	shuffle = e.keycode == Controls.default_key(SHUFFLE_ACTION)
	if ctx.is_server():
		vote_from(HOST, shuffle)
	else:
		ctx.do_action({"a": "rematch", "s": shuffle})
		_show(shown)

func _publish() -> void:
	var d: Dictionary = tally.to_dict()
	ctx.net.broadcast_event("rematch_vote", d)
	_show(d)
	if tally.passed():
		var moves := RematchVote.shuffle_moves(ctx.roster.slots, ctx.ratings()) if tally.shuffles() else {}
		tally = null
		ctx.call_deferred("start_rematch", moves)   # not mid-tick: votes arrive inside the host's sim step

## The local player voted and the vote is still open: the post-game waits for it.
func holds() -> bool:
	return voted and not shown.is_empty()

func _show(d: Dictionary) -> void:
	shown = d
	var yes: int = d["yes"]
	var of: int = d["of"]
	var s: int = d.get("shuffle") if d.get("shuffle") is int else 0
	var left := maxi(1, of / 2 + 1 - yes)
	var count := "%d of %d in%s" % [yes, of, " (%d shuffle)" % s if s > 0 else ""]
	title.text = ("SHUFFLE: YOU'RE IN" if shuffle else "REMATCH: YOU'RE IN") if voted else "REMATCH?"
	if voted:
		sub.text = "Waiting for %d more vote%s  ·  %s" % [left, "" if left == 1 else "s", count]
	else:
		sub.text = "%s: same teams  ·  %s: shuffle teams by rating
%s, %d needed" % [
			Controls.hint(VOTE_ACTION).to_upper(), Controls.hint(SHUFFLE_ACTION).to_upper(), count, of / 2 + 1]
	layer.visible = true
