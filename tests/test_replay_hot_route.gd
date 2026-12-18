extends "res://tests/test_case.gd"
## #729: a replay cut reaches the live prompt even when physics rendering is paused.

const Athlete := preload("res://src/sim/athlete.gd")
const HotRoute := preload("res://src/game/components/hot_route.gd")
const World := preload("res://src/sim/world.gd")

class TestContext extends RefCounted:
	var world = World.new()
	var my_id := -1
	var replay_active := false

	func in_lobby() -> bool:
		return false

	func play_picker_rect() -> Rect2:
		return Rect2()

	func awaiting_snap() -> bool:
		return world.phase == World.Phase.PRESNAP

func test_replay_cut_updates_the_hot_route_pill() -> void:
	var ctx := TestContext.new()
	ctx.my_id = ctx.world.add_athlete(0, Athlete.Role.QB, Vector2.ZERO).id
	ctx.world.setup_formation(30.0)
	ctx.world.call_play("Mesh")
	var hot := HotRoute.new()
	hot.ctx = ctx
	hot._ready()
	hot.on_render()
	var prompt := hot.label.text
	assert_true(hot.pill.visible and not prompt.is_empty(), "the live QB has a suggestion")
	ctx.replay_active = true
	hot.on_frame(0.0)
	assert_true(not hot.pill.visible, "entry hides it without a live physics render")
	ctx.replay_active = false
	hot.on_frame(0.0)
	assert_true(hot.pill.visible and hot.label.text == prompt, "exit restores the live suggestion")
	hot.free()
