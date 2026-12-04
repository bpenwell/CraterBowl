extends RefCounted
## Quit a headless test without leaking sounds (#650, #280). Godot 4.3 never frees a playback still
## in the audio server when the process exits ("N resources still in use at exit"), and the mixer
## thread drops a stopped one only a few of its buffers later, in real time, however many frames
## pass. So: stop every playing player, pause the tree so nothing new starts, and wait until the
## server has let go of each playback (held weakly here, so it is freed then), 3 s at most.

static func quiet(tree: SceneTree) -> void:
	var held := []
	# ponytail: AudioStreamPlayer only (all src/ uses); add the 2D/3D players if that changes.
	for p in tree.root.find_children("*", "AudioStreamPlayer", true, false):
		if p.playing:
			held.append(weakref(p.get_stream_playback()))
			p.stop()
	tree.paused = true   # after stop(): a paused player no longer counts as playing
	var deadline := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline and held.any(func(w): return w.get_ref() != null):
		await tree.process_frame
