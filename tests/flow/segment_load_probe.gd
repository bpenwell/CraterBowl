extends SceneTree
## Child process for tests/test_flow_segments.gd so an expected parse error stays in its log.

const FlowSegments := preload("res://tests/flow/segments.gd")

class FlowProbe:
	var main := {}
	var ok := true

	func check(condition: bool, message: String) -> void:
		if not condition:
			print("FLOW FAIL " + message)
			ok = false

func _initialize() -> void:
	var directory := OS.get_cmdline_user_args()[0]
	var flow := FlowProbe.new()
	FlowSegments.append(flow, [], directory)
	quit(0 if flow.ok else 1)
