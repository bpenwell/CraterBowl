extends "res://src/game/component.gd"
## #916 Who plays each athlete, as the host sees it. A client's own roster only ever seats the client
## itself (main._spawn_teams auto-assigns it the first free slot, whatever seat the host gave it), so
## a client names athletes from this table instead (main.owner_name): name tags (#504), quick chat
## (#861), pings (#862), the Tab ping table (#885) and the spectator HUD (#868).
## Host: whenever a roster slot changes owner (match start, a join or a leave mid-match, a QB election
## swap, a rematch) or a viewer arrives, it sends every connection the event `seats`
## {"s": {athlete id: display name}}, one entry per human seat, its own included. Client: keeps the
## last table, cleaned at the trust boundary (`clean`); an athlete missing from it is a bot.

const TextChatNet := preload("res://src/net/text_chat_net.gd")

var names := {}                    # client: athlete id -> the host's name for whoever plays it
var _sent := PackedInt32Array()    # host: every slot's owner at the last send, then the viewer count

## The host's name for whoever plays athlete `aid` ("Bot" when the host seats nobody there).
func name_of(aid: int) -> String:
	return names.get(aid, "Bot")

## A new match (a rematch or the host's size too): the host re-sends, a client waits for it.
func on_configure() -> void:
	names = {}
	_sent.clear()

func on_frame(_delta: float) -> void:
	if ctx.is_server() and _seats_changed():
		var table := {}
		for s in ctx.roster.slots:
			if s["owner"] >= 0:
				table[s["athlete_id"]] = ctx.owner_name(s["athlete_id"])
		ctx.net.broadcast_event("seats", {"s": table})

## Host: has a slot changed owner, or the viewer count, since the last send? Remembers the new state.
## Every reseat path changes an owner, so none of them has to call in. No allocation while nothing changes.
func _seats_changed() -> bool:
	var slots: Array = ctx.roster.slots
	var n := slots.size()
	var viewers: int = ctx.net.spectators.viewing.size()
	var same := _sent.size() == n + 1 and _sent[n] == viewers
	for i in n:
		same = same and _sent[i] == slots[i]["owner"]
	if same:
		return false
	_sent.resize(n + 1)
	for i in n:
		_sent[i] = slots[i]["owner"]
	_sent[n] = viewers
	return true

func on_world_event(n: String, d: Dictionary) -> void:
	if n == "seats" and ctx.is_client():
		names = clean(d.get("s"), ctx.world.athletes.size())

## The host's table as a client may show it: keys must be athletes of this world (ints below
## `athletes`), names are cleaned as chat names are (TextChatNet.clean, cut to 16); junk entries drop.
static func clean(table, athletes: int) -> Dictionary:
	var out := {}
	if table is Dictionary:
		for aid in table:
			var who := TextChatNet.clean(table[aid]).left(TextChatNet.NAME_LEN)
			if aid is int and aid >= 0 and aid < athletes and who != "":
				out[aid] = who
	return out
