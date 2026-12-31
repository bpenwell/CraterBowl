extends RefCounted
## Quit a test without leaking sounds (#650, #280, #657). Godot 4.3 never frees a playback still
## in the audio server when the process exits ("N resources still in use at exit"), and the mixer
## thread drops a stopped one only a few of its buffers later, in real time, however many frames
## pass. So: stop every playing player, pause the tree so nothing new starts, and wait until the
## server has let go of each playback (held weakly here, so it is freed then), 3 s at most.
## A player freed before quiet() (a case that frees the main scene mid-cue, #964) is out of
## find_children's reach, and freeing it only stops its playback: watch() holds those weakly too.

static var _left: Array[WeakRef] = []   # playbacks of players that left the tree since watch()

## Call once, at startup: from then on quiet() also waits for the sound of a player that left the
## tree with a playback (paused as it leaves, stopped when freed, dropped a few buffers later).
static func watch(tree: SceneTree) -> void:
	tree.node_removed.connect(func(n: Node) -> void:
		if n is AudioStreamPlayer and n.has_stream_playback():
			_left.append(weakref(n.get_stream_playback())))

static func quiet(tree: SceneTree) -> void:
	var held := _left.filter(func(w): return w.get_ref() != null)
	# ponytail: AudioStreamPlayer only (all src/ uses); add the 2D/3D players if that changes.
	for p in tree.root.find_children("*", "AudioStreamPlayer", true, false):
		if p.playing:
			held.append(weakref(p.get_stream_playback()))
			p.stop()
	tree.paused = true   # after stop(): a paused player no longer counts as playing
	var deadline := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline and held.any(func(w): return w.get_ref() != null):
		await tree.process_frame
