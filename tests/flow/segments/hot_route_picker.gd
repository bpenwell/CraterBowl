extends "res://tests/flow/segment.gd"
## #731: the QB's hot-route prompt tracks the play picker through real H and Q presses.

func setup() -> void:
	main.configure(3)
	main.series.start(0, 30.0)
	main.set_controlled(main.my_id)

func steps() -> Array:
	return [[10, _select_receiver], [20, _close_picker], [30, _open_picker], [40, _check_reopened]]

func _select_receiver() -> void:
	_check_clear("the default prompt clears the play picker")
	flow._key(KEY_H)
	check(main.hot_route.target_id == main.world.receivers_in_order()[0].id, "H selects the left receiver with the picker open")

func _close_picker() -> void:
	_check_clear("the selected receiver instructions clear the play picker")
	flow._key(KEY_Q)

func _open_picker() -> void:
	var pill: Control = main.hot_route.pill
	check(not main.pres.overlay.picker.visible and pill.visible, "Q closes the picker while keeping the prompt")
	check(is_equal_approx(pill.get_global_rect().get_center().x, main.get_viewport().get_visible_rect().get_center().x),
		"the prompt returns to the top center")
	flow._key(KEY_Q)

func _check_reopened() -> void:
	_check_clear("reopening the picker moves the same prompt clear")

func _check_clear(description: String) -> void:
	var pill: Control = main.hot_route.pill
	var picker: Control = main.pres.overlay.picker
	var bounds := pill.get_global_rect()
	check(picker.visible and pill.visible and main.get_viewport().get_visible_rect().encloses(bounds)
		and not bounds.intersects(picker.get_global_rect()), description)
