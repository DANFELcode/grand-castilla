extends VehicleBody3D

@export var max_engine_force := 3800.0
@export var reverse_force := 2200.0
@export var max_speed_kmh := 110.0
@export var max_reverse_kmh := 35.0
@export var service_brake := 90.0
@export var handbrake_force := 260.0
@export var handbrake_slip := 1.15
@export var parking_brake := 45.0
@export var low_speed_steer := 0.52
@export var high_speed_steer := 0.28
@export var steer_speed := 4.5
@export var mouse_sensitivity := 0.0025

@onready var wheel_fl: VehicleWheel3D = $WheelFL
@onready var wheel_fr: VehicleWheel3D = $WheelFR
@onready var wheel_bl: VehicleWheel3D = $WheelBL
@onready var wheel_br: VehicleWheel3D = $WheelBR
@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D
@onready var exit_point: Marker3D = $ExitPoint

var driver = null
var mouse_idle_time := 2.0
var exit_cooldown := 0.0
var base_rear_slip := 3.3


func _ready() -> void:
	add_to_group("vehicles")
	spring_arm.add_excluded_object(get_rid())
	if is_zero_approx(angular_damp):
		angular_damp = 0.8
	# Mas agarre atras que adelante evita trompos involuntarios al doblar rapido.
	if wheel_bl.wheel_friction_slip < wheel_fl.wheel_friction_slip:
		wheel_fl.wheel_friction_slip = 4.2
		wheel_fr.wheel_friction_slip = 4.2
		wheel_bl.wheel_friction_slip = 4.8
		wheel_br.wheel_friction_slip = 4.8
	base_rear_slip = wheel_bl.wheel_friction_slip
	brake = parking_brake
	camera_pivot.top_level = true
	_sync_camera_behind_car()


func _unhandled_input(event: InputEvent) -> void:
	if driver == null:
		return

	if event.is_action_pressed("ui_cancel"):
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if event.is_action_pressed("interact") and exit_cooldown <= 0.0:
		get_viewport().set_input_as_handled()
		exit_vehicle()
		return

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		mouse_idle_time = 0.0
		camera_pivot.rotation.y -= event.relative.x * mouse_sensitivity
		camera_pivot.rotation.x = clampf(
			camera_pivot.rotation.x - event.relative.y * mouse_sensitivity,
			deg_to_rad(-45.0),
			deg_to_rad(15.0)
		)


func _process(delta: float) -> void:
	if driver == null:
		return

	camera_pivot.global_position = global_position + Vector3(0.0, 1.6, 0.0)

	var forward_speed := linear_velocity.dot(global_basis.z)
	var speed_kmh := absf(forward_speed) * 3.6
	mouse_idle_time += delta
	if mouse_idle_time > 1.2 and speed_kmh > 3.0:
		var forward_flat := Vector3(global_basis.z.x, 0.0, global_basis.z.z).normalized()
		if forward_flat.length_squared() > 0.001:
			var reversing := forward_speed < -1.5 and Input.is_action_pressed("move_backward")
			var look_dir := -forward_flat if reversing else forward_flat
			var target_yaw := atan2(-look_dir.x, -look_dir.z)
			camera_pivot.rotation.y = lerp_angle(camera_pivot.rotation.y, target_yaw, 4.5 * delta)
			camera_pivot.rotation.x = lerpf(camera_pivot.rotation.x, deg_to_rad(-12.0), 3.0 * delta)


func _physics_process(delta: float) -> void:
	if driver == null:
		engine_force = 0.0
		steering = move_toward(steering, 0.0, steer_speed * 2.0 * delta)
		brake = parking_brake
		return

	if exit_cooldown > 0.0:
		exit_cooldown -= delta

	driver.global_position = global_position + Vector3(0.0, 2.5, 0.0)

	var forward_speed := linear_velocity.dot(global_basis.z)
	var speed_kmh := absf(forward_speed) * 3.6
	var speed_ratio := clampf(speed_kmh / max_speed_kmh, 0.0, 1.0)

	var steer_limit := lerpf(low_speed_steer, high_speed_steer, speed_ratio)
	var steer_input := Input.get_axis("move_right", "move_left")
	var current_steer_rate := steer_speed * 2.2 if is_zero_approx(steer_input) else steer_speed
	steering = move_toward(steering, steer_input * steer_limit, current_steer_rate * delta)

	var throttle := Input.get_action_strength("move_forward")
	var reverse_in := Input.get_action_strength("move_backward")

	engine_force = 0.0
	brake = 0.0

	if throttle > 0.0:
		if forward_speed < -1.0:
			brake = service_brake
		elif speed_kmh < max_speed_kmh:
			engine_force = max_engine_force * throttle * (1.0 - speed_ratio * 0.35)
	elif reverse_in > 0.0:
		if forward_speed > 1.0:
			brake = service_brake
		elif speed_kmh < max_reverse_kmh:
			engine_force = -reverse_force * reverse_in

	if Input.is_action_pressed("handbrake"):
		if throttle > 0.0:
			engine_force *= 0.45
			wheel_bl.brake = handbrake_force * 0.2
			wheel_br.brake = handbrake_force * 0.2
		else:
			engine_force = 0.0
			wheel_bl.brake = handbrake_force
			wheel_br.brake = handbrake_force
		wheel_bl.wheel_friction_slip = handbrake_slip
		wheel_br.wheel_friction_slip = handbrake_slip
	else:
		wheel_bl.wheel_friction_slip = base_rear_slip
		wheel_br.wheel_friction_slip = base_rear_slip


func enter_vehicle(new_driver: Node3D) -> void:
	driver = new_driver
	add_collision_exception_with(new_driver)
	exit_cooldown = 0.25
	mouse_idle_time = 2.0
	brake = 0.0
	_sync_camera_behind_car()
	driver.on_enter_vehicle()
	camera.make_current()


func exit_vehicle() -> void:
	var old_driver = driver
	driver = null
	engine_force = 0.0
	wheel_bl.wheel_friction_slip = base_rear_slip
	wheel_br.wheel_friction_slip = base_rear_slip
	brake = parking_brake

	var spawn_pos := _get_safe_exit_position() + Vector3(0.0, 0.15, 0.0)
	var forward_flat := Vector3(global_basis.z.x, 0.0, global_basis.z.z).normalized()
	var face_yaw := atan2(-forward_flat.x, -forward_flat.z)
	old_driver.on_exit_vehicle(spawn_pos, face_yaw)

	get_tree().create_timer(0.35).timeout.connect(
		func() -> void:
			if is_instance_valid(old_driver) and driver != old_driver:
				remove_collision_exception_with(old_driver)
	)


func get_speed_kmh() -> float:
	return absf(linear_velocity.dot(global_basis.z)) * 3.6


func _sync_camera_behind_car() -> void:
	camera_pivot.global_position = global_position + Vector3(0.0, 1.6, 0.0)
	var forward_flat := Vector3(global_basis.z.x, 0.0, global_basis.z.z).normalized()
	if forward_flat.length_squared() > 0.001:
		camera_pivot.rotation = Vector3(deg_to_rad(-12.0), atan2(-forward_flat.x, -forward_flat.z), 0.0)


func _get_safe_exit_position() -> Vector3:
	var origin := global_position + Vector3(0.0, 0.9, 0.0)
	var left_target := exit_point.global_position
	var query := PhysicsRayQueryParameters3D.create(origin, left_target)
	query.exclude = [get_rid()]
	if get_world_3d().direct_space_state.intersect_ray(query).is_empty():
		return left_target
	var right_local := Vector3(-exit_point.position.x, exit_point.position.y, exit_point.position.z)
	return to_global(right_local)
