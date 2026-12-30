
extends Camera3D

@export var target: Node3D
@export var offset: Vector3 = Vector3(0, 5, 8) # Height (Y) and distance behind (Z)
@export var follow_speed: float = 5.0

func _physics_process(delta: float) -> void:
	if not target:
		return
		
	# Desired position relative to player
	var target_position := target.global_position + offset
	
	# Smoothly move towards target position using lerp
	global_position = global_position.lerp(target_position, follow_speed * delta)
	
	# Keep camera looking directly at the player
	look_at(target.global_position, Vector3.UP)
