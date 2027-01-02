extends RefCounted
## #973 Display names from each peer's `hello`, cleaned at the trust boundary (Lobby.clean_name).
## Client: `mine` is the name its hello announces. Host: remembers each peer's name until it disconnects,
## seeds its lobby entry with it (NetSession._admit), and main.owner_name names a peer seated outside the
## lobby with it (a joiner after kickoff, or any joiner of a --no-lobby host), so the seat table (#916),
## chat, pings, stats and the leaderboard show that name instead of P<peer id>. Owned by NetSession (`net.names`).

const Lobby := preload("res://src/net/lobby.gd")

var mine := ""       # client: our display name ("You", the unset default, is dropped by the host's clean)
var _by_peer := {}   # host: peer id -> cleaned name

## Host: remember the name in peer `id`'s hello; a missing or junk name leaves none.
func heard(id: int, hello: Dictionary) -> void:
	var n := Lobby.clean_name(hello.get("n"))
	if n != "":
		_by_peer[id] = n

func forget(id: int) -> void:
	_by_peer.erase(id)

## The name peer `id` announced, or `fallback` when it sent none worth showing.
func name_of(id: int, fallback: String) -> String:
	return _by_peer.get(id, fallback)
