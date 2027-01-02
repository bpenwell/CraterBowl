extends "res://tests/flow/segment.gd"
## #477: a human field goal through the real keys. K K calls it and the kicker stands START behind
## his spot; Space snaps and he runs up with the snap, on his spot by the time a bot would kick;
## J kicks and the swing starts there. V replays it: on each recorded tick after the kick the
## replayed kicker is as far into the swing as live was on that tick (components/kick_runup.gd,
## the replay's `kick` move).

const RunUp := preload("res://src/game/components/kick_runup.gd")
const Replay := preload("res://src/sim/replay.gd")
const Kicking := preload("res://src/sim/kicking.gd")
const Tick := preload("res://src/sim/tick.gd")

var _k := -1
var _live := []   # [recorded frame time of the tick, live kick_t: the frame drawn after it swung one frame on]

func setup() -> void:
	super.setup()
	main.ai.defense_enabled = false
	main.auto_replay = false
	main.series.huddles = false
	var mine: int = main.world.get_athlete(main.my_id).team
	main.series.start(mine, 80.0)
	main.series.downs.down = 4

func steps() -> Array:
	return [
		[4, _call],
		[10, _stance],
		[11, func(): flow._key(KEY_SPACE)],
		[20, _running],
		[50, _kick],
		[51, _sample], [52, _sample], [54, _sample], [58, _sample],
		[300, _replay],
		[302, _replayed],
		[303, func(): flow._key(KEY_V)],
	]

func _view():
	return main.views[_k]

func _off() -> Vector3:
	var a = main.world.get_athlete(_k)
	return _view().position - Vector3(a.position.x, 0.0, -a.position.y)

func _call() -> void:
	flow._key(KEY_K)
	flow._key(KEY_K)
	check(main.world.kick_play == "fg", "K K calls a field goal (%s)" % main.world.kick_play)
	_k = main.world.kicker().id
	main.set_controlled(_k)

func _stance() -> void:
	check(_off().distance_to(RunUp.START["fg"]) < 0.05, "before the snap he stands START behind his spot (%s)" % _off())

func _running() -> void:
	var off := _off()
	check(off.z > 0.1 and off.z < RunUp.START["fg"].z - 0.1, "the snap starts his run-up: coming in (%.2f yd back)" % off.z)
	check(_view()._cur == "Jog_Fwd", "running (%s)" % _view()._cur)

func _kick() -> void:
	check(main.can_kick(), "he has the snap")
	check(_off().length() < 0.02, "by now he is on his spot (%.3f yd off)" % _off().length())
	flow._key(KEY_J)
	flow._key(KEY_J, false)
	check(main.world.kicked, "J kicks")
	check(_view().kick_t >= 0.0, "the swing starts on his spot")

func _sample() -> void:
	_live.append([float(main.replay._tick) / Replay.FRAME_EVERY - 1.0, _view().kick_t])

func _replay() -> void:
	var w = main.world
	if w.phase != w.Phase.DEAD:
		Kicking.dead(w, "field_goal", Vector2(w.field.width * 0.5, w.field.posts_y()), {"good": true, "distance": 30.0})
	flow._key(KEY_V)
	check(main.replay_active, "V replays the field goal")
	main.replay.paused = true

func _replayed() -> void:
	var v = _view()
	for s in _live:
		main.replay.time = s[0]
		main._render_replay()
		var replayed: float = v.kick_t
		check(absf(s[1] - Tick.DT - replayed) < 0.002,
			"replayed tick %.1f: %.3f s into the swing, as live (%.3f, one frame's swing on)" % [s[0], replayed, s[1]])
