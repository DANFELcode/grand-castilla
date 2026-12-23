extends "res://scripts/car.gd"


func _ready() -> void:
	max_engine_force = 14500.0
	reverse_force = 7500.0
	max_speed_kmh = 74.0
	service_brake = 220.0
	handbrake_force = 480.0
	parking_brake = 140.0
	low_speed_steer = 0.56
	high_speed_steer = 0.28
	max_vehicle_health = 750.0
	camera_height = 2.95
	super._ready()
	add_to_group("sitp_buses")
	_attach_vehicle_model("res://assets/vehicles/sitp_bus.glb", 0.0)


func start_traffic_ai(
	nodes_data: Array,
	neighbors_data: Array,
	start_idx: int,
	next_idx: int,
	widths_data: Array = [],
	oneway_data: Array = [],
	bus_ok_data: Array = [],
	inter_data: Array = []
) -> void:
	super.start_traffic_ai(nodes_data, neighbors_data, start_idx, next_idx, widths_data, oneway_data, bus_ok_data, inter_data)
	ai_cruise_kmh = 26.0


func enter_as_passenger(new_passenger: Node3D) -> void:
	if not ai_active or driver != null or passenger != null or is_disabled:
		return
	passenger = new_passenger
	add_collision_exception_with(passenger)
	exit_cooldown = 0.35
	mouse_idle_time = 2.0
	_sync_camera_behind_car()
	passenger.on_enter_vehicle()
	camera.make_current()


func exit_as_passenger() -> void:
	if passenger == null:
		return
	var old_pass := passenger
	passenger = null
	var exit_pos := _get_safe_exit_position()
	var face_yaw := atan2(-global_basis.z.x, -global_basis.z.z)
	old_pass.on_exit_vehicle(exit_pos, face_yaw)
	get_tree().create_timer(0.35).timeout.connect(func():
		if is_instance_valid(old_pass):
			remove_collision_exception_with(old_pass)
	)


func _unhandled_input(event: InputEvent) -> void:
	if passenger != null:
		if event.is_action_pressed("ui_cancel"):
			if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			else:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if exit_cooldown <= 0.0:
			var wants_exit: bool = event.is_action_pressed("interact") or (event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_G)
			if wants_exit:
				get_viewport().set_input_as_handled()
				exit_as_passenger()
				return
		if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			mouse_idle_time = 0.0
			camera_pivot.rotation.y -= event.relative.x * mouse_sensitivity
			camera_pivot.rotation.x = clampf(
				camera_pivot.rotation.x - event.relative.y * mouse_sensitivity,
				deg_to_rad(-45.0),
				deg_to_rad(15.0)
			)
		return
	super._unhandled_input(event)


func _process(delta: float) -> void:
	super._process(delta)
	if passenger != null:
		camera_pivot.global_position = global_position + Vector3(0.0, camera_height, 0.0)
		var forward_speed := linear_velocity.dot(global_basis.z)
		var speed_kmh := absf(forward_speed) * 3.6
		mouse_idle_time += delta
		if mouse_idle_time > 1.5 and speed_kmh > 3.0 and not Input.is_action_pressed("aim"):
			var forward_flat := Vector3(global_basis.z.x, 0.0, global_basis.z.z).normalized()
			if forward_flat.length_squared() > 0.001:
				var target_yaw := atan2(-forward_flat.x, -forward_flat.z)
				camera_pivot.rotation.y = lerp_angle(camera_pivot.rotation.y, target_yaw, 4.0 * delta)
				camera_pivot.rotation.x = lerpf(camera_pivot.rotation.x, deg_to_rad(-12.0), 3.0 * delta)


func _physics_process(delta: float) -> void:
	if passenger != null:
		if exit_cooldown > 0.0:
			exit_cooldown -= delta
		passenger.global_position = global_position + Vector3(0.0, 2.2, 0.0)
		if is_disabled:
			exit_as_passenger()
		else:
			_check_police_ambush()
	super._physics_process(delta)


func _check_police_ambush() -> void:
	var ws = get_tree().get_first_node_in_group("wanted_system")
	if ws == null or ws.wanted_level <= 0 or ws.is_evading:
		return
	for cop in get_tree().get_nodes_in_group("police"):
		if cop is Node3D and cop.global_position.distance_to(global_position) < 16.0:
			ambush_evacuate()
			return
	for pcar in get_tree().get_nodes_in_group("police_cars"):
		if pcar is Node3D and not pcar.stolen_by_player and pcar.driver == null and not pcar.is_disabled:
			if pcar.global_position.distance_to(global_position) < 18.0:
				ambush_evacuate()
				return


func ambush_evacuate() -> void:
	ai_active = false
	engine_force = 0.0
	brake = parking_brake * 2.0
	var saved_driver_model := ai_driver_model_path
	_clear_ai_driver_visual()
	# El conductor y 3 pasajeros bajan asustados del SITP durante la emboscada policial.
	var root := get_tree().current_scene
	if root != null:
		var first := true
		for z_off in [2.4, 1.0, -0.5, -1.8]:
			var npc := PEDESTRIAN_SCENE.instantiate()
			if first and saved_driver_model != "":
				npc.model_override = saved_driver_model
			first = false
			root.add_child(npc)
			npc.global_position = to_global(Vector3(2.2, 0.3, z_off))
			npc.alert_danger(global_position)
	exit_as_passenger()


func _apply_sitp_livery() -> void:
	var visual_root := get_node_or_null("visual")
	if visual_root == null:
		return

	var body_mesh := visual_root.get_node_or_null("Carroceria")
	if body_mesh is MeshInstance3D:
		var blue_mat := StandardMaterial3D.new()
		blue_mat.albedo_color = Color(0.05, 0.28, 0.72)
		blue_mat.roughness = 0.35
		blue_mat.metallic = 0.2
		body_mesh.material_override = blue_mat

	# Franja blanca superior, ventanales oscuros y letrero LED frontal naranja del SITP.
	var stripe := MeshInstance3D.new()
	var s_mesh := BoxMesh.new()
	s_mesh.size = Vector3(2.34, 0.28, 7.64)
	var s_mat := StandardMaterial3D.new()
	s_mat.albedo_color = Color(0.95, 0.96, 0.98)
	s_mesh.material = s_mesh_mat(s_mat)
	stripe.mesh = s_mesh
	stripe.position = Vector3(0.0, 1.35, 0.0)
	visual_root.add_child(stripe)

	var windows := MeshInstance3D.new()
	var w_mesh := BoxMesh.new()
	w_mesh.size = Vector3(2.36, 0.90, 7.2)
	var w_mat := StandardMaterial3D.new()
	w_mat.albedo_color = Color(0.08, 0.11, 0.16)
	w_mat.roughness = 0.12
	w_mat.metallic = 0.5
	w_mesh.material = w_mat
	windows.mesh = w_mesh
	windows.position = Vector3(0.0, 1.98, 0.05)
	visual_root.add_child(windows)

	var led := MeshInstance3D.new()
	var led_mesh := BoxMesh.new()
	led_mesh.size = Vector3(1.4, 0.22, 0.08)
	var led_mat := StandardMaterial3D.new()
	led_mat.albedo_color = Color(1.0, 0.58, 0.08)
	led_mat.emission_enabled = true
	led_mat.emission = Color(1.0, 0.55, 0.05)
	led_mat.emission_energy_multiplier = 2.6
	led_mesh.material = led_mat
	led.mesh = led_mesh
	led.position = Vector3(0.0, 2.42, 3.82)
	visual_root.add_child(led)


func s_mesh_mat(mat: StandardMaterial3D) -> StandardMaterial3D:
	mat.roughness = 0.35
	return mat


func apply_traffic_paint() -> void:
	# El bus SITP conserva siempre su pintura azul institucional.
	pass
