extends "res://tests/flow/segment.gd"
## #932: the in-match pickers that aren't buttons play the #893 UI sounds through UiSounds.play(), so the
## UI volume covers them. Real input throughout, with the --headless silence lifted (game_flow drains
## audio before it quits) so each cue really plays on the UI bus:
## - coin toss (seed 0: we win): the mouse onto a card ticks once (moving within it doesn't tick again),
##   onto the other card ticks again; clicking KICK clicks once, and a second click on the decided
##   card stays quiet. A second toss: key 1 picks receive with exactly one click.
## - taunt wheel (X) and team quick chat (U): the selector moving onto a slice ticks, moving within it
##   doesn't, onto another slice ticks again; releasing on a slice clicks once; releasing in the hub
##   (a quick-chat cancel) stays quiet.
## Audio isn't visible, so there's no capture. Counts are deltas: Launch (and its UiSounds) lives for
## the whole run.

const TOSS_CARDS := 222   # 60 Hz: the coin lands 180 frames in, the cards are up 33 frames later
const REPICK := 300       # the first cutscene has faded out by now

var ui
var base := {}

func setup() -> void:
	_toss()
	ui = main.get_tree().root.get_node("Launch/UiSounds")
	ui.silent = false

func _toss() -> void:
	main.opening_kickoff = true
	main.toss_seed = 0   # HELIOS, the local team, wins
	main.configure(7)

func _mark() -> void:
	base = ui.played.duplicate()

func _n(cue: String) -> int:
	return ui.played.get(cue, 0) - base.get(cue, 0)

func _hover(at: Vector2) -> void:
	var move := InputEventMouseMotion.new()
	move.position = at
	move.global_position = at
	flow.root.push_input(move, true)

func _mid(c: Control) -> Vector2:
	return c.get_global_transform_with_canvas() * (c.size * 0.5)

func steps() -> Array:
	return [[TOSS_CARDS, _cards], [REPICK, _toss], [REPICK + TOSS_CARDS, _toss_key], [REPICK + TOSS_CARDS + 70, _wheels]]

func _cards() -> void:
	var ct = main.coin_toss
	check(ct != null and ct.choosing() and ct.card_row.visible, "picker sounds: we won the toss, the cards are up")
	if ct == null:
		return
	check(ui.players.values().all(func(p): return p.bus == &"UI"), "the tick and the click play on the UI bus (picker sounds)")
	_hover(Vector2(4, 4))   # off the cards (a stale mouse may sit anywhere)
	_mark()
	_hover(_mid(ct.cards[0]))
	check(_n("tick") == 1 and _n("click") == 0 and ui.players["tick"].playing, "the mouse onto RECEIVE ticks once on the UI bus (tick %d)" % _n("tick"))
	_hover(_mid(ct.cards[0]) + Vector2(20, 0))
	check(_n("tick") == 1, "moving within the card doesn't tick again (tick %d)" % _n("tick"))
	_hover(_mid(ct.cards[1]))
	check(_n("tick") == 2, "the mouse onto KICK ticks again (tick %d)" % _n("tick"))
	flow._click(ct.cards[1])
	check(_n("click") == 1 and _n("tick") == 2 and ui.players["click"].playing, "clicking KICK clicks once on the UI bus (click %d, tick %d)" % [_n("click"), _n("tick")])
	check(main.series.state == main.Match.State.KICKOFF and main.world.offense_team == ct.my_team(), "the click picked KICK (picker sounds)")
	flow._click(ct.cards[1])
	check(_n("click") == 1, "a click on the decided card stays quiet (click %d)" % _n("click"))

func _toss_key() -> void:
	var ct = main.coin_toss
	check(ct != null and ct.choosing() and main.series.state == main.Match.State.TOSS, "picker sounds: a second toss, the cards are up")
	_mark()
	flow._key(KEY_1)
	check(_n("click") == 1 and ui.players["click"].playing, "key 1 picks with exactly one click on the UI bus (click %d)" % _n("click"))
	check(main.series.state == main.Match.State.KICKOFF and main.series.toss_choice == "receive", "key 1 picked receive (picker sounds)")

func _wheels() -> void:
	main.opening_kickoff = false
	main.configure(7)
	main.series.start(0, 35.0)
	main.set_controlled(main.my_id)
	main.play_picker_open = false
	var w = main.taunt_wheel
	_mark()
	flow._key(KEY_X)
	check(w.open and not w.is_quick_chat() and _n("tick") == 0, "X opens the taunt wheel without a sound")
	flow._mouse(Vector2(0, -80))
	check(w.highlighted_index() == 0 and _n("tick") == 1 and ui.players["tick"].playing, "the selector onto the top slice ticks once on the UI bus (tick %d)" % _n("tick"))
	flow._mouse(Vector2(0, -5))
	check(w.highlighted_index() == 0 and _n("tick") == 1, "moving within the slice doesn't tick again (tick %d)" % _n("tick"))
	flow._mouse(Vector2(160, 80))
	check(w.highlighted_index() == 2 and _n("tick") == 2, "onto the right slice ticks again (tick %d)" % _n("tick"))
	flow._key(KEY_X, false)
	check(not w.open and _n("click") == 1 and ui.players["click"].playing, "releasing on a slice clicks once on the UI bus (click %d)" % _n("click"))
	check(main.views[main.controlled_id].emote_id == w.ids[2], "the release performed the taunt (picker sounds)")
	_mark()
	flow._key(KEY_U)
	flow._key(KEY_U, false)
	check(not w.open and _n("click") == 0 and _n("tick") == 0, "a team wheel released in the hub (cancel) stays quiet")
	flow._key(KEY_U)
	flow._mouse(Vector2(0, -80))
	check(w.is_quick_chat() and _n("tick") == 1, "the selector onto a team-chat slice ticks once (tick %d)" % _n("tick"))
	flow._key(KEY_U, false)
	check(_n("click") == 1 and main.quick_chat.line.text.ends_with("Hot route!"), "picking a team callout clicks once (click %d, %s)" % [_n("click"), main.quick_chat.line.text])
	ui.silent = true
