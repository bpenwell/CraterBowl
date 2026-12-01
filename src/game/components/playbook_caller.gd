extends "res://src/game/component.gd"
## Your custom playbooks in a match: the offense and defense playbooks you picked before the
## match (per match size, src/ui/playbook_store.gd) and the plays the play-call menu offers
## from them (src/game/play_call_menu.gd). With a custom playbook picked, the team's play caller
## (roster slot 0: the QB on offense, the LB on defense) opens each down on that playbook's
## first call, so your playbook runs even if nobody opens the menu. Bots use the default one.

const PlaybookStore := preload("res://src/ui/playbook_store.gd")
const Playbook := preload("res://src/sim/playbook.gd")
const World := preload("res://src/sim/world.gd")
const Protocol := preload("res://src/net/protocol.gd")

var books := {"offense": {}, "defense": {}}   # picked playbooks, {} = Default (use_book() in tests)
var _armed := true   # the next pre-snap still has to be opened on the playbook
var _lists := {}     # cached plays() results: the menu asks every frame

func _ready() -> void:
	on_configure()   # added after main's first configure()

func on_configure() -> void:
	_armed = true
	_lists = {}
	books = {"offense": {}, "defense": {}}
	var launch := get_node_or_null("/root/Launch")
	if launch == null or launch.settings.playbook_pick.is_empty():
		return
	var all := PlaybookStore.load_books()
	var size: int = ctx.world.athletes.size() / 2
	for side in books:
		books[side] = PlaybookStore.picked(all, launch.settings.playbook_pick, side, size)

func use_book(side: String, book: Dictionary) -> void:
	books[side] = Playbook.sanitize_book(book)
	_lists = {}

## The plays the menu shows for `side`: the picked playbook's (runs only when their carrier is on
## the field: the RB, or the WR of an end around, #555), else the default plays.
func plays(side: String) -> Array:
	var w = ctx.world
	var key := side + str(w.has_run_back()) + str(w.athletes.size())
	if not _lists.has(key):
		if books[side].is_empty():
			_lists[key] = Playbook.default_offense(w.has_run_back()) if side == "offense" else Playbook.default_defense()
		else:
			# Custom formations ride with each play (Playbook.resolve), so a call carries its alignment.
			_lists[key] = books[side]["plays"].filter(func(p): return side == "defense" or p["kind"] == "pass" \
					or (not w.is_chaos() and w.athlete_at_slot(w.offense_team, Playbook.carrier(p)) != null)) \
				.map(func(p): return Playbook.resolve(books[side], p))
	return _lists[key]

func book_name(side: String) -> String:
	return str(books[side].get("name", "Default playbook"))

## The action that calls `play`: built-in plays keep their name-based actions.
static func action_for(play: Dictionary, side: String) -> Dictionary:
	if play.get("builtin", false):
		return {"a": "play", "p": play["name"]} if side == "offense" else {"a": "defense", "p": play["call"]}
	return {"a": "cplay" if side == "offense" else "cdefense", "d": play}

## True when `play` is the call in effect for `side`.
static func is_called(w, play: Dictionary, side: String) -> bool:
	if side == "defense":
		return w.defensive_call == play.get("call") and w.custom_defense.is_empty() if play.get("builtin", false) \
			else w.custom_defense.get("name") == play["name"]
	return w.play_name == play["name"] and w.custom_play.is_empty() == play.get("builtin", false)

func on_render() -> void:
	var w = ctx.world
	if w.phase != World.Phase.PRESNAP:
		_armed = true
		return
	if not _armed:
		return
	_armed = false
	var me = w.get_athlete(ctx.my_id)
	if me == null or w.is_chaos() or not w.kick_play.is_empty() or ctx.replay_active or ctx.in_drill() \
			or ctx.in_lobby() or w.slot_of(me) != 0:
		return
	var side := "offense" if me.team == w.offense_team else "defense"
	var list := plays(side)
	if not books[side].is_empty() and not list.is_empty():
		var act := action_for(list[0], side)
		act["h"] = true   # an automatic call: the offense stays in its huddle until someone picks
		ctx.do_action(act)

## A client keeps the host's custom calls (src/net/protocol.gd receive_custom_call); snapshots
## only say "*" while one is in effect.
func on_world_event(n: String, d: Dictionary) -> void:
	if n == "custom_call" and ctx.is_client():
		Protocol.receive_custom_call(ctx.world, d)

## The formations the menu's formation picker lists for `side`: built-in, then the playbook's own.
func formation_names(side: String) -> Array:
	return Playbook.formation_names(books[side]) if not books[side].is_empty() else Playbook.builtin_formations(side)
