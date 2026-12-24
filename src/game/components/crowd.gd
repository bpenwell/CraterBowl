extends "res://src/game/component.gd"
## Stadium crowd (#875): a looping crowd bed on the Crowd bus (default_bus_layout.tres, so the Master
## and Crowd volume settings cover it) for as long as the main scene is up. Big plays swell it:
## a touchdown, a turnover or a blocked kick the moment it happens, a made kick, and at the whistle
## any play the replay calls a highlight (TD, turnover, sack, 20+ yd; PlaySummary.finish). The swell
## rises over about a quarter second and settles back to the bed over a few seconds (1 - exp(-k*dt)).
## World events drive it, so online clients hear the same swells. Live events under an instant
## replay don't swell it (#567). The bed is original: tools/audio/crowd_bed.py synthesizes it (ASSETS.md).

const BED := preload("res://assets/sfx/crowd_bed.wav")   # loops (edit/loop_mode in its .import)
const BUS := &"Crowd"
const VisualFreeze := preload("res://src/game/visual_freeze.gd")
const SWELLS := {"touchdown": 1.0, "interception": 0.8, "fumble": 0.8, "kick_blocked": 0.8}
const BIG_PLAY := 0.5      # a made kick, or a highlight play at its whistle
const BED_DB := -12.0      # the bed at rest
const SWELL_DB := 12.0     # added at a full swell (level 1)
const SWELL_PITCH := 0.08  # and this much brighter: a roaring crowd's voices rise
const RISE_K := 8.0        # level chases the swell target this fast (1/s)
const FALL_K := 0.8        # the target falls back to the bed this fast (1/s): back at rest ~6 s after a TD

var bed: AudioStreamPlayer
var target := 0.0   # 0 = the bed, 1 = a full roar
var level := 0.0    # what's playing: chases target
var swells := 0     # times a big play swelled it (tests read it)
## #650: a sound still playing when a Dummy-driver run quits leaks in Godot 4.3's audio teardown, and
## the bed always is, so it stays silent under --headless and in visual cases (VISUAL_FREEZE), like the
## menu music. A visual case that frees the main scene before harness.finish() leaves the freed bed's
## playback where audio_drain.gd can't see it. game_flow (which drains audio before quitting) turns it
## on to check the real playback.
var silent := DisplayServer.get_name() == "headless" or VisualFreeze.on
var _last_play := -1   # the replay play last checked for a highlight

func _ready() -> void:
	name = "Crowd"
	bed = AudioStreamPlayer.new()
	bed.name = "CrowdBed"
	bed.stream = BED
	bed.bus = BUS
	bed.volume_db = BED_DB
	add_child(bed)

func on_configure() -> void:
	target = 0.0   # a new match starts at the bed
	_last_play = -1

func on_world_event(n: String, d: Dictionary) -> void:
	if ctx.replay_active:
		return
	if SWELLS.has(n):
		swell(SWELLS[n])
	elif n == "field_goal" and d.get("good", false):
		swell(BIG_PLAY)
	elif n == "whistle":   # after the end event, so the replay has finished the play (sim emits both)
		var plays: Array = ctx.replay.plays
		var i := plays.size() - 1
		if i >= 0 and i != _last_play and plays[i].has("whistle"):
			_last_play = i
			if plays[i]["highlight"]:
				swell(BIG_PLAY)

func swell(to: float) -> void:
	swells += 1
	target = maxf(target, to)

func on_frame(delta: float) -> void:
	if not silent and not bed.playing:
		bed.play()
	if target == 0.0 and level == 0.0:
		return   # at rest: nothing to push
	target -= target * (1.0 - exp(-FALL_K * delta))
	level += (target - level) * (1.0 - exp(-RISE_K * delta))
	if target < 0.01 and level < 0.01:   # 0.1 dB: settled
		target = 0.0
		level = 0.0
	bed.volume_db = BED_DB + SWELL_DB * level
	bed.pitch_scale = 1.0 + SWELL_PITCH * level
