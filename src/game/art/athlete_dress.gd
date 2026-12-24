extends RefCounted
## What an athlete view wears (player.gd): skin and uniform colors, pads, the open helmet and the
## opponent uniform, jersey numbers, the blob shadow and the cosmetic look, plus the taunt bubble
## and FAIR CATCH label built on first use. View-only. Static: the nodes stay on the view, where
## main.gd, coin_toss.gd and the tests reach them. Moved out of player.gd (#405).

const Cos := preload("res://src/sim/cosmetics.gd")
const Mats := preload("res://src/game/art/materials.gd")
const CharacterArt := preload("res://src/game/art/character_art.gd")
const Uniforms := preload("res://src/game/art/football_uniforms.gd")
const RC := preload("res://src/game/render_cache.gd")
const BoneFollow := preload("res://src/game/art/bone_follow.gd")

const SKIN_TONES := [Color(0.98, 0.80, 0.66), Color(0.87, 0.65, 0.48), Color(0.72, 0.50, 0.34),
	Color(0.55, 0.36, 0.23), Color(0.40, 0.26, 0.17), Color(0.30, 0.20, 0.13)]

## Skin and uniform colors, the trim material, the chest, Head and hand_r attachments and the open
## helmet on the Head. Returns the chest holder for gear(). Runs before the pose modifiers join
## the skeleton, so they stay after the bone attachments in child order.
static func uniform(v, skel: Skeleton3D) -> Node3D:
	CharacterArt.dress_mesh(v.mesh_i)
	v._skin_color = SKIN_TONES[(v.athlete.id * 7 + v.athlete.team * 3) % SKIN_TONES.size()]
	if v.mesh_i:
		_set_uniform(v, "jersey", v.color)
		_set_uniform(v, "pants", v.pants_color)
		_set_uniform(v, "sock", v.color.darkened(0.3))
		_set_uniform(v, "skin", v._skin_color)
	v.trim_mat = Mats.cloth(Color.WHITE)
	var chest := _attach(v, skel, "spine_03")
	var head_bone := bone(v, skel, "Head")
	v.hand_r = _attach(v, skel, "hand_r")
	v._open_helmet = Uniforms.open_helmet(head_bone)   # a child of the Head attachment, not the skeleton
	return chest

## Pads and neck roll on the chest, the opponent uniform, jersey numbers front and back, the blob shadow.
static func gear(v, chest: Node3D) -> void:
	var open_gear := Node3D.new()
	v._open_gear = open_gear
	chest.add_child(open_gear)
	var pads := _part(open_gear, RC.sphere(0.5, 1.0), Mats.cloth(v.color), Vector3(0, 0.1, -0.01))
	pads.scale = Vector3(0.46, 0.15, 0.27)
	_part(open_gear, RC.cylinder(0.085, 0.05), v.trim_mat, Vector3(0, 0.2, 0.0))
	v._opponent_mesh = Uniforms.opponent_mesh(v.mesh_i)
	v.number_front = _number_label(chest, 0.205)
	v.number_back = _number_label(chest, -0.205)
	v.set_opponent(v.is_opponent)
	v._shadow = _blob_shadow()
	v.add_child(v._shadow)

static func _set_uniform(v, n: String, value) -> void:
	if v.mesh_i and v.mesh_i.material_override is ShaderMaterial:
		(v.mesh_i.material_override as ShaderMaterial).set_shader_parameter(n, value)

## Gear sized in yards: a child of the bone that undoes the model scale.
static func _attach(v, skel: Skeleton3D, bone_name: String) -> Node3D:
	var ba := bone(v, skel, bone_name)
	if not ba is BoneFollow:
		return ba
	var holder := Node3D.new()
	holder.scale = Vector3.ONE / v.MODEL_SCALE
	ba.add_child(holder)
	return holder

## A node that follows `bone_name`, in the rig's own (bone-space) units.
static func bone(v, skel: Skeleton3D, bone_name: String) -> Node3D:
	if skel == null or skel.find_bone(bone_name) < 0:
		var n := Node3D.new()
		n.position.y = {"Head": 1.7, "spine_03": 1.35, "hand_r": 1.0}.get(bone_name, 1.0)
		v.body.add_child(n)
		return n
	var ba := BoneFollow.new(skel, bone_name)
	skel.add_child(ba)
	return ba

static func _part(parent: Node3D, mesh: Mesh, mat: Material, at: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = at
	# Small gear sits inside the body's shadow; each caster is redrawn once per shadow
	# split, so only the body (and the helmet, set below) cast. docs/optimization/README.md
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

static func _blob_shadow() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "BlobShadow"
	mi.mesh = RC.ground_quad(Vector2(1.3, 1.3))
	mi.material_override = Mats.blob_shadow()
	mi.position.y = 0.02
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

static func _number_label(parent: Node3D, z: float) -> Label3D:
	var l := Label3D.new()
	l.font_size = 72
	l.outline_size = 14
	l.pixel_size = 0.0034
	l.font = Mats.number_font()
	l.position = Vector3(0, -0.08, z)
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if z < 0.0:
		l.rotation.y = PI
	parent.add_child(l)
	return l

static func set_opponent(v, opponent: bool) -> void:
	v.is_opponent = opponent
	v.mesh_i.visible = not opponent
	v._open_gear.visible = not opponent
	v._open_helmet.visible = not opponent
	v._opponent_mesh.visible = opponent

## Apply a (sanitized) look. Purely visual.
static func apply_look(v, lk: Dictionary) -> void:
	v.look = Cos.sanitize_look(lk)
	v.trim_color = Cos.color_of("trim", v.look["trim"])
	v.trim_mat.albedo_color = v.trim_color
	if v.mesh_i:
		_set_uniform(v, "trim", v.trim_color)
	var hc: Color = Cos.color_of("helmet", v.look["helmet"])
	var helmet_stripe := Mats.metal(hc) if v.look["helmet"] == "chrome" else Mats.glossy(hc)
	Uniforms.recolor(v._open_helmet, v.color, v._skin_color, v.trim_mat, helmet_stripe)
	Uniforms.recolor(v._opponent_mesh, v.color, v._skin_color, v.trim_mat, helmet_stripe)
	v.number_text = str(int(v.look["number"]))
	for l in [v.number_front, v.number_back]:
		l.text = v.number_text
		l.modulate = v.trim_color
		l.outline_modulate = v.color.darkened(0.55) if v.trim_color.get_luminance() > 0.5 else Color(0.95, 0.95, 0.95)

## The taunt's speech bubble overhead (player.gd emote), built on the first taunt.
static func taunt_bubble(v) -> Label3D:
	var bubble := Label3D.new()
	bubble.name = "TauntBubble"
	bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	bubble.no_depth_test = true
	bubble.fixed_size = false
	bubble.pixel_size = 0.0032
	bubble.font_size = 64
	bubble.outline_size = 16
	bubble.modulate = Color(1.0, 0.9, 0.35)
	bubble.position = Vector3(0, 2.4, 0)
	v.add_child(bubble)
	return bubble

## Fair-catch signal (#189): a raised arm (player.gd) plus a label everyone can read, while the
## kick is in the air. Change-driven: called only when the signal flips.
static func show_fair_catch(v, on: bool) -> void:
	v.fair_catch_shown = on
	if on and v.fair_catch_label == null:
		var label := Label3D.new()
		label.name = "FairCatchSignal"
		label.text = "FAIR CATCH"
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.pixel_size = 0.0032
		label.font_size = 64
		label.outline_size = 16
		label.modulate = Color(1.0, 1.0, 1.0)
		label.outline_modulate = Color(0.05, 0.05, 0.1)
		label.position = Vector3(0, 2.7, 0)
		v.fair_catch_label = label
		v.add_child(label)
	if v.fair_catch_label:
		v.fair_catch_label.visible = on
