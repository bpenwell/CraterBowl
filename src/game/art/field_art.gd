extends RefCounted
## Builds the playing surface: turf shader, yard numbers, end-zone names,
## midfield emblem, pylons, goalposts. Purely visual; sizes come from sim Field.

const Mats := preload("res://src/game/art/materials.gd")
const Goalpost := preload("res://src/game/art/goalpost.gd")
const T := preload("res://src/sim/tuning.gd")
const TEAM_NAMES := ["HELIOS", "NEBULA"]
const APRON := 14.0
const BASE_BACK := 1.6   # m the goalpost base stands behind the end line

static func build(root: Node3D, field, team_colors: Array) -> void:
	var w: float = field.width
	var L: float = field.length
	var ez: float = field.endzone_depth
	var turf := MeshInstance3D.new()
	turf.name = "Turf"
	var pm := PlaneMesh.new()
	pm.size = Vector2(w + APRON * 2.0, L + ez * 2.0 + APRON * 2.0)
	turf.mesh = pm
	turf.position = Vector3(w / 2.0, 0.0, -L / 2.0)
	var tm := Mats.shader("res://src/game/art/turf.gdshader")
	tm.set_shader_parameter("field_w", w)
	tm.set_shader_parameter("field_len", L)
	tm.set_shader_parameter("ez", ez)
	tm.set_shader_parameter("hash_inset", w * 0.438)
	tm.set_shader_parameter("home_color", team_colors[0])
	tm.set_shader_parameter("away_color", team_colors[1])
	tm.set_shader_parameter("grass_tex", load("res://assets/textures/grass/Grass004_1K-JPG_Color.jpg"))
	tm.set_shader_parameter("grass_nrm", load("res://assets/textures/grass/Grass004_1K-JPG_NormalGL.jpg"))
	turf.material_override = tm
	turf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # flat ground never casts
	root.add_child(turf)
	_yard_numbers(root, w, L)
	_end_zone_names(root, w, L, ez, team_colors)
	_midfield_emblem(root, w, L)
	for y in [0.0, L, -ez, L + ez]:
		for x in [0.0, w]:
			_pylon(root, Vector3(x, 0, -y))
	_goalpost(root, field, -ez, 1.0)
	_goalpost(root, field, field.posts_y(), -1.0)

static func _flat_label(root: Node3D, text: String, at: Vector3, yaw: float, size: int, px: float, c: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = Mats.number_font()
	l.font_size = size
	l.pixel_size = px
	l.outline_size = 0
	l.modulate = c
	l.shaded = true
	l.double_sided = false
	l.position = at
	l.rotation = Vector3(-PI / 2.0, yaw, 0)
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(l)
	return l

## Numbers every 10 yards, distance to the nearest goal, readable from each sideline.
static func _yard_numbers(root: Node3D, w: float, L: float) -> void:
	var inset := clampf(w * 0.17, 5.0, 9.0)
	var px := 0.0115 * clampf(w / 53.33, 0.7, 1.0)
	for yd in range(10, int(L), 10):
		var num := mini(yd, int(L) - yd)
		var y := float(yd)
		var t := str(num)
		_flat_label(root, t, Vector3(inset, 0.012, -y), -PI / 2.0, 220, px, Color(0.96, 0.96, 0.94, 0.95)).name = "YardNum%dL" % yd
		_flat_label(root, t, Vector3(w - inset, 0.012, -y), PI / 2.0, 220, px, Color(0.96, 0.96, 0.94, 0.95)).name = "YardNum%dR" % yd

static func _end_zone_names(root: Node3D, w: float, L: float, ez: float, team_colors: Array) -> void:
	var px := 0.03 * clampf(w / 53.33, 0.55, 1.0) * clampf(ez / 10.0, 0.8, 1.0)
	for i in 2:
		var y := -ez * 0.5 if i == 0 else L + ez * 0.5
		var l := _flat_label(root, TEAM_NAMES[i], Vector3(w / 2.0, 0.014, -y), 0.0 if i == 1 else PI, 200, px, Color(0.97, 0.97, 0.97, 0.92))
		l.outline_size = 36
		l.outline_modulate = (team_colors[i] as Color).darkened(0.5)
		l.name = "EndZoneName%d" % i

## #89/#93: the view is offense-relative (the offense always attacks -z), so the end
## zone behind the offense must show the end that offense defends this period.
## `behind` = Match.defended_end(offense): 0 = HELIOS paint, 1 = NEBULA paint.
## Change-driven: call only when it changes.
static func orient_ends(root: Node3D, behind: int, team_colors: Array) -> void:
	var turf := root.get_node_or_null("Turf") as GeometryInstance3D
	if turf != null:
		var tm := turf.material_override as ShaderMaterial
		tm.set_shader_parameter("home_color", team_colors[behind])
		tm.set_shader_parameter("away_color", team_colors[1 - behind])
	for i in 2:
		var l := root.get_node_or_null("EndZoneName%d" % i) as Label3D
		if l == null:
			continue
		var end := behind if i == 0 else 1 - behind
		l.text = TEAM_NAMES[end]
		l.outline_modulate = (team_colors[end] as Color).darkened(0.5)

static func _midfield_emblem(root: Node3D, w: float, L: float) -> void:
	var mi := MeshInstance3D.new()
	mi.name = "MidfieldEmblem"
	var q := QuadMesh.new()
	var s := clampf(w * 0.26, 8.0, 14.0)
	q.size = Vector2(s, s)
	q.orientation = PlaneMesh.FACE_Y
	mi.mesh = q
	mi.material_override = Mats.shader("res://src/game/art/emblem.gdshader")
	mi.position = Vector3(w / 2.0, 0.011, -L / 2.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)

static func _pylon(root: Node3D, at: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(0.18, 0.5, 0.18)
	mi.mesh = b
	mi.material_override = Mats.emissive(Color(1.0, 0.42, 0.08), 0.6)
	mi.position = at + Vector3(0, 0.25, 0)
	mi.name = "Pylon"
	root.add_child(mi)

## Slingshot goalpost on an end line; `dir` is the world z sign pointing away from the field.
## Goalpost0 stands behind the offense (z > 0), Goalpost1 at the end it attacks.
## #673: the node sits on the end line, the plane Field.posts_y() judges kicks on. The crossbar
## and uprights stand in that plane; the base is behind the end line and the neck reaches
## forward (toward the field, -dir) over it, as on a real field.
static func _goalpost(root: Node3D, field, y: float, dir: float) -> void:
	var gp := Goalpost.new()
	gp.name = "Goalpost0" if dir > 0.0 else "Goalpost1"
	gp.outward = dir   # #272: hides while the camera is past it looking at the field
	gp.position = Vector3(field.width / 2.0, 0, -y)
	root.add_child(gp)
	var mat := Mats.glossy(Color(1.0, 0.86, 0.2))
	var span: float = field.upright_span()
	var up_h := 9.0
	var bar_h := T.CROSSBAR_HEIGHT
	var back := dir * BASE_BACK
	_rod(gp, Vector3(0, bar_h * 0.5, back), 0.2, bar_h, Vector3.ZERO, mat)          # gooseneck base
	_rod(gp, Vector3(0, bar_h, back * 0.5), 0.14, BASE_BACK, Vector3(PI / 2, 0, 0), mat) # neck to crossbar
	_rod(gp, Vector3(0, bar_h, 0), 0.1, span, Vector3(0, 0, PI / 2), mat).name = "Crossbar"
	for sx in [-0.5, 0.5]:
		_rod(gp, Vector3(span * sx, bar_h + up_h * 0.5, 0), 0.08, up_h, Vector3.ZERO, mat).name = "Upright%s" % ("L" if sx < 0.0 else "R")
		var flag := MeshInstance3D.new()
		var fb := BoxMesh.new()
		fb.size = Vector3(0.05, 0.9, 0.25)
		flag.mesh = fb
		flag.material_override = Mats.emissive(Color(1.0, 0.42, 0.08), 0.8)
		flag.position = Vector3(span * sx, bar_h + up_h - 0.2, 0)
		gp.add_child(flag)
	var pad := MeshInstance3D.new()
	var pc := CylinderMesh.new()
	pc.top_radius = 0.34
	pc.bottom_radius = 0.34
	pc.height = 2.0
	pad.mesh = pc
	pad.material_override = Mats.cloth(Color(0.1, 0.12, 0.2))
	pad.position = Vector3(0, 1.0, back)
	gp.add_child(pad)

static func _rod(parent: Node3D, at: Vector3, r: float, h: float, rot: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 10
	mi.mesh = c
	mi.material_override = mat
	mi.position = at
	mi.rotation = rot
	parent.add_child(mi)
	return mi
