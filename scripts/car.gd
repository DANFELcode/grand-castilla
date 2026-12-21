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
@export var camera_height := 1.6
@export var max_vehicle_health := 350.0
var vehicle_health := 350.0
var is_disabled := false
var is_exploded := false
var fire_timer := 0.0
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
var ai_lane_offset := 2.0
var ai_stuck_timer := 0.0
var ai_reverse_timer := 0.0
var ai_yield_timer := 0.0
var ai_bypass_timer := 0.0
static var _veh_scene_cache: Dictionary = {}
var custom_model_root: Node3D = null
var passenger: Node3D = null
var cutscene_locked := false
var cutscene_autopilot := false
var cutscene_steer_input := 0.0
var cutscene_throttle := 0.0
var cutscene_brake := 0.0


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
	if get_script() == load("res://scripts/car.gd"):
		if randf() < 0.5:
			_attach_vehicle_model("res://assets/vehicles/sedan.glb", PI)
		else:
			_attach_vehicle_model("res://assets/vehicles/sedan_euv.glb", 0.0)


func _attach_vehicle_model(glb_path: String, rot_y: float = 0.0, y_offset: float = 0.0) -> void:
	if not ResourceLoader.exists(glb_path):
		return
	var scene: PackedScene = _veh_scene_cache.get(glb_path)
	if scene == null:
		scene = load(glb_path)
		if scene == null:
			return
		_veh_scene_cache[glb_path] = scene
	var vroot := get_node_or_null("visual")
	if vroot == null:
		vroot = get_node_or_null("Visual")
	if vroot == null:
		return
	if custom_model_root != null and is_instance_valid(custom_model_root):
		custom_model_root.queue_free()
	for child in vroot.get_children():
		if child is MeshInstance3D:
			child.visible = false
	for w in [wheel_fl, wheel_fr, wheel_bl, wheel_br]:
		if w != null:
			for wc in w.get_children():
				if wc is MeshInstance3D:
					wc.visible = false
	custom_model_root = scene.instantiate()
	custom_model_root.rotation.y = rot_y
	custom_model_root.position.y = y_offset
	vroot.add_child(custom_model_root)


func apply_traffic_paint() -> void:
	var roll := randf()

	# 28% Taxi amarillo de Bogota.
	if roll < 0.28:
		_attach_vehicle_model("res://assets/vehicles/taxi.glb", 0.0)
		return

	# 22% Camioneta / SUV (Toyota Fortuner, mas resistente y con mas torque).
	if roll < 0.50:
		max_vehicle_health = 480.0
		vehicle_health = 480.0
		max_engine_force = 4300.0
		_attach_vehicle_model("res://assets/vehicles/suv.glb", 0.0)
		return

	# 50% Sedan particular (Spark clasico o Spark EUV).
	if randf() < 0.5:
		_attach_vehicle_model("res://assets/vehicles/sedan.glb", PI)
	else:
		_attach_vehicle_model("res://assets/vehicles/sedan_euv.glb", 0.0)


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
	if driver == null or cutscene_locked:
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
	if is_disabled and not is_exploded:
		fire_timer -= delta
		if fire_timer <= 0.0:
			_explode()

	if vehicle_health < max_vehicle_health * 0.5 and not is_exploded:
		smoke_timer -= delta
		if smoke_timer <= 0.0:
			smoke_timer = 0.11 if is_disabled else 0.26
			_spawn_engine_smoke()

	if headlights_root != null and (driver != null or ai_active):
		if headlights_override == -1 or ai_active:
			var dn := get_tree().get_first_node_in_group("day_night")
			headlights_root.visible = dn != null and dn.is_night

	if engine_audio != null:
		if (driver != null or passenger != null) and not is_disabled:
			if not engine_audio.playing:
				engine_audio.play()
			var ratio := clampf(get_speed_kmh() / maxf(max_speed_kmh, 1.0), 0.0, 1.0)
			var base_p := 1.15 if mass <= 500.0 else (0.52 if mass > 3000.0 else 0.72)
			var top_p := 2.65 if mass <= 500.0 else (1.35 if mass > 3000.0 else 1.95)
			engine_audio.pitch_scale = lerpf(engine_audio.pitch_scale, lerpf(base_p, top_p, ratio), 6.0 * delta)
		elif engine_audio.playing:
			engine_audio.stop()

	if driver == null:
		return

	camera_pivot.global_position = global_position + Vector3(0.0, camera_height, 0.0)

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
	var steer_input := cutscene_steer_input if cutscene_autopilot else Input.get_axis("move_right", "move_left")
	var current_steer_rate := steer_speed * 2.2 if is_zero_approx(steer_input) else steer_speed
	steering = move_toward(steering, steer_input * steer_limit, current_steer_rate * delta)

	var throttle := cutscene_throttle if cutscene_autopilot else Input.get_action_strength("move_forward")
	var reverse_in := 0.0 if cutscene_autopilot else Input.get_action_strength("move_backward")

	if is_disabled:
		engine_force = 0.0
		brake = service_brake * 0.6
		return

	engine_force = 0.0
	brake = 0.0

	if cutscene_autopilot and cutscene_brake > 0.0:
		brake = cutscene_brake
		wheel_bl.wheel_friction_slip = base_rear_slip
		wheel_br.wheel_friction_slip = base_rear_slip
		return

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

	if not cutscene_autopilot and Input.is_action_pressed("handbrake"):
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
	var seg_len := seg_dir.length()
	var seg_fwd := seg_dir / seg_len if seg_len > 1.0 else Vector3.FORWARD
	var seg_right := seg_fwd.cross(Vector3.UP).normalized()
	var lane_end := raw_target + seg_right * ai_lane_offset

	var dist_to_end := global_position.distance_to(lane_end)
	var arrive_dist := 6.5 if mass > 3000.0 else 5.0
	if dist_to_end < arrive_dist:
		_pick_next_road_node()
		return

	if ai_reverse_timer > 0.0:
		ai_reverse_timer -= delta
		steering = move_toward(steering, 0.42, 4.2 * delta)
		engine_force = -reverse_force * 0.65
		brake = 0.0
		return

	# Semaforo sincronizado en intersecciones (3+ salidas): alterna Norte-Sur y Este-Oeste cada 10s.
	var is_panicking := ai_cruise_kmh > 60.0
	var nbs_at_target: Array = road_neighbors[target_node_idx]
	if not is_panicking and nbs_at_target.size() >= 3 and dist_to_end > 6.5 and dist_to_end < 14.5:
		var ns_green := (int(Time.get_ticks_msec() / 10000) % 2) == 0
		var going_ns := absf(seg_fwd.z) >= absf(seg_fwd.x)
		if going_ns != ns_green:
			engine_force = 0.0
			brake = service_brake * 1.4
			ai_stuck_timer = 0.0
			return

	# Punto guia proyectado sobre el carril derecho para no invadir contravia en curvas.
	var along := clampf((global_position - prev_pos).dot(seg_fwd) + 10.0, 0.0, seg_len)
	var steer_target := prev_pos + seg_fwd * along + seg_right * ai_lane_offset
	var local_target := to_local(steer_target)
	var max_ai_steer := low_speed_steer if mass > 3000.0 else 0.48
	var desired_steer := clampf(atan2(local_target.x, maxf(local_target.z, 1.2)), -max_ai_steer, max_ai_steer)
	steering = move_toward(steering, desired_steer, 4.6 * delta)

	if ai_bypass_timer > 0.0:
		ai_bypass_timer -= delta
	elif _check_obstacle_ahead():
		engine_force = 0.0
		brake = service_brake * 1.8
		ai_stuck_timer = 0.0
		ai_yield_timer += delta
		# Rompe deadlocks si dos carros se bloquean mutuamente mas de 4s.
		if ai_yield_timer > 4.0:
			ai_yield_timer = 0.0
			if (get_instance_id() % 2) == 0:
				ai_bypass_timer = 2.2
			else:
				ai_reverse_timer = 1.1
		return
	else:
		ai_yield_timer = 0.0

	var speed_kmh := get_speed_kmh()
	var turn_slowdown := 1.0 - clampf(absf(desired_steer) * 1.45, 0.0, 0.72)
	var target_speed := ai_cruise_kmh * turn_slowdown

	if speed_kmh < target_speed:
		engine_force = max_engine_force * 0.52
		brake = 0.0
	elif speed_kmh > target_speed + 4.0:
		engine_force = 0.0
		brake = service_brake * 0.6
	else:
		engine_force = 0.0
		brake = 0.0

	if speed_kmh < 2.0:
		ai_stuck_timer += delta
		if ai_stuck_timer > 2.2:
			ai_stuck_timer = 0.0
			ai_reverse_timer = 1.4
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
	var straight: Array = []
	for nb in nbs:
		if nb == prev_node_idx:
			continue
		var p_next: Array = road_nodes[nb]
		var out_dir := Vector2(p_next[0] - p_curr[0], p_next[1] - p_curr[1])
		if out_dir.length_squared() > 0.01:
			var d := in_dir.dot(out_dir.normalized())
			if d > -0.25:
				valid.append(nb)
			if d > 0.55:
				straight.append(nb)

	if mass > 3000.0 and not straight.is_empty():
		valid = straight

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
	var bumper_z := 4.0 if mass > 3000.0 else 2.3
	var sensor_dist := 12.0 if mass > 3000.0 else 10.0
	for angle_deg in [-8.0, 0.0, 8.0]:
		var ray_dir := fwd.rotated(Vector3.UP, deg_to_rad(angle_deg))
		var origin := to_global(Vector3(0.0, 0.9, bumper_z))
		var query := PhysicsRayQueryParameters3D.create(origin, origin + ray_dir * sensor_dist)
		query.exclude = [get_rid()]
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		var col = hit["collider"]
		# Solo frena por vehiculos, peatones o el jugador; ignora trafico en el carril contrario.
		if col is VehicleBody3D:
			var other_fwd := Vector3(col.global_basis.z.x, 0.0, col.global_basis.z.z).normalized()
			var local_other := to_local(col.global_position)
			if fwd.dot(other_fwd) < -0.5 and local_other.x > 1.2:
				continue
			return true
		if col is CharacterBody3D:
			if col.is_in_group("pedestrians") and col.has_method("alert_danger"):
				col.alert_danger(global_position)
			return true
	return false

func enter_vehicle(new_driver: Node3D) -> void:
	var ws = get_tree().get_first_node_in_group("wanted_system")
	if ai_active:
		ai_active = false
		remove_from_group("traffic_vehicles")
		# El conductor NPC sale corriendo al ser robado su vehiculo.
		var victim := PEDESTRIAN_SCENE.instantiate()
		get_tree().current_scene.add_child(victim)
		victim.global_position = _get_safe_exit_position() + Vector3(0.0, 0.15, 0.0)
		victim.alert_danger(global_position)
		if ws != null and not (ws.wanted_level > 0 and ws.is_evading):
			ws.report_crime(1, true)

	if ws != null and ws.has_method("on_vehicle_entered"):
		ws.on_vehicle_entered(self)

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
	camera_pivot.global_position = global_position + Vector3(0.0, camera_height, 0.0)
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
	if is_exploded:
		return
	if is_disabled:
		# Disparar a un vehiculo ya en llamas acelera la explosion.
		fire_timer -= maxf(0.45, amount * 0.08)
		if fire_timer <= 0.0:
			_explode()
		return
	vehicle_health = maxf(0.0, vehicle_health - amount)

	var ws = get_tree().get_first_node_in_group("wanted_system")
	if ws != null:
		if is_in_group("police_cars"):
			# Disparar a una patrulla de la policia da estrellas de inmediato (GTA V / SA).
			ws.report_crime(2, false)
		else:
			# Disparar a cualquier carro civil (parqueado o en movimiento) da estrella si la policia te ve.
			ws.report_crime(1, true)

	if ai_active:
		ai_cruise_kmh = 78.0

	if vehicle_health <= 0.0:
		is_disabled = true
		fire_timer = 7.0
		engine_force = 0.0
		if ws != null:
			# Dejar un carro en llamas alerta a testigos/policia.
			ws.report_crime(1, false)
		if ai_active:
			ai_active = false
			remove_from_group("traffic_vehicles")
			var victim := PEDESTRIAN_SCENE.instantiate()
			get_tree().current_scene.add_child(victim)
			victim.global_position = _get_safe_exit_position() + Vector3(0.0, 0.15, 0.0)
			victim.alert_danger(global_position)


func _explode() -> void:
	if is_exploded:
		return
	is_exploded = true
	is_disabled = true
	ai_active = false
	remove_from_group("traffic_vehicles")
	engine_force = 0.0
	brake = parking_brake * 2.5
	SoundFX.play_explosion(global_position)
	apply_central_impulse(Vector3(randf_range(-1.5, 1.5), 4.5, randf_range(-1.5, 1.5)) * mass)

	# Una explosion en plena calle alerta de inmediato a la policia (como en GTA V).
	var ws_exp = get_tree().get_first_node_in_group("wanted_system")
	if ws_exp != null:
		ws_exp.report_crime(2, false)

	# Mata/expulsa a quien siga adentro ANTES de ennegrecer las mallas (evita quemar a Stiven en la moto).
	if driver != null and driver.has_method("take_damage"):
		driver.take_damage(200.0)
	if passenger != null and passenger.has_method("take_damage"):
		passenger.take_damage(200.0)

	# Ennegrece la carroceria tras la explosion.
	var burnt_mat := StandardMaterial3D.new()
	burnt_mat.albedo_color = Color(0.07, 0.07, 0.07)
	burnt_mat.roughness = 0.95
	for child in find_children("*", "MeshInstance3D", true, false):
		if child is MeshInstance3D:
			child.material_override = burnt_mat

	# Bola de fuego expansiva.
	var boom := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 1.1
	sphere.height = 2.2
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.albedo_color = Color(1.0, 0.48, 0.08)
	sphere.material = bmat
	boom.mesh = sphere
	get_tree().current_scene.add_child(boom)
	boom.global_position = global_position + Vector3(0.0, 1.2, 0.0)
	var tw := create_tween()
	tw.tween_property(boom, "scale", Vector3.ONE * 5.2, 0.35)
	tw.tween_property(boom, "scale", Vector3.ONE * 0.1, 0.30)
	tw.finished.connect(boom.queue_free)

	# Dana a peatones/policias cercanos.
	for grp in ["pedestrians", "police", "gang_urbanos"]:
		for n in get_tree().get_nodes_in_group(grp):
			if n is Node3D and n.global_position.distance_to(global_position) < 11.0 and n.has_method("take_damage"):
				n.take_damage(150.0, global_position, false)

	# Dano al jugador a pie segun distancia (muerte instantanea muy cerca, dano gradual mas lejos).
	var root := get_tree().current_scene
	var p = root.find_child("Player", true, false) if root != null else null
	if p != null and not p.in_vehicle:
		var p_dist: float = p.global_position.distance_to(global_position)
		if p_dist < 5.5:
			p.take_damage(150.0)
		elif p_dist < 12.0:
			var blast_dmg := lerpf(90.0, 20.0, (p_dist - 5.5) / 6.5)
			p.take_damage(blast_dmg)
			var away: Vector3 = (p.global_position - global_position).normalized()
			p.velocity = Vector3(away.x, 0.35, away.z).normalized() * 10.0

	# Reaccion en cadena con otros vehiculos cercanos (incluyendo el tuyo si esta pegado).
	for v in get_tree().get_nodes_in_group("vehicles"):
		if v == self or not (v is Node3D) or v.is_exploded:
			continue
		var v_dist: float = v.global_position.distance_to(global_position)
		if v_dist < 6.5:
			var target_v = v
			get_tree().create_timer(0.28).timeout.connect(func():
				if is_instance_valid(target_v) and not target_v.is_exploded:
					target_v._explode()
			)
		elif v_dist < 11.0 and v.has_method("take_damage"):
			v.take_damage(180.0)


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
	var hood_pos := Vector3(randf_range(-0.25, 0.25), 0.95, 1.45) if mass > 500.0 else Vector3(randf_range(-0.10, 0.10), 0.48, 0.48)
	puff.global_position = to_global(hood_pos)
	var tw := create_tween()
	tw.tween_property(puff, "global_position:y", puff.global_position.y + 1.8, 0.55)
	tw.finished.connect(puff.queue_free)
