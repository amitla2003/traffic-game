class_name LaneCar
extends Node3D
## The player's car. It speeds up by itself, and the player only moves it sideways.
## The car stays at z = 0 and the world moves towards it, so very long runs stay accurate.

## What the car does by itself when the player lets go of the steering.
enum LaneHelp {
	SNAP, ## Moves into the nearest lane.
	STRAIGHT, ## Turns to face forward and stays where it is, also between two lanes.
	OFF, ## Nothing: it keeps going the way it was pointing.
}

const LEFT := -1
const RIGHT := 1
## The four wheels it drives on, such as wheel-back-left. A spare wheel is just "wheel-back".
const ROLLING_WHEELS := "wheel-*-*"
const WHEEL_RADIUS := 0.3

@export_group("Speed")
@export var start_speed: float = 14.0
@export var max_speed: float = 42.0
@export var acceleration: float = 0.9
## Speed lost per second while steering. Small, so steering only costs a little.
@export var steer_slowdown: float = 1.6
## Speed lost per second in a drift. The only way to slow down on purpose.
@export var drift_slowdown: float = 4.5
@export var min_speed: float = 11.0
@export var turbo_boost: float = 16.0

@export_group("Steering")
@export var lane_help: LaneHelp = LaneHelp.SNAP
@export var side_speed: float = 5.5
@export var side_grip: float = 32.0
## Grip with lane help off. Lower, so a short tap only turns the car a little.
@export var free_grip: float = 14.0
@export var snap_strength: float = 5.0
## How much grip is left on wet tyres.
@export var wet_grip: float = 0.3

@export_group("Drift")
## The tail kicks out fast, then the car hangs in a slow slide that can be held.
@export var drift_kick: float = 4.5
@export var drift_kick_time: float = 0.15
@export var drift_side_speed: float = 1.2
@export var drift_grip: float = 10.0
@export var drift_angle: float = 0.62
## Seconds until the tyres grip fully again after a drift.
@export var drift_recovery: float = 0.35

@export_group("Size")
@export var half_width: float = 0.6
@export var half_length: float = 1.3

var speed: float = 0.0
var distance: float = 0.0
var side_velocity: float = 0.0
var drifting: bool = false
var drift_time: float = 0.0
## True for one step when a drift starts, also when it follows another one directly.
var drift_started: bool = false
## How long the last finished drift took.
var last_drift_time: float = 0.0
## The kerb the car is touching: LEFT, RIGHT or 0 for none.
var edge_side: int = 0
## Survives one crash.
var shield: bool = false
var turbo_left: float = 0.0
## Seconds until the tyres are dry again after a splash.
var wet_left: float = 0.0

## Sides being held, oldest first. Two sides at once is a drift towards the first one.
var held: Array[int] = []

var _drift_side: int = 0
var _cruise: float = 0.0
var _boost: float = 0.0
var _recovering: float = 0.0
var _yaw_speed: float = 0.0
var _steer: float = 0.0
var _spin: float = 0.0
var _front_rest: Array[Basis] = []

@onready var body: Node3D = $Body
@onready var smoke: CPUParticles3D = $Smoke
@onready var flames: CPUParticles3D = $Body/Flames
@onready var bubble: Node3D = $Bubble
@onready var front_wheels: Array[Node] = body.find_children("wheel-front-*", "", true, false)
@onready var back_wheels: Array[Node] = body.find_children("wheel-back-*", "", true, false)


func _ready() -> void:
	for wheel: Node3D in front_wheels:
		_front_rest.append(wheel.basis)


func reset() -> void:
	speed = start_speed
	distance = 0.0
	side_velocity = 0.0
	drifting = false
	drift_time = 0.0
	drift_started = false
	last_drift_time = 0.0
	_drift_side = 0
	edge_side = 0
	shield = false
	turbo_left = 0.0
	wet_left = 0.0
	position = Vector3.ZERO
	body.transform = Transform3D.IDENTITY
	smoke.emitting = false
	flames.emitting = false
	bubble.hide()
	_cruise = start_speed
	_boost = 0.0
	_recovering = 0.0
	_yaw_speed = 0.0


func press(side: int) -> void:
	if side not in held:
		held.append(side)


func release(side: int) -> void:
	held.erase(side)


## With turbo the car knocks everything out of the way, until the extra speed is nearly gone.
func is_smashing() -> bool:
	return turbo_left > 0.0 or _boost > 2.0


func step(delta: float, road: LaneRoad) -> void:
	var direction := held[0] if not held.is_empty() else 0
	_update_drift(delta, direction)
	_update_speed(delta, direction)
	_update_side(delta, direction, road)
	distance += speed * delta
	_update_looks(delta, direction)


## Pushes the car sideways after a scrape and takes some of its speed.
func bump(away: int, speed_kept: float) -> void:
	side_velocity = away * 3.0
	lose_speed(speed_kept)


func lose_speed(speed_kept: float) -> void:
	_cruise = maxf(_cruise * speed_kept, min_speed)
	speed = _cruise + _boost


func _update_drift(delta: float, direction: int) -> void:
	# Leaning against the kerb isn't a drift.
	drifting = held.size() == 2 and edge_side != direction
	var side := direction if drifting else 0
	drift_started = drifting and side != _drift_side
	if side != _drift_side and _drift_side != 0:
		last_drift_time = drift_time
	_drift_side = side
	if drifting:
		drift_time = 0.0 if drift_started else drift_time + delta
		_recovering = drift_recovery
	else:
		_recovering = maxf(_recovering - delta, 0.0)


func _update_speed(delta: float, direction: int) -> void:
	var change := acceleration * (1.0 - _cruise / max_speed)
	if drifting:
		change -= drift_slowdown
	elif direction != 0:
		change -= steer_slowdown
	_cruise = clampf(_cruise + change * delta, min_speed, max_speed)
	turbo_left = maxf(turbo_left - delta, 0.0)
	if turbo_left > 0.0:
		_boost = move_toward(_boost, turbo_boost, 40.0 * delta)
	else:
		_boost = move_toward(_boost, 0.0, 22.0 * delta)
	speed = _cruise + _boost


func _update_side(delta: float, direction: int, road: LaneRoad) -> void:
	var wanted := 0.0
	var grip := side_grip
	if drifting and drift_time < drift_kick_time:
		wanted = direction * maxf(drift_kick, direction * side_velocity)
		grip = side_grip * 1.4
	elif drifting:
		wanted = direction * drift_side_speed
		grip = drift_grip
	else:
		if lane_help == LaneHelp.OFF:
			grip = free_grip
		if direction != 0:
			wanted = direction * side_speed
		elif lane_help == LaneHelp.SNAP:
			wanted = _snap_velocity(road)
		elif lane_help == LaneHelp.OFF:
			wanted = side_velocity
		if drift_recovery > 0.0:
			grip = lerpf(grip, drift_grip, _recovering / drift_recovery)
	wet_left = maxf(wet_left - delta, 0.0)
	if wet_left > 0.0:
		grip *= wet_grip
	side_velocity = move_toward(side_velocity, wanted, grip * delta)
	position.x += side_velocity * delta
	_stay_on_road(road)


func _snap_velocity(road: LaneRoad) -> float:
	# Look a bit further down the road, so the car also leaves a lane that is about to end.
	var lanes := road.lanes_between(distance, distance + speed * 0.8)
	# Look slightly sideways too, so letting go halfway through a change finishes it.
	var lane := road.nearest_lane(position.x + side_velocity * 0.12, lanes)
	return clampf((road.lane_x(lane) - position.x) * snap_strength, -side_speed, side_speed)


func _stay_on_road(road: LaneRoad) -> void:
	var front := distance + half_length
	var back := distance - half_length
	var left_limit := maxf(road.edge(LEFT, front), road.edge(LEFT, back)) + half_width
	var right_limit := minf(road.edge(RIGHT, front), road.edge(RIGHT, back)) - half_width
	edge_side = 0
	if position.x <= left_limit:
		edge_side = LEFT
		position.x = left_limit
	elif position.x >= right_limit:
		edge_side = RIGHT
		position.x = right_limit
	if edge_side != 0:
		side_velocity = 0.0


func _update_looks(delta: float, direction: int) -> void:
	# A springy turn: the tail swings out in a drift and wags a little when it grips again.
	var turn := -side_velocity * 0.045
	var steer := -direction * 0.35
	if drifting:
		turn = -direction * drift_angle
		steer = direction * 0.55
	_yaw_speed += ((turn - body.rotation.y) * 130.0 - _yaw_speed * 14.0) * delta
	body.rotation.y += _yaw_speed * delta
	var blend := 1.0 - exp(-11.0 * delta)
	var roll := direction * 0.07 if drifting else side_velocity * 0.012
	body.rotation.z = lerp_angle(body.rotation.z, roll, blend)
	_steer = lerpf(_steer, steer, blend)

	_spin = fmod(_spin + speed * delta / WHEEL_RADIUS, TAU)
	for i in front_wheels.size():
		front_wheels[i].basis = Basis(Vector3.UP, _steer) * _front_rest[i] * Basis(Vector3.RIGHT, _spin)
	for wheel: Node3D in back_wheels:
		wheel.rotate_object_local(Vector3.RIGHT, speed * delta / WHEEL_RADIUS)

	# The smoke stays behind on the road instead of flying along with the car.
	smoke.emitting = drifting
	smoke.position.x = sin(body.rotation.y) * half_length
	smoke.initial_velocity_min = speed * 0.55
	smoke.initial_velocity_max = speed * 0.8
	flames.emitting = turbo_left > 0.0
	bubble.visible = shield
