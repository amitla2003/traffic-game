class_name LaneDrops
extends Node3D
## What special trucks throw on the road. Garbage trucks throw trash to avoid and powerups
## to collect. Fire trucks spray water that makes the car slide for a moment.
## Trash and water never end a run, and never land in the lane that leads past the truck.
## Everything lands far enough ahead of the car to react to it.

signal trash_hit
signal trash_smashed
signal picked_up(power: Power)
signal splashed

enum Kind { TRASH, POWER, WATER }
enum Power { SHIELD, TURBO, DOUBLE }

const OLD_TYRE := preload("res://assets/Vehicle Models/debris-tire.glb")
## What a garbage truck throws, in order. A powerup comes early, so a fast car also sees one.
const THROWS: Array[Kind] = [
	Kind.TRASH, Kind.POWER, Kind.TRASH, Kind.TRASH, Kind.POWER, Kind.TRASH, Kind.TRASH]
const WATER_BALLS := 7


class Drop:
	var node: Node3D
	var kind: Kind
	var power: Power
	var distance: float
	var x: float
	var thrown_from: Vector3
	var flight: float = 0.0
	var height: float = 0.0
	## A puddle only splashes once.
	var used: bool = false


class Truck:
	var vehicle: LaneTraffic.Vehicle
	var beacons: Array[Node3D] = []
	var throws: int = 0
	var next_gap: float


## The truck starts throwing when the car is this close, then once every few metres.
@export var first_throw_gap: float = 115.0
@export var throw_every: float = 15.0
@export var spray_every: float = 10.0
## The truck stops when the car would have less than this many seconds to react.
@export var reaction_time: float = 1.6
@export var flight_time: float = 0.6
@export var trash_half_size: float = 0.35
@export var power_half_size: float = 0.7
@export var puddle_half_width: float = 0.55
@export var puddle_half_length: float = 1.2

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
		if vehicle.trick != LaneTraffic.Trick.NONE and not _is_known(vehicle):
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


## What the nearest special truck in sight throws, or NONE.
func trick_ahead(car: LaneCar) -> LaneTraffic.Trick:
	var nearest := first_throw_gap + 10.0
	var trick := LaneTraffic.Trick.NONE
	for truck in trucks:
		var gap := truck.vehicle.distance - car.distance
		if gap > 5.0 and gap < nearest:
			nearest = gap
			trick = truck.vehicle.trick
	return trick


func _is_known(vehicle: LaneTraffic.Vehicle) -> bool:
	for truck in trucks:
		if truck.vehicle == vehicle:
			return true
	return false


## Gives a special truck its blinking lights.
func _add_truck(vehicle: LaneTraffic.Vehicle) -> void:
	var truck := Truck.new()
	truck.vehicle = vehicle
	truck.next_gap = first_throw_gap
	var fire := vehicle.trick == LaneTraffic.Trick.WATER
	for side: int in [-1, 1]:
		var light := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.34, 0.26, 0.26)
		mesh.material = _material(Color("2f7dff") if fire else Color("ffb000"), true)
		light.mesh = mesh
		light.position = Vector3(side * 0.5, 1.8 if fire else 1.72, -0.9)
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
	if truck.vehicle.trick == LaneTraffic.Trick.WATER:
		truck.next_gap = gap - spray_every
		_throw(truck, Kind.WATER, car, road)
	else:
		truck.next_gap = gap - throw_every
		_throw(truck, THROWS[truck.throws % THROWS.size()], car, road)
	truck.throws += 1


func _throw(truck: Truck, kind: Kind, car: LaneCar, road: LaneRoad) -> void:
	var vehicle := truck.vehicle
	var lands_at := vehicle.distance - vehicle.half_length - (4.0 if kind == Kind.WATER else 1.5)
	var lanes := road.lanes_between(lands_at - 4.0, lands_at + 4.0)
	var choices: Array[int] = []
	for lane in range(lanes.x, lanes.y + 1):
		# A powerup never lures the car into the back of the row it came from.
		if kind == Kind.POWER:
			if lane in vehicle.free_lanes:
				choices.append(lane)
		elif lane != vehicle.open_lane and absi(lane - vehicle.lane) <= 2:
			choices.append(lane)
	if choices.is_empty():
		return
	var power: Power = _next_power() if kind == Kind.POWER else Power.SHIELD
	var start := Vector3(vehicle.node.position.x, 1.5, vehicle.node.position.z + vehicle.half_length)
	_add_drop(kind, power, road.lane_x(choices.pick_random()), lands_at, start, car)


func _add_drop(kind: Kind, power: Power, x: float, at: float, start: Vector3, car: LaneCar) -> Drop:
	var drop := Drop.new()
	drop.kind = kind
	drop.power = power
	drop.x = x
	drop.distance = at
	drop.thrown_from = start
	match kind:
		Kind.TRASH:
			drop.node = _build_trash()
		Kind.POWER:
			drop.node = _build_power(power)
		Kind.WATER:
			drop.node = _build_water()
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
	if drop.kind == Kind.WATER:
		_step_water(drop, car)
		return
	var is_trash := drop.kind == Kind.TRASH
	var under := false
	if drop.flight >= 1.0:
		for vehicle in traffic.vehicles:
			if absf(vehicle.node.position.x - drop.x) < 1.0 and absf(vehicle.distance - drop.distance) < vehicle.half_length + 0.6:
				under = true
	# Powerups float, and rise to let traffic pass. Traffic kicks trash off the road.
	var rest := 0.0
	if not is_trash:
		rest = 0.75 + sin(_clock * 4.0) * 0.12 + (1.7 if under else 0.0)
	drop.height = lerpf(drop.height, rest, 1.0 - exp(-9.0 * delta))
	var arc := sin(drop.flight * PI) * 1.6
	drop.node.position = Vector3(
		lerpf(drop.thrown_from.x, drop.x, drop.flight),
		lerpf(drop.thrown_from.y, drop.height, drop.flight) + arc,
		car.distance - drop.distance)
	if drop.flight < 1.0 or not is_trash:
		drop.node.rotation.y += delta * (7.0 if is_trash else 3.0)
	if under and is_trash:
		_remove(drop, 1 if drop.x >= 0.0 else -1)


## The water flies as a row of balls, and the puddle grows where they land.
func _step_water(drop: Drop, car: LaneCar) -> void:
	drop.node.position = Vector3(drop.x, 0, car.distance - drop.distance)
	for i in WATER_BALLS:
		var ball: Node3D = drop.node.get_child(i)
		var flown := drop.flight * 1.6 - i * 0.1
		ball.visible = flown > 0.0 and flown < 1.0
		ball.position = Vector3(
			lerpf(drop.thrown_from.x - drop.x, 0.0, flown),
			lerpf(drop.thrown_from.y, 0.0, flown) + sin(flown * PI) * 1.3,
			lerpf(-4.0, 0.0, flown))
	var size := smoothstep(0.55, 1.0, drop.flight)
	drop.node.get_child(WATER_BALLS).scale = Vector3(maxf(size, 0.01), 1, maxf(size, 0.01))


func _check_contact(car: LaneCar) -> void:
	for drop: Drop in drops.duplicate():
		if drop.flight < 1.0 or drop.used or not _touches(drop, car):
			continue
		match drop.kind:
			Kind.TRASH:
				_remove(drop, 1 if drop.x >= car.position.x else -1)
				if car.is_smashing():
					trash_smashed.emit()
				else:
					car.lose_speed(0.85)
					trash_hit.emit()
			Kind.POWER:
				drops.erase(drop)
				drop.node.queue_free()
				picked_up.emit(drop.power)
			Kind.WATER:
				drop.used = true
				splashed.emit()


func _touches(drop: Drop, car: LaneCar) -> bool:
	var size := Vector2.ONE * trash_half_size
	if drop.kind == Kind.POWER:
		size = Vector2.ONE * power_half_size
	elif drop.kind == Kind.WATER:
		size = Vector2(puddle_half_width, puddle_half_length)
	return absf(drop.x - car.position.x) < car.half_width + size.x \
		and absf(drop.distance - car.distance) < car.half_length + size.y


func _remove(drop: Drop, side: int) -> void:
	drops.erase(drop)
	KnockAway.send(drop.node, side)


## A tied bag, an old tyre or a fallen bin. Light against the dark road, so it is easy to see
## without telling colours apart, and flat on the ground, unlike the powerups.
func _build_trash() -> Node3D:
	var trash := Node3D.new()
	match randi() % 4:
		0:
			var tyre: Node3D = OLD_TYRE.instantiate()
			tyre.rotation.z = PI / 2.0
			tyre.position.y = 0.18
			trash.add_child(tyre)
			var hub := _add_mesh(trash, _cylinder(0.17, 0.17, 0.04), Color("eef1f4"), false)
			hub.position.y = 0.36
		1:
			var bin := _add_mesh(trash, _cylinder(0.27, 0.34, 0.85), Color("d5dbe1"), false)
			bin.rotation.z = PI / 2.0
			bin.position.y = 0.33
			var lid := _add_mesh(trash, _cylinder(0.36, 0.36, 0.07), Color("eef1f4"), false)
			lid.position = Vector3(0.62, 0.04, 0.3)
		_:
			var bag := _add_mesh(trash, _ball(0.42), Color("eef1f4"), false)
			bag.position.y = 0.33
			var knot := _add_mesh(trash, _ball(0.13), Color("3a4049"), false)
			knot.position.y = 0.72
	return trash


func _build_water() -> Node3D:
	var water := Node3D.new()
	for i in WATER_BALLS:
		_add_mesh(water, _ball(0.24 - i * 0.015), Color("a9e4ff"))
	var puddle := Node3D.new()
	water.add_child(puddle)
	# A white edge and ripples, so the puddle also stands out by its shape.
	var rings := [[0.98, Color.WHITE], [0.88, Color("6cc4ee")], [0.5, Color("d8f3ff")], [0.42, Color("6cc4ee")]]
	for i in rings.size():
		var ring := _cylinder(rings[i][0], rings[i][0], 0.01)
		ring.radial_segments = 24
		var part := _add_mesh(puddle, ring, rings[i][1], false)
		part.position.y = 0.03 + i * 0.006
		part.scale.z = 1.45
	return water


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
