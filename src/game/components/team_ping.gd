extends "res://src/game/component.gd"
## Team pings (#862): the Ping key (B; RB + Back on a pad) marks the spot at the centre of the
## screen, or the athlete standing on it, for the sender's team for a few seconds. The host checks
## the sender and the target, cools each sender down and relays only to that team (the packets
## are src/net/ping_net.gd). Each sender has one marker; a new ping moves it.

const RenderCache := preload("res://src/game/render_cache.gd")
const ArtMats := preload("res://src/game/art/materials.gd")

const COOLDOWN_MS := 1000
const SHOW_SECONDS := 3.0
const SNAP_RADIUS := 2.0   # yd: a ping this close to an athlete marks the athlete, and follows them
const COLOR := Color(0.68, 0.95, 1.0)   # the team callout's colour (quick_chat.gd)

var pings := {}        # sender athlete -> {"target": athlete or -1, "spot": Vector2, "left": s}
var _markers := {}     # sender athlete -> Node3D, reused (never freed mid-match: headless_mesh_guard.gd)
var _last_send := {}   # host: sender athlete -> ms of their last accepted ping
var _ring_mat: ShaderMaterial
var _cone_mat := StandardMaterial3D.new()

func _ready() -> void:
	_ring_mat = ArtMats.shader("res://src/game/art/ring.gdshader")
	_ring_mat.set_shader_parameter("color", Color(COLOR, 0.95))
	_ring_mat.set_shader_parameter("dashes", 0.0)
	_cone_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_cone_mat.albedo_color = COLOR
	_cone_mat.fixed_size = true   # the same size on screen at any range: a ping is for across the field
	_cone_mat.no_depth_test = true
	_cone_mat.render_priority = 2

func attach(session) -> void:
	session.team_ping.requested.connect(relay)
	session.team_ping.received.connect(receive)

func on_configure() -> void:
	_last_send.clear()
	pings.clear()
	for m in _markers.values():
		m.hide()

## The Ping key: aim with the camera, as the screen centre (the passer's crosshair) shows.
func ping_here() -> bool:
	if ctx.in_lobby() or ctx.replay_active or ctx.taunt_wheel.open or ctx.camera == null:
		return false
	var spot := look_spot(ctx.camera)
	var target := athlete_at(spot)
	if ctx.is_client():
		ctx.net.team_ping.send(target, spot)
		return true
	return relay(ctx.controlled_id, target, spot)

## Where the screen centre meets the turf, kept on the playable field (a look above the horizon
## reaches the far edge).
func look_spot(camera: Camera3D) -> Vector2:
	var centre := camera.get_viewport().get_visible_rect().size * 0.5
	var from := camera.project_ray_origin(centre)
	var dir := camera.project_ray_normal(centre)
	var hit := from + dir * (-from.y / dir.y if dir.y < -0.01 else 200.0)
	return ctx.field.clamp_playable(Vector2(hit.x, -hit.z))

## The athlete nearest `spot` within SNAP_RADIUS, else -1 (the spot itself).
func athlete_at(spot: Vector2) -> int:
	var best := -1
	var best_d := SNAP_RADIUS
	for a in ctx.world.athletes:
		var d: float = a.position.distance_to(spot)
		if d < best_d:
			best = a.id
			best_d = d
	return best

## Host (or offline): check the sender and target, cool down, deliver to the sender's team.
## An athlete target travels with the athlete's position, so a receiver can fall back on it.
func relay(sender_id: int, target: int, spot: Vector2) -> bool:
	var sender = ctx.world.get_athlete(sender_id)
	if sender == null or ctx.in_lobby() or ctx.series.is_final():
		return false
	if target >= 0:
		var marked = ctx.world.get_athlete(target)
		if marked == null:
			return false
		spot = marked.position
	elif not (spot.is_finite() and ctx.field.clamp_playable(spot) == spot):
		return false
	target = maxi(target, -1)
	var now := Time.get_ticks_msec()
	if now - int(_last_send.get(sender_id, -COOLDOWN_MS)) < COOLDOWN_MS:
		return false
	_last_send[sender_id] = now
	if ctx.is_server():
		for peer in ctx.net.peer_athlete:
			var teammate = ctx.world.get_athlete(ctx.net.peer_athlete[peer])
			if teammate != null and teammate.team == sender.team:
				ctx.net.team_ping.send_to(peer, sender_id, target, spot)
	var local = ctx.world.get_athlete(ctx.my_id)
	if local != null and local.team == sender.team:
		receive(sender_id, target, spot)
	return true

func receive(sender_id: int, target: int, spot: Vector2) -> void:
	if ctx.in_lobby() or ctx.replay_active or not spot.is_finite():
		return
	if target >= ctx.views.size():
		target = -1
	pings[sender_id] = {"target": target, "spot": spot, "left": SHOW_SECONDS}
	var m := _marker(sender_id)
	(m.get_node("Name") as Label3D).text = ctx.owner_name(sender_id)
	_place(m, pings[sender_id])
	m.show()

func on_frame(delta: float) -> void:
	for sender_id in pings.keys():
		var p: Dictionary = pings[sender_id]
		p["left"] -= delta
		if p["left"] <= 0.0 or ctx.in_lobby() or ctx.replay_active:
			pings.erase(sender_id)
			_markers[sender_id].hide()
		else:
			_place(_markers[sender_id], p)

func _place(m: Node3D, p: Dictionary) -> void:
	var at := Vector3(p["spot"].x, 0.0, -p["spot"].y)
	if p["target"] >= 0:
		var g: Vector3 = ctx.views[p["target"]].global_position
		at = Vector3(g.x, 0.0, g.z)
	m.position = at

## Ring on the turf, a cone pointing down at it and the sender's name above. The cone and the name
## keep their screen size (fixed_size: their units are screen heights at 1 m), the ring is on the turf.
func _marker(sender_id: int) -> Node3D:
	if _markers.has(sender_id):
		return _markers[sender_id]
	var m := Node3D.new()
	m.name = "Ping%d" % sender_id
	var ring := MeshInstance3D.new()
	ring.mesh = RenderCache.ground_quad(Vector2(2.6, 2.6))
	ring.material_override = _ring_mat
	ring.position.y = 0.04
	var cone := MeshInstance3D.new()
	cone.mesh = RenderCache.cone(0.02, 0.0, 0.04)
	cone.material_override = _cone_mat
	cone.position.y = 3.3   # above an athlete's name tag (nameplates.gd TAG_HEIGHT)
	var label := Label3D.new()
	label.name = "Name"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.fixed_size = true
	label.pixel_size = 0.0007
	label.font = ArtMats.ui_font(700)
	label.font_size = 64
	label.outline_size = 14
	label.modulate = COLOR
	label.outline_modulate = Color(0.02, 0.04, 0.09, 0.92)
	label.render_priority = 2
	label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	label.offset = Vector2(0.0, 40.0)   # just above the cone (+y is up)
	label.position.y = cone.position.y
	for n in [ring, cone, label]:
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.add_child(n)
	add_child(m)
	_markers[sender_id] = m
	return m
