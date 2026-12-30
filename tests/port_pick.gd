extends RefCounted
## #947: a port for a listener a test binds in-process (a matchmaker, `_host_game`, a NetSession
## host) that nothing on this machine holds right now. A random port alone can be one a parallel
## run's listener or client socket holds (Linux hands out client ports from 32768-60999), and the
## bind then fails the run. The GDScript twin of `listen` in scripts/wait_lib.sh (#925, #941).
##
## It probes with PacketPeerUDP, which fails a bind quietly. A failed ENet `create_server` logs an
## engine `ERROR:` line, and smoke, test.sh and the visual cases fail on any of those, so retrying
## the real bind would not save the run. ponytail: the port is free when probed, not reserved; a
## socket can still take it before the real bind (a window of one call).
##   const PortPick := preload("res://tests/port_pick.gd")
##   var port := PortPick.free_port(30000, 49999)       # or span 2 for port and port + 1

const TRIES := 20

## A random port p in [lo, hi] with p .. p + span - 1 all free for UDP. `first` (> 0) is the first
## try, so a test can be shown a held port. -1 after `tries` held ports.
static func free_port(lo: int, hi: int, span := 1, first := 0, tries := TRIES) -> int:
	var rng := RandomNumberGenerator.new()
	rng.randomize()   # tests seed the global randi() (visual_freeze.gd), so parallel runs would pick alike
	for attempt in tries:
		var port := first if attempt == 0 and first > 0 else rng.randi_range(lo, hi)
		if _binds(port, span):
			return port
		print("PORT %d held (span %d), trying another" % [port, span])
	print("PORT PICK FAIL: no free UDP port in %d-%d (span %d) after %d tries" % [lo, hi, span, tries])
	return -1

static func _binds(port: int, span: int) -> bool:
	var socks: Array[PacketPeerUDP] = []
	var ok := true
	for p in range(port, port + span):
		socks.append(PacketPeerUDP.new())
		ok = ok and socks[-1].bind(p) == OK
	for s in socks:
		s.close()
	return ok
