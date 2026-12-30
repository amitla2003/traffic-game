extends Node3D

@export var player: Node3D
@export var road_tile_scene: PackedScene

@export var tile_length: float = 6.0     
# Length of your tile along the Z-axis
@export var max_tiles: int = 10       
# Maximum tiles loaded at once
@export var spawn_distance: float = 100.0 
# How far ahead to spawn tiles

var active_tiles: Array[Node3D] = []
var next_spawn_z: float = 0.0

func _ready() -> void:
	if not player or not road_tile_scene:
		push_warning("RoadManager: Please assign Player and Road Tile Scene in the Inspector!")
		return

	# Spawn initial batch of road tiles starting at origin
	for i in range(max_tiles):
		spawn_tile()

func _process(_delta: float) -> void:
	if not player:
		return

	# Check if player is close enough to the next spawn threshold (-Z is forward)
	if player.global_position.z - spawn_distance < next_spawn_z:
		spawn_tile()
		remove_oldest_tile()

func spawn_tile() -> void:
	# Explicit typing prevents "inferred from Variant" errors
	var tile: Node3D = road_tile_scene.instantiate() as Node3D
	add_child(tile)
	
	# Place the tile at the next Z position
	tile.global_position = Vector3(0, 0, next_spawn_z)
	active_tiles.append(tile)
	
	# Move the next spawn position further ahead (assuming driving into -Z)
	next_spawn_z -= tile_length

func remove_oldest_tile() -> void:
	if active_tiles.size() > max_tiles:
		var oldest_tile: Node3D = active_tiles.pop_front()
		if is_instance_valid(oldest_tile):
			oldest_tile.queue_free()
