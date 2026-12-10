extends "res://src/game/component.gd"
## Line Play 2.0 feedback (#523, docs/features/line-play.md "Feedback"): world-space HUD over
## the line.
## - Leverage bar: a billboard pill over every engaged pair. The local player's pair gets the
##   full bar, every other pair a thin one. It fills from the centre toward whoever is winning
##   the pair's `leverage` (stored on the defender), in that side's team colour. Your team's
##   end is always on the right, so "filling right" means you are winning; a spectator sees
##   the blocker's end on the right.
## - Contact cue: a pop label over the pair (WIN, TIE, BEAT, CHOP, FLIP, HURDLE, PANCAKE, SHED)
##   coloured for the side that won it, and the `cue` signal for audio (#22) to bind.
## Everything is read from synced World state (line_cues.gd), never host-only events, so a
## joiner sees what the host sees. Uniform pushes and label text changes are change-driven.
## - Press / jam (#35, src/sim/press.gd): JAM (the defender's colour), RELEASE (the receiver's)
##   or WHIFF over the pair, from the world's "jam" event, which the host sends every client.
##   A one-off hit, not state: a joiner who misses the event misses a 0.9 s label.

const World := preload("res://src/sim/world.gd")
const LineCues := preload("res://src/game/line_cues.gd")
const Mats := preload("res://src/game/art/materials.gd")
const LinePlay := preload("res://src/sim/line_play.gd")

## A cue popped: `text` is one of LineCues.TEXTS, `at` the world position over the pair,
## `mine` true when the local player is in the pair, `blocker_won` which side the cue favours.
## Sound hook for #22: connect it (main.line_hud.cue) and play a sting per text; nothing here
## plays audio.
signal cue(text: String, at: Vector3, mine: bool, blocker_won: bool)

const BAR_SIZE := Vector2(1.5, 0.27)        # yd, the local player's pair
const THIN_SIZE := Vector2(1.05, 0.095)     # yd, everyone else's
const BAR_LIFT := 2.75                      # yd over the turf (taunt bubble sits at 2.4)
const THIN_LIFT := 2.55
const CUE_LIFT := 3.15
const CUE_RISE := 0.45                      # yd the label drifts up over its life
const CUE_TIME := 0.9                       # s on screen
const CUE_POP := 0.12                       # s of the overshoot pop at the start
const CUE_FADE := 0.3                       # s of fade at the end
const MAX_BARS := 8
const MAX_CUES := 6
const NEUTRAL := Color(0.92, 0.94, 1.0)

var cues := LineCues.new()
var _cue_layout := preload("res://src/game/contact_cue_layout.gd").new()
var bars: Array = []          # MeshInstance3D pool
var labels: Array = []        # Label3D pool
var shown_pairs: Array = []   # [[blocker, defender]] per visible bar, in pool order (tests)
var cue_log: Array = []       # every cue text popped since configure (tests, docs runs)
var pushes := 0               # shader uniform pushes (tests: change-driven)
var _bar_state: Array = []    # per bar: [value, left, right, thin] last pushed
var _cue_state: Array = []    # per label: {t, a, b, base} while live
var _big_mesh := QuadMesh.new()
var _thin_mesh := QuadMesh.new()

func _ready() -> void:
	name = "LineHud"
	_big_mesh.size = BAR_SIZE
	_thin_mesh.size = THIN_SIZE
	var shader: Shader = load("res://src/game/art/leverage_bar.gdshader")
	for i in MAX_BARS:
		var m := MeshInstance3D.new()
		m.name = "LeverageBar%d" % i
		var mat := ShaderMaterial.new()
		mat.shader = shader
		m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visible = false
		add_child(m)
		bars.append(m)
		_bar_state.append([])
	for i in MAX_CUES:
		var l := Label3D.new()
		l.name = "ContactCue%d" % i
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.fixed_size = false
		l.pixel_size = 0.0042
		l.font = Mats.ui_font(700)
		l.font_size = 96
		l.outline_size = 22
		l.outline_modulate = Color(0.03, 0.04, 0.08, 0.92)
		l.render_priority = 2
		l.outline_render_priority = 1
		l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		l.visible = false
		add_child(l)
		labels.append(l)
		_cue_state.append({})

const JAM_TEXTS := {"jam": "JAM", "release": "RELEASE", "whiff": "WHIFF"}

func on_world_event(n: String, d: Dictionary) -> void:
	if n == "jam" and JAM_TEXTS.has(d.get("outcome")) and ctx.world != null and not ctx.replay_active:
		_pop({"text": JAM_TEXTS[d["outcome"]], "blocker": int(d.get("by", -1)), "defender": int(d.get("id", -1)),
			"won": d["outcome"] == "jam"})

func on_configure() -> void:
	cues.reset()
	cue_log.clear()
	for i in labels.size():
		labels[i].visible = false
		_cue_state[i] = {}
	_hide_bars_from(0)

func on_render() -> void:
	var world: World = ctx.world
	if ctx.replay_active or ctx.in_lobby() or world == null:
		cues.reset()
		_hide_bars_from(0)
		return
	for c in cues.observe(world):
		_pop(c)
	_update_bars(world)

func on_frame(delta: float) -> void:
	var views: Array = ctx.views
	_place_bars(views)
	for i in labels.size():
		var s: Dictionary = _cue_state[i]
		if s.is_empty():
			continue
		s["t"] += delta
		_place_cue(i, views)
	var viewport := get_viewport()
	if viewport != null:
		_cue_layout.arrange(labels, viewport.get_camera_3d())

func _place_bars(views: Array) -> void:
	for i in shown_pairs.size():
		var pair: Array = shown_pairs[i]
		var mid = _mid(views, pair[0], pair[1])
		if mid != null:
			bars[i].position = mid + Vector3(0, THIN_LIFT if _bar_state[i][3] else BAR_LIFT, 0)

## Which pair is the local player's (full bar) and how the bar reads from his side.
func _local_ids() -> Array:
	return [ctx.my_id, ctx.controlled_id]

## Bar value on screen: + fills right. The viewer's team owns the right end; leverage is +
## toward the blocker, so flip it when the viewer is on the rusher's team.
static func screen_value(leverage: float, viewer_team: int, blocker_team: int) -> float:
	return leverage if viewer_team < 0 or viewer_team == blocker_team else -leverage

func _update_bars(world: World) -> void:
	var pt := world.possession_team()
	var me = world.get_athlete(ctx.my_id)
	var viewer_team: int = me.team if me != null else -1
	var local := _local_ids()
	var pairs := []
	for d in world.athletes:
		if d.team == pt or d.engaged_with < 0:
			continue
		var b = world.get_athlete(d.engaged_with)
		if b == null:
			continue
		var mine: bool = d.id in local or b.id in local
		var entry := [b, d, mine]
		if mine:
			pairs.push_front(entry)
		else:
			pairs.append(entry)
	shown_pairs.clear()
	var n := mini(pairs.size(), MAX_BARS)
	var colors: Array = ctx.team_colors
	for i in n:
		var b = pairs[i][0]
		var d = pairs[i][1]
		var thin: bool = not pairs[i][2]
		var right_team: int = viewer_team if viewer_team >= 0 else b.team
		var left_team: int = 1 - right_team
		shown_pairs.append([b.id, d.id])
		_set_bar(i, screen_value(d.leverage, viewer_team, b.team), colors[right_team], colors[left_team], thin)
	_hide_bars_from(n)
	_place_bars(ctx.views)

func _set_bar(i: int, value: float, right: Color, left: Color, thin: bool) -> void:
	var m: MeshInstance3D = bars[i]
	var key := [value, left, right, thin]
	m.visible = true
	if _bar_state[i] == key:
		return
	var mat: ShaderMaterial = m.material_override
	if _bar_state[i].is_empty() or _bar_state[i][3] != thin:
		m.mesh = _thin_mesh if thin else _big_mesh
		var sz: Vector2 = THIN_SIZE if thin else BAR_SIZE
		mat.set_shader_parameter("aspect", sz.y / sz.x)
	mat.set_shader_parameter("value", value)
	mat.set_shader_parameter("left_color", left)
	mat.set_shader_parameter("right_color", right)
	pushes += 1
	_bar_state[i] = key

func _hide_bars_from(n: int) -> void:
	for i in range(n, bars.size()):
		bars[i].visible = false
	if shown_pairs.size() > n:
		shown_pairs.resize(n)

## The bar's current value (tests): what was last pushed for pool slot i.
func bar_value(i: int) -> float:
	return _bar_state[i][0] if i < _bar_state.size() and not _bar_state[i].is_empty() else 0.0

func bar_thin(i: int) -> bool:
	return _bar_state[i][3] if i < _bar_state.size() and not _bar_state[i].is_empty() else false

## Pop a cue over the pair: reuse the oldest label when all are busy.
func _pop(c: Dictionary) -> void:
	var world: World = ctx.world
	var text: String = c["text"]
	var won: bool = c.get("won", LineCues.blocker_won(text))   # a jam cue says who won (#35)
	var b = world.get_athlete(c["blocker"])
	var d = world.get_athlete(c["defender"])
	var winner = b if won else d
	var color: Color = NEUTRAL
	if text != "TIE" and winner != null:
		color = ctx.team_colors[winner.team]
	var slot := 0
	var oldest := -1.0
	for i in labels.size():
		var s: Dictionary = _cue_state[i]
		if s.is_empty():
			slot = i
			break
		if s["t"] > oldest:
			oldest = s["t"]
			slot = i
	var l: Label3D = labels[slot]
	l.text = text
	l.modulate = color.lightened(0.25)
	_cue_state[slot] = {"t": 0.0, "a": c["blocker"], "b": c["defender"], "text": text}
	cue_log.append(text)
	_place_cue(slot, ctx.views)
	var local := _local_ids()
	cue.emit(text, l.position, c["blocker"] in local or c["defender"] in local, won)

func _place_cue(i: int, views: Array) -> void:
	var s: Dictionary = _cue_state[i]
	var l: Label3D = labels[i]
	var t: float = s["t"]
	if t >= CUE_TIME:
		l.visible = false
		_cue_state[i] = {}
		return
	var mid = _mid(views, s["a"], s["b"])
	if mid == null:
		l.visible = false
		_cue_state[i] = {}
		return
	l.visible = true
	l.position = mid + Vector3(0, CUE_LIFT + CUE_RISE * t / CUE_TIME, 0)
	l.scale = Vector3.ONE * cue_scale(t)
	l.modulate.a = clampf((CUE_TIME - t) / CUE_FADE, 0.0, 1.0)
	l.outline_modulate.a = l.modulate.a * 0.92

## The pop: overshoots to 1.3x in CUE_POP, then settles at 1.
static func cue_scale(t: float) -> float:
	if t < CUE_POP:
		return lerpf(0.55, 1.3, t / CUE_POP)
	return lerpf(1.3, 1.0, clampf((t - CUE_POP) / 0.1, 0.0, 1.0))

## Midpoint of two athletes' views (either may be missing: then the other one), or null.
func _mid(views: Array, a: int, b: int):
	var va = views[a] if a >= 0 and a < views.size() else null
	var vb = views[b] if b >= 0 and b < views.size() else null
	if va == null and vb == null:
		return null
	if va == null:
		return vb.global_position
	if vb == null:
		return va.global_position
	return (va.global_position + vb.global_position) * 0.5

## Live cue labels' texts (tests).
func live_cues() -> Array:
	var out := []
	for s in _cue_state:
		if not s.is_empty():
			out.append(s["text"])
	return out
