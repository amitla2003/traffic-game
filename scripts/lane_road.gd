class_name LaneRoad
extends Node3D
## An endless straight road where lanes are added and removed along the way.
## Lane 0 is the middle one, negative lanes are left of it and positive lanes are right of it.
## A lane never moves sideways: only the edges of the road do.
## A fixed set of pieces is moved from behind the car to the front.

const PIECE_LENGTH := 12.0
const PIECES := 14
const PIECES_BEHIND := 2
## How much road it takes for a lane to appear or disappear. Must be whole pieces.
const TAPER := 36.0
## Arrows on the road start this far before a lane ends.
const WARNING := 84.0
## Lanes go from -OUTER_LANE to OUTER_LANE.
const OUTER_LANE := 2
const FEWEST_LANES := 2
## How far ahead the lane changes are decided. Traffic needs to know them early.
const PLAN_AHEAD := 700.0
const TOWN: Array[PackedScene] = [
	preload("res://assets/Buildings/building-a.glb"),
	preload("res://assets/Buildings/building-b.glb"),
	preload("res://assets/Buildings/building-c.glb"),
	preload("res://assets/Buildings/building-d.glb"),
	preload("res://assets/Buildings/building-e.glb"),
	preload("res://assets/Buildings/building-f.glb"),
	preload("res://assets/Buildings/building-g.glb"),
	preload("res://assets/Buildings/building-h.glb"),
	preload("res://assets/Buildings/building-i.glb"),
	preload("res://assets/Buildings/building-j.glb"),
	preload("res://assets/Buildings/building-k.glb"),
]
const DOWNTOWN: Array[PackedScene] = [
	preload("res://assets/Buildings/building-l.glb"),
	preload("res://assets/Buildings/building-m.glb"),
	preload("res://assets/Buildings/building-n.glb"),
	preload("res://assets/Buildings/building-skyscraper-a.glb"),
	preload("res://assets/Buildings/building-skyscraper-b.glb"),
	preload("res://assets/Buildings/building-skyscraper-c.glb"),
	preload("res://assets/Buildings/building-skyscraper-d.glb"),
	preload("res://assets/Buildings/building-skyscraper-e.glb"),
]
## The city changes between town and downtown after this many pieces.
const DISTRICT := 40
const BUILDING_SCALE := 6.0
## The pavement between the road and the buildings.
const PAVEMENT := 3.4
const CONE := preload("res://assets/Vehicle Models/cone.glb")
const WHITE := Color("f4f4f0")


## A stretch of road with the same lanes. The change from the stretch before it
## happens in the first TAPER metres.
class Section:
	var start: float
	var left: int
	var right: int

	func _init(from: float, left_lane: int, right_lane: int) -> void:
		start = from
		left = left_lane
		right = right_lane


## A lane that disappears: which one, on which side of the road, and from where.
class LaneEnd:
	var lane: int
	var side: int
	var start: float


## A building with the room it takes up.
class Building:
	var scene: PackedScene
	var node: Node3D
	var depth: float


class Piece:
	var node: Node3D
	var index: int
	var sides: Dictionary[int, Node3D] = {}
	var buildings: Dictionary[int, Building] = {}
	var dashes: Array[Node3D] = []
	var arrow: Node3D
	var sign_post: Node3D
	var sign_text: Label3D
	var cones: Array[Node3D] = []


@export var lane_width: float = 2.2
## Metres until the first change, and between later ones, counted in pieces.
@export var first_change_pieces: int = 20
@export var fewest_pieces: int = 15
@export var most_pieces: int = 26

var _pieces: Array[Piece] = []
var _sections: Array[Section] = []
## Buildings that aren't on the road right now, to use again.
var _spare: Dictionary[PackedScene, Array] = {}
var _materials: Dictionary[Color, StandardMaterial3D] = {}


func _ready() -> void:
	for i in PIECES:
		var piece := _build_piece(i)
		add_child(piece.node)
		_pieces.append(piece)
	reset()


func reset() -> void:
	_sections = [Section.new(-INF, -1, 1)]
	_plan_until(PLAN_AHEAD)
	var first := -PIECES_BEHIND
	for i in PIECES:
		_dress(_pieces[posmod(first + i, PIECES)], first + i)
	step(0.0)


func step(distance: float) -> void:
	_plan_until(distance + PLAN_AHEAD)
	while _sections.size() > 2 and _sections[2].start < distance - 100.0:
		_sections.pop_front()
	var first := floori(distance / PIECE_LENGTH) - PIECES_BEHIND
	for i in PIECES:
		var index := first + i
		var piece := _pieces[posmod(index, PIECES)]
		if piece.index != index:
			_dress(piece, index)
		piece.node.position.z = distance - index * PIECE_LENGTH


func lane_x(lane: int) -> float:
	return lane * lane_width


## Where the road ends on one side (-1 left, 1 right) at this point.
func edge(side: int, distance: float) -> float:
	var i := _section_at(distance)
	var here := _section_edge(_sections[i], side)
	if i == 0:
		return here
	var done := clampf((distance - _sections[i].start) / TAPER, 0.0, 1.0)
	return lerpf(_section_edge(_sections[i - 1], side), here, done)


## The first and last lane that are fully there the whole way between two points.
func lanes_between(from: float, to: float) -> Vector2i:
	var lanes := Vector2i(-OUTER_LANE, OUTER_LANE)
	for i in _sections.size():
		var section := _sections[i]
		var end := _sections[i + 1].start + TAPER if i + 1 < _sections.size() else INF
		if section.start <= to and end > from:
			lanes.x = maxi(lanes.x, section.left)
			lanes.y = mini(lanes.y, section.right)
	return lanes


func nearest_lane(x: float, lanes: Vector2i) -> int:
	return clampi(roundi(x / lane_width), lanes.x, lanes.y)


## Where a lane starts to disappear after this point, or INF if that isn't planned yet.
func lane_end(lane: int, after: float) -> float:
	for section in _sections:
		if section.start > after and (lane < section.left or lane > section.right):
			return section.start
	return INF


## The first lane that is ending somewhere between two points, or null.
func ending_lane(from: float, to: float) -> LaneEnd:
	for i in range(1, _sections.size()):
		var before := _sections[i - 1]
		var section := _sections[i]
		if section.start > to or section.start + TAPER < from:
			continue
		if section.right < before.right or section.left > before.left:
			var ending := LaneEnd.new()
			ending.side = 1 if section.right < before.right else -1
			ending.lane = before.right if ending.side > 0 else before.left
			ending.start = section.start
			return ending
	return null


func _section_at(distance: float) -> int:
	for i in range(_sections.size() - 1, 0, -1):
		if distance >= _sections[i].start:
			return i
	return 0


func _section_edge(section: Section, side: int) -> float:
	return ((section.right if side > 0 else section.left) + side * 0.5) * lane_width


func _plan_until(distance: float) -> void:
	while _sections[-1].start < distance:
		var last := _sections[-1]
		var first_change := last.start == -INF
		var options: Array[Vector2i] = []
		if last.left > -OUTER_LANE:
			options.append(Vector2i(last.left - 1, last.right))
		if last.right < OUTER_LANE:
			options.append(Vector2i(last.left, last.right + 1))
		# The first change always adds a lane, for an easy start.
		if not first_change and last.right - last.left + 1 > FEWEST_LANES:
			options.append(Vector2i(last.left + 1, last.right))
			options.append(Vector2i(last.left, last.right - 1))
		var lanes: Vector2i = options.pick_random()
		# Changes start exactly where a piece starts, so each piece has straight edges.
		var start := first_change_pieces * PIECE_LENGTH - PIECE_LENGTH / 2.0
		if not first_change:
			start = last.start + randi_range(fewest_pieces, most_pieces) * PIECE_LENGTH
		_sections.append(Section.new(start, lanes.x, lanes.y))


## Makes a piece look like the part of the road it now stands for.
func _dress(piece: Piece, index: int) -> void:
	piece.index = index
	var centre := index * PIECE_LENGTH
	var near := centre - PIECE_LENGTH / 2.0
	var far := centre + PIECE_LENGTH / 2.0
	for side: int in piece.sides:
		var near_x := edge(side, near + 0.001)
		var far_x := edge(side, far - 0.001)
		# Leaning the side sideways follows the edge where a lane comes or goes.
		var lean := Vector3((near_x - far_x) / PIECE_LENGTH, 0, 1)
		piece.sides[side].transform = Transform3D(
			Basis(Vector3.RIGHT, Vector3.UP, lean), Vector3((near_x + far_x) / 2.0, 0, 0))
		_place_building(piece, side, index)
		var building := piece.buildings[side]
		building.node.position.x = side * (maxf(side * near_x, side * far_x) + PAVEMENT + building.depth / 2.0)
	for dash in piece.dashes:
		var at := centre - dash.position.z
		dash.visible = dash.position.x > edge(-1, at) + 0.7 and dash.position.x < edge(1, at) - 0.7
	_dress_warning(piece, centre, near, far)


## Always the same building for the same place, and never the same one twice in a row.
func _pick_building(index: int, side: int) -> PackedScene:
	var district := floori(index / float(DISTRICT))
	var kinds := TOWN if posmod(district, 2) == 0 else DOWNTOWN
	var round_number := floori(index / float(kinds.size()))
	return kinds[posmod(index * 5 + round_number * 2 + district + (3 if side > 0 else 0), kinds.size())]


func _place_building(piece: Piece, side: int, index: int) -> void:
	var scene := _pick_building(index, side)
	var old: Building = piece.buildings.get(side)
	if old:
		if old.scene == scene:
			return
		piece.node.remove_child(old.node)
		_spare[old.scene].append(old)
	if scene not in _spare:
		_spare[scene] = []
	var building: Building = _spare[scene].pop_back() if not _spare[scene].is_empty() else _build_building(scene)
	building.node.rotation.y = -side * PI / 2.0
	piece.node.add_child(building.node)
	piece.buildings[side] = building


func _build_building(scene: PackedScene) -> Building:
	var building := Building.new()
	building.scene = scene
	building.node = scene.instantiate()
	var size := model_size(building.node)
	# Wide buildings are a bit smaller, so they stay on their own piece.
	var scaling := minf(BUILDING_SCALE, (PIECE_LENGTH - 0.3) / size.x)
	building.node.scale = Vector3.ONE * scaling
	building.node.position.y = 0.1
	building.depth = size.z * scaling
	return building


## The size of a model, all its parts together.
static func model_size(model: Node3D) -> Vector3:
	var box := AABB()
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var place := part.transform
		var parent := part.get_parent() as Node3D
		while parent and parent != model:
			place = parent.transform * place
			parent = parent.get_parent() as Node3D
		var part_box := place * part.get_aabb()
		box = part_box if box.size == Vector3.ZERO else box.merge(part_box)
	return box.size


## Buildings that aren't on the road aren't part of the scene, so clean them up here.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for buildings: Array in _spare.values():
			for building: Building in buildings:
				building.node.free()


func _dress_warning(piece: Piece, centre: float, near: float, far: float) -> void:
	piece.arrow.hide()
	piece.sign_post.hide()
	for cone in piece.cones:
		cone.hide()
	var ending := ending_lane(near + 1.0, far + WARNING)
	if ending == null:
		return
	if near < ending.start - 1.0:
		piece.arrow.position.x = lane_x(ending.lane)
		piece.arrow.rotation.y = ending.side * 0.22
		piece.arrow.show()
		var pieces_left := roundi((ending.start - near) / PIECE_LENGTH)
		if pieces_left == 6 or pieces_left == 2:
			piece.sign_post.position.x = edge(ending.side, centre) + ending.side * 1.5
			piece.sign_text.text = "LANE\nENDS\n%s" % ("<<<" if ending.side > 0 else ">>>")
			piece.sign_post.show()
	else:
		for cone in piece.cones:
			cone.position.x = edge(ending.side, centre - cone.position.z) + ending.side * 0.3
			cone.show()


func _build_piece(number: int) -> Piece:
	var piece := Piece.new()
	piece.node = Node3D.new()
	var widest := (OUTER_LANE * 2 + 1) * lane_width + 0.6
	_add_box(piece.node, Vector3(widest, 0.1, PIECE_LENGTH), Vector3(0, -0.05, 0), Color("4a4f59"))
	for lane in range(-OUTER_LANE, OUTER_LANE):
		for z: float in [-3.0, 3.0]:
			var x := lane_x(lane) + lane_width / 2.0
			piece.dashes.append(_add_box(piece.node, Vector3(0.12, 0.02, 2.8), Vector3(x, 0.01, z), WHITE))
	for side: int in [-1, 1]:
		var border := Node3D.new()
		piece.node.add_child(border)
		piece.sides[side] = border
		_add_box(border, Vector3(0.12, 0.02, PIECE_LENGTH), Vector3(side * -0.02, 0.01, 0), WHITE)
		_add_box(border, Vector3(0.35, 0.3, PIECE_LENGTH), Vector3(side * 0.3, 0.05, 0), Color("c9c6bd"))
		var pavement := Color("a9b89a") if number % 2 == 0 else Color("9fae90")
		_add_box(border, Vector3(24.0, 0.1, PIECE_LENGTH), Vector3(side * 12.4, 0.05, 0), pavement)
	piece.arrow = _build_arrow()
	piece.node.add_child(piece.arrow)
	_build_sign(piece)
	for z: float in [-4.0, 0.0, 4.0]:
		var cone: Node3D = CONE.instantiate()
		cone.position = Vector3(0, 0.2, z)
		piece.node.add_child(cone)
		piece.cones.append(cone)
	return piece


## An arrow painted on the road. It points away from the car.
func _build_arrow() -> Node3D:
	var arrow := Node3D.new()
	_add_box(arrow, Vector3(0.26, 0.02, 2.6), Vector3(0, 0.01, 0.8), WHITE)
	var head := MeshInstance3D.new()
	var shape := PrismMesh.new()
	shape.size = Vector3(1.0, 1.5, 0.02)
	shape.material = _material(WHITE)
	head.mesh = shape
	head.position = Vector3(0, 0.01, -1.2)
	head.rotation.x = -PI / 2.0
	arrow.add_child(head)
	return arrow


func _build_sign(piece: Piece) -> void:
	var post := Node3D.new()
	_add_box(post, Vector3(0.12, 1.6, 0.12), Vector3(0, 0.8, 0), Color("6f747c"))
	_add_box(post, Vector3(1.75, 1.75, 0.08), Vector3(0, 2.1, 0), Color("1d2128"))
	_add_box(post, Vector3(1.6, 1.6, 0.1), Vector3(0, 2.1, 0), Color("ffd23f"))
	var text := Label3D.new()
	text.position = Vector3(0, 2.1, 0.07)
	text.font_size = 96
	text.pixel_size = 0.005
	text.line_spacing = -24.0
	text.outline_size = 0
	text.modulate = Color("1d2128")
	post.add_child(text)
	piece.node.add_child(post)
	piece.sign_post = post
	piece.sign_text = text


func _add_box(parent: Node3D, size: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = _material(color)
	var box := MeshInstance3D.new()
	box.mesh = mesh
	box.position = at
	parent.add_child(box)
	return box


func _material(color: Color) -> StandardMaterial3D:
	if color not in _materials:
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 1.0
		_materials[color] = material
	return _materials[color]
