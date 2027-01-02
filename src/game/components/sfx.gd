extends "res://src/game/component.gd"
## In-match sound cues (#543): a whistle when a play ends, a clap when a team breaks its huddle,
## and short hits for the throw, the catch, the kick and the tackle. World events drive them, and
## online clients get the same events over the wire. The huddle break comes from the huddle flags,
## which clients also get in snapshots. Replays fire no events, and the live match's events (online
## it runs on under a replay) stay unheard while one is on screen (#567).
## A sack is a `tackle` event the sim flags `sack: true` (Tackling.is_sack, #911); it plays the `sack` cues.
## Big events have their own cue on top (#876): the ball thudding dead on an incompletion, a big hit,
## a touchdown fanfare, interception and fumble stings, and the Chaosball explosion.
## Cues play on the SFX bus (default_bus_layout.tres), so the Master and Effects volume settings cover them (#874).
## Files and licences: assets/sfx/CREDITS.md.

## World event -> the cues it plays (in order). `whistle` is every dead ball but an incompletion:
## a tackle, out of bounds, a touchdown, a kick that ends dead, a Chaosball explode.
const EVENT_CUES := {
	"whistle": ["whistle"], "incomplete": ["whistle", "incomplete"],
	"catch": ["catch"], "kick_catch": ["catch"], "interception": ["catch", "interception"],
	"tackle": ["tackle"], "sack": ["tackle"], "fumble": ["tackle", "fumble"],   # a fumble is a strip: the hit, then the sting
	"touchdown": ["touchdown"], "explode": ["explosion"],
	"throw": ["throw"], "kick": ["kick"],
}
const BIG_HIT := ["big_hit"]   # a tackle at BIG_HIT_SPEED or more plays this instead of `tackle`
## Closing speed (yd/s along the tackler's dive) that makes a tackle a big hit: a dive (DIVE_SPEED 11)
## into a carrier running at the tackler at 4+ yd/s. A dive from the side or behind never is.
## The sim's strip chance grows with the same speed (Tackling.fumble_risk: "big hits").
const BIG_HIT_SPEED := 15.0
## Cue -> [stream, volume_db]. Gains roughly level the files (they're all normalized near 0 dB peak).
const CUES := {
	"whistle": [preload("res://assets/sfx/whistle.ogg"), -4.0],
	"clap": [preload("res://assets/sfx/huddle_clap.ogg"), -2.0],
	"catch": [preload("res://assets/sfx/catch.ogg"), -3.0],
	"tackle": [preload("res://assets/sfx/tackle.ogg"), 0.0],
	"throw": [preload("res://assets/sfx/throw.ogg"), -9.0],
	"kick": [preload("res://assets/sfx/kick.ogg"), -3.0],
	"incomplete": [preload("res://assets/sfx/incomplete.wav"), -3.0],
	"big_hit": [preload("res://assets/sfx/big_hit.wav"), 0.0],
	"touchdown": [preload("res://assets/sfx/touchdown.wav"), -6.0],
	"interception": [preload("res://assets/sfx/interception.wav"), -5.0],
	"fumble": [preload("res://assets/sfx/fumble.wav"), -5.0],
	"explosion": [preload("res://assets/sfx/explosion.wav"), -2.0],
}
const BUS := &"SFX"

var players := {}    # cue -> AudioStreamPlayer (one each: a repeat restarts it)
var played := {}     # cue -> times played (tests read it; bounded by the cue count)
var _off_in := false   # offense / defense in its huddle last tick
var _def_in := false
var _carrier_id := -1   # the ball carrier on the last live tick, and his velocity then: the whistle
var _carrier_vel := Vector2.ZERO   # stops him before the tackle event fires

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
	_carrier_id = -1

func on_world_event(n: String, d: Dictionary) -> void:
	if not EVENT_CUES.has(n) or ctx.replay_active:
		return
	for cue in cues_for(cue_event(n, d), is_big_hit(n, d)):
		play(cue)

## World event `n` is a tackle at BIG_HIT_SPEED or more. The hit-stop and shake (juice.gd) and the
## crowd (crowd.gd) read it too (#38).
func is_big_hit(n: String, d: Dictionary) -> bool:
	return n == "tackle" and _closing_speed(d) >= BIG_HIT_SPEED

## The EVENT_CUES key for world event `n`: a tackle the sim flags as a sack (#911) plays `sack`.
static func cue_event(n: String, d: Dictionary) -> String:
	return "sack" if n == "tackle" and d.get("sack", false) else n

## The cues event `n` plays; `big_hit` only for a tackle (a sack is one too).
static func cues_for(n: String, big_hit := false) -> Array:
	return BIG_HIT if big_hit else EVENT_CUES.get(n, [])

## How hard the tackler hit: his velocity minus the carrier's (as of the last live tick), along his dive.
## No tackler (a carrier's own dive to the turf) is 0. A carrier we didn't see live counts as standing.
func _closing_speed(d: Dictionary) -> float:
	var t = ctx.world.get_athlete(int(d.get("by", -1)))
	if t == null:
		return 0.0
	var cv := _carrier_vel if _carrier_id == int(d.get("carrier", -1)) else Vector2.ZERO
	return closing_speed(t.velocity, t.facing, cv)

static func closing_speed(tackler_vel: Vector2, tackler_facing: Vector2, carrier_vel: Vector2) -> float:
	return (tackler_vel - carrier_vel).dot(tackler_facing)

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
	var c = w.carrier()
	if c != null and w.phase == w.Phase.LIVE:
		_carrier_id = c.id
		_carrier_vel = c.velocity

func play(cue: String) -> void:
	played[cue] = played.get(cue, 0) + 1
	players[cue].play()
