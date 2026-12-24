extends "res://src/game/component.gd"
## Watching a private match by invite code (#868). A client that joined with the Online screen's
## WATCH button (or `--join=CODE --watch`) never takes a seat: the host admits it as a viewer
## (src/net/spectators.gd, #867), it waits on the lobby screen, then follows the host's snapshots
## from this broadcast camera with the scorebug's clock and score. Esc -> Leave match exits.
## main.gd asks main.spectating() to skip what belongs to a seated player (prediction, aim, keys,
## prompts, the play-call menu, the controlled ring), and ctx.my_id / ctx.controlled_id read -1,
## so components treat a spectator as having no athlete.
## Camera controls (#869): Q / E follow the previous / next athlete, F the offense's quarterback,
## Space goes back to the broadcast (pad X / Y / B / A, the same keys through Launch).

const UITheme := preload("res://src/ui/ui_theme.gd")
const Controls := preload("res://src/ui/controls.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const LOBBY_LINE := "SPECTATING. The broadcast starts when every player is ready."
const EASE := 4.0   # 1/s, the replay cameras' easing (main._replay_camera)
const FOLLOW_EASE := 10.0   # 1/s, a seated player's follow camera (main._update_camera)
const FOLLOW_OFFSET := Vector3(0.0, 6.0, 9.0)   # main.FOLLOW_CAM_OFFSET at 1.0x zoom
const FOLLOW_FOV := 65.0   # the follow camera's FOV outside the QB's aim-zoom
const TELEPORT := 12.0   # m: a followed athlete this far from the camera's spot jumped (main._update_camera)

## What the camera shows: the broadcast, the athlete picked with Q / E, or whoever is the offense's QB.
enum View { BROADCAST, ATHLETE, QB }

var requested := false   # joined with Watch: this client never takes a seat (main._join_game)
var tag: Label           # "SPECTATING" over the live view, with the camera keys
var view := View.BROADCAST
var follow_id := -1      # View.ATHLETE: the athlete picked
var _shown := -1         # the athlete on screen last frame (-1 = the broadcast): a new one cuts
var _cut := true         # the next camera frame cuts instead of easing
var _text_in := 0.0      # seconds until the tag's text is rebuilt (10 Hz)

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

func on_frame(delta: float) -> void:
	var live: bool = ctx.spectating() and not ctx.in_lobby() and not ctx.replay_active and not ctx.postgame_active
	tag.visible = live
	_text_in -= delta
	if live and _text_in <= 0.0:
		_text_in = 0.1   # names and the device in the hints rarely change: 10 Hz, not every frame
		tag.text = tag_text()
	if ctx.replay_active:
		_cut = true   # TV-style cut back to the live view after a replay

## main._unhandled_key_input hands a spectator's keys here outside replays (V opens one first).
## A pad presses the same default keys through Launch: X is Q, Y is E (H outside live play, #662),
## B is F, A is Space. Always true: a spectator has no athlete, so no key of theirs may reach a
## seated player's jobs (coin_toss.key() returns whether it owns the keys the same way).
func key(code: int) -> bool:
	match code:
		KEY_Q, KEY_E, KEY_H:
			cycle(-1 if code == KEY_Q else 1)
		KEY_F:
			view = View.QB
		KEY_SPACE:
			view = View.BROADCAST
	_text_in = 0.0   # the tag names the new view next frame
	return true

## Follow the next (+1) or previous (-1) athlete by id (team 0, then team 1), counting from the
## one on screen; from the broadcast, the first or the last. It wraps around.
func cycle(step: int) -> void:
	var n: int = ctx.world.athletes.size()
	var a = subject()
	follow_id = posmod(a.id + step, n) if a != null else (0 if step > 0 else n - 1)
	view = View.ATHLETE

## The athlete the camera follows, null for the broadcast. A picked athlete stays picked through
## new plays and possession changes (ids don't change during a match); one who is gone (a smaller
## match after a rematch) drops the view back to the broadcast. The QB view asks each frame who
## lines up at QB for the offense, so a change of possession moves it to the other team's QB, and
## it shows the broadcast while nobody does (a mode without a QB).
func subject():
	var w = ctx.world
	if view == View.QB:
		return w.find_role(w.offense_team, Athlete.Role.QB)
	if view == View.ATHLETE and w.get_athlete(follow_id) == null:
		view = View.BROADCAST
	return w.get_athlete(follow_id) if view == View.ATHLETE else null

func tag_text() -> String:
	var a = subject()
	var on := "BROADCAST"
	if a != null:
		on = "%s%s  %s" % ["QB CAM  ·  " if view == View.QB else "", Athlete.Role.find_key(a.role), ctx.owner_name(a.id).to_upper()]
	return "SPECTATING  ·  %s\n%s/%s ATHLETES  ·  %s QB  ·  %s BROADCAST  ·  %s MENU" % [on,
		Controls.hint("spin_left").to_upper(), Controls.hint("spin_right").to_upper(), Controls.hint("tackle").to_upper(),
		Controls.hint("snap").to_upper(), "START" if Controls.using_pad() else "ESC"]

## main._process: the live view. The broadcast sits high on the near sideline and pans with the
## ball; following an athlete, the camera sits behind the drawn (interpolated) athlete. A new
## subject (a key, or a new QB after a change of possession) cuts instead of panning across the
## field, and so does the followed athlete jumping to the next play's formation.
func place_camera(delta: float) -> void:
	var a = subject()
	var id: int = a.id if a != null else -1
	var pose := broadcast_pose(ctx.world.ball.position) if a == null \
		else follow_pose(ctx.views[id].global_position, a.team != ctx.world.offense_team)
	var cam: Camera3D = ctx.camera
	_cut = _cut or id != _shown or (a != null and cam.global_position.distance_to(pose[0]) > TELEPORT)
	_shown = id
	var k := 1.0 if _cut else 1.0 - exp(-(EASE if a == null else FOLLOW_EASE) * delta)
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

## [position, look-at target, fov] behind an athlete drawn at `at`, framed as a seated player's
## follow camera: on offense it looks the way the offense attacks (-z), on `defense` back at the
## offense, so the snap and the ball stay in front. A change of possession flips it (a cut).
static func follow_pose(at: Vector3, defense := false) -> Array:
	var s := -1.0 if defense else 1.0
	return [at + Vector3(FOLLOW_OFFSET.x, FOLLOW_OFFSET.y, FOLLOW_OFFSET.z * s), at + Vector3(0.0, 1.0, -8.0 * s), FOLLOW_FOV]
