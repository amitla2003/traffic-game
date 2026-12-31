extends Node3D
## One run from start to crash: input, score, combo, camera and the text on screen.

const BEST_FILE := "user://best_score.cfg"
const COMBO_TIME := 4.0
const MAX_COMBO := 5

@export var near_miss_points: float = 50.0
@export var drift_points_per_second: float = 60.0
@export var scrape_cost: float = 100.0

var score: float = 0.0
var best: int = 0
var combo: int = 1
var running: bool = false

var _combo_left: float = 0.0
var _drift_time: float = 0.0
var _since_crash: float = 0.0
var _shake: float = 0.0
var _touches: Dictionary[int, int] = {}
var _message_tween: Tween

@onready var car: LaneCar = $Car
@onready var road: LaneRoad = $Road
@onready var traffic: LaneTraffic = $Traffic
@onready var camera: Camera3D = $Camera
@onready var score_label: Label = %Score
@onready var info_label: Label = %Info
@onready var message_label: Label = %Message
@onready var hint_label: Label = %Hint
@onready var results: Control = %Results
@onready var results_label: Label = %ResultsText
@onready var lane_button: Button = %LaneButton


func _ready() -> void:
	traffic.near_miss.connect(_on_near_miss)
	traffic.scraped.connect(_on_scraped)
	traffic.crashed.connect(_on_crashed)
	lane_button.pressed.connect(_toggle_return_to_lane)
	get_window().size_changed.connect(_fit_screen)
	var file := ConfigFile.new()
	if file.load(BEST_FILE) == OK:
		best = file.get_value("score", "best", 0)
	_fit_screen()
	_show_lane_setting()
	start()


func start() -> void:
	score = 0.0
	combo = 1
	_combo_left = 0.0
	_drift_time = 0.0
	_shake = 0.0
	car.reset()
	traffic.reset(road)
	results.hide()
	hint_label.show()
	message_label.modulate.a = 0.0
	running = true


func _process(delta: float) -> void:
	# A slow frame must not let the car jump through something.
	step(minf(delta, 0.05))


func step(delta: float) -> void:
	if running:
		car.step(delta, road)
		road.step(car.distance)
		traffic.step(delta, car, road)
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
	score += car.speed * delta
	if car.drifting:
		_drift_time += delta
		score += drift_points_per_second * combo * delta
	elif _drift_time > 0.0:
		if _drift_time > 0.25:
			_raise_combo()
			_say("Drift!")
		_drift_time = 0.0
	_combo_left -= delta
	if _combo_left <= 0.0:
		combo = 1


func _raise_combo() -> void:
	combo = mini(combo + 1, MAX_COMBO)
	_combo_left = COMBO_TIME


func _on_near_miss() -> void:
	var points := near_miss_points * combo
	score += points
	_say("Near miss +%d" % points)
	_raise_combo()


func _on_scraped() -> void:
	score = maxf(score - scrape_cost, 0.0)
	combo = 1
	_shake = 0.25
	_say("Scrape -%d" % scrape_cost)


func _on_crashed() -> void:
	running = false
	_since_crash = 0.0
	_shake = 0.6
	car.smoke.emitting = true
	var points := int(score)
	var record := points > best
	if record:
		best = points
		var file := ConfigFile.new()
		file.set_value("score", "best", best)
		file.save(BEST_FILE)
	results_label.text = "Crash!\n\nScore %d\n%s\n%d m\n\nTap or press Enter to drive again" % [
		points, "New best!" if record else "Best %d" % best, int(car.distance)]
	results.show()
	hint_label.hide()


func _unhandled_input(event: InputEvent) -> void:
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
		_toggle_return_to_lane()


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


func _try_restart() -> void:
	# A short pause, so a finger that was still steering doesn't skip the results.
	if not running and _since_crash > 0.6:
		start()


func _toggle_return_to_lane() -> void:
	car.return_to_lane = not car.return_to_lane
	_show_lane_setting()


func _show_lane_setting() -> void:
	lane_button.text = "Lane help: %s" % ("on" if car.return_to_lane else "off")


func _say(text: String) -> void:
	message_label.text = text
	message_label.modulate.a = 1.0
	if _message_tween:
		_message_tween.kill()
	_message_tween = create_tween()
	_message_tween.tween_interval(0.5)
	_message_tween.tween_property(message_label, "modulate:a", 0.0, 0.4)


func _update_text() -> void:
	score_label.text = str(int(score))
	info_label.text = "%d km/h%s" % [car.speed * 5.0, "   combo x%d" % combo if combo > 1 else ""]


func _update_camera(delta: float) -> void:
	_shake = maxf(_shake - delta, 0.0)
	var rush := car.speed / car.max_speed
	var wanted := Vector3(car.position.x * 0.7, 4.6 + rush, 7.0 + rush * 1.2)
	camera.position = camera.position.lerp(wanted, 1.0 - exp(-7.0 * delta))
	camera.look_at(Vector3(car.position.x * 0.75, 0.6, -6.0))
	camera.h_offset = randf_range(-1.0, 1.0) * _shake * 0.5
	camera.v_offset = randf_range(-1.0, 1.0) * _shake * 0.5


## Works upright and sideways: the text keeps its size and the road stays in view.
func _fit_screen() -> void:
	var window := get_window()
	var upright := window.size.y > window.size.x
	var wanted := Vector2i(648, 1152) if upright else Vector2i(1152, 648)
	if window.content_scale_size != wanted:
		window.content_scale_size = wanted
	camera.fov = 78.0 if upright else 58.0
