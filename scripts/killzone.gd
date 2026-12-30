extends Area3D

func _ready() -> void:
	# Connect the collision signal programmatically
	body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node3D) -> void:
	# Check if the object entering the area is the Player
	if body.name == "Player" or body.is_in_group("player"):
		reset_player(body)

func reset_player(player: Node3D) -> void:
	# Reset position back to the origin (or your spawn point)
	player.global_position = Vector3(0,0.1,0)
	
	# Stop any lingering movement speed/velocity
	if "current_speed" in player:
		player.current_speed = 0.0
	
	if "velocity" in player:
		player.velocity = Vector3.ZERO
		
	# Reset rotation so the car faces forward again
	player.global_rotation = Vector3.ZERO
