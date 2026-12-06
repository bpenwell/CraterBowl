extends "res://src/game/component.gd"
## #26 Rematch: at the final whistle of an online match every human can vote to run it back with
## the same teams. The host counts (src/net/rematch_vote.gd: a strict majority of the humans still
## here) and starts the new match in this session (main.start_rematch). A client votes with the
## action {"a": "rematch"} and shows the tally the host sends as the `rematch_vote` event; the
## `rematch` event tells it to rebuild. Whoever voted stays on the post-game (main.finish_postgame
## asks holds()) instead of leaving for the menu, so finishing the presentation first can't lose
## the vote. Not offered in ranked matches, and no Shuffle option yet (#695).

const RematchVote := preload("res://src/net/rematch_vote.gd")
const UITheme := preload("res://src/ui/ui_theme.gd")
const Controls := preload("res://src/ui/controls.gd")
const HOST := 1   # main.LOCAL_PLAYER: the host's player id is its peer id
const VOTE_ACTION := "dash"   # its key votes: dash does nothing after the whistle (R by default)

var tally            # host: the open RematchVote, null otherwise
var shown := {}      # the tally on screen, {"yes", "of"}; {} = no vote open
var voted := false   # the local player voted
var layer: CanvasLayer
var title: Label
var sub: Label

func _ready() -> void:
	layer = CanvasLayer.new()
	layer.name = "Rematch"
	layer.layer = 61   # over Players of the Game (60), under the link banner (70) and the Esc menu (90)
	layer.visible = false
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", UITheme.box(UITheme.PANEL, UITheme.CYAN, 2, 10))
	panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_left = 20
	panel.offset_bottom = -18   # mirrors the POTG stage's hint pill in the bottom-right corner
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
	layer.visible = false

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
	if n == "rematch_vote" and d.get("yes") is int and d.get("of") is int:
		_show(d)
	elif n == "rematch" and ctx.is_client():
		ctx.start_rematch()   # now, not deferred: the host's next event (looks) is for the new match

## Host: a vote from `player` (HOST = this machine, else a seated peer's rematch action).
func vote_from(player: int) -> void:
	if tally != null and tally.vote(player):
		_publish()

func _unhandled_key_input(e: InputEvent) -> void:
	if shown.is_empty() or voted or not (e is InputEventKey and e.pressed and not e.echo):
		return
	if e.keycode != Controls.default_key(VOTE_ACTION):   # Launch hands the match each action's default key
		return
	get_viewport().set_input_as_handled()
	voted = true
	if ctx.is_server():
		vote_from(HOST)
	else:
		ctx.do_action({"a": "rematch"})
		_show(shown)

func _publish() -> void:
	var d: Dictionary = tally.to_dict()
	ctx.net.broadcast_event("rematch_vote", d)
	_show(d)
	if tally.passed():
		tally = null
		ctx.call_deferred("start_rematch")   # not mid-tick: votes arrive inside the host's sim step

## The local player voted and the vote is still open: the post-game waits for it.
func holds() -> bool:
	return voted and not shown.is_empty()

func _show(d: Dictionary) -> void:
	shown = d
	var yes: int = d["yes"]
	var of: int = d["of"]
	var left := maxi(1, of / 2 + 1 - yes)
	title.text = "REMATCH: YOU'RE IN" if voted else "REMATCH?"
	if voted:
		sub.text = "Waiting for %d more vote%s  ·  %d of %d in" % [left, "" if left == 1 else "s", yes, of]
	else:
		sub.text = "%s: run it back, same teams  ·  %d of %d in, %d needed" % [Controls.hint(VOTE_ACTION).to_upper(), yes, of, of / 2 + 1]
	layer.visible = true
