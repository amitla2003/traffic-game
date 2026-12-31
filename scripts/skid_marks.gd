class_name SkidMarks
extends MultiMeshInstance3D
## Dark tyre marks that a drift leaves on the road. The oldest ones are used again.

const MARKS := 320
const SHORTEST := 0.25

## Marks are placed relative to this point, which moves along so the numbers stay small.
var _origin: float = 0.0
var _next: int = 0
var _newest: float = -INF
var _last: Dictionary[Node, Vector3] = {}


func _ready() -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("23262c")
	material.roughness = 1.0
	var mesh := BoxMesh.new()
	mesh.material = material
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = MARKS
	custom_aabb = AABB(Vector3(-20, -1, -10000), Vector3(40, 2, 20000))
	reset()


func reset() -> void:
	_origin = 0.0
	_newest = -INF
	_last.clear()
	_clear()


func step(car: LaneCar) -> void:
	if car.drifting:
		if _last.is_empty() and car.distance - _newest > 60.0:
			_clear()
			_origin = car.distance
		for wheel: Node3D in car.back_wheels:
			var at := wheel.global_position
			var point := Vector3(at.x, 0.024, at.z - (car.distance - _origin))
			if wheel not in _last:
				_last[wheel] = point
			elif point.distance_to(_last[wheel]) > SHORTEST:
				_add_mark(_last[wheel], point)
				_last[wheel] = point
		_newest = car.distance
	else:
		_last.clear()
	position.z = car.distance - _origin


func _add_mark(from: Vector3, to: Vector3) -> void:
	var size := Vector3(0.2, 0.006, from.distance_to(to) + 0.05)
	var turned := Basis.looking_at(to - from, Vector3.UP).scaled_local(size)
	multimesh.set_instance_transform(_next, Transform3D(turned, (from + to) / 2.0))
	_next = (_next + 1) % MARKS


func _clear() -> void:
	_next = 0
	for i in MARKS:
		multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
