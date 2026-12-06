extends RefCounted
## Per-peer message cap over one-second windows (#55). The caller passes the clock (seconds).
## Over the cap a message is dropped; the first drop per peer in each window is logged.
## Used by the host (`act` / `lact`, net_session.gd) and the matchmaker (every packet, mm_server.gd).

var cap: int
var label: String
var _window_end := -INF
var _counts := {}   # peer id -> messages in the current window; cleared with it, so it can't grow

func _init(per_second: int, what: String) -> void:
	cap = per_second
	label = what

## True if `peer` may send one more message at `now`. The window is one second from the first
## message after the last one ended, shared by all peers; a burst straddling two windows can pass
## up to 2 * cap.
func allow(peer: int, now: float) -> bool:
	if now >= _window_end:
		_window_end = now + 1.0
		_counts.clear()
	var n: int = _counts.get(peer, 0) + 1
	_counts[peer] = n
	if n == cap + 1:
		print("%s: peer %d over %d messages/s, dropping the rest of this second (#55)" % [label, peer, cap])
	return n <= cap
