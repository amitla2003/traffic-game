extends Node3D

@export var speed: float = 15.0
@export var brake_distance: float = 4.0

@onready var agent: RoadLaneAgent = %road_lane_agent
@onready var vehicle_body: CharacterBody3D = $VehicleBody
@onready var raycast: RayCast3D = $VehicleBody/RayCast3D

func _ready() -> void:
	raycast.target_position = Vector3(0.0, 0.0, -brake_distance)
	raycast.add_exception(vehicle_body)

func _physics_process(delta: float) -> void:
	if not is_instance_valid(agent.current_lane):
		if agent.assign_nearest_lane() != OK:
			queue_free()
			return

	if raycast.is_colliding():
		return

	var next_pos := agent.move_along_lane(speed * delta)
	global_position = next_pos

	var orientation := agent.test_move_along_lane(0.05)
	if not global_position.is_equal_approx(orientation):
		look_at(orientation, Vector3.UP)
