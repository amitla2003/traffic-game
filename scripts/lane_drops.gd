class_name LaneDrops
extends Node3D
## What garbage trucks throw on the road: trash to avoid and powerups to collect.
## Trash never ends a run, and never lands in the lane that leads past the truck.
## Everything lands far enough ahead of the car to react to it.

signal trash_hit
signal trash_smashed
signal picked_up(power: Power)

enum Power { SHIELD, TURBO, DOUBLE }

const OLD_TYRE := preload("res://assets/Vehicle Models/debris-tire.glb")
## What a truck throws, in order. A powerup comes early, so a fast car also sees one.
const THROWS: Array[bool] = [false, true, false, false, true, false, false]


class Drop:
	var node: Node3D
	var is_trash: bool
	var power: Power
	var distance: float
	var x: float
	var thrown_from: Vector3
	var flight: float = 0.0
	var height: float = 0.0


class Truck:
	var vehicle: LaneTraffic.Vehicle
	var beacons: Array[Node3D] = []
	var throws: int = 0
	var next_gap: float


## The truck starts throwing when the car is this close, then once every few metres.
@export var first_throw_gap: float = 115.0
@export var throw_every: float = 15.0
## The truck stops when the car would have less than this many seconds to react.
@export var reaction_time: float = 1.6
@export var flight_time: float = 0.6
@export var trash_half_size: float = 0.35
@export var power_half_size: float = 0.7

var drops: Array[Drop] = []
var trucks: Array[Truck] = []

var _bag: Array[Power] = []
var _clock: float = 0.0


func reset() -> void:
	for drop in drops:
		drop.node.queue_free()
	drops.clear()
	trucks.clear()
	_bag.clear()


func step(delta: float, car: LaneCar, road: LaneRoad, traffic: LaneTraffic) -> void:
	_clock += delta
	for vehicle in traffic.vehicles:
		if vehicle.is_garbage_truck and not _is_known(vehicle):
			_add_truck(vehicle)
	for i in range(trucks.size() - 1, -1, -1):
		if trucks[i].vehicle in traffic.vehicles:
			_step_truck(trucks[i], car, road)
		else:
			trucks.remove_at(i)
	for i in range(drops.size() - 1, -1, -1):
		var drop := drops[i]
		if drop.distance < car.distance - 14.0:
			drops.remove_at(i)
			drop.node.queue_free()
		else:
			_step_drop(drop, delta, car, traffic)
	_check_contact(car)


## True while a garbage truck that can still throw something is in sight.
func truck_ahead(car: LaneCar) -> bool:
	for truck in trucks:
		var gap := truck.vehicle.distance - car.distance
		if gap > 5.0 and gap < first_throw_gap + 10.0:
			return true
	return false


func _is_known(vehicle: LaneTraffic.Vehicle) -> bool:
	for truck in trucks:
		if truck.vehicle == vehicle:
			return true
	return false


## Gives a garbage truck its blinking lights.
func _add_truck(vehicle: LaneTraffic.Vehicle) -> void:
	var truck := Truck.new()
	truck.vehicle = vehicle
	truck.next_gap = first_throw_gap
	for side: int in [-1, 1]:
		var light := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.34, 0.26, 0.26)
		mesh.material = _material(Color("ffb000"), true)
		light.mesh = mesh
		light.position = Vector3(side * 0.5, 1.72, -0.9)
		vehicle.node.add_child(light)
		truck.beacons.append(light)
	trucks.append(truck)


func _step_truck(truck: Truck, car: LaneCar, road: LaneRoad) -> void:
	var blink := int(_clock * 5.0) % 2
	for i in truck.beacons.size():
		truck.beacons[i].scale = Vector3.ONE * (1.35 if i == blink else 0.7)
	var gap := truck.vehicle.distance - car.distance
	if gap > truck.next_gap or gap < car.speed * reaction_time + 4.0:
		return
	truck.next_gap = gap - throw_every
	_throw(truck, THROWS[truck.throws % THROWS.size()], car, road)
	truck.throws += 1


func _throw(truck: Truck, is_power: bool, car: LaneCar, road: LaneRoad) -> void:
	var vehicle := truck.vehicle
	var lands_at := vehicle.distance - vehicle.half_length - 1.5
	var lanes := road.lanes_between(lands_at - 4.0, lands_at + 4.0)
	var choices: Array[int] = []
	for lane in range(lanes.x, lanes.y + 1):
		# A powerup never lures the car into the back of the row it came from.
		if is_power and lane in vehicle.free_lanes:
			choices.append(lane)
		elif not is_power and lane != vehicle.open_lane and absi(lane - vehicle.lane) <= 2:
			choices.append(lane)
	if choices.is_empty():
		return
	var power: Power = _next_power() if is_power else Power.SHIELD
	var start := Vector3(vehicle.node.position.x, 1.5, vehicle.node.position.z + vehicle.half_length)
	_add_drop(not is_power, power, road.lane_x(choices.pick_random()), lands_at, start, car)


func _add_drop(is_trash: bool, power: Power, x: float, at: float, start: Vector3, car: LaneCar) -> Drop:
	var drop := Drop.new()
	drop.is_trash = is_trash
	drop.power = power
	drop.x = x
	drop.distance = at
	drop.thrown_from = start
	drop.node = _build_trash() if is_trash else _build_power(power)
	drop.node.position = Vector3(start.x, start.y, car.distance - at)
	add_child(drop.node)
	drops.append(drop)
	return drop


## Every powerup comes up once before any of them comes back.
func _next_power() -> Power:
	if _bag.is_empty():
		_bag = [Power.SHIELD, Power.TURBO, Power.DOUBLE]
		_bag.shuffle()
	return _bag.pop_back()


func _step_drop(drop: Drop, delta: float, car: LaneCar, traffic: LaneTraffic) -> void:
	drop.flight = minf(drop.flight + delta / flight_time, 1.0)
	var under := false
	if drop.flight >= 1.0:
		for vehicle in traffic.vehicles:
			if absf(vehicle.node.position.x - drop.x) < 1.0 and absf(vehicle.distance - drop.distance) < vehicle.half_length + 0.6:
				under = true
	# Powerups float, and rise to let traffic pass. Traffic kicks trash off the road.
	var rest := 0.0
	if not drop.is_trash:
		rest = 0.75 + sin(_clock * 4.0) * 0.12 + (1.7 if under else 0.0)
	drop.height = lerpf(drop.height, rest, 1.0 - exp(-9.0 * delta))
	var arc := sin(drop.flight * PI) * 1.6
	drop.node.position = Vector3(
		lerpf(drop.thrown_from.x, drop.x, drop.flight),
		lerpf(drop.thrown_from.y, drop.height, drop.flight) + arc,
		car.distance - drop.distance)
	if drop.flight < 1.0 or not drop.is_trash:
		drop.node.rotation.y += delta * (3.0 if not drop.is_trash else 7.0)
	if under and drop.is_trash:
		_remove(drop, 1 if drop.x >= 0.0 else -1)


func _check_contact(car: LaneCar) -> void:
	for drop: Drop in drops.duplicate():
		if drop.flight < 1.0:
			continue
		var size := trash_half_size if drop.is_trash else power_half_size
		if absf(drop.distance - car.distance) > car.half_length + size:
			continue
		if absf(drop.x - car.position.x) > car.half_width + size:
			continue
		if not drop.is_trash:
			drops.erase(drop)
			drop.node.queue_free()
			picked_up.emit(drop.power)
			continue
		_remove(drop, 1 if drop.x >= car.position.x else -1)
		if car.is_smashing():
			trash_smashed.emit()
		else:
			car.lose_speed(0.85)
			trash_hit.emit()


func _remove(drop: Drop, side: int) -> void:
	drops.erase(drop)
	KnockAway.send(drop.node, side)


## A tied bag, an old tyre or a fallen bin: dull and flat on the road, unlike the powerups.
func _build_trash() -> Node3D:
	var trash := Node3D.new()
	match randi() % 4:
		0:
			var tyre: Node3D = OLD_TYRE.instantiate()
			tyre.rotation.z = PI / 2.0
			tyre.position.y = 0.18
			trash.add_child(tyre)
		1:
			var bin := _add_mesh(trash, _cylinder(0.27, 0.34, 0.85), Color("7d858f"), false)
			bin.rotation.z = PI / 2.0
			bin.position.y = 0.33
			var lid := _add_mesh(trash, _cylinder(0.36, 0.36, 0.07), Color("59616b"), false)
			lid.position = Vector3(0.62, 0.04, 0.3)
		_:
			var bag := _add_mesh(trash, _ball(0.42), Color("23272e"), false)
			bag.position.y = 0.33
			var knot := _add_mesh(trash, _ball(0.13), Color("4b525c"), false)
			knot.position.y = 0.72
	return trash


func _cylinder(top: float, bottom: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 14
	return mesh


func _ball(radius: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 1.7
	mesh.radial_segments = 10
	mesh.rings = 6
	return mesh


## Every powerup has its own shape and its name, so it never depends on colour.
func _build_power(power: Power) -> Node3D:
	var node := Node3D.new()
	var name_tag := Label3D.new()
	name_tag.text = power_name(power).to_upper()
	name_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_tag.position.y = 1.25
	name_tag.font_size = 80
	name_tag.outline_size = 26
	name_tag.pixel_size = 0.0095
	node.add_child(name_tag)
	match power:
		Power.SHIELD:
			var ball := SphereMesh.new()
			ball.radius = 0.45
			ball.height = 0.9
			_add_mesh(node, ball, Color("5ad1ff"))
			var ring := TorusMesh.new()
			ring.inner_radius = 0.55
			ring.outer_radius = 0.68
			_add_mesh(node, ring, Color.WHITE).rotation.x = PI / 2.0
		Power.TURBO:
			for i in 2:
				var arrow := PrismMesh.new()
				arrow.size = Vector3(0.95, 0.5, 0.3)
				_add_mesh(node, arrow, Color("ff8a1f")).position.y = i * 0.5 - 0.2
		Power.DOUBLE:
			var text := TextMesh.new()
			text.text = "x2"
			text.font_size = 72
			text.pixel_size = 0.014
			text.depth = 0.22
			_add_mesh(node, text, Color("ffe14d"))
	return node


static func power_name(power: Power) -> String:
	return ["Shield", "Turbo", "Double"][power]


func _add_mesh(parent: Node3D, mesh: PrimitiveMesh, color: Color, glows: bool = true) -> MeshInstance3D:
	mesh.material = _material(color, glows)
	var part := MeshInstance3D.new()
	part.mesh = mesh
	parent.add_child(part)
	return part


func _material(color: Color, glows: bool) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = glows
	material.emission = color
	material.emission_energy_multiplier = 0.45
	return material
