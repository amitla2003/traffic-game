class_name LaneTraffic
extends Node3D
## Puts rows of vehicles on the road and tells the game when the car passes or touches one.
## Every row leaves one lane open, at most one lane away from the last open one,
## so there is always a way through.
## Some vehicles change lanes. They signal first and are done well before the car gets there.
## That rule counts for the lanes they end up in.

signal near_miss
signal scraped
signal crashed(into: String)
## The shield took a crash.
signal saved
## The car knocked a vehicle away with turbo.
signal smashed

## What a special truck throws on the road. LaneDrops does the throwing.
enum Trick { NONE, TRASH, WATER }

const KINDS: Array[Dictionary] = [
	{"scene": preload("res://assets/Vehicle Models/suv.glb"), "name": "an SUV", "half_width": 0.7, "half_length": 1.3},
	{"scene": preload("res://assets/Vehicle Models/taxi.glb"), "name": "a taxi", "half_width": 0.7, "half_length": 1.3},
	{"scene": preload("res://assets/Vehicle Models/van.glb"), "name": "a van", "half_width": 0.7, "half_length": 1.3},
	{"scene": preload("res://assets/Vehicle Models/sedan.glb"), "name": "a sedan", "half_width": 0.7, "half_length": 1.22},
	{"scene": preload("res://assets/Vehicle Models/sedan-sports.glb"), "name": "a sports car", "half_width": 0.62, "half_length": 1.22},
	{"scene": preload("res://assets/Vehicle Models/suv-luxury.glb"), "name": "a big SUV", "half_width": 0.7, "half_length": 1.37},
	{"scene": preload("res://assets/Vehicle Models/truck.glb"), "name": "a pickup truck", "half_width": 0.7, "half_length": 1.42},
	{"scene": preload("res://assets/Vehicle Models/truck-flat.glb"), "name": "a flatbed pickup", "half_width": 0.7, "half_length": 1.32},
	{"scene": preload("res://assets/Vehicle Models/delivery.glb"), "name": "a delivery truck", "half_width": 0.7, "half_length": 1.57},
	{"scene": preload("res://assets/Vehicle Models/delivery-flat.glb"), "name": "a flatbed truck", "half_width": 0.7, "half_length": 1.57},
	{"scene": preload("res://assets/Vehicle Models/police.glb"), "name": "a police car", "half_width": 0.7, "half_length": 1.5, "rare": true},
	{"scene": preload("res://assets/Vehicle Models/ambulance.glb"), "name": "an ambulance", "half_width": 0.7, "half_length": 1.57, "rare": true},
]
const GARBAGE_TRUCK := {
	"scene": preload("res://assets/Vehicle Models/garbage-truck.glb"), "name": "a garbage truck", "half_width": 0.75, "half_length": 1.7,
	"trick": Trick.TRASH}
const FIRE_TRUCK := {
	"scene": preload("res://assets/Vehicle Models/firetruck.glb"), "name": "a fire truck", "half_width": 0.7, "half_length": 1.65,
	"trick": Trick.WATER}


class Vehicle:
	var name: String
	var node: Node3D
	var wheels: Array[Node]
	var distance: float
	var lane: int
	var half_width: float
	var half_length: float
	## Waits here if its lane ends before the car has passed it.
	var stop_at: float = INF
	var trick: Trick = Trick.NONE
	## Lanes without a vehicle in the same row, and the one that is sure to lead on.
	var free_lanes: Array[int] = []
	var open_lane: int = 0
	var beside: bool = false
	var touched: bool = false
	var passed: bool = false
	var closest: float = INF
	## A lane changer drives in from_lane until it moves over to its own lane.
	var from_lane: int = 0
	var signal_lights: Node3D
	var changed: float = 1.0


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

@export_group("Special trucks")
@export var first_truck: float = 170.0
@export var truck_every_min: float = 420.0
@export var truck_every_max: float = 700.0
@export var first_fire_truck: float = 450.0
@export var fire_truck_every_min: float = 550.0
@export var fire_truck_every_max: float = 900.0

@export_group("Lane changers")
@export var first_lane_changer: float = 300.0
## How many rows have one, at the start and once the run is at its hardest.
@export var changers_easy: float = 0.25
@export var changers_hard: float = 0.5
## Seconds before the car reaches it: when it starts to signal, and when it starts to move.
@export var signal_at: float = 3.6
@export var change_at: float = 2.4
@export var change_time: float = 0.8

var vehicles: Array[Vehicle] = []

var _next_row: float = 0.0
var _next_truck: float = 0.0
var _next_fire_truck: float = 0.0
var _open_lane: int = 0
var _clock: float = 0.0


func reset() -> void:
	for vehicle in vehicles:
		_stop_signal(vehicle)
		vehicle.node.queue_free()
	vehicles.clear()
	_next_row = first_row
	_next_truck = first_truck
	_next_fire_truck = first_fire_truck
	_open_lane = 0


func step(delta: float, car: LaneCar, road: LaneRoad) -> void:
	_clock += delta
	_next_row += speed * delta
	while _next_row < car.distance + view_distance:
		_add_row(car, road)
	for i in range(vehicles.size() - 1, -1, -1):
		var vehicle := vehicles[i]
		var before := vehicle.distance
		vehicle.distance = maxf(before, minf(before + speed * delta, vehicle.stop_at))
		vehicle.node.position.z = car.distance - vehicle.distance
		if vehicle.changed < 1.0:
			_change_lane(vehicle, delta, car, road)
		for wheel: Node3D in vehicle.wheels:
			wheel.rotate_object_local(Vector3.RIGHT, (vehicle.distance - before) / LaneCar.WHEEL_RADIUS)
		if vehicle.distance < car.distance - 14.0:
			_stop_signal(vehicle)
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
	var free_lanes: Array[int] = [_open_lane]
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
		elif i == 0 and _next_row >= _next_fire_truck:
			row.append(_add_vehicle(FIRE_TRUCK, blocked[i], _next_row, road))
			_next_fire_truck = _next_row + randf_range(fire_truck_every_min, fire_truck_every_max)
		elif i == 0 or randf() < lerpf(0.2, 0.85, hardness):
			row.append(_add_vehicle(_pick_kind(), blocked[i], _next_row, road))
		else:
			free_lanes.append(blocked[i])
	for vehicle in row:
		vehicle.free_lanes = free_lanes
		vehicle.open_lane = _open_lane
	if _next_row > first_lane_changer and randf() < lerpf(changers_easy, changers_hard, hardness):
		_add_lane_changer(row, free_lanes, road)
	# The car will be a bit faster by the time it gets here.
	var closing := maxf(car.speed + 3.0 - speed, 6.0)
	_next_row += closing * lerpf(row_time_easy, row_time_hard, hardness) + 3.4


func _pick_kind() -> Dictionary:
	var kind: Dictionary = KINDS.pick_random()
	if kind.get("rare", false) and randf() < 0.6:
		kind = KINDS.pick_random()
	return kind


func _add_vehicle(kind: Dictionary, lane: int, at: float, road: LaneRoad) -> Vehicle:
	var vehicle := Vehicle.new()
	vehicle.name = kind.name
	vehicle.node = kind.scene.instantiate()
	vehicle.node.rotation.y = PI
	vehicle.node.position.x = road.lane_x(lane)
	vehicle.wheels = vehicle.node.find_children(LaneCar.ROLLING_WHEELS, "", true, false)
	vehicle.distance = at
	vehicle.lane = lane
	vehicle.half_width = kind.half_width
	vehicle.half_length = kind.half_length
	vehicle.stop_at = road.lane_end(lane, at) - vehicle.half_length - 2.0
	vehicle.trick = kind.get("trick", Trick.NONE)
	add_child(vehicle.node)
	vehicles.append(vehicle)
	return vehicle


## Lets one vehicle of a row start in the lane next to its own.
func _add_lane_changer(row: Array[Vehicle], free_lanes: Array[int], road: LaneRoad) -> void:
	for vehicle in row:
		# Special trucks throw things in certain lanes of their row, so that row stays as it is.
		if vehicle.trick != Trick.NONE:
			return
	for vehicle in row:
		var starts: Array[int] = []
		for lane in free_lanes:
			if absi(lane - vehicle.lane) == 1:
				starts.append(lane)
		if starts.is_empty():
			continue
		vehicle.from_lane = starts.pick_random()
		vehicle.changed = 0.0
		vehicle.node.position.x = road.lane_x(vehicle.from_lane)
		vehicle.stop_at = minf(vehicle.stop_at, road.lane_end(vehicle.from_lane, vehicle.distance) - vehicle.half_length - 2.0)
		vehicle.signal_lights = _build_signal(signi(vehicle.lane - vehicle.from_lane), vehicle.half_length)
		add_child(vehicle.signal_lights)
		return


func _change_lane(vehicle: Vehicle, delta: float, car: LaneCar, road: LaneRoad) -> void:
	var gap := vehicle.distance - car.distance - vehicle.half_length - car.half_length
	var seconds_left := gap / maxf(car.speed - speed, 0.1)
	if vehicle.changed > 0.0 or seconds_left < change_at:
		vehicle.changed = minf(vehicle.changed + delta / change_time, 1.0)
	var from := road.lane_x(vehicle.from_lane)
	var to := road.lane_x(vehicle.lane)
	vehicle.node.position.x = lerpf(from, to, smoothstep(0.0, 1.0, vehicle.changed))
	# It points a little to the side while it moves over.
	vehicle.node.rotation.y = PI - signf(to - from) * sin(vehicle.changed * PI) * 0.2
	vehicle.signal_lights.position = vehicle.node.position
	vehicle.signal_lights.visible = seconds_left < signal_at and fmod(_clock, 0.36) < 0.22
	if vehicle.changed >= 1.0:
		_stop_signal(vehicle)


func _stop_signal(vehicle: Vehicle) -> void:
	if vehicle.signal_lights:
		vehicle.signal_lights.queue_free()
		vehicle.signal_lights = null


## Blinking lights on one side and an arrow above the roof, so it doesn't depend on colour.
func _build_signal(side: int, half_length: float) -> Node3D:
	var lights := Node3D.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("ffb000")
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for z: float in [half_length, -half_length]:
		var lamp := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.28, 0.2, 0.2)
		box.material = material
		lamp.mesh = box
		lamp.position = Vector3(side * 0.62, 0.62, z)
		lights.add_child(lamp)
	var arrow := MeshInstance3D.new()
	var shape := PrismMesh.new()
	shape.size = Vector3(0.9, 0.75, 0.12)
	shape.material = material
	arrow.mesh = shape
	arrow.position = Vector3(side * 0.25, 2.1, 0)
	arrow.rotation.z = -side * PI / 2.0
	lights.add_child(arrow)
	return lights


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
				crashed.emit(vehicle.name)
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
	_stop_signal(vehicle)
	KnockAway.send(vehicle.node, 1 if vehicle.node.position.x >= car.position.x else -1)
