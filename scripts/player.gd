extends CharacterBody3D

@export var walk_speed := 4.5
@export var sprint_speed := 8.0
@export var aim_speed := 2.8
@export var acceleration := 14.0
@export var jump_velocity := 6.2
@export var jump_gravity := 18.0
@export var fall_gravity := 25.0
@export var rotation_speed := 12.0
@export var mouse_sensitivity := 0.0025
@export var enter_vehicle_range := 3.2

@export var normal_spring_length := 3.5
@export var aim_spring_length := 1.6
@export var normal_fov := 75.0
@export var aim_fov := 55.0
@export var normal_side_offset := 0.25
@export var aim_side_offset := 0.65
@export var normal_pivot_y := 1.5
@export var aim_pivot_y := 1.65
@export var aim_zoom_speed := 12.0

@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var visual: Node3D = $Visual
@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D

var in_vehicle := false


func _ready() -> void:
	# Evita que el brazo de la camara colisione con la capsula del propio jugador.
	spring_arm.add_excluded_object(get_rid())
	camera.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if in_vehicle:
		return

	if event.is_action_pressed("ui_cancel"):
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if event.is_action_pressed("interact"):
		if _try_enter_nearest_vehicle():
			get_viewport().set_input_as_handled()
			return

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sens := mouse_sensitivity * 0.65 if Input.is_action_pressed("aim") else mouse_sensitivity
		camera_pivot.rotation.y -= event.relative.x * sens
		camera_pivot.rotation.x = clampf(
			camera_pivot.rotation.x - event.relative.y * sens,
			deg_to_rad(-65.0),
			deg_to_rad(45.0)
		)


func _physics_process(delta: float) -> void:
	if in_vehicle:
		return

	if not is_on_floor():
		var current_gravity := jump_gravity if velocity.y > 0.0 else fall_gravity
		velocity.y -= current_gravity * delta

	if Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = jump_velocity

	var is_aiming := Input.is_action_pressed("aim")
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	# Solo se usa el giro horizontal (Y) de la camara para que mirar al suelo no frene el avance.
	var direction := Vector3(input_dir.x, 0.0, input_dir.y).rotated(Vector3.UP, camera_pivot.rotation.y)

	var target_speed := walk_speed
	if is_aiming:
		target_speed = aim_speed
	elif Input.is_action_pressed("sprint"):
		target_speed = sprint_speed

	var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(direction * target_speed, acceleration * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z

	if is_aiming:
		visual.rotation.y = lerp_angle(visual.rotation.y, camera_pivot.rotation.y, rotation_speed * 1.5 * delta)
	elif direction.length_squared() > 0.001:
		var target_angle := atan2(-direction.x, -direction.z)
		visual.rotation.y = lerp_angle(visual.rotation.y, target_angle, rotation_speed * delta)

	var desired_side := aim_side_offset if is_aiming else normal_side_offset
	var safe_side := _get_safe_side_offset(desired_side)
	var target_pivot_y := aim_pivot_y if is_aiming else normal_pivot_y
	var target_length := aim_spring_length if is_aiming else normal_spring_length
	var target_fov := aim_fov if is_aiming else normal_fov

	spring_arm.position.x = lerpf(spring_arm.position.x, safe_side, aim_zoom_speed * delta)
	camera_pivot.position.y = lerpf(camera_pivot.position.y, target_pivot_y, aim_zoom_speed * delta)
	spring_arm.spring_length = lerpf(spring_arm.spring_length, target_length, aim_zoom_speed * delta)
	camera.fov = lerpf(camera.fov, target_fov, aim_zoom_speed * delta)

	move_and_slide()


func on_enter_vehicle() -> void:
	in_vehicle = true
	velocity = Vector3.ZERO
	visual.visible = false
	collision_shape.set_deferred("disabled", true)


func on_exit_vehicle(spawn_pos: Vector3, face_yaw: float) -> void:
	global_position = spawn_pos
	velocity = Vector3.ZERO
	visual.rotation.y = face_yaw
	camera_pivot.rotation = Vector3(0.0, face_yaw, 0.0)
	visual.visible = true
	collision_shape.set_deferred("disabled", false)
	in_vehicle = false
	camera.make_current()


func _try_enter_nearest_vehicle() -> bool:
	var nearest = null
	var best_dist := enter_vehicle_range
	for node in get_tree().get_nodes_in_group("vehicles"):
		if node is Node3D:
			var dist := global_position.distance_to(node.global_position)
			if dist < best_dist:
				best_dist = dist
				nearest = node
	if nearest != null:
		nearest.enter_vehicle(self)
		return true
	return false


func _get_safe_side_offset(desired_offset: float) -> float:
	var origin := camera_pivot.global_position
	var right_dir := camera_pivot.global_basis.x.normalized()
	var margin := 0.15
	var query := PhysicsRayQueryParameters3D.create(origin, origin + right_dir * (desired_offset + margin))
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		return maxf(0.0, origin.distance_to(hit["position"]) - margin)
	return desired_offset
