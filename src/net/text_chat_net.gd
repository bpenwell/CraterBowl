extends RefCounted
## Team and all text chat on the wire (#863): the client's `tc` request and the host's `tc_line` delivery.
## The host routes, applies mutes and echoes in src/game/components/text_chat.gd; this only moves packets,
## cleans the text at the trust boundary and caps how fast a peer may talk. Owned by NetSession (`net.text_chat`).

signal requested(athlete_id: int, text: String, to_all: bool)   # server: a seated client said something
signal received(athlete_id: int, who: String, text: String, to_all: bool)   # client: the host delivered a line

const MAX_LEN := 120   # characters after cleaning; a longer line is dropped, not cut (the box stops here)
const RATE := 2        # lines a peer may send per second (src/net/rate_limit.gd windows)
const NAME_LEN := 16   # display names are 2-16 characters (settings_store.gd clean_name)
## C0/C1 control characters, and the invisible and direction-override marks that could fake a name.
const JUNK := "[\\x{0}-\\x{1f}\\x{7f}-\\x{9f}\\x{200b}-\\x{200f}\\x{202a}-\\x{202e}\\x{2066}-\\x{2069}\\x{feff}]"

static var _junk := RegEx.create_from_string(JUNK)

var _net   # NetSession (untyped: it preloads this file)
var _rate := preload("res://src/net/rate_limit.gd").new(RATE, "NET text chat cap")   # server

func _init(net) -> void:
	_net = net

## The text a player may show: junk removed and trimmed, "" for a non-string, empty or oversize line.
static func clean(text) -> String:
	if not text is String or text.length() > MAX_LEN * 4:
		return ""
	var out: String = _junk.sub(text, "", true).strip_edges()
	return out if out.length() <= MAX_LEN else ""

func send(text: String, to_all: bool) -> void:
	if _net.mode == _net.Mode.CLIENT and _net.my_athlete >= 0:
		_net._send(1, {"k": "tc", "t": text, "all": to_all}, true)

## Host: one approved line for peer `id`. The host names the sender: clients don't know other seats' owners.
func send_line(id: int, athlete_id: int, who: String, text: String, to_all: bool) -> void:
	if _net.mode == _net.Mode.SERVER:
		_net._send(id, {"k": "tc_line", "by": athlete_id, "n": who, "t": text, "all": to_all}, true)

func receive(from: int, msg: Dictionary) -> void:
	var text := clean(msg.get("t"))
	var to_all = msg.get("all")
	if text == "" or not to_all is bool:
		return
	if msg.get("k") == "tc":
		# The sender is whoever owns the connection: a `by` in the packet is never read.
		if _net.mode == _net.Mode.SERVER and _net.peer_athlete.has(from) and _rate.allow(from, _net._now()):
			requested.emit(_net.peer_athlete[from], text, to_all)
		return
	var by = msg.get("by")
	var who := clean(msg.get("n")).left(NAME_LEN)
	if _net.mode == _net.Mode.CLIENT and from == 1 and _net.my_athlete >= 0 and by is int and who != "":
		received.emit(by, who, text, to_all)
