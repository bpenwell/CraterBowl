extends "res://src/game/component.gd"
## Athlete roster names on the field (#504). The overlay stays below the match HUD.

const Layout := preload("res://src/game/nameplate_layout.gd")
const CueLayout := preload("res://src/game/contact_cue_layout.gd")
const ThemeColors := preload("res://src/ui/ui_theme.gd")
const FONT := preload("res://assets/fonts/BarlowSemiCondensed-SemiBold-UI.ttf")
const TAG_HEIGHT := 2.65
const NAME_REFRESH := 0.1

var _layer := CanvasLayer.new()
var _labels: Array[Label] = []
var _placed: Array[Rect2] = []
var _placed_count := 0
var _refresh_left := 0.0
var _highlighted := -1

func _ready() -> void:
	name = "AthleteNameplates"
	_layer.name = "Overlay"
	_layer.layer = 0
	_layer.hide()
	add_child(_layer)
	# Main updates the camera after its component frame hooks.
	process_priority = 1

func on_configure() -> void:
	for tag in _labels:
		tag.hide()
	while _labels.size() < ctx.views.size():
		var tag := Label.new()
		tag.name = "Name%d" % _labels.size()
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag.add_theme_font_override("font", FONT)
		tag.add_theme_font_size_override("font_size", 16)
		tag.add_theme_font_size_override("outline_size", int(Layout.OUTLINE))
		tag.add_theme_color_override("font_outline_color", ThemeColors.SPACE)
		tag.hide()
		_layer.add_child(tag)
		_labels.append(tag)
	_refresh_left = 0.0

func _process(delta: float) -> void:
	var viewport := get_viewport()
	var camera := viewport.get_camera_3d()
	var show_tags: bool = camera != null and ctx.world != null and not ctx.in_lobby() \
		and not ctx.in_drill() and not ctx.replay_active and not ctx.series.is_final()
	_layer.visible = show_tags
	if not show_tags:
		_refresh_left = 0.0
		return
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_refresh_left = NAME_REFRESH
		_refresh_names()
	_highlight_controlled()
	var views: Array = ctx.views
	var carrier_id: int = ctx.world.ball.holder_id
	var carrier := Rect2()
	if carrier_id >= 0 and carrier_id < views.size() and views[carrier_id].is_visible_in_tree():
		carrier = Layout.carrier_rect(camera, _feet(views[carrier_id]))
	var screen := viewport.get_visible_rect()
	_reserve_line_feedback(camera, screen)
	if _highlighted >= 0 and _highlighted < views.size():
		_place(_labels[_highlighted], views[_highlighted], camera, carrier, screen)
	for i in views.size():
		if i != _highlighted:
			_place(_labels[i], views[i], camera, carrier, screen)

func _reserve_line_feedback(camera: Camera3D, screen: Rect2) -> void:
	var cues: Array = ctx.contact_cues
	var bars: Array = ctx.leverage_bars
	var capacity := _labels.size() + cues.size() + bars.size()
	if _placed.size() < capacity:
		_placed.resize(capacity)
	_placed_count = 0
	_reserve_billboards(cues, camera, screen)
	_reserve_billboards(bars, camera, screen)

func _reserve_billboards(items: Array, camera: Camera3D, screen: Rect2) -> void:
	for billboard: VisualInstance3D in items:
		if not billboard.is_visible_in_tree() or camera.is_position_behind(billboard.global_position):
			continue
		var bounds := CueLayout.screen_bounds(billboard, camera)
		if bounds.has_area() and screen.intersects(bounds):
			_placed[_placed_count] = bounds
			_placed_count += 1

func _refresh_names() -> void:
	for i in ctx.views.size():
		var tag := _labels[i]
		var display: String = ctx.owner_name(i)
		if tag.text != display:
			tag.text = display
			tag.reset_size()

func _highlight_controlled() -> void:
	var controlled: int = ctx.controlled_id
	if controlled == _highlighted:
		return
	if _highlighted >= 0 and _highlighted < _labels.size():
		_labels[_highlighted].remove_theme_color_override("font_color")
	if controlled >= 0 and controlled < _labels.size():
		_labels[controlled].add_theme_color_override("font_color", ThemeColors.GOLD)
	_highlighted = controlled

func _place(tag: Label, view, camera: Camera3D, carrier: Rect2, screen: Rect2) -> void:
	if view.athlete == null or not view.is_visible_in_tree() or not ctx.shows_name(view.athlete.id):
		tag.hide()
		return
	var anchor := _feet(view) + Vector3.UP * TAG_HEIGHT
	var alpha := Layout.alpha_at(anchor.distance_to(camera.global_position))
	if alpha <= 0.0 or camera.is_position_behind(anchor):
		tag.hide()
		return
	var bounds := Layout.tag_rect(camera.unproject_position(anchor), tag.size)
	if not Layout.can_show(bounds, carrier, screen):
		tag.hide()
		return
	bounds = Layout.clear_placed(bounds, _placed, _placed_count)
	tag.visible = Layout.can_show(bounds, carrier, screen)
	if not tag.visible:
		return
	_placed[_placed_count] = bounds.grow(Layout.OUTLINE)
	_placed_count += 1
	if tag.position != bounds.position:
		tag.position = bounds.position
	if not is_equal_approx(tag.modulate.a, alpha):
		tag.modulate.a = alpha

static func _feet(view) -> Vector3:
	return view.ground_position() + Vector3.UP * view.jump_pose.lift()
