class_name LaneRoad
extends Node3D
## An endless straight road. A fixed set of pieces is moved from behind the car to the front.

const PIECE_LENGTH := 12.0
const PIECES := 14
const PIECES_BEHIND := 2
const BUILDINGS: Array[PackedScene] = [
	preload("res://assets/Buildings/building-a.glb"),
	preload("res://assets/Buildings/building-c.glb"),
	preload("res://assets/Buildings/building-e.glb"),
	preload("res://assets/Buildings/building-f.glb"),
]

@export var lane_count: int = 3
@export var lane_width: float = 2.2

var _pieces: Array[Node3D] = []


func _ready() -> void:
	for i in PIECES:
		var piece := _build_piece(i)
		add_child(piece)
		_pieces.append(piece)
	step(0.0)


func step(distance: float) -> void:
	var first := floori(distance / PIECE_LENGTH) - PIECES_BEHIND
	for i in PIECES:
		var index := first + i
		_pieces[posmod(index, PIECES)].position.z = distance - index * PIECE_LENGTH


func half_width() -> float:
	return lane_count * lane_width / 2.0


func lane_x(lane: int) -> float:
	return (lane - (lane_count - 1) / 2.0) * lane_width


func nearest_lane_x(x: float) -> float:
	var lane := roundi(x / lane_width + (lane_count - 1) / 2.0)
	return lane_x(clampi(lane, 0, lane_count - 1))


func _build_piece(number: int) -> Node3D:
	var piece := Node3D.new()
	var edge := half_width()
	_add_box(piece, Vector3(edge * 2.0 + 0.3, 0.1, PIECE_LENGTH), Vector3(0, -0.05, 0), Color("4a4f59"))
	for line in range(1, lane_count):
		var x := lane_x(line) - lane_width / 2.0
		for z: float in [-3.0, 3.0]:
			_add_box(piece, Vector3(0.12, 0.02, 2.8), Vector3(x, 0.01, z), Color("f4f4f0"))
	for side: int in [-1, 1]:
		_add_box(piece, Vector3(0.12, 0.02, PIECE_LENGTH), Vector3(side * (edge - 0.02), 0.01, 0), Color("f4f4f0"))
		_add_box(piece, Vector3(0.35, 0.3, PIECE_LENGTH), Vector3(side * (edge + 0.3), 0.05, 0), Color("c9c6bd"))
		var pavement := Color("a9b89a") if number % 2 == 0 else Color("9fae90")
		_add_box(piece, Vector3(24.0, 0.1, PIECE_LENGTH), Vector3(side * (edge + 12.4), 0.05, 0), pavement)
		var building: Node3D = BUILDINGS[(number * 3 + (1 if side > 0 else 0)) % BUILDINGS.size()].instantiate()
		building.scale = Vector3.ONE * 6.0
		building.position = Vector3(side * (edge + 6.2), 0.1, 0)
		building.rotation.y = -side * PI / 2.0
		piece.add_child(building)
	return piece


func _add_box(parent: Node3D, size: Vector3, at: Vector3, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	mesh.material = material
	var box := MeshInstance3D.new()
	box.mesh = mesh
	box.position = at
	parent.add_child(box)
