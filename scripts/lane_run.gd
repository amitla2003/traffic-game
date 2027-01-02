extends Node3D
## The game from the start screen to the crash: input, score, combo, camera and the text on screen.

const BEST_FILE := "user://best_score.cfg"
const COMBO_TIME := 4.0
const MAX_COMBO := 5

@export var near_miss_points: float = 50.0
@export var drift_points_per_second: float = 60.0
## A drift shorter than this doesn't count, one longer than long_drift counts twice.
@export var shortest_drift: float = 0.4
@export var long_drift: float = 1.5
@export var smash_points: float = 75.0
@export var pickup_points: float = 100.0
@export var scrape_cost: float = 100.0
@export var trash_cost: float = 50.0
@export var turbo_time: float = 3.0
@export var double_time: float = 10.0
@export var wet_time: float = 1.6
## Seconds to get ready after a pause.
@export var ready_time: float = 1.2
## Pauses when another app or window comes in front.
@export var pause_when_left: bool = true

var score: float = 0.0
var best: int = 0
var combo: int = 1
var running: bool = false
## The start screen is open, with an empty road behind it.
var in_menu: bool = false
var settings := GameSettings.new()

var _ready_left: float = 0.0
var _combo_left: float = 0.0
var _drift_points: float = 0.0
var _double_left: float = 0.0
var _fov: float = 58.0
var _roll: float = 0.0
var _since_crash: float = 0.0
var _shake: float = 0.0
var _touches: Dictionary[int, int] = {}
var _message_tween: Tween

@onready var car: LaneCar = $Car
@onready var road: LaneRoad = $Road
@onready var traffic: LaneTraffic = $Traffic
@onready var drops: LaneDrops = $Drops
@onready var splash: CPUParticles3D = $Car/Splash
@onready var water_drops: WaterDrops = %WaterDrops
@onready var skid_marks: SkidMarks = $SkidMarks
@onready var camera: Camera3D = $Camera
@onready var score_label: Label = %Score
@onready var info_label: Label = %Info
@onready var message_label: Label = %Message
@onready var powers_label: Label = %Powers
@onready var warning_label: Label = %Warning
@onready var hint_label: Label = %Hint
@onready var pause_button: Button = %PauseButton
@onready var screen: CanvasLayer = $Screen
@onready var menus: Menus = $Menus


func _ready() -> void:
	traffic.near_miss.connect(_on_near_miss)
	traffic.scraped.connect(_on_scraped)
	traffic.crashed.connect(_on_crashed)
	traffic.saved.connect(_on_saved)
	traffic.smashed.connect(_on_smashed)
	drops.trash_hit.connect(_on_trash_hit)
	drops.trash_smashed.connect(_on_smashed)
	drops.picked_up.connect(_on_picked_up)
	drops.splashed.connect(_on_splashed)
	pause_button.pressed.connect(pause)
	menus.play_pressed.connect(_on_play_pressed)
	menus.continue_pressed.connect(resume)
	menus.main_menu_pressed.connect(show_menu)
	menus.pause_pressed.connect(pause)
	menus.lane_help_pressed.connect(_next_lane_help)
	menus.vibration_pressed.connect(_switch_vibration)
	if not DisplayServer.is_touchscreen_available():
		hint_label.text = "Hold an arrow key to steer.\nHold one, then add the other to drift."
	get_window().size_changed.connect(_fit_screen)
	var file := ConfigFile.new()
	if file.load(BEST_FILE) == OK:
		best = file.get_value("score", "best", 0)
	settings.load_file()
	_use_settings()
	_fit_screen()
	show_menu()


## The start screen, with the car driving down an empty road behind it.
func show_menu() -> void:
	start()
	running = false
	in_menu = true
	screen.hide()
	menus.show_start(best)


func pause() -> void:
	if running and not get_tree().paused:
		_let_go()
		get_tree().paused = true
		menus.show_pause()


func resume() -> void:
	get_tree().paused = false
	menus.close()
	_ready_left = ready_time


func start() -> void:
	get_tree().paused = false
	in_menu = false
	screen.show()
	menus.close()
	_ready_left = 0.0
	score = 0.0
	combo = 1
	_combo_left = 0.0
	_drift_points = 0.0
	_double_left = 0.0
	_shake = 0.0
	car.reset()
	road.reset()
	traffic.reset()
	drops.reset()
	skid_marks.reset()
	water_drops.clear()
	hint_label.show()
	message_label.modulate.a = 0.0
	running = true


func _process(delta: float) -> void:
	# A slow frame must not let the car jump through something.
	step(minf(delta, 0.05))


func _notification(what: int) -> void:
	# Letting go isn't reported while another app is in front, so let go right away.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready():
		_let_go()
		if pause_when_left:
			pause()


func _let_go() -> void:
	_touches.clear()
	car.held.clear()


func step(delta: float) -> void:
	if in_menu:
		car.step(delta, road)
		road.step(car.distance)
	elif running and _ready_left > 0.0:
		_ready_left -= delta
		_show_message("Get ready" if _ready_left > 0.0 else "")
	elif running:
		car.step(delta, road)
		road.step(car.distance)
		traffic.step(delta, car, road)
		# The crash may have just happened, and nothing counts after it.
		if running:
			drops.step(delta, car, road, traffic)
		skid_marks.step(car)
		_update_score(delta)
		if car.distance > 90.0:
			hint_label.hide()
	else:
		_since_crash += delta
	_update_camera(delta)
	_update_text()


func _update_score(delta: float) -> void:
	if not running:
		return
	_double_left = maxf(_double_left - delta, 0.0)
	_add_points(car.speed * delta)
	if car.drifting and not car.drift_started:
		# Holding a drift for longer is worth more and more.
		_drift_points += _add_points(drift_points_per_second * (1.0 + car.drift_time) * combo * delta)
		if car.drift_time > shortest_drift:
			_show_message("Drift +%d" % _drift_points)
	elif _drift_points > 0.0:
		if car.last_drift_time > shortest_drift:
			var long := car.last_drift_time > long_drift
			_say("%s +%d" % ["Long drift!" if long else "Drift!", _drift_points])
			_raise_combo(2 if long else 1)
		_drift_points = 0.0
	# A drift keeps the combo alive.
	if not car.drifting:
		_combo_left -= delta
	if _combo_left <= 0.0:
		combo = 1


## Adds points, doubled if that powerup is on, and returns how many it were.
func _add_points(points: float) -> float:
	if _double_left > 0.0:
		points *= 2.0
	score += points
	return points


func _raise_combo(steps: int = 1) -> void:
	combo = mini(combo + steps, MAX_COMBO)
	_combo_left = COMBO_TIME


func _on_near_miss() -> void:
	_say("Near miss +%d" % _add_points(near_miss_points * combo))
	_raise_combo()


func _on_scraped() -> void:
	_lose_points("Scrape", scrape_cost)


func _on_trash_hit() -> void:
	_lose_points("Trash", trash_cost)


func _lose_points(reason: String, cost: float) -> void:
	score = maxf(score - cost, 0.0)
	combo = 1
	_shake = 0.25
	_vibrate(60)
	_say("%s -%d" % [reason, cost])


func _on_saved() -> void:
	_shake = 0.5
	_say("Shield used!")


func _on_smashed() -> void:
	_shake = 0.2
	_say("Smash +%d" % _add_points(smash_points))


func _on_picked_up(power: LaneDrops.Power) -> void:
	_add_points(pickup_points)
	match power:
		LaneDrops.Power.SHIELD:
			car.shield = true
			_say("Shield: survive one crash")
		LaneDrops.Power.TURBO:
			car.turbo_left = turbo_time
			_say("Turbo: smash through!")
		LaneDrops.Power.DOUBLE:
			_double_left = double_time
			_say("Double points!")


func _on_splashed() -> void:
	splash.restart()
	water_drops.splash()
	# Turbo flies over the puddle.
	if not car.is_smashing():
		car.wet_left = wet_time
		_say("Splash! Slippery")


func _on_crashed(into: String) -> void:
	running = false
	_since_crash = 0.0
	_shake = 0.6
	_vibrate(250)
	car.smoke.emitting = true
	car.flames.emitting = false
	var points := int(score)
	var record := points > best
	if record:
		best = points
		var file := ConfigFile.new()
		file.set_value("score", "best", best)
		file.save(BEST_FILE)
	menus.show_results("You hit %s\n\nScore %d\n%s\n%d m" % [
		into, points, "New best!" if record else "Best %d" % best, int(car.distance)])
	hint_label.hide()


func _unhandled_input(event: InputEvent) -> void:
	if in_menu:
		return
	if event is InputEventScreenTouch:
		_on_touch(event)
	elif event.is_action_pressed("ui_left"):
		car.press(LaneCar.LEFT)
	elif event.is_action_pressed("ui_right"):
		car.press(LaneCar.RIGHT)
	elif event.is_action_released("ui_left"):
		car.release(LaneCar.LEFT)
	elif event.is_action_released("ui_right"):
		car.release(LaneCar.RIGHT)
	elif event.is_action_pressed("ui_accept"):
		_try_restart()
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_L:
		_next_lane_help()


func _on_touch(event: InputEventScreenTouch) -> void:
	if event.pressed:
		_try_restart()
		var middle := get_viewport().get_visible_rect().size.x / 2.0
		_touches[event.index] = LaneCar.LEFT if event.position.x < middle else LaneCar.RIGHT
		car.press(_touches[event.index])
	elif event.index in _touches:
		var side := _touches[event.index]
		_touches.erase(event.index)
		if side not in _touches.values():
			car.release(side)


## A steering finger may land on a button of the results, so those also wait a moment.
func _on_play_pressed() -> void:
	if in_menu or running:
		start()
	else:
		_try_restart()


func _try_restart() -> void:
	# A short pause, so a finger that was still steering doesn't skip the results.
	if not running and _since_crash > 0.6:
		start()


func _next_lane_help() -> void:
	settings.lane_help = ((settings.lane_help + 1) % Menus.LANE_HELP_NAMES.size()) as LaneCar.LaneHelp
	_use_settings()
	settings.save_file()
	_say("Lane help: %s" % Menus.LANE_HELP_NAMES[settings.lane_help])


func _switch_vibration() -> void:
	settings.vibration = not settings.vibration
	_use_settings()
	settings.save_file()
	_vibrate(60)


func _use_settings() -> void:
	car.lane_help = settings.lane_help
	menus.show_choices(settings)


func _vibrate(milliseconds: int) -> void:
	if settings.vibration:
		Input.vibrate_handheld(milliseconds)


func _show_message(text: String) -> void:
	if _message_tween:
		_message_tween.kill()
	message_label.text = text
	message_label.modulate.a = 1.0


## Shows a message for a moment.
func _say(text: String) -> void:
	_show_message(text)
	_message_tween = create_tween()
	_message_tween.tween_interval(0.7)
	_message_tween.tween_property(message_label, "modulate:a", 0.0, 0.4)


func _update_text() -> void:
	score_label.text = str(int(score))
	info_label.text = "%d km/h%s" % [car.speed * 5.0, "   combo x%d" % combo if combo > 1 else ""]
	var powers: Array[String] = []
	if car.shield:
		powers.append("Shield")
	if car.turbo_left > 0.0:
		powers.append("Turbo %d" % ceili(car.turbo_left))
	if _double_left > 0.0:
		powers.append("Double points %d" % ceili(_double_left))
	if car.wet_left > 0.0:
		powers.append("Slippery")
	powers_label.text = "  |  ".join(powers)
	warning_label.text = _warning() if running else ""


func _warning() -> String:
	var ending := road.ending_lane(car.distance, car.distance + car.speed * 2.0 + 10.0)
	if ending and road.nearest_lane(car.position.x, Vector2i(-9, 9)) == ending.lane:
		return "Lane ends: go %s" % ("left" if ending.side > 0 else "right")
	match drops.trick_ahead(car):
		LaneTraffic.Trick.TRASH:
			return "Garbage truck! Watch for trash"
		LaneTraffic.Trick.WATER:
			return "Fire truck! Watch for water"
	return ""


func _update_camera(delta: float) -> void:
	_shake = maxf(_shake - delta, 0.0)
	var rush := car.speed / car.max_speed
	var wanted := Vector3(car.position.x * 0.7, 4.6 + rush, 7.0 + rush * 1.2)
	camera.position = camera.position.lerp(wanted, 1.0 - exp(-7.0 * delta))
	camera.look_at(Vector3(car.position.x * 0.75, 0.6, -6.0))
	# Leans into a drift, and turbo makes the view wider.
	var blend := 1.0 - exp(-6.0 * delta)
	_roll = lerpf(_roll, car.held[0] * -0.045 if running and car.drifting else 0.0, blend)
	camera.rotate_object_local(Vector3.BACK, _roll)
	camera.fov = lerpf(camera.fov, _fov + (14.0 if car.turbo_left > 0.0 else 0.0), blend)
	camera.h_offset = randf_range(-1.0, 1.0) * _shake * 0.5
	camera.v_offset = randf_range(-1.0, 1.0) * _shake * 0.5


## Works upright and sideways: the text keeps its size and the road stays in view.
func _fit_screen() -> void:
	var window := get_window()
	var upright := window.size.y > window.size.x
	var wanted := Vector2i(648, 1152) if upright else Vector2i(1152, 648)
	if window.content_scale_size != wanted:
		window.content_scale_size = wanted
	_fov = 78.0 if upright else 58.0
	camera.fov = _fov
	# Sideways, text in the middle would cover the road ahead, so the score goes to the corner.
	for label: Label in [score_label, info_label, powers_label]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if upright else HORIZONTAL_ALIGNMENT_RIGHT
		label.offset_right = 0.0 if upright else -24.0
	_place_label(warning_label, 192.0 if upright else 20.0)
	_place_label(message_label, 232.0 if upright else 58.0)


func _place_label(label: Label, top: float) -> void:
	var height := label.offset_bottom - label.offset_top
	label.offset_top = top
	label.offset_bottom = top + height
