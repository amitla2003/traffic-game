extends Node

@export var traffic_suv_scene: PackedScene = preload("res://scenes/traffic_suv.tscn")
@export var spawn_interval: float = 2.5
@export var min_speed: float = 12.0
@export var max_speed: float = 18.0

@onready var road_container: RoadContainer = $"../RoadManager/RoadContainer"

var spawn_timer: float = 0.0

func _process(delta: float) -> void:
	spawn_timer += delta
	if spawn_timer >= spawn_interval:
		spawn_timer = 0.0
		spawn_vehicle()

func spawn_vehicle() -> void:
	var lanes: Array[RoadLane] = []
	for node in road_container.get_tree().get_nodes_in_group("road_lanes"):
		if node is RoadLane and not node.transition:
			lanes.append(node)
	if lanes.is_empty():
		return

	var selected_lane: RoadLane = lanes.pick_random()
	var suv_instance = traffic_suv_scene.instantiate()
	suv_instance.speed = randf_range(min_speed, max_speed)
	add_child(suv_instance)
	suv_instance.global_position = selected_lane.get_lane_start()

	var agent: RoadLaneAgent = suv_instance.get_node("%road_lane_agent")
	agent.assign_lane(selected_lane)
