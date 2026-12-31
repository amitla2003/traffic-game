class_name LaneTraffic
extends Node3D
## Puts rows of vehicles on the road and tells the game when the car passes or touches one.
## Every row leaves one lane open, at most one lane away from the last open one,
## so there is always a way through.

signal near_miss
signal scraped
signal crashed

const KINDS: Array[Dictionary] = [
	{"scene": preload("res://assets/Vehicle Models/suv.glb"), "half_width": 0.7, "half_length": 1.3},
	{"scene": preload("res://assets/Vehicle Models/taxi.glb"), "half_width": 0.7, "half_length": 1.3},
	{"scene": preload("res://assets/Vehicle Models/van.glb"), "half_width": 0.7, "half_length": 1.3},
	{"scene": preload("res://assets/Vehicle Models/garbage-truck.glb"), "half_width": 0.75, "half_length": 1.7},
]


class Vehicle:
	var node: Node3D
	var wheels: Array[Node]
	var distance: float
	var half_width: float
	var half_length: float
	var beside: bool = false
	var touched: bool = false
	var passed: bool = false
	var closest: float = INF


@export var speed: float = 8.0
@export var view_distance: float = 130.0
@export var first_row: float = 55.0
## Seconds between rows, at the start and once the run is at its hardest.
@export var row_time_easy: float = 2.0
@export var row_time_hard: float = 1.15
@export var hardest_after: float = 2500.0
## Passing closer than this counts as a near miss.
@export var near_miss_gap: float = 0.45
## Overlap that still counts as clipping a corner and not as a crash.
@export var corner: float = 0.35

var vehicles: Array[Vehicle] = []
var open_lanes: Array[int] = []

var _next_row: float = 0.0
var _open_lane: int = 1


func reset(road: LaneRoad) -> void:
	for vehicle in vehicles:
		vehicle.node.queue_free()
	vehicles.clear()
	_next_row = first_row
	@warning_ignore("integer_division")
	_open_lane = road.lane_count / 2


func step(delta: float, car: LaneCar, road: LaneRoad) -> void:
	_next_row += speed * delta
	while _next_row < car.distance + view_distance:
		_add_row(car, road)
	for vehicle in vehicles:
		vehicle.distance += speed * delta
		vehicle.node.position.z = car.distance - vehicle.distance
		for wheel: Node3D in vehicle.wheels:
			wheel.rotate_object_local(Vector3.RIGHT, speed * delta / 0.3)
	while not vehicles.is_empty() and vehicles[0].distance < car.distance - 14.0:
		vehicles.pop_front().node.queue_free()
	_check_contact(car)


func _add_row(car: LaneCar, road: LaneRoad) -> void:
	var hardness := clampf(car.distance / hardest_after, 0.0, 1.0)
	_open_lane = clampi(_open_lane + randi_range(-1, 1), 0, road.lane_count - 1)
	var blocked: Array[int] = []
	for lane in road.lane_count:
		if lane != _open_lane:
			blocked.append(lane)
	var keep: int = blocked.pick_random()
	for lane in blocked:
		if lane == keep or randf() < lerpf(0.2, 0.85, hardness):
			_add_vehicle(road.lane_x(lane), _next_row)
	# The car will be a bit faster by the time it gets here.
	var closing := maxf(car.speed + 3.0 - speed, 6.0)
	_next_row += closing * lerpf(row_time_easy, row_time_hard, hardness) + 3.4


func _add_vehicle(x: float, at: float) -> void:
	var kind: Dictionary = KINDS.pick_random()
	var vehicle := Vehicle.new()
	vehicle.node = kind.scene.instantiate()
	vehicle.node.rotation.y = PI
	vehicle.node.position.x = x
	vehicle.wheels = vehicle.node.find_children("wheel-*", "", true, false)
	vehicle.distance = at
	vehicle.half_width = kind.half_width
	vehicle.half_length = kind.half_length
	add_child(vehicle.node)
	vehicles.append(vehicle)


func _check_contact(car: LaneCar) -> void:
	for vehicle in vehicles:
		var ahead := vehicle.distance - car.distance
		var side := car.position.x - vehicle.node.position.x
		var gap := absf(side) - vehicle.half_width - car.half_width
		if absf(ahead) < vehicle.half_length + car.half_length:
			if gap >= 0.0:
				vehicle.beside = true
				vehicle.closest = minf(vehicle.closest, gap)
			elif vehicle.beside or gap > -corner:
				_scrape(car, vehicle, 1 if side >= 0.0 else -1)
			else:
				crashed.emit()
				return
		elif ahead < 0.0 and not vehicle.passed:
			vehicle.passed = true
			if not vehicle.touched and vehicle.closest < near_miss_gap:
				near_miss.emit()


func _scrape(car: LaneCar, vehicle: Vehicle, away: int) -> void:
	car.position.x = vehicle.node.position.x + away * (vehicle.half_width + car.half_width)
	vehicle.beside = true
	# Leaning on the same vehicle only costs you once.
	car.bump(away, 1.0 if vehicle.touched else 0.75)
	if not vehicle.touched:
		vehicle.touched = true
		scraped.emit()
