extends RefCounted
## Match recording + playback. Pure (file I/O via save/load only).

const Tick := preload("res://src/sim/tick.gd")
const Passing := preload("res://src/sim/passing.gd")
const Ball := preload("res://src/sim/ball.gd")
const FRAME_EVERY := 2           # physics ticks per frame (60 Hz -> 30 Hz)
const FPS := Tick.HZ / FRAME_EVERY
const HEADER := 4                # phase + ball bits, ball x, y, z
## The header's first float. Bits 0-1: the phase. Since v5 (#557), bits 2-4: the ball's state + 1
## (0 = an older file, not recorded), bits 5-10: its holder's id + 1 (0 = nobody), and bit 11: the
## holder is a passer holding it in both hands. Bit 12 marks a kickoff (v8, #559).
const PHASE_MASK := 3
const BALL_STATE_SHIFT := 2
const BALL_STATE_MASK := 7
const HOLDER_SHIFT := 5
const HOLDER_MASK := 63
const TWO_HAND := 1 << 11
const KICKOFF := 1 << 12
const PER_ATHLETE := 3           # x, y, flags
## Per-athlete flag bits. 1 and 2 since v1; 4, 8 and 16 since v3; 32+ since v4 (older files: off).
const F_DIVING := 1
const F_GROUNDED := 2
const F_PUSH := 4                # pushing in a block (the view's push pose); set by the caller
const F_CATCH := 8               # reaching for a pass (the view's catch pose); set by the caller
const F_FAIR_CATCH := 16         # the returner signalling a fair catch (raised arm + label)
## Stumble (#389), since v4: bits 5-6 the Athlete.Stumble tier, bits 7-12 its ticks left, so the
## view rebuilds the stumble pose from any frame (seek, slow motion) without events.
const F_STUMBLE_SHIFT := 5
const F_STUMBLE_TICK_SHIFT := 7
const F_STUMBLE_TICK_MAX := 63
## Line Play clip (#522), since v6: bits 13-16 the view's line_pose.gd Kind (grab, chop, hurdle,
## flip, pancake, shed...), set by the caller like F_PUSH, so a replay shows the same clip as live.
const F_LINE_SHIFT := 13
const F_LINE_MASK := 15
## Jump (#380), since v7: bits 17-22, its ticks left (bits 13-16 are Line Play's).
## Bit 22 is the highest used; a float32 holds whole numbers exactly up to bit 23.
const F_JUMP_SHIFT := 17
const F_JUMP_MAX := 63
const DOWN_FRAMES := 3 * FPS      # how far back sample() looks for the start of a dive or a fall
const LANDED_FRAMES := 6         # how far back sample() looks for a landing (0.2 s: longer than the landing pose)
const END_EVENTS := ["tackle", "out_of_bounds", "touchdown", "incomplete", "explode"]
## How a kick that nobody runs back ends its play (world.gd _kick_dead), and what the summary says (#565).
const KICK_ENDS := {"field_goal": "", "touchback": "touchback", "kick_out_of_bounds": "out of bounds",
	"kick_downed": "downed", "fair_catch": "fair catch"}
const BIG_PLAY_YARDS := 20.0     # gains (or losses) this long are highlights
const SLOWMO_TAIL := int(2.0 * FPS)  # frames (2 s) of slow motion at the end of a highlight clip
const SLOWMO_SPEED := 0.35
const MAX_SPEED := 30.0           # yd/s: faster than this is a move to a new spot, not a run
const MOVE_WINDOW := 1.0         # s of recorded time a move stays in sample(): longer than any the views play
## File format version save() stamps. Bump it when the file layout or a field's meaning changes:
## load_file refuses a file stamped higher, which a newer build wrote and this one may misread (#382).
const VERSION := 8

var frames: Array = []           # Array[PackedFloat32Array]
## [{start, end, label, summary, highlight, yards, los, off, kind, tags, context}]. Files from
## before B04 only have start/end/label, so readers use .get() with defaults.
var plays: Array = []
## One-shot moves that no frame shows, since v7 (#558; older files: none), oldest first:
## [frame it starts on, event name, athlete id, direction (Vector2, field; zero = none)].
var moves: Array = []
var meta := {}
var load_error := ""             # why the last load_file failed, for the player ("" after a load)
var context := ""                # prefix for the next play's label (e.g. "Q2 3rd & 4"); set by the game
var _tick := 0
var _open := -1                  # index into plays of the play in progress
var _world = null

# --- recording ---
func attach(world) -> void:
	_world = world
	world.event.connect(record_event)

## Consume a local world event or a ruling relayed by the match host.
func record_event(n: String, d: Dictionary) -> void:
	if n == "snap":
		plays.append({"start": frames.size(), "end": frames.size(), "label": "Play %d" % (plays.size() + 1),
			"summary": "", "highlight": false, "yards": 0.0, "kind": "run", "tags": [], "context": context,
			"los": _world.los_y if _world else 0.0, "off": _world.offense_team if _world else 0, "qb": d.get("qb", -1)})
		_open = plays.size() - 1
		return
	if _open < 0:
		return
	var p: Dictionary = plays[_open]
	var tags: Array = p["tags"]
	match n:
		"throw":
			p["kind"] = "pass"
			_record_move(n, d)
		"kick":
			p["kick"] = d.get("kind", "")
			if p["kick"] == "kickoff" and _world != null:
				var kicker = _world.get_athlete(int(d.get("by", -1)))
				if kicker != null:
					p["kickoff_spot"] = kicker.position
		"kick_catch":   # fielded: the other team having it is the return, not a turnover (#564)
			_start_return(p, d, "kick" if p.get("kick", "") in ["", "fg"] else p["kick"])
		"kick_blocked":   # a loose ball the kicking team still owns (#578)
			var kick := "punt" if p.get("kick", "") == "punt" else "kick"
			p["kind"] = kick
			p["blocked"] = true
			tags.append("BLOCKED " + kick.to_upper())
		"interception":
			if not tags.has("INTERCEPTION"):
				tags.append("INTERCEPTION")
		"recovery":
			# The first pickup of a blocked kick: the return team's is a return, not a fumble (#578).
			if p.erase("blocked"):
				if d.get("turnover", false):
					_start_return(p, d, p["kind"])
			elif d.get("turnover", false) and not tags.has("FUMBLE LOST"):
				tags.append("FUMBLE LOST")
	if END_EVENTS.has(n) or KICK_ENDS.has(n):
		p["end"] = frames.size()
		_finish(_open, n, d)
		_open = -1

## The return team has the kick: its yards count from `d.at`, where they got it (at most the goal line).
func _start_return(p: Dictionary, d: Dictionary, kick: String) -> void:
	p["kind"] = "%s return" % kick
	if d.get("at") is Vector2:   # a catch can be a bit past the goal line
		p["return_from"] = clampf(d["at"].y, _world.field.goal_line_a(), _world.field.goal_line_b()) if _world else d["at"].y

## The ball has left the passer's hands by the next recorded frame, so the move starts on it.
func _record_move(n: String, d: Dictionary) -> void:
	var id := int(d.get("by", -1))
	var a = _world.get_athlete(id) if _world else null
	if a != null:
		var target = d.get("target")
		moves.append([frames.size(), n, id, target - a.position if target is Vector2 else Vector2.ZERO])

## Fill summary/yards/highlight/label for play `i`, which just ended with event `n`.
## Offense always attacks +y, so yards = end spot - line of scrimmage. A kick's returner runs
## toward -y, so its yards = where he fielded it - end spot. They alone don't make a highlight.
func _finish(i: int, n: String, d: Dictionary) -> void:
	var p: Dictionary = plays[i]
	var tags: Array = p["tags"]
	var returned: bool = str(p["kind"]).ends_with(" return")
	var turnover: bool = tags.has("INTERCEPTION") or tags.has("FUMBLE LOST") \
		or (not returned and int(d.get("team", p["off"])) != int(p["off"]))
	if turnover and not (tags.has("INTERCEPTION") or tags.has("FUMBLE LOST")):
		tags.append("TURNOVER")
	var spot = d.get("spot", d.get("at", null))
	var yards := 0.0
	if spot is Vector2 and n != "incomplete" and n != "explode" and not turnover and not KICK_ENDS.has(n):
		var y: float = spot.y
		if _world:
			y = clampf(y, _world.field.goal_line_a(), _world.field.goal_line_b())
		yards = float(p.get("return_from", y)) - y if returned else y - float(p["los"])
	if n == "touchdown":
		tags.append("TOUCHDOWN")
	if n == "tackle" and p["kind"] == "run" and not p.has("kick") and int(d.get("carrier", -2)) == int(p["qb"]) and yards < 0.0:
		tags.append("SACK")
	var what: String
	if n == "incomplete":
		what = "pass incomplete"
	elif n == "explode":
		what = "ball exploded"
	elif n == "field_goal":   # or an extra point: the event doesn't say which
		what = "kick %s from %d yd" % ["good" if d.get("good", false) else "no good", int(round(float(d.get("distance", 0.0))))]
	elif KICK_ENDS.has(n):
		what = "%s, %s" % [p.get("kick", "kick"), KICK_ENDS[n]]
	elif turnover:
		what = "change of possession"
	else:
		var yd := int(round(yards))
		what = "%s for %s" % [p["kind"], "no gain" if yd == 0 else ("%d yd" % yd if yd > 0 else "a loss of %d" % -yd)]
		if n == "out_of_bounds":
			what += ", out of bounds"
	if tags.has("SACK"):
		what = "loss of %d" % int(round(-yards))
	p["yards"] = yards
	p["summary"] = what if tags.is_empty() else ("%s: %s" % [" + ".join(tags), what])
	p["highlight"] = not tags.is_empty() or (not returned and absf(yards) >= BIG_PLAY_YARDS)
	p["label"] = "Play %d%s: %s" % [i + 1, (" (%s)" % p["context"]) if p["context"] != "" else "", p["summary"]]

## `view_bits[i]` holds athlete i's F_PUSH / F_CATCH / F_LINE bits. Push and catch windows are view
## logic (player.gd replay_bits), so the game passes them in; empty = none. frame_due() says
## whether this call records a frame, so the game only computes them then.
func capture(world, view_bits := PackedInt32Array()) -> void:
	_tick += 1
	if _tick % FRAME_EVERY != 0:
		return
	var f := PackedFloat32Array([float(_header_bits(world)), world.ball.position.x, world.ball.position.y, world.ball.position.z])
	var fair: int = world.fair_catch_id if int(world.phase) == 1 else -1
	for i in world.athletes.size():
		var a = world.athletes[i]
		var bits := (F_DIVING if a.is_diving() else 0) | (F_GROUNDED if a.is_grounded() else 0) \
			| (F_FAIR_CATCH if a.id == fair else 0) | (view_bits[i] if i < view_bits.size() else 0)
		if a.stumble_t > 0.0:
			bits |= stumble_bits(a.stumble_tier, a.stumble_t)
		if a.jump_t > 0.0:
			bits |= clampi(roundi(a.jump_t * Tick.HZ), 1, F_JUMP_MAX) << F_JUMP_SHIFT
		f.append_array([a.position.x, a.position.y, float(bits)])
	frames.append(f)
	if _open >= 0:
		plays[_open]["end"] = frames.size()

static func _header_bits(world) -> int:
	var b = world.ball
	return int(world.phase) | (int(b.state) + 1) << BALL_STATE_SHIFT | (b.holder_id + 1) << HOLDER_SHIFT \
		| (TWO_HAND if Passing.two_hand_hold(world) else 0) | (KICKOFF if world.kick_play == "kickoff" else 0)

## Replay flag bits for a stumble of `tier` with `t` s left (0 when not stumbling).
static func stumble_bits(tier: int, t: float) -> int:
	if tier == 0 or t <= 0.0:
		return 0
	return (tier << F_STUMBLE_SHIFT) | (mini(roundi(t * Tick.HZ), F_STUMBLE_TICK_MAX) << F_STUMBLE_TICK_SHIFT)

## The Athlete.Stumble tier recorded in replay `flags` (0 when none).
static func stumble_tier_of(flags: int) -> int:
	return (flags >> F_STUMBLE_SHIFT) & 3

## Seconds left of the stumble recorded in replay `flags` (0 when none).
static func stumble_left_of(flags: int) -> float:
	return float((flags >> F_STUMBLE_TICK_SHIFT) & F_STUMBLE_TICK_MAX) / Tick.HZ if stumble_tier_of(flags) != 0 else 0.0

## Seconds left of the jump recorded in replay `flags` (0 on the ground and in older files).
static func jump_left_of(flags: int) -> float:
	return float((flags >> F_JUMP_SHIFT) & F_JUMP_MAX) / Tick.HZ

## [tier, s left] (tests and tools; the view reads the two above, no array per frame).
static func stumble_of(flags: int) -> Array:
	return [stumble_tier_of(flags), stumble_left_of(flags)]

## The line_pose.gd Kind recorded in replay `flags` (0 when none).
static func line_kind_of(flags: int) -> int:
	return (flags >> F_LINE_SHIFT) & F_LINE_MASK

## The next capture() call records a frame.
func frame_due() -> bool:
	return (_tick + 1) % FRAME_EVERY == 0

func last_play() -> Dictionary:
	var i := last_play_index()
	return plays[i] if i >= 0 else {}

func last_play_index() -> int:
	for i in range(plays.size() - 1, -1, -1):
		if plays[i]["end"] > plays[i]["start"]:
			return i
	return -1

## Indexes of finished highlight plays (TD, turnover, sack, 20+ yd), in order.
func highlights() -> Array:
	var out := []
	for i in plays.size():
		if plays[i].get("highlight", false) and plays[i]["end"] > plays[i]["start"] and i != _open:
			out.append(i)
	return out

# --- playback ---
var time := 0.0                  # in frames (fractional)
var speed := 1.0
var stop_at := -1.0              # clip end (frames) or -1 = end of match
var clip_start := 0.0            # clip start (frames); only meaningful while stop_at >= 0
var paused := false
var slowmo_from := -1.0          # frames; >= 0 slows playback from here to the clip end
var reel: Array = []             # play indexes still to show after the current clip

func play_range(start: int, end: int, spd: float = 1.0) -> void:
	time = float(start)
	clip_start = float(start)
	stop_at = float(end)
	speed = spd
	paused = false
	slowmo_from = -1.0

## Clip of one play at `spd` (<= 0 keeps the current speed). `highlight` adds a slow-motion finish.
func clip_play(i: int, spd: float = 1.0, highlight := false) -> bool:
	if i < 0 or i >= plays.size() or plays[i]["end"] <= plays[i]["start"]:
		return false
	play_range(plays[i]["start"], plays[i]["end"], spd if spd > 0.0 else speed)
	if highlight:
		slowmo_from = maxf(float(plays[i]["start"]), float(plays[i]["end"]) - SLOWMO_TAIL)
	return true

## Play several clips back to back (highlight reel). False if none are playable.
func start_reel(indexes: Array) -> bool:
	reel = indexes.duplicate()
	return next_in_reel()

func next_in_reel() -> bool:
	while not reel.is_empty():
		if clip_play(reel.pop_front(), 1.0, true):
			return true
	return false

## The first highlight after the current play (wrapping), or -1.
func next_highlight() -> int:
	var hs := highlights()
	if hs.is_empty():
		return -1
	var cur := current_play()
	for i in hs:
		if i > cur:
			return i
	return hs[0]

func seek_play(i: int) -> void:
	if i >= 0 and i < plays.size():
		time = float(plays[i]["start"])
		stop_at = -1.0
		slowmo_from = -1.0

func current_play() -> int:
	for i in range(plays.size() - 1, -1, -1):
		if time >= plays[i]["start"]:
			return i
	return 0

## Move by whole frames (frame-step while paused), clamped to the clip.
func step_frames(n: int) -> void:
	if frames.is_empty():
		return
	time = clampf(floor(time) + n, clip_start if stop_at >= 0.0 else 0.0, _limit())

## 0..1 through the current clip (or the whole match when not clipped).
func progress() -> float:
	if frames.is_empty():
		return 0.0
	var lo := clip_start if stop_at >= 0.0 else 0.0
	return clampf((time - lo) / maxf(1.0, _limit() - lo), 0.0, 1.0)

func effective_speed() -> float:
	return speed * (SLOWMO_SPEED if slowmo_from >= 0.0 and time >= slowmo_from else 1.0)

func advance(dt: float) -> void:
	if paused or frames.is_empty():
		return
	time = minf(time + dt * FPS * effective_speed(), _limit())

func _limit() -> float:
	var last := float(frames.size() - 1)
	return minf(stop_at, last) if stop_at >= 0.0 else last

func ended() -> bool:
	return frames.is_empty() or time >= _limit()

func phase() -> int:   # the recorded World.Phase at the current time (-1: nothing recorded)
	return int(frames[clampi(int(floor(time)), 0, frames.size() - 1)][0]) & PHASE_MASK if not frames.is_empty() else -1

func athlete_count() -> int:
	return 0 if frames.is_empty() else (frames[0].size() - HEADER) / PER_ATHLETE

## {"ball": Vector3, "pos": Array[Vector2], "flags": Array[int], "phase": int,
## "jump": Array[float] (s left in the air, 0 = on the ground), "landed": Array[Vector2] (see
## _landed), "down": Array[Vector2] (see _down_since), "vel": Array[Vector2] (recorded yd/s,
## whatever the playback speed), "moves": active_moves()} at the current time.
func sample() -> Dictionary:
	if frames.is_empty():
		return {}
	var i := clampi(int(floor(time)), 0, frames.size() - 1)
	var j := mini(i + 1, frames.size() - 1)
	var k := clampf(time - float(i), 0.0, 1.0)
	var a: PackedFloat32Array = frames[i]
	var b: PackedFloat32Array = frames[j]
	var pos := []
	var flags := []
	var jump := []
	var landed := []
	var down := []
	var vel := []
	var before: PackedFloat32Array = frames[maxi(j - 1, 0)]   # the last frame keeps the speed he arrived with
	for n in athlete_count():
		var o := HEADER + n * PER_ATHLETE
		pos.append(Vector2(lerpf(a[o], b[o], k), lerpf(a[o + 1], b[o + 1], k)))
		flags.append(int(a[o + 2]))
		var left := jump_left_of(int(a[o + 2]))
		var next := jump_left_of(int(b[o + 2]))
		jump.append(lerpf(left, next, k) if left > 0.0 and next > 0.0 else left)   # smooth in the air
		landed.append(_landed(n, i))
		down.append(_down_since(n, i))
		var v := Vector2(b[o] - before[o], b[o + 1] - before[o + 1]) * FPS
		vel.append(v if v.length() < MAX_SPEED else Vector2.ZERO)
	return {"ball": Vector3(lerpf(a[1], b[1], k), lerpf(a[2], b[2], k), lerpf(a[3], b[3], k)), "pos": pos, "flags": flags, "phase": int(a[0]) & PHASE_MASK,
		"jump": jump, "landed": landed, "down": down, "vel": vel, "moves": active_moves()}

## Athlete `n`'s dive or time on the turf as of frame `i`: (s since that state began, 1 when it is
## or follows a dive), or zero when he's up. Read from the frames, so a pause or a seek can't change it.
func _down_since(n: int, i: int) -> Vector2:
	var o := HEADER + n * PER_ATHLETE + 2
	var state := int(frames[i][o]) & (F_DIVING | F_GROUNDED)
	if state == 0:
		return Vector2.ZERO
	var f := i
	while f > 0 and i - f < DOWN_FRAMES and int(frames[f - 1][o]) & (F_DIVING | F_GROUNDED) == state:
		f -= 1
	var dove := state & F_DIVING != 0 or (f > 0 and int(frames[f - 1][o]) & F_DIVING != 0)
	return Vector2((time - f) / FPS, 1.0 if dove else 0.0)

## Athlete `n`'s last landing as of frame `i`: (s since it, his speed then in yd/s), or INF s when
## he is in the air or hasn't landed in LANDED_FRAMES. Read from the frames, so a seek, a pause or
## slow motion can't make or miss one.
func _landed(n: int, i: int) -> Vector2:
	var o := HEADER + n * PER_ATHLETE
	if jump_left_of(int(frames[i][o + 2])) <= 0.0:
		for f in range(i, maxi(i - LANDED_FRAMES, 0), -1):
			var before: PackedFloat32Array = frames[f - 1]
			if jump_left_of(int(before[o + 2])) > 0.0:
				var moved := Vector2(frames[f][o] - before[o], frames[f][o + 1] - before[o + 1])
				return Vector2((time - f) / FPS, moved.length() * FPS)
	return Vector2(INF, 0.0)

## athlete id -> {"name", "t": s of recorded time since it started, "dir"}: each athlete's latest
## move within MOVE_WINDOW. Keyed to the playback time, so pause, slow motion and seeks all work.
func active_moves() -> Dictionary:
	var out := {}
	for m in moves:
		if m[0] > time:
			break
		var t: float = (time - m[0]) / FPS
		if t < MOVE_WINDOW:
			out[m[2]] = {"name": m[1], "t": t, "dir": m[3]}
	return out

## The recorded ball at the current time, in the terms presentation.gd draws the live one (#557).
## state: a Ball.State, or -1 when the file doesn't say (before v5; then nobody holds it).
## velocity: yd/s between frames of the same state, so a flight ending doesn't bend it.
func ball_state() -> Dictionary:
	if frames.is_empty():
		return {"state": -1, "holder_id": -1, "two_hand": false, "velocity": Vector3.ZERO,
			"on_tee": false, "kickoff_spot": Vector2.INF}
	var i := clampi(int(floor(time)), 0, frames.size() - 1)
	var bits := int(frames[i][0])
	var st := _ball_state_at(i)
	var kickoff := bits & KICKOFF != 0
	var on_tee := kickoff and bits & PHASE_MASK == 0 and st == Ball.State.HELD
	var spot = Vector2.INF
	if kickoff and not on_tee and not plays.is_empty():
		var play: Dictionary = plays[current_play()]
		if play["start"] <= i:
			spot = play.get("kickoff_spot", Vector2.INF)
	var to := i + 1 if i + 1 < frames.size() and _ball_state_at(i + 1) == st else i
	var a: PackedFloat32Array = frames[maxi(to - 1, 0)]
	var b: PackedFloat32Array = frames[to]
	return {"state": st, "holder_id": (bits >> HOLDER_SHIFT & HOLDER_MASK) - 1, "two_hand": bits & TWO_HAND != 0,
		"velocity": Vector3(b[1] - a[1], b[2] - a[2], b[3] - a[3]) * FPS, "on_tee": on_tee, "kickoff_spot": spot}

func _ball_state_at(frame: int) -> int:
	return (int(frames[frame][0]) >> BALL_STATE_SHIFT & BALL_STATE_MASK) - 1

## Where the ball flew over the last `n` ticks, newest first (sim space). Read from the frames, so
## a pause, a seek or a step back shows the right trail. Runs out n ticks after the flight ends.
func flight_trail(n: int) -> Array:
	var out := []
	for k in n:
		var t := time - float(k) / FRAME_EVERY
		if t < 0.0 or frames.is_empty():
			break
		var i := mini(int(t), frames.size() - 1)
		if _ball_state_at(i) == Ball.State.IN_FLIGHT:
			var a: PackedFloat32Array = frames[i]
			var b: PackedFloat32Array = frames[mini(i + 1, frames.size() - 1)]
			out.append(Vector3(a[1], a[2], a[3]).lerp(Vector3(b[1], b[2], b[3]), clampf(t - i, 0.0, 1.0)))
		elif not out.is_empty():
			break   # the launch
	return out

## `delta` s on screen as seconds of recorded time (0 while paused).
func play_delta(delta: float) -> float:
	return 0.0 if paused else delta * effective_speed()

var _drawn := 0.0   # `time` at the last view_rate()

## How fast the views' clips run this drawn frame (1 = live; call it once per frame): the playback
## speed, or 0 while paused or at the end. A short frame step while paused runs them by that step
## (backward too); a longer seek doesn't.
func view_rate(delta: float) -> float:
	var moved := (time - _drawn) / FPS
	_drawn = time
	if not paused and not ended():
		return effective_speed()
	return moved / delta if paused and delta > 0.0 and absf(moved) < 0.1 else 0.0

# --- persistence ---
func save(path: String) -> bool:
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return false
	f.store_var({"version": VERSION, "meta": meta, "plays": plays, "moves": moves, "frames": frames})
	return true

## False (state untouched, load_error says why) for an unreadable file or one from a newer build.
func load_file(path: String) -> bool:
	load_error = ""
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		load_error = "Couldn't open the replay %s." % path.get_file()
		return false
	var d = f.get_var(false)   # never decode objects
	if not (d is Dictionary) or not (d.get("frames") is Array) or not (d.get("version", 1) is int):
		load_error = "%s isn't a Crater Bowl replay." % path.get_file()
		return false
	load_error = version_problem(d.get("version", 1))
	if load_error != "":
		return false
	frames = d["frames"]
	plays = d.get("plays", [])
	moves = d.get("moves", [])
	meta = d.get("meta", {})
	time = 0.0
	stop_at = -1.0
	slowmo_from = -1.0
	reel = []
	return true

## Why this build can't play a file stamped `version`, or "" when it can. Files saved before the
## stamp existed have no version key and count as version 1.
static func version_problem(version: int) -> String:
	if version > VERSION:
		return "This replay is from a newer version of Crater Bowl (replay v%d, this build reads up to v%d). Update the game to watch it." % [version, VERSION]
	return ""
