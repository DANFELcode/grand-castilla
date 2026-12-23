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
var road_edge_widths: Array = []
var road_edge_oneway: Array = []
var road_edge_bus_ok: Array = []
var road_is_intersection: Array = []
var prev_node_idx := -1
var target_node_idx := -1
var planned_next_idx := -1
var ai_cruise_kmh := 34.0
var ai_lane_offset := 2.0
var ai_stuck_timer := 0.0
var ai_wedged_total := 0.0
var ai_mutual_wait := 0.0
var ai_creep_timer := 0.0
var ai_blocked_by_conflict := false
var ai_conflict_other_id := 0
var ai_reverse_timer := 0.0
var ai_reverse_steer := 0.0
static var _veh_scene_cache: Dictionary = {}
static var _driver_scene_cache: Dictionary = {}
static var _driver_pool_paths: Array[String] = []
static var _driver_pool_scanned := false

const DRIVER_SEAT_OFFSETS: Dictionary = {
	"res://assets/vehicles/sedan.glb": Vector3(0.36, -0.43, 0.05),
	"res://assets/vehicles/sedan_euv.glb": Vector3(0.18, -0.39, 0.10),
	"res://assets/vehicles/suv.glb": Vector3(-0.38, -0.14, 0.02),
	"res://assets/vehicles/sitp_bus.glb": Vector3(0.65, -0.08, 4.12),
}

var current_glb_path := ""
var custom_model_root: Node3D = null
var ai_driver_visual: Node3D = null
var ai_driver_model_path := ""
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
	current_glb_path = glb_path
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
	is_traffic_vehicle = true
	ai_active = true
	road_nodes = nodes_data
	road_neighbors = neighbors_data
	road_edge_widths = widths_data
	road_edge_oneway = oneway_data
	road_edge_bus_ok = bus_ok_data
	road_is_intersection = inter_data
	prev_node_idx = start_idx
	target_node_idx = next_idx
	planned_next_idx = _choose_outgoing_node(target_node_idx, prev_node_idx)
	ai_lane_offset = _get_edge_lane_offset(prev_node_idx, target_node_idx)
	ai_cruise_kmh = randf_range(28.0, 38.0)
	brake = 0.0
	add_to_group("traffic_vehicles")
	_spawn_ai_driver_visual()


func has_driver_seat_view() -> bool:
	return DRIVER_SEAT_OFFSETS.has(current_glb_path)


func get_driver_seat_offset() -> Vector3:
	var off: Vector3 = DRIVER_SEAT_OFFSETS.get(current_glb_path, Vector3(0.34, -0.40, 0.06))
	return off


func apply_car_driver_pose(skel: Skeleton3D, seated: bool) -> void:
	if skel == null:
		return
	skel.reset_bone_poses()
	if not seated:
		return
	var bone_rots := {
		"Hips": Vector3(-10.0, 0.0, 0.0),
		"Spine": Vector3(4.0, 0.0, 0.0),
		"Spine1": Vector3(6.0, 0.0, 0.0),
		"Head": Vector3(2.0, 0.0, 0.0),
		"LeftUpLeg": Vector3(84.0, 0.0, 5.0),
		"RightUpLeg": Vector3(84.0, 0.0, -5.0),
		"LeftLeg": Vector3(-78.0, 0.0, 0.0),
		"RightLeg": Vector3(-78.0, 0.0, 0.0),
		"LeftArm": Vector3(52.0, 0.0, 68.0),
		"RightArm": Vector3(52.0, 0.0, -68.0),
		"LeftForeArm": Vector3(22.0, 0.0, 18.0),
		"RightForeArm": Vector3(22.0, 0.0, -18.0),
	}
	for i in range(skel.get_bone_count()):
		var bname := skel.get_bone_name(i)
		var clean := bname.get_slice(":", 1) if ":" in bname else bname
		if "_" in clean:
			clean = clean.get_slice("_", clean.get_slice_count("_") - 1)
		if bone_rots.has(clean):
			var deg: Vector3 = bone_rots[clean]
			var q := Quaternion.from_euler(Vector3(deg_to_rad(deg.x), deg_to_rad(deg.y), deg_to_rad(deg.z)))
			skel.set_bone_pose_rotation(i, skel.get_bone_rest(i).basis.get_rotation_quaternion() * q)


func _spawn_ai_driver_visual() -> void:
	_clear_ai_driver_visual()
	if not has_driver_seat_view():
		return
	var vroot := get_node_or_null("visual") as Node3D
	if vroot == null:
		vroot = get_node_or_null("Visual") as Node3D
	if vroot == null:
		return

	if not _driver_pool_scanned:
		_driver_pool_scanned = true
		var dir := DirAccess.open("res://assets/characters")
		if dir != null:
			dir.list_dir_begin()
			var fname := dir.get_next()
			while fname != "" and _driver_pool_paths.size() < 14:
				if fname.begins_with("ped_") and fname.ends_with(".glb"):
					_driver_pool_paths.append("res://assets/characters/" + fname)
				fname = dir.get_next()
			dir.list_dir_end()
	if _driver_pool_paths.is_empty():
		return

	ai_driver_model_path = _driver_pool_paths[randi() % _driver_pool_paths.size()]
	var d_scene: PackedScene = _driver_scene_cache.get(ai_driver_model_path) as PackedScene
	if d_scene == null:
		d_scene = load(ai_driver_model_path) as PackedScene
		if d_scene == null:
			return
		_driver_scene_cache[ai_driver_model_path] = d_scene

	ai_driver_visual = d_scene.instantiate() as Node3D
	ai_driver_visual.position = get_driver_seat_offset()
	ai_driver_visual.rotation = Vector3.ZERO
	vroot.add_child(ai_driver_visual)

	var anim := ai_driver_visual.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim != null:
		anim.stop()
	var skel := ai_driver_visual.find_child("Skeleton3D", true, false) as Skeleton3D
	apply_car_driver_pose(skel, true)


func _clear_ai_driver_visual() -> void:
	if ai_driver_visual != null and is_instance_valid(ai_driver_visual):
		ai_driver_visual.queue_free()
	ai_driver_visual = null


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


func _get_edge_lane_offset(u_idx: int, v_idx: int) -> float:
	var is_bus := mass > 3000.0
	var width := 8.5 if is_bus else 7.4
	var oneway := false
	if u_idx >= 0 and u_idx < road_neighbors.size():
		var nbs: Array = road_neighbors[u_idx]
		var k := nbs.find(v_idx)
		if k >= 0:
			if u_idx < road_edge_widths.size() and k < road_edge_widths[u_idx].size():
				width = float(road_edge_widths[u_idx][k])
			if u_idx < road_edge_oneway.size() and k < road_edge_oneway[u_idx].size():
				oneway = bool(road_edge_oneway[u_idx][k])
	if oneway:
		if width >= 10.0:
			return 1.65
		if width >= 8.0:
			return 1.15
		return 0.0
	if width >= 12.0:
		return 2.65 if is_bus else 2.55
	if width >= 9.8:
		return 2.15
	if width >= 8.2:
		return 2.00 if is_bus else 1.95
	return 1.68


func _process_traffic_ai(delta: float) -> void:
	if target_node_idx < 0 or target_node_idx >= road_nodes.size():
		ai_active = false
		return

	var is_bus := mass > 3000.0
	var my_front_z := 5.75 if is_bus else 2.30
	var my_half_w := 1.34 if is_bus else 0.88
	var my_wheelbase := 4.70 if is_bus else 2.65

	if planned_next_idx < 0 or planned_next_idx >= road_nodes.size():
		planned_next_idx = _choose_outgoing_node(target_node_idx, prev_node_idx)

	var p_prev: Array = road_nodes[prev_node_idx] if (prev_node_idx >= 0 and prev_node_idx < road_nodes.size()) else road_nodes[target_node_idx]
	var p_curr: Array = road_nodes[target_node_idx]
	var prev_pos := Vector3(float(p_prev[0]), global_position.y, float(p_prev[1]))
	var raw_target := Vector3(float(p_curr[0]), global_position.y, float(p_curr[1]))

	var seg_dir := raw_target - prev_pos
	seg_dir.y = 0.0
	var seg_len := seg_dir.length()
	var seg_fwd := seg_dir / seg_len if seg_len > 0.5 else Vector3(global_basis.z.x, 0.0, global_basis.z.z).normalized()
	var seg_right := seg_fwd.cross(Vector3.UP).normalized()
	ai_lane_offset = _get_edge_lane_offset(prev_node_idx, target_node_idx)

	var next_fwd := seg_fwd
	var next_right := seg_right
	var next_offset := ai_lane_offset
	if planned_next_idx >= 0 and planned_next_idx < road_nodes.size():
		var p_next: Array = road_nodes[planned_next_idx]
		var next_pos := Vector3(float(p_next[0]), global_position.y, float(p_next[1]))
		var ndir := next_pos - raw_target
		ndir.y = 0.0
		if ndir.length_squared() > 0.25:
			next_fwd = ndir.normalized()
			next_right = next_fwd.cross(Vector3.UP).normalized()
			next_offset = _get_edge_lane_offset(target_node_idx, planned_next_idx)

	var turn_dot := clampf(seg_fwd.dot(next_fwd), -1.0, 1.0)
	var turn_cross := seg_fwd.cross(next_fwd).y

	var along_now := (global_position - prev_pos).dot(seg_fwd)
	# Nunca inicia el giro 10m antes de la esquina: espera a entrar a la caja del cruce para no cortar andenes ni chocar casas.
	var switch_before := 3.5
	if turn_dot <= 0.72:
		if turn_cross < -0.25:
			# Giro a la derecha: cambia al tramo saliente justo al cruzar la linea de esquina.
			switch_before = 4.8 if is_bus else 4.0
		elif turn_cross > 0.25:
			# Giro a la izquierda: avanza hasta el centro del cruce antes de girar.
			switch_before = 2.4 if is_bus else 1.8

	var s_switch := maxf(2.0, seg_len - switch_before)
	var lane_end := prev_pos + seg_fwd * s_switch + seg_right * ai_lane_offset

	if along_now >= s_switch or global_position.distance_to(lane_end) < (3.4 if is_bus else 2.6):
		_advance_to_planned_node()
		return

	# Maniobra corta de desatasco solo si hubo choque fisico y el espacio trasero esta 100% libre.
	if ai_reverse_timer > 0.0:
		ai_reverse_timer -= delta
		if not _is_rear_clear(my_front_z, my_half_w):
			ai_reverse_timer = 0.0
			engine_force = 0.0
			brake = service_brake * 1.5
			return
		steering = move_toward(steering, ai_reverse_steer, 4.0 * delta)
		engine_force = -reverse_force * 0.52
		brake = 0.0
		return

	# Pure-pursuit estricto sobre el carril actual (sin envolver antes de tiempo por encima de las esquinas).
	var lookahead := (8.0 if along_now < 9.0 else 10.5) if is_bus else (5.8 if along_now < 8.0 else 8.0)
	var s_look := clampf(along_now + lookahead, 0.0, seg_len)
	var steer_target := prev_pos + seg_fwd * s_look + seg_right * ai_lane_offset

	var local_target := to_local(steer_target)
	var max_ai_steer := low_speed_steer if is_bus else 0.50
	var desired_steer := clampf(atan2(local_target.x, maxf(local_target.z, 1.0)), -max_ai_steer, max_ai_steer)

	# Sensor anti-paredes a 1.25m de altura (solo edificios/postes): desvia suavemente o frena antes de tocar cualquier fachada.
	var wall_avoid := _check_wall_ahead(my_front_z, my_half_w)
	if wall_avoid == 99.0:
		engine_force = 0.0
		brake = service_brake * 1.8
		if _is_rear_clear(my_front_z, my_half_w):
			ai_reverse_steer = -signf(desired_steer) * 0.42 if absf(desired_steer) > 0.05 else -0.36
			ai_reverse_timer = 0.95
		return
	elif absf(wall_avoid) > 0.01:
		desired_steer = clampf(desired_steer + wall_avoid, -max_ai_steer, max_ai_steer)

	steering = move_toward(steering, desired_steer, (3.8 if is_bus else 5.2) * delta)

	# Evalua normas de transito (semaforos con fase de despeje, prioridad en cruce, giro izquierdo) y distancia de seguimiento ACC.
	if ai_creep_timer > 0.0:
		ai_creep_timer -= delta
	var bumper_to_center := (raw_target - global_position).dot(seg_fwd) - my_front_z
	var inter_cap := _evaluate_intersection_rules(raw_target, seg_fwd, turn_cross, bumper_to_center, is_bus)
	var traffic_cap := _evaluate_traffic_ahead(my_front_z, my_half_w, my_wheelbase, is_bus)

	var allowed_kmh := ai_cruise_kmh
	if inter_cap < 0.0 or traffic_cap < 0.0:
		allowed_kmh = -1.0
	else:
		allowed_kmh = minf(allowed_kmh, minf(inter_cap, traffic_cap))

	# Resuelve bloqueos mutuos en esquinas estrechas: si dos carros opuestos/cruzados se frenan mutuamente > 2.4s (sin semaforo en rojo), uno avanza lento con prioridad.
	if allowed_kmh < 0.0 and inter_cap >= 0.0 and ai_blocked_by_conflict:
		ai_mutual_wait += delta
		if ai_mutual_wait > 2.4:
			if get_instance_id() < ai_conflict_other_id or ai_mutual_wait > 5.5:
				ai_creep_timer = 1.9
				ai_mutual_wait = 0.0
				allowed_kmh = 9.5
			elif ai_mutual_wait > 4.2 and _is_rear_clear(my_front_z, my_half_w):
				ai_mutual_wait = 0.0
				ai_reverse_steer = -signf(desired_steer) * 0.35 if absf(desired_steer) > 0.05 else 0.25
				ai_reverse_timer = 0.95
				return
	else:
		ai_mutual_wait = 0.0

	# Desaceleracion anticipada antes de doblar una esquina (como conductores reales).
	if turn_dot < 0.78 and bumper_to_center < 14.0:
		var corner_spd := (14.5 if is_bus else 19.0) if turn_dot < 0.35 else (19.0 if is_bus else 25.0)
		var approach_t := clampf((bumper_to_center - 2.0) / 12.0, 0.0, 1.0)
		if allowed_kmh >= 0.0:
			allowed_kmh = minf(allowed_kmh, lerpf(corner_spd, ai_cruise_kmh, approach_t))

	if allowed_kmh < 0.0:
		engine_force = 0.0
		brake = service_brake * 1.85
		ai_stuck_timer = 0.0
		ai_wedged_total = 0.0
		return

	var speed_kmh := get_speed_kmh()
	var turn_slowdown := 1.0 - clampf(absf(desired_steer) * 1.25, 0.0, 0.58)
	var target_speed := minf(allowed_kmh, ai_cruise_kmh * turn_slowdown)

	if target_speed <= 1.2:
		engine_force = 0.0
		brake = service_brake * 1.5
		ai_stuck_timer = 0.0
		return

	if speed_kmh < target_speed - 1.0:
		var accel_frac := clampf((target_speed - speed_kmh) / 14.0, 0.20, 0.55 if not is_bus else 0.65)
		engine_force = max_engine_force * accel_frac
		brake = 0.0
	elif speed_kmh > target_speed + 2.2:
		engine_force = 0.0
		brake = service_brake * clampf((speed_kmh - target_speed) / 10.0, 0.35, 1.6)
	else:
		engine_force = max_engine_force * 0.12
		brake = 0.0

	# Solo cuenta como atascado si tiene via libre (target_speed > 8 km/h) pero esta fisicamente trabado contra un obstaculo estatico.
	if target_speed > 8.0 and speed_kmh < 1.2:
		ai_stuck_timer += delta
		ai_wedged_total += delta
		if ai_stuck_timer > 3.2:
			ai_stuck_timer = 0.0
			if _is_rear_clear(my_front_z, my_half_w):
				ai_reverse_steer = -signf(desired_steer) * 0.38 if absf(desired_steer) > 0.05 else -0.32
				ai_reverse_timer = 0.95
		if ai_wedged_total > 9.0:
			var cam_now := get_viewport().get_camera_3d()
			if cam_now == null or cam_now.global_position.distance_to(global_position) > 48.0:
				queue_free()
				return
	else:
		ai_stuck_timer = 0.0
		if speed_kmh > 4.0:
			ai_wedged_total = 0.0


func _advance_to_planned_node() -> void:
	var next_idx := planned_next_idx
	if next_idx < 0 or next_idx >= road_nodes.size():
		next_idx = _choose_outgoing_node(target_node_idx, prev_node_idx)
	if next_idx < 0:
		return
	prev_node_idx = target_node_idx
	target_node_idx = next_idx
	planned_next_idx = _choose_outgoing_node(target_node_idx, prev_node_idx)


func _choose_outgoing_node(curr_idx: int, from_idx: int) -> int:
	if curr_idx < 0 or curr_idx >= road_neighbors.size():
		return -1
	var nbs: Array = road_neighbors[curr_idx]
	if nbs.is_empty():
		return -1

	var is_bus := mass > 3000.0
	var p_prev: Array = road_nodes[from_idx] if (from_idx >= 0 and from_idx < road_nodes.size()) else road_nodes[curr_idx]
	var p_curr: Array = road_nodes[curr_idx]
	var in_dir := Vector2(float(p_curr[0]) - float(p_prev[0]), float(p_curr[1]) - float(p_prev[1]))
	if in_dir.length_squared() > 0.01:
		in_dir = in_dir.normalized()

	var valid: Array[int] = []
	var straight: Array[int] = []
	for k in range(nbs.size()):
		var nb: int = int(nbs[k])
		if nb == from_idx:
			continue
		if is_bus and curr_idx < road_edge_bus_ok.size() and k < road_edge_bus_ok[curr_idx].size():
			if not bool(road_edge_bus_ok[curr_idx][k]):
				continue
		var p_next: Array = road_nodes[nb]
		var out_dir := Vector2(float(p_next[0]) - float(p_curr[0]), float(p_next[1]) - float(p_curr[1]))
		if out_dir.length_squared() > 0.01:
			var d := in_dir.dot(out_dir.normalized())
			var min_turn_dot := 0.20 if is_bus else -0.12
			if d > min_turn_dot:
				valid.append(nb)
			if d > 0.65:
				straight.append(nb)

	if is_bus and not straight.is_empty() and randf() < 0.92:
		return straight[randi() % straight.size()]
	if not valid.is_empty():
		return valid[randi() % valid.size()]

	# Fallback sin devolverse 180° salvo que sea la unica arista existente.
	for k in range(nbs.size()):
		var nb2: int = int(nbs[k])
		if nb2 != from_idx:
			if not is_bus or (curr_idx < road_edge_bus_ok.size() and k < road_edge_bus_ok[curr_idx].size() and bool(road_edge_bus_ok[curr_idx][k])):
				valid.append(nb2)
	if not valid.is_empty():
		return valid[randi() % valid.size()]
	for nb3 in nbs:
		if int(nb3) != from_idx:
			return int(nb3)
	return int(nbs[0])


func _evaluate_intersection_rules(inter_center: Vector3, seg_fwd: Vector3, turn_cross: float, bumper_to_center: float, is_bus: bool) -> float:
	var is_panicking := ai_cruise_kmh > 60.0
	if is_panicking:
		return ai_cruise_kmh

	var is_inter := false
	if target_node_idx >= 0 and target_node_idx < road_is_intersection.size():
		is_inter = bool(road_is_intersection[target_node_idx])
	elif target_node_idx >= 0 and target_node_idx < road_neighbors.size():
		is_inter = (road_neighbors[target_node_idx] as Array).size() >= 3
	if not is_inter:
		return ai_cruise_kmh

	# Si la defensa delantera ya entro a la caja del cruce (< 3.6m del centro), termina de despejar sin clavarse en mitad de la via.
	if bumper_to_center < 3.6 or bumper_to_center > 17.5:
		return ai_cruise_kmh

	var stop_line_dist := 5.6 if is_bus else 4.9
	var dist_to_stop := bumper_to_center - stop_line_dist

	# 1) Semaforo inteligente con 1.8s de rojo total de despeje entre fases (ciclo 22.4s).
	var t_cycle := fmod(float(Time.get_ticks_msec()) * 0.001, 22.4)
	var going_ns := absf(seg_fwd.z) >= absf(seg_fwd.x)
	var has_green := (t_cycle < 9.4) if going_ns else (t_cycle >= 11.2 and t_cycle < 20.6)

	var must_stop := not has_green

	# 2) Regla de "no bloquear el cruce" y prioridad a quien ya ocupa la interseccion o viene de frente al girar a la izquierda.
	if not must_stop and bumper_to_center < 12.5:
		for v in get_tree().get_nodes_in_group("vehicles"):
			if v == self or not (v is Node3D):
				continue
			var v_node: Node3D = v as Node3D
			var v_pos: Vector3 = v_node.global_position
			var d_inter := Vector2(v_pos.x - inter_center.x, v_pos.z - inter_center.z).length()
			if d_inter > 22.0:
				continue
			var other_rb := v as RigidBody3D
			var other_bus: bool = other_rb != null and other_rb.mass > 3000.0
			var other_front := 5.80 if other_bus else 2.42
			var other_fwd := Vector3(v_node.global_basis.z.x, 0.0, v_node.global_basis.z.z).normalized()
			var other_spd := (other_rb.linear_velocity.length() * 3.6) if other_rb != null else 0.0
			var align := seg_fwd.dot(other_fwd)

			# Mismo sentido delante de nosotros lo maneja el ACC (_evaluate_traffic_ahead).
			if align > 0.72:
				continue

			# Trafico transversal que YA esta cruzando dentro de la caja (ignora los que estan detenidos detras de su semaforo en rojo).
			var other_to_center := (inter_center - v_pos).dot(other_fwd) - other_front
			var box_radius := 9.8 if (is_bus or other_bus) else 7.2
			var inside_box := (other_to_center < 4.0 and other_to_center > -9.0 and d_inter < box_radius) or (other_spd > 4.5 and d_inter < box_radius)
			if absf(align) <= 0.72 and inside_box:
				if other_to_center < bumper_to_center - 0.3 or other_spd > 3.5:
					must_stop = true
					break

			# Giro a la izquierda: ceder el paso a vehiculos que vienen de frente con luz verde.
			if turn_cross > 0.30 and align < -0.60:
				if other_to_center > -4.0 and other_to_center < 19.0 and (other_spd > 3.5 or other_to_center < 4.0):
					must_stop = true
					break

	if not must_stop:
		return ai_cruise_kmh

	if dist_to_stop <= 0.85:
		return -1.0
	return clampf(dist_to_stop * 2.35, 3.2, ai_cruise_kmh)


func _evaluate_traffic_ahead(my_front_z: float, my_half_w: float, my_wheelbase: float, is_bus: bool) -> float:
	ai_blocked_by_conflict = false
	ai_conflict_other_id = 0
	var allowed_kmh := ai_cruise_kmh
	var fwd := Vector3(global_basis.z.x, 0.0, global_basis.z.z).normalized()
	var min_gap := 3.2 if is_bus else 2.2
	var max_look_z := my_front_z + (22.0 if is_bus else 17.5)

	# 1) Deteccion OBB multi-esfera de todos los vehiculos cercanos (cubre los 11.4m completos de los buses SITP).
	for v in get_tree().get_nodes_in_group("vehicles"):
		if v == self or not (v is Node3D):
			continue
		var v_node2: Node3D = v as Node3D
		if v_node2.global_position.distance_squared_to(global_position) > 1089.0:
			continue

		var other_rb2 := v as RigidBody3D
		var other_bus: bool = other_rb2 != null and other_rb2.mass > 3000.0
		var other_moto: bool = other_rb2 != null and other_rb2.mass <= 500.0
		var other_fwd := Vector3(v_node2.global_basis.z.x, 0.0, v_node2.global_basis.z.z).normalized()
		var align := fwd.dot(other_fwd)
		var other_abs_spd := (other_rb2.linear_velocity.length() * 3.6) if other_rb2 != null else 0.0

		var offsets: Array[float] = [-1.15, 1.15]
		if other_bus:
			offsets = [-4.0, 0.0, 4.0]
		elif other_moto:
			offsets = [0.0]
		var sample_r := 1.32 if other_bus else (0.72 if other_moto else 0.86)

		for off in offsets:
			var sp: Vector3 = v_node2.global_position + other_fwd * off
			var lp := to_local(sp)
			if lp.z < 0.4 or lp.z > max_look_z:
				continue

			# Ignora trafico que viene por su carril izquierdo contrario en calles residenciales y avenidas.
			if align < -0.22 and lp.x > (my_half_w + sample_r * 0.62) and steering < 0.14:
				continue

			var curve_x := clampf(tan(steering) * (lp.z * lp.z) / maxf(2.0 * my_wheelbase, 1.0), -2.6, 2.6)
			if absf(lp.x - curve_x) < (my_half_w + sample_r):
				var gap := lp.z - my_front_z - sample_r
				# Durante avance prioritario de desbloqueo, permite pasar rozando suavemente a otro carro detenido en angulo.
				if ai_creep_timer > 0.0 and align < 0.55 and other_abs_spd < 2.0 and gap > 0.85:
					allowed_kmh = minf(allowed_kmh, 9.5)
					continue
				if gap <= min_gap:
					if align < 0.55 and other_abs_spd < 2.0:
						ai_blocked_by_conflict = true
						ai_conflict_other_id = v.get_instance_id()
					return -1.0
				var other_spd_kmh := 0.0
				if other_rb2 != null:
					other_spd_kmh = maxf(0.0, other_rb2.linear_velocity.dot(fwd) * 3.6)
				var follow_spd := other_spd_kmh * clampf((gap - min_gap) / 8.5, 0.0, 1.0) + maxf(0.0, (gap - min_gap) * 2.25)
				allowed_kmh = minf(allowed_kmh, follow_spd)

	# 2) Peatones, policias, pandilleros y Stiven a pie cruzando la calle.
	var char_groups: Array[String] = ["pedestrians", "police", "gang_urbanos"]
	for grp in char_groups:
		for ch in get_tree().get_nodes_in_group(grp):
			var ch_node: Node3D = ch as Node3D
			if ch_node == null or ch_node.global_position.distance_squared_to(global_position) > 324.0:
				continue
			var lp_c: Vector3 = to_local(ch_node.global_position)
			if lp_c.z < 0.3 or lp_c.z > my_front_z + 13.0:
				continue
			var curve_xc := clampf(tan(steering) * (lp_c.z * lp_c.z) / maxf(2.0 * my_wheelbase, 1.0), -3.2, 3.2)
			if absf(lp_c.x - curve_xc) < (my_half_w + 0.85):
				var gap_c := lp_c.z - my_front_z - 0.55
				if gap_c <= 3.0:
					return -1.0
				allowed_kmh = minf(allowed_kmh, maxf(0.0, (gap_c - 3.0) * 2.5))

	var root := get_tree().current_scene
	var pl_node: Node3D = (root.find_child("Player", true, false) as Node3D) if root != null else null
	if pl_node != null and not bool(pl_node.get("in_vehicle")):
		if pl_node.global_position.distance_squared_to(global_position) < 324.0:
			var lp_p: Vector3 = to_local(pl_node.global_position)
			if lp_p.z > 0.3 and lp_p.z < my_front_z + 14.0:
				var curve_xp := clampf(tan(steering) * (lp_p.z * lp_p.z) / maxf(2.0 * my_wheelbase, 1.0), -3.2, 3.2)
				if absf(lp_p.x - curve_xp) < (my_half_w + 0.90):
					var gap_p := lp_p.z - my_front_z - 0.65
					if gap_p <= 3.2:
						return -1.0
					allowed_kmh = minf(allowed_kmh, maxf(0.0, (gap_p - 3.2) * 2.5))

	return allowed_kmh


func _check_wall_ahead(my_front_z: float, my_half_w: float) -> float:
	var space := get_world_3d().direct_space_state
	var fwd := Vector3(global_basis.z.x, 0.0, global_basis.z.z).normalized()
	var hit_left := false
	var hit_right := false
	var hit_center := false

	for idx in range(3):
		var lat := (-my_half_w * 0.82) if idx == 0 else ((my_half_w * 0.82) if idx == 2 else 0.0)
		var ang := deg_to_rad(-16.0 if idx == 0 else (16.0 if idx == 2 else 0.0))
		var ray_dir := fwd.rotated(Vector3.UP, ang)
		var origin := to_global(Vector3(lat, 1.25, my_front_z - 0.35))
		var dist := 3.0 if idx == 1 else 3.8
		var query := PhysicsRayQueryParameters3D.create(origin, origin + ray_dir * dist)
		query.hit_from_inside = true
		query.exclude = [get_rid()]
		var hit := space.intersect_ray(query)
		if not hit.is_empty() and hit["collider"] is StaticBody3D:
			if idx == 0:
				hit_right = true
			elif idx == 2:
				hit_left = true
			else:
				hit_center = true

	if hit_center or (hit_left and hit_right):
		return 99.0
	if hit_left:
		return -0.38
	if hit_right:
		return 0.38
	return 0.0


func _is_rear_clear(my_front_z: float, my_half_w: float) -> bool:
	var space := get_world_3d().direct_space_state
	var back_dir := -Vector3(global_basis.z.x, 0.0, global_basis.z.z).normalized()
	for lat in [-my_half_w * 0.75, 0.0, my_half_w * 0.75]:
		var origin := to_global(Vector3(lat, 0.85, -my_front_z + 0.25))
		var query := PhysicsRayQueryParameters3D.create(origin, origin + back_dir * 3.6)
		query.hit_from_inside = true
		query.exclude = [get_rid()]
		if not space.intersect_ray(query).is_empty():
			return false
	return true

func enter_vehicle(new_driver: Node3D) -> void:
	var ws = get_tree().get_first_node_in_group("wanted_system")
	if ai_active:
		ai_active = false
		remove_from_group("traffic_vehicles")
		var saved_driver_model := ai_driver_model_path
		_clear_ai_driver_visual()
		# El mismo conductor NPC que iba sentado al volante sale corriendo al ser robado su vehiculo.
		var victim := PEDESTRIAN_SCENE.instantiate()
		if saved_driver_model != "":
			victim.model_override = saved_driver_model
		get_tree().current_scene.add_child(victim)
		victim.global_position = _get_safe_exit_position() + Vector3(0.0, 0.15, 0.0)
		victim.alert_danger(global_position)
		if ws != null and not (ws.wanted_level > 0 and ws.is_evading):
			ws.report_crime(1, true)
	else:
		_clear_ai_driver_visual()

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
			var saved_driver_model := ai_driver_model_path
			_clear_ai_driver_visual()
			var victim := PEDESTRIAN_SCENE.instantiate()
			if saved_driver_model != "":
				victim.model_override = saved_driver_model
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
	_clear_ai_driver_visual()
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
