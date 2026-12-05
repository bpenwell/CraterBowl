extends "res://tests/test_case.gd"
## #586: replays can seek, pause or step during the tackler's transition from dive to prone.

const Athlete := preload("res://src/sim/athlete.gd")
const PlayerNode := preload("res://src/game/player.gd")
const Replay := preload("res://src/sim/replay.gd")

func test_dive_landing_blend_uses_recorded_time() -> void:
	var view := PlayerNode.new()
	view.setup(Athlete.new(), Color.WHITE, null)
	view._ready()
	view.replay_held = true
	view.replay_flags = Replay.F_GROUNDED
	view.replay_down = Vector2(0.10, 1.0)
	view._choose_replay_anim(0.0)
	assert_eq(view._cur, view.PRONE_CLIP, "the dive transitions into the prone clip")
	assert_eq(view.anim.speed_scale, 0.0, "only the replay clock advances the landing")
	assert_near(view.replay_dive_pose._age, 0.10, 0.001, "the blend starts at the recorded time")
	view.replay_down.x = 0.16
	view._choose_replay_anim(0.0)
	assert_near(view.replay_dive_pose._age, 0.16)
	view.replay_down.x = 0.10
	view._choose_replay_anim(0.0)
	assert_near(view.replay_dive_pose._age, 0.10)
	view.replay_down.x = 0.40
	view._choose_replay_anim(0.0)
	assert_eq(view._cur, view.PRONE_CLIP, "the tackler is prone after landing")
	assert_eq(view.replay_dive_pose._age, -1.0, "a seek past the landing ends the blend")
	view.replay_down.x = 0.90
	view._choose_replay_anim(0.0)
	assert_eq(view._cur, view.GETUP_CLIP, "the tackler pushes back up near the end of recovery")
	view.free()
