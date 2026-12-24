extends "res://src/game/component.gd"
## In-match sound cues (#543): a whistle when a play ends, a clap when a team breaks its huddle,
## and short hits for the throw, the catch, the kick and the tackle. World events drive them, and
## online clients get the same events over the wire. The huddle break comes from the huddle flags,
## which clients also get in snapshots. Replays fire no events, and the live match's events (online
## it runs on under a replay) stay unheard while one is on screen (#567).
## Cues play on the SFX bus (default_bus_layout.tres), so the Master and Effects volume settings cover them (#874).
## Files and licences: assets/sfx/CREDITS.md.

const EVENT_CUES := {
	"whistle": "whistle", "incomplete": "whistle",   # every dead ball: tackle, out, TD, kick, incompletion
	"catch": "catch", "interception": "catch", "kick_catch": "catch",
	"tackle": "tackle", "sack": "tackle",
	"throw": "throw", "kick": "kick",
}
## Cue -> [stream, volume_db]. Gains roughly level the files (they're all normalized near 0 dB peak).
const CUES := {
	"whistle": [preload("res://assets/sfx/whistle.ogg"), -4.0],
	"clap": [preload("res://assets/sfx/huddle_clap.ogg"), -2.0],
	"catch": [preload("res://assets/sfx/catch.ogg"), -3.0],
	"tackle": [preload("res://assets/sfx/tackle.ogg"), 0.0],
	"throw": [preload("res://assets/sfx/throw.ogg"), -9.0],
	"kick": [preload("res://assets/sfx/kick.ogg"), -3.0],
}
const BUS := &"SFX"

var players := {}    # cue -> AudioStreamPlayer (one each: a repeat restarts it)
var played := {}     # cue -> times played (tests read it; bounded by the cue count)
var _off_in := false   # offense / defense in its huddle last tick
var _def_in := false

func _ready() -> void:
	for cue in CUES:
		var p := AudioStreamPlayer.new()
		p.name = "Sfx_" + cue
		p.stream = CUES[cue][0]
		p.volume_db = CUES[cue][1]
		p.bus = BUS
		add_child(p)
		players[cue] = p

func on_configure() -> void:
	_off_in = false   # a new world: whatever it starts in isn't a break
	_def_in = false

func on_world_event(n: String, _d: Dictionary) -> void:
	if EVENT_CUES.has(n) and not ctx.replay_active:
		play(EVENT_CUES[n])

func on_frame(_delta: float) -> void:
	if ctx.replay_active:   # on_render doesn't run under a replay: a huddle that broke there claps neither then nor after
		on_configure()

func on_render() -> void:
	var w = ctx.world
	var off_in: bool = w.huddle == w.Huddle.IN
	var def_in: bool = w.def_huddle == w.Huddle.IN
	if (_off_in and not off_in) or (_def_in and not def_in):
		play("clap")   # both sides breaking on the same tick is one clap
	_off_in = off_in
	_def_in = def_in

func play(cue: String) -> void:
	played[cue] = played.get(cue, 0) + 1
	players[cue].play()
