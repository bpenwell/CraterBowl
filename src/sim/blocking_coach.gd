extends RefCounted
## Blocking station coach (#523, docs/features/training.md): drills Line Play 2.0 reads and
## mirrors. Pure; drills.gd owns one and calls in from start_rep / override_inputs / on_event
## / tick. It scripts the rusher lined up on you over the bot AI's input:
## - at contact (within RUSH_READ_RANGE) he commits to this rep's move, picked from his level's
##   RUSH_MOVES: bull = his natural rush (MID); rip_l / rip_r = a hard cut to your left / right
##   (a side); dip = Low, straight in (LOW beats a MID grab: jump to beat it);
## - the station is pass pro (no run call: World.block_mode() is ANCHOR, #520), so your Low reads
##   as MID: no chop here, and the coaching never suggests one;
## - once you grab him he jukes side to side every JUKE_EVERY s, so you practise the mirror.
## It counts your reads (from the world's `read` events) and your mirrors (from the leverage
## bar's steps), and writes the coaching line, banners and session record the overlay shows.

const LinePlay := preload("res://src/sim/line_play.gd")
const ReadAI := preload("res://src/sim/ai_line_reads.gd")
const T := preload("res://src/sim/tuning.gd")
const Tick := preload("res://src/sim/tick.gd")
const O := LinePlay.Outcome

const RUSH_MOVES := [["bull"], ["bull", "rip_l", "rip_r"], ["bull", "rip_l", "rip_r", "dip"]]
const RUSH_READ_RANGE := 2.0          # yd from you: the rusher commits to his move
const JUKE_EVERY := [0.5, 0.4, 0.3]   # s between his jukes once you've grabbed him, per level

var level := 1
var rush_move := ""              # this rep's contact move (RUSH_MOVES)
var read_counts := {}            # LinePlay.Outcome -> times you (the blocker) got that read
var mirrors := 0                 # jukes you matched inside MIRROR_WINDOW (the bar moved your way)
var jukes := 0                   # jukes he threw at you while engaged, matched or not
var pancakes := 0
var sheds := 0                   # he emptied the bar (leverage shed)
var rep_read := ""               # cue text of this rep's first read against you ("" = none yet)
var rep_mirrors := 0
var rep_jukes := 0
var tip := ""                    # one line on the last read: what he did and what beats it
var _lev := {}                   # rusher id -> leverage last tick while engaged with you

## A new rep at `p_level`; `rep_i` rotates the move so every level-3 move comes up within 8 reps.
func start_rep(p_level: int, rep_i: int) -> void:
	level = p_level
	var moves: Array = RUSH_MOVES[level - 1]
	rush_move = moves[(rep_i * 7 + 3) % moves.size()]
	rep_read = ""
	rep_mirrors = 0
	rep_jukes = 0
	tip = ""
	_lev.clear()

## Which way his juke goes this tick, in your frame: +1 your right, -1 your left. He flips
## every JUKE_EVERY s of play time (tests and tools/line_play_reps.gd mirror him with it).
func juke_sign(world) -> float:
	var n := maxi(1, roundi(JUKE_EVERY[level - 1] * Tick.HZ))
	return 1.0 if (roundi(world.play_time * Tick.HZ) / n) % 2 == 0 else -1.0

## Overwrite rusher `rid`'s bot input against you (`me`) for this tick.
func steer(world, inputs: Dictionary, me: int, rid: int) -> void:
	inputs.get(rid, {}).erase(ReadAI.KEY)   # #840: he plays this rep's scripted move, not a bot read
	var r = world.get_athlete(rid)
	var m = world.get_athlete(me)
	if r == null or m == null or not r.can_act():
		return
	var to_me: Vector2 = m.position - r.position
	var axis := -to_me.normalized()            # blocker -> rusher, as LinePlay reads it
	var right := Vector2(axis.y, -axis.x)      # the blocker's right
	var inp: Dictionary = inputs.get(rid, {}).duplicate()
	if r.engaged_with == me:
		inp["dir"] = (right * juke_sign(world) - axis * 0.3).normalized()
		inp["low"] = false
	elif r.engaged_with < 0 and to_me.length() <= RUSH_READ_RANGE and rush_move != "bull":
		# Keep his rush lane but swap its sideways part for the move's: a rip cuts hard to
		# one side, a dip goes straight in, low. A bull is his natural rush, untouched.
		var lane: Vector2 = inp.get("dir", -axis)
		lane -= right * lane.dot(right)
		if lane.length() < 0.1:
			lane = -axis
		var side: float = {"rip_l": -1.0, "rip_r": 1.0}.get(rush_move, 0.0)
		inp["dir"] = (lane.normalized() * 0.7 + right * 0.7 * side).normalized()
		inp["low"] = rush_move == "dip"
	else:
		return
	inputs[rid] = inp

## A world event. Returns a banner [title, sub, kind] to show, or [].
func on_event(n: String, d: Dictionary, me: int, rid: int) -> Array:
	if d.get("blocker", -1) != me:
		return []
	match n:
		"read":
			var o: int = d.get("outcome", 0)
			read_counts[o] = int(read_counts.get(o, 0)) + 1
			if rep_read == "":
				rep_read = LinePlay.LABELS[o]
			tip = coach_line(o, rush_move if d.get("defender", -1) == rid else "")
		"pancake":
			pancakes += 1
			return ["PANCAKE", "YOU FILLED THE BAR  ·  HE'S ON HIS BACK", "good"]
		"leverage_shed":
			sheds += 1
			return ["SHED", "MIRROR EVERY JUKE TO HOLD THE BAR", "miss"]
	return []

## Count a juke as matched or missed from how the bar moved this tick: a mirror is
## +MIRROR_GAIN, a missed window -JUKE_GAIN; drift from run/pass modes is far smaller.
func track_bar(world, rushers: Array, me: int) -> void:
	for id in rushers:
		var r = world.get_athlete(id)
		var was = _lev.get(id)
		if was != null:
			var dv: float = r.leverage - float(was)
			# The last step into a full bar is clamped at +-1, so it can look small.
			if dv >= T.MIRROR_GAIN * 0.6 or (dv > 0.0 and r.leverage >= 1.0):
				mirrors += 1
				rep_mirrors += 1
				jukes += 1
				rep_jukes += 1
			elif dv <= -T.JUKE_GAIN * 0.6 or (dv < 0.0 and r.leverage <= -1.0):
				jukes += 1
				rep_jukes += 1
		if r.engaged_with == me:
			_lev[id] = r.leverage
		else:
			_lev.erase(id)

## What beat what, for the status line after a read against you.
static func coach_line(outcome: int, move: String) -> String:
	var what: String = {"bull": "HE BULLED STRAIGHT", "rip_l": "HE RIPPED TO YOUR LEFT", "rip_r": "HE RIPPED TO YOUR RIGHT",
		"dip": "HE DIPPED LOW"}.get(move, "")
	var how := ""
	match outcome:
		O.WIN, O.CHOP, O.FLIP:
			how = "YOU WON THE HIT"
		O.TIE:
			how = "EVEN: NOW MIRROR HIS JUKES"
		O.SLIP:
			how = "JUMP ({snap}) OVER A DIP" if move == "dip" else "MIRROR HIS SIDE"   # {snap}: filled by the HUD (#215)
		O.HURDLE:
			how = "HE JUMPED YOUR CHOP: STAY UP"
	var label: String = LinePlay.LABELS[outcome] if outcome > 0 and outcome < LinePlay.LABELS.size() else ""
	return "  ·  ".join([label, what, how].filter(func(x): return x != ""))

## This rep's read and mirrors for the result banner, "" when nothing happened.
func rep_summary() -> String:
	var out := ""
	if rep_read != "":
		out += "  ·  READ %s" % rep_read
	if rep_jukes > 0:
		out += "  ·  MIRRORED %d/%d" % [rep_mirrors, rep_jukes]
	return out

## Session totals: reads won / even / lost, mirrors, pancakes, sheds.
func read_record() -> Dictionary:
	var won := 0
	var lost := 0
	for o in read_counts:
		if o in [O.WIN, O.CHOP, O.FLIP]:
			won += read_counts[o]
		elif o in [O.SLIP, O.HURDLE]:
			lost += read_counts[o]
	return {"won": won, "tied": int(read_counts.get(O.TIE, 0)), "lost": lost,
		"mirrors": mirrors, "jukes": jukes, "pancakes": pancakes, "sheds": sheds}

## The session record line for the coaching card, "" before the first read.
func record_text() -> String:
	var r := read_record()
	if r["won"] + r["tied"] + r["lost"] == 0:
		return ""
	return "\nREADS %d WON · %d EVEN · %d LOST  ·  MIRRORED %d/%d" % [r["won"], r["tied"], r["lost"], r["mirrors"], r["jukes"]]
