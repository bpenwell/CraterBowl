extends "res://src/game/component.gd"
## Live lines use the current drive. Replay uses only the field position saved with the play.

var _was_replaying := false

func _ready() -> void:
	on_render()

func on_render() -> void:
	if ctx.replay_active:
		return
	var downs = ctx.series.downs
	ctx.los_marker.position = Vector3(ctx.field.width * 0.5, 0.03, -downs.los)
	ctx.los_marker.show()
	ctx.fd_marker.position = Vector3(ctx.field.width * 0.5, 0.03, -downs.first_down_y)
	ctx.fd_marker.visible = not downs.is_goal_to_go()

func on_frame(_delta: float) -> void:
	if ctx.replay_active:
		var los := recorded_los(ctx.replay)
		ctx.los_marker.visible = is_finite(los)
		if ctx.los_marker.visible:
			ctx.los_marker.position = Vector3(ctx.field.width * 0.5, 0.03, -los)
		ctx.fd_marker.hide()
	elif _was_replaying:
		on_render()
	_was_replaying = ctx.replay_active

static func recorded_los(replay) -> float:
	if replay.plays.is_empty() or replay.frames.is_empty():
		return INF
	var play: Dictionary = replay.plays[replay.current_play()]
	if replay.time < play.get("start", INF) or replay.time > play.get("end", -INF):
		return INF
	var los = play.get("los", INF)
	return float(los) if los is float or los is int else INF
