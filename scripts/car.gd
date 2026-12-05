extends VehicleBody3D

const PEDESTRIAN_SCENE: PackedScene = preload("res://scenes/pedestrian.tscn")
const TRAFFIC_COLORS: Array[Color] = [
	Color(0.95, 0.74, 0.08),
	Color(0.95, 0.74, 0.08),
	Color(0.86, 0.87, 0.89),
	Color(0.45, 0.47, 0.50),
	Color(0.16, 0.17, 0.19),
	Color(0.58, 0.12, 0.14),
	Color(0.14, 0.24, 0.44),
]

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
@export var max_vehicle_health := 350.0
var vehicle_health := 350.0
var is_disabled := false
var smoke_timer := 0.0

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
var headlights_root: Node3D
var headlights_override := -1
var engine_audio: AudioStreamPlayer3D

var ai_active := false
var is_traffic_vehicle := false
var road_nodes: Array = []
var road_neighbors: Array = []
var prev_node_idx := -1
var target_node_idx := -1
var ai_cruise_kmh := 34.0
var ai_stuck_timer := 0.0
var ai_reverse_timer := 0.0


func _ready() -> void:
	vehicle_health = 180.0 if mass <= 500.0 else max_vehicle_health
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
	_setup_headlights()
	engine_audio = AudioStreamPlayer3D.new()
	engine_audio.stream = SoundFX.engine_stream
	engine_audio.volume_db = -14.0
	engine_audio.max_distance = 35.0
	engine_audio.unit_size = 6.0
	add_child(engine_audio)


func apply_traffic_paint() -> void:
	var body_mesh := find_child("Carroceria", true, false)
	if body_mesh is MeshInstance3D:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = TRAFFIC_COLORS[randi() % TRAFFIC_COLORS.size()]
		mat.roughness = 0.35
		mat.metallic = 0.25
		body_mesh.material_override = mat


func start_traffic_ai(nodes_data: Array, neighbors_data: Array, start_idx: int, next_idx: int) -> void:
	is_traffic_vehicle = true
	ai_active = true
	road_nodes = nodes_data
	road_neighbors = neighbors_data
	prev_node_idx = start_idx
	target_node_idx = next_idx
	ai_cruise_kmh = randf_range(28.0, 42.0)
	brake = 0.0
	add_to_group("traffic_vehicles")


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

	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_H:
		headlights_override = 0 if headlights_root.visible else 1
		headlights_root.visible = headlights_override == 1

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		mouse_idle_time = 0.0
		camera_pivot.rotation.y -= event.relative.x * mouse_sensitivity
		camera_pivot.rotation.x = clampf(
			camera_pivot.rotation.x - event.relative.y * mouse_sensitivity,
			deg_to_rad(-45.0),
			deg_to_rad(15.0)
		)


func _process(delta: float) -> void:
	if vehicle_health < max_vehicle_health * 0.5:
		smoke_timer -= delta
		if smoke_timer <= 0.0:
			smoke_timer = 0.14 if is_disabled else 0.26
			_spawn_engine_smoke()

	if headlights_root != null and (driver != null or ai_active):
		if headlights_override == -1 or ai_active:
			var dn := get_tree().get_first_node_in_group("day_night")
			headlights_root.visible = dn != null and dn.is_night

	if engine_audio != null:
		if driver != null and not is_disabled:
			if not engine_audio.playing:
				engine_audio.play()
			var ratio := clampf(get_speed_kmh() / maxf(max_speed_kmh, 1.0), 0.0, 1.0)
			var base_p := 1.15 if mass <= 500.0 else 0.72
			var top_p := 2.65 if mass <= 500.0 else 1.95
			engine_audio.pitch_scale = lerpf(engine_audio.pitch_scale, lerpf(base_p, top_p, ratio), 6.0 * delta)
		elif engine_audio.playing:
			engine_audio.stop()

	if driver == null:
		return

	camera_pivot.global_position = global_position + Vector3(0.0, 1.6, 0.0)

	var forward_speed := linear_velocity.dot(global_basis.z)
	var speed_kmh := absf(forward_speed) * 3.6
	mouse_idle_time += delta
	if mouse_idle_time > 1.2 and speed_kmh > 3.0 and not Input.is_action_pressed("aim"):
		var forward_flat := Vector3(global_basis.z.x, 0.0, global_basis.z.z).normalized()
		if forward_flat.length_squared() > 0.001:
			var reversing := forward_speed < -1.5 and Input.is_action_pressed("move_backward")
			var look_dir := -forward_flat if reversing else forward_flat
			var target_yaw := atan2(-look_dir.x, -look_dir.z)
			camera_pivot.rotation.y = lerp_angle(camera_pivot.rotation.y, target_yaw, 4.5 * delta)
			camera_pivot.rotation.x = lerpf(camera_pivot.rotation.x, deg_to_rad(-12.0), 3.0 * delta)


func _physics_process(delta: float) -> void:
	if driver == null:
		if ai_active:
			_process_traffic_ai(delta)
			return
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

	if is_disabled:
		engine_force = 0.0
		brake = service_brake * 0.6
		return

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


func _process_traffic_ai(delta: float) -> void:
	if target_node_idx < 0 or target_node_idx >= road_nodes.size():
		ai_active = false
		return

	var p_prev: Array = road_nodes[prev_node_idx] if prev_node_idx >= 0 else road_nodes[target_node_idx]
	var p_curr: Array = road_nodes[target_node_idx]
	var prev_pos := Vector3(p_prev[0], global_position.y, p_prev[1])
	var raw_target := Vector3(p_curr[0], global_position.y, p_curr[1])

	var seg_dir := raw_target - prev_pos
	seg_dir.y = 0.0
	var lane_target := raw_target
	if seg_dir.length_squared() > 1.0:
		var seg_right := seg_dir.normalized().cross(Vector3.UP).normalized()
		lane_target = raw_target + seg_right * 2.0

	if global_position.distance_to(lane_target) < 5.5:
		_pick_next_road_node()
		return

	var local_target := to_local(lane_target)
	var desired_steer := clampf(atan2(local_target.x, maxf(local_target.z, 1.5)), -0.46, 0.46)
	steering = move_toward(steering, desired_steer, 3.8 * delta)

	if _check_obstacle_ahead():
		engine_force = 0.0
		brake = service_brake * 1.5
		ai_stuck_timer += delta
		if ai_stuck_timer > 5.0:
			queue_free()
		return

	var speed_kmh := get_speed_kmh()
	var turn_slowdown := 1.0 - clampf(absf(desired_steer) * 1.35, 0.0, 0.62)
	var target_speed := ai_cruise_kmh * turn_slowdown

	if speed_kmh < target_speed:
		engine_force = max_engine_force * 0.48
		brake = 0.0
	elif speed_kmh > target_speed + 4.0:
		engine_force = 0.0
		brake = service_brake * 0.6
	else:
		engine_force = 0.0
		brake = 0.0

	if speed_kmh < 2.0:
		ai_stuck_timer += delta
		if ai_stuck_timer > 5.0:
			queue_free()
	else:
		ai_stuck_timer = 0.0

func _pick_next_road_node() -> void:
	var nbs: Array = road_neighbors[target_node_idx]
	if nbs.is_empty():
		return

	var p_prev: Array = road_nodes[prev_node_idx] if prev_node_idx >= 0 else road_nodes[target_node_idx]
	var p_curr: Array = road_nodes[target_node_idx]
	var in_dir := Vector2(p_curr[0] - p_prev[0], p_curr[1] - p_prev[1])
	if in_dir.length_squared() > 0.01:
		in_dir = in_dir.normalized()

	var valid: Array = []
	for nb in nbs:
		if nb == prev_node_idx:
			continue
		var p_next: Array = road_nodes[nb]
		var out_dir := Vector2(p_next[0] - p_curr[0], p_next[1] - p_curr[1])
		if out_dir.length_squared() > 0.01 and in_dir.dot(out_dir.normalized()) > -0.25:
			valid.append(nb)

	if valid.is_empty():
		for nb in nbs:
			if nb != prev_node_idx:
				valid.append(nb)
	if valid.is_empty():
		valid = nbs

	var chosen: int = valid[randi() % valid.size()]
	prev_node_idx = target_node_idx
	target_node_idx = chosen

func _check_obstacle_ahead() -> bool:
	var fwd := Vector3(global_basis.z.x, 0.0, global_basis.z.z).normalized()
	var space := get_world_3d().direct_space_state
	for x_off in [-0.65, 0.0, 0.65]:
		var origin := to_global(Vector3(x_off, 0.85, 2.3))
		var query := PhysicsRayQueryParameters3D.create(origin, origin + fwd * 8.0)
		query.exclude = [get_rid()]
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		var col = hit["collider"]
		# Solo frena por vehiculos, peatones o el jugador; ignora casas y postes al llegar a esquinas.
		if col is VehicleBody3D or col is CharacterBody3D:
			if col.is_in_group("pedestrians") and col.has_method("alert_danger"):
				col.alert_danger(global_position)
			return true
	return false

func enter_vehicle(new_driver: Node3D) -> void:
	if ai_active:
		ai_active = false
		remove_from_group("traffic_vehicles")
		# El conductor NPC sale corriendo al ser robado su vehiculo.
		var victim := PEDESTRIAN_SCENE.instantiate()
		get_tree().current_scene.add_child(victim)
		victim.global_position = _get_safe_exit_position() + Vector3(0.0, 0.15, 0.0)
		victim.alert_danger(global_position)
		var ws = get_tree().get_first_node_in_group("wanted_system")
		if ws != null:
			ws.report_crime(1)
		


	driver = new_driver
	headlights_override = -1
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
	if headlights_root != null:
		headlights_root.visible = false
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


func _setup_headlights() -> void:
	headlights_root = Node3D.new()
	headlights_root.name = "Headlights"
	var mount_parent: Node3D = self
	if mass <= 500.0:
		var vis := find_child("Visual", false, false)
		if vis is Node3D:
			mount_parent = vis
	mount_parent.add_child(headlights_root)

	var offsets: Array[Vector3] = []
	if mass > 500.0:
		offsets = [Vector3(-0.65, 0.65, 2.15), Vector3(0.65, 0.65, 2.15)]
	else:
		offsets = [Vector3(0.0, 0.85, 0.68)]

	for offset in offsets:
		var spot := SpotLight3D.new()
		spot.position = offset
		spot.rotation = Vector3(deg_to_rad(-6.0), PI, 0.0)
		spot.light_color = Color(1.0, 0.96, 0.86)
		spot.light_energy = 3.2
		spot.spot_range = 38.0
		spot.spot_angle = 32.0
		headlights_root.add_child(spot)

	headlights_root.visible = false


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


func take_damage(amount: float) -> void:
	if is_disabled:
		return
	vehicle_health = maxf(0.0, vehicle_health - amount)

	if ai_active:
		# Avisa a la policia si disparas a carros ajenos y el conductor huye a toda velocidad.
		var ws = get_tree().get_first_node_in_group("wanted_system")
		if ws != null:
			ws.report_crime(1)
		ai_cruise_kmh = 78.0

	if vehicle_health <= 0.0:
		is_disabled = true
		engine_force = 0.0
		if ai_active:
			ai_active = false
			remove_from_group("traffic_vehicles")
			var victim := PEDESTRIAN_SCENE.instantiate()
			get_tree().current_scene.add_child(victim)
			victim.global_position = _get_safe_exit_position() + Vector3(0.0, 0.15, 0.0)
			victim.alert_danger(global_position)


func _spawn_engine_smoke() -> void:
	var puff := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.28 if is_disabled else 0.18
	sphere.height = sphere.radius * 2.0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.18, 0.16, 0.15) if not is_disabled else (Color(1.0, 0.42, 0.1) if randf() < 0.25 else Color(0.12, 0.12, 0.12))
	sphere.material = mat
	puff.mesh = sphere
	get_tree().current_scene.add_child(puff)
	var hood_z := 1.45 if mass > 500.0 else 0.2
	puff.global_position = to_global(Vector3(randf_range(-0.25, 0.25), 0.95, hood_z))
	var tw := create_tween()
	tw.tween_property(puff, "global_position:y", puff.global_position.y + 1.8, 0.55)
	tw.finished.connect(puff.queue_free)
