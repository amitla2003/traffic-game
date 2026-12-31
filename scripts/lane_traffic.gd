class_name LaneTraffic
extends Node3D
## Puts rows of vehicles on the road and tells the game when the car passes or touches one.
## Every row leaves one lane open, at most one lane away from the last open one,
## so there is always a way through.

signal near_miss
signal scraped
signal crashed
## The shield took a crash.
signal saved
## The car knocked a vehicle away with turbo.
signal smashed

const KINDS: Array[Dictionary] = [
	{"scene": preload("res://assets/Vehicle Models/suv.glb"), "half_width": 0.7, "half_length": 1.3},
	{"scene": preload("res://assets/Vehicle Models/taxi.glb"), "half_width": 0.7, "half_length": 1.3},
	{"scene": preload("res://assets/Vehicle Models/van.glb"), "half_width": 0.7, "half_length": 1.3},
]
const GARBAGE_TRUCK := {
	"scene": preload("res://assets/Vehicle Models/garbage-truck.glb"), "half_width": 0.75, "half_length": 1.7}


class Vehicle:
	var node: Node3D
	var wheels: Array[Node]
	var distance: float
	var lane: int
	var half_width: float
	var half_length: float
	## Waits here if its lane ends before the car has passed it.
	var stop_at: float = INF
	var is_garbage_truck: bool = false
	## Lanes without a vehicle in the same row, and the one that is sure to lead on.
	var free_lanes: Array[int] = []
	var open_lane: int = 0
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

@export_group("Garbage truck")
@export var first_truck: float = 170.0
@export var truck_every_min: float = 420.0
@export var truck_every_max: float = 700.0

var vehicles: Array[Vehicle] = []

var _next_row: float = 0.0
var _next_truck: float = 0.0
var _open_lane: int = 0


func reset() -> void:
	for vehicle in vehicles:
		vehicle.node.queue_free()
	vehicles.clear()
	_next_row = first_row
	_next_truck = first_truck
	_open_lane = 0


func step(delta: float, car: LaneCar, road: LaneRoad) -> void:
	_next_row += speed * delta
	while _next_row < car.distance + view_distance:
		_add_row(car, road)
	for i in range(vehicles.size() - 1, -1, -1):
		var vehicle := vehicles[i]
		var before := vehicle.distance
		vehicle.distance = maxf(before, minf(before + speed * delta, vehicle.stop_at))
		vehicle.node.position.z = car.distance - vehicle.distance
		for wheel: Node3D in vehicle.wheels:
			wheel.rotate_object_local(Vector3.RIGHT, (vehicle.distance - before) / LaneCar.WHEEL_RADIUS)
		if vehicle.distance < car.distance - 14.0:
			vehicle.node.queue_free()
			vehicles.remove_at(i)
	_check_contact(car)


func _add_row(car: LaneCar, road: LaneRoad) -> void:
	var hardness := clampf(car.distance / hardest_after, 0.0, 1.0)
	# Only use lanes that are still there by the time the car reaches this row.
	var slow_closing := maxf(car.speed * 0.7 - speed, 5.0)
	var meeting := _next_row + speed * (_next_row - car.distance) / slow_closing
	var lanes := road.lanes_between(_next_row - 5.0, meeting + 20.0)
	_open_lane = clampi(_open_lane + randi_range(-1, 1), lanes.x, lanes.y)
	var free: Array[int] = [_open_lane]
	var blocked: Array[int] = []
	for lane in range(lanes.x, lanes.y + 1):
		if lane != _open_lane:
			blocked.append(lane)
	blocked.shuffle()
	var row: Array[Vehicle] = []
	for i in blocked.size():
		# The first one is always there, the others more often later in the run.
		if i == 0 and _next_row >= _next_truck:
			row.append(_add_vehicle(GARBAGE_TRUCK, blocked[i], _next_row, road))
			_next_truck = _next_row + randf_range(truck_every_min, truck_every_max)
		elif i == 0 or randf() < lerpf(0.2, 0.85, hardness):
			row.append(_add_vehicle(KINDS.pick_random(), blocked[i], _next_row, road))
		else:
			free.append(blocked[i])
	for vehicle in row:
		vehicle.free_lanes = free
		vehicle.open_lane = _open_lane
	# The car will be a bit faster by the time it gets here.
	var closing := maxf(car.speed + 3.0 - speed, 6.0)
	_next_row += closing * lerpf(row_time_easy, row_time_hard, hardness) + 3.4


func _add_vehicle(kind: Dictionary, lane: int, at: float, road: LaneRoad) -> Vehicle:
	var vehicle := Vehicle.new()
	vehicle.node = kind.scene.instantiate()
	vehicle.node.rotation.y = PI
	vehicle.node.position.x = road.lane_x(lane)
	vehicle.wheels = vehicle.node.find_children(LaneCar.ROLLING_WHEELS, "", true, false)
	vehicle.distance = at
	vehicle.lane = lane
	vehicle.half_width = kind.half_width
	vehicle.half_length = kind.half_length
	vehicle.stop_at = road.lane_end(lane, at) - vehicle.half_length - 2.0
	vehicle.is_garbage_truck = kind == GARBAGE_TRUCK
	add_child(vehicle.node)
	vehicles.append(vehicle)
	return vehicle


func _check_contact(car: LaneCar) -> void:
	for vehicle: Vehicle in vehicles.duplicate():
		var ahead := vehicle.distance - car.distance
		var side := car.position.x - vehicle.node.position.x
		var gap := absf(side) - vehicle.half_width - car.half_width
		if absf(ahead) < vehicle.half_length + car.half_length:
			if gap >= 0.0:
				vehicle.beside = true
				vehicle.closest = minf(vehicle.closest, gap)
			elif car.is_smashing():
				_knock_away(vehicle, car)
				smashed.emit()
			elif vehicle.beside or gap > -corner:
				_scrape(car, vehicle, 1 if side >= 0.0 else -1)
			elif car.shield:
				car.shield = false
				car.lose_speed(0.8)
				_knock_away(vehicle, car)
				saved.emit()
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


func _knock_away(vehicle: Vehicle, car: LaneCar) -> void:
	vehicles.erase(vehicle)
	KnockAway.send(vehicle.node, 1 if vehicle.node.position.x >= car.position.x else -1)
