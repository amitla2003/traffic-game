extends CharacterBody3D

@export_group("Car Physics")
@export var max_speed: float = 20.0
@export var acceleration: float = 15.0
@export var friction: float = 10.0
@export var gravity: float = 9.8

@export_group("Steering Settings")
@export var max_steer_angle: float = 360.0  # Maximum turning angle in degrees (-30° to +30°)
@export var turn_speed: float = 60.0       # How fast the car turns (degrees per second)
@export var return_speed: float = 0.0     # How fast the car auto-centers back to 0°

var current_speed: float = 0.0

func _physics_process(delta: float) -> void:
	# 1. Apply Gravity if off the ground
	if not is_on_floor():
		velocity.y -= gravity * delta

	# 2. Get Input Directions
	# Accelerate (W / Up) and Reverse/Brake (S / Down)
	var forward_input := Input.get_axis("ui_down", "ui_up")
	# Steering Left (A) and Right (D)
	var steer_input := Input.get_axis("ui_right", "ui_left")

	# 3. Handle Forward & Backward Acceleration
	if forward_input != 0.0:
		current_speed = move_toward(current_speed, forward_input * max_speed, acceleration * delta)
	else:
		# Apply friction when no input is pressed
		current_speed = move_toward(current_speed, 0.0, friction * delta)

	# 4. Handle Steering & Angle-Clamped Rotation (Degrees)
	if abs(current_speed) > 0.1:
		var steer_direction := 1.0 if current_speed >= 0 else -1.0
		
		if steer_input != 0.0:
			# Actively turn the car in degrees
			rotation_degrees.y += steer_input * turn_speed * steer_direction * delta
		else:
			# Auto-center the car back to 0 degrees when steering is released
			rotation_degrees.y = move_toward(rotation_degrees.y, 0.0, return_speed * delta)

		# Hard clamp the rotation within [-max_steer_angle, +max_steer_angle]
		rotation_degrees.y = clampf(rotation_degrees.y, -max_steer_angle, max_steer_angle)

	# 5. Calculate Forward Velocity Vector
	# transform.basis.z points backward in Godot 3D, so -basis.z is forward
	var forward_vector := -transform.basis.z
	velocity.x = forward_vector.x * current_speed
	velocity.z = forward_vector.z * current_speed

	# 6. Apply Movement
	move_and_slide()
