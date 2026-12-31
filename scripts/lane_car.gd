class_name LaneCar
extends Node3D
## The player's car. It speeds up by itself, and the player only moves it sideways.
## The car stays at z = 0 and the world moves towards it, so very long runs stay accurate.

const LEFT := -1
const RIGHT := 1

@export_group("Speed")
@export var start_speed: float = 14.0
@export var max_speed: float = 42.0
@export var acceleration: float = 0.9
## Speed lost per second while steering. Small, so steering only costs a little.
@export var steer_slowdown: float = 1.6
## Speed lost per second in a drift. The only way to slow down on purpose.
@export var drift_slowdown: float = 7.0
@export var min_speed: float = 11.0

@export_group("Steering")
## On: letting go drifts the car gently to the nearest lane.
## Off: the car stays where you left it, and holding the lane is your job.
@export var return_to_lane: bool = true
@export var side_speed: float = 5.5
@export var side_grip: float = 32.0
@export var return_strength: float = 5.0
@export var drift_side_speed: float = 8.5

@export_group("Size")
@export var half_width: float = 0.6
@export var half_length: float = 1.3

var speed: float = 0.0
var distance: float = 0.0
var side_velocity: float = 0.0
var drifting: bool = false
var at_edge: bool = false

## Sides being held, oldest first. Two sides at once is a drift towards the first one.
var held: Array[int] = []

@onready var body: Node3D = $Body
@onready var smoke: CPUParticles3D = $Smoke
@onready var wheels: Array[Node] = body.find_children("wheel-*", "", true, false)


func reset() -> void:
	speed = start_speed
	distance = 0.0
	side_velocity = 0.0
	drifting = false
	at_edge = false
	position = Vector3.ZERO
	body.transform = Transform3D.IDENTITY
	smoke.emitting = false


func press(side: int) -> void:
	if side not in held:
		held.append(side)


func release(side: int) -> void:
	held.erase(side)


func step(delta: float, road: LaneRoad) -> void:
	var direction := held[0] if not held.is_empty() else 0
	drifting = held.size() == 2 and not at_edge
	_update_speed(delta, direction)
	_update_side(delta, direction, road)
	distance += speed * delta
	_update_looks(delta, direction)


## Pushes the car sideways after a scrape and takes some of its speed.
func bump(away: int, speed_kept: float) -> void:
	side_velocity = away * 3.0
	speed = maxf(speed * speed_kept, min_speed)


func _update_speed(delta: float, direction: int) -> void:
	var change := acceleration * (1.0 - speed / max_speed)
	if drifting:
		change -= drift_slowdown
	elif direction != 0:
		change -= steer_slowdown
	speed = clampf(speed + change * delta, min_speed, max_speed)


func _update_side(delta: float, direction: int, road: LaneRoad) -> void:
	var wanted := 0.0
	if direction != 0:
		wanted = direction * (drift_side_speed if drifting else side_speed)
	elif return_to_lane:
		# Look slightly ahead, so letting go halfway through a change finishes it.
		var lane_x := road.nearest_lane_x(position.x + side_velocity * 0.12)
		wanted = clampf((lane_x - position.x) * return_strength, -side_speed, side_speed)
	side_velocity = move_toward(side_velocity, wanted, side_grip * delta)
	position.x += side_velocity * delta

	var limit := road.half_width() - half_width
	at_edge = absf(position.x) >= limit
	if at_edge:
		position.x = clampf(position.x, -limit, limit)
		side_velocity = 0.0


func _update_looks(delta: float, direction: int) -> void:
	var turn := -side_velocity * 0.045
	if drifting:
		turn = -direction * 0.6
	var blend := 1.0 - exp(-11.0 * delta)
	body.rotation.y = lerp_angle(body.rotation.y, turn, blend)
	body.rotation.z = lerp_angle(body.rotation.z, side_velocity * 0.012, blend)
	smoke.emitting = drifting
	for wheel: Node3D in wheels:
		wheel.rotate_object_local(Vector3.RIGHT, speed * delta / 0.3)
