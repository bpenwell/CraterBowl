extends "res://tests/test_case.gd"
## #876: big events get their own sound. Each new cue plays from exactly one world event (sfx.gd
## EVENT_CUES), a big hit only from a tackle at BIG_HIT_SPEED or more (a dive into a carrier running at
## the tackler), and every cue has its own stream. The real game path and replays:
## tests/flow/segments/event_cues.gd.

const Sfx := preload("res://src/game/components/sfx.gd")
const T := preload("res://src/sim/tuning.gd")
## New cue -> the one event that plays it.
const FROM := {"incomplete": "incomplete", "touchdown": "touchdown", "interception": "interception",
	"fumble": "fumble", "explosion": "explode"}

func test_each_big_event_cue_plays_from_its_own_event_only() -> void:
	for cue in FROM:
		var from := []
		for n in Sfx.EVENT_CUES:
			if cue in Sfx.cues_for(n):
				from.append(n)
		assert_eq(from, [FROM[cue]], "events that play %s:" % cue)
	for n in Sfx.EVENT_CUES:
		assert_true("big_hit" not in Sfx.cues_for(n), "%s plays no big hit by itself" % n)
	assert_eq(Sfx.cues_for("tackle", true), ["big_hit"], "a big hit replaces the plain tackle hit")
	assert_eq(Sfx.cues_for("incomplete"), ["whistle", "incomplete"], "an incompletion keeps its whistle")
	assert_eq(Sfx.cues_for("interception"), ["catch", "interception"], "a pick is a catch, then the sting")
	assert_eq(Sfx.cues_for("fumble"), ["tackle", "fumble"], "a strip is a hit, then the sting")
	assert_eq(Sfx.cues_for("snap"), [], "events without a cue stay silent")

func test_a_big_hit_is_a_dive_into_a_carrier_running_at_you() -> void:
	var face := Vector2(0, -1)   # diving down the field at the carrier
	var dive := face * T.DIVE_SPEED
	var big := func(carrier_vel: Vector2) -> bool: return Sfx.closing_speed(dive, face, carrier_vel) >= Sfx.BIG_HIT_SPEED
	assert_true(big.call(Vector2(0, T.RUN_SPEED)), "into a carrier running at him")
	assert_true(big.call(Vector2(0, T.SPRINT_SPEED).rotated(0.6)), "into a sprinter 34 degrees off head-on")
	assert_true(not big.call(Vector2.ZERO), "not at a standing carrier")
	assert_true(not big.call(Vector2(0, 3.0)), "not at one walking into it")
	assert_true(not big.call(Vector2(T.SPRINT_SPEED, 0)), "not at one sprinting across")
	assert_true(not big.call(Vector2(0, -T.SPRINT_SPEED)), "not from behind")

func test_every_cue_has_its_own_sound() -> void:
	var paths := {}
	for cue in Sfx.CUES:
		var s = Sfx.CUES[cue][0]
		assert_true(s is AudioStream and s.get_length() > 0.1, "%s has a sound" % cue)
		assert_true(not paths.has(s.resource_path), "%s shares %s with %s" % [cue, s.resource_path, paths.get(s.resource_path)])
		paths[s.resource_path] = cue
	for cue in FROM.keys() + ["big_hit"]:
		var s: AudioStream = Sfx.CUES[cue][0]
		assert_true(s.get_length() < 2.0, "%s is a short cue (%.2f s)" % [cue, s.get_length()])
