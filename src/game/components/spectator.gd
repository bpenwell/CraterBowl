extends "res://src/game/component.gd"
## Watching a private match by invite code (#868). A client that joined with the Online screen's
## WATCH button (or `--join=CODE --watch`) never takes a seat: the host admits it as a viewer
## (src/net/spectators.gd, #867), it waits on the lobby screen, then follows the host's snapshots
## from this broadcast camera with the scorebug's clock and score. Esc -> Leave match exits.
## main.gd asks main.spectating() to skip what belongs to a seated player (prediction, aim, keys,
## prompts, the play-call menu, the controlled ring), and ctx.my_id / ctx.controlled_id read -1,
## so components treat a spectator as having no athlete. #869's camera controls gate on
## ctx.spectating().

const UITheme := preload("res://src/ui/ui_theme.gd")
const Controls := preload("res://src/ui/controls.gd")
const LOBBY_LINE := "SPECTATING. The broadcast starts when every player is ready."
const EASE := 4.0   # 1/s, the replay cameras' easing (main._replay_camera)

var requested := false   # joined with Watch: this client never takes a seat (main._join_game)
var tag: Label           # "SPECTATING" over the live view
var _cut := true         # the next camera frame cuts instead of easing

func _ready() -> void:
	var layer := CanvasLayer.new()
	layer.name = "SpectatorTag"
	layer.layer = 50   # over the field, under Players of the Game (60) and the Esc menu (90)
	tag = UITheme.heading("", 22, UITheme.CYAN)
	tag.position = Vector2(24, 20)
	tag.visible = false
	layer.add_child(tag)
	add_child(layer)

func on_configure() -> void:
	_cut = true

func on_frame(_delta: float) -> void:
	var live: bool = ctx.spectating() and not ctx.in_lobby() and not ctx.replay_active and not ctx.postgame_active
	tag.visible = live
	if live:
		tag.text = "SPECTATING  ·  %s MENU" % ("START" if Controls.using_pad() else "ESC")
	if ctx.replay_active:
		_cut = true   # TV-style cut back to the live view after a replay

## main._process: the live broadcast view, high on the near sideline and panning with the ball.
func place_camera(delta: float) -> void:
	var pose := broadcast_pose(ctx.world.ball.position)
	var cam: Camera3D = ctx.camera
	var k := 1.0 if _cut else 1.0 - exp(-EASE * delta)
	_cut = false
	cam.global_position = cam.global_position.lerp(pose[0], k)
	cam.look_at(pose[1])
	cam.fov = lerpf(cam.fov, pose[2], k)

## [position, look-at target, fov] for a ball at sim `ball` (x, y, height). The replay's
## Broadcast angle (main.replay_camera_pose) is the same idea zoomed in on a play already known;
## live, the camera sits further back and wider so the formation and the throw both stay in shot.
static func broadcast_pose(ball: Vector3) -> Array:
	var t := Vector3(ball.x, maxf(ball.z, 0.5), -ball.y)
	return [Vector3(-14.0, 12.0, t.z + 3.0), t, 40.0]
