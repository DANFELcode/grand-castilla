extends CharacterBody3D

const STIVEN_MODEL_PATH := "res://assets/characters/stiven.glb"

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

@export var max_health := 100.0
@export var weapon_damage := 25.0
@export var weapon_range := 120.0
@export var fire_rate := 0.18
@export var mag_size := 12
@export var reload_time := 1.2

@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var visual: Node3D = $Visual
@onready var arma: MeshInstance3D = $Visual/Arma
@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D
@onready var crosshair: ColorRect = $AimUI/Crosshair

var health := 100.0
var money: int = 12000
var weapons: Array[Dictionary] = [
	{
		"name": "PUNOS",
		"unlocked": true,
		"is_melee": true,
		"damage": 14.0,
		"fire_rate": 0.65,
		"mag_size": 0,
		"ammo": 0,
		"reserve": 0,
		"reload_time": 0.0,
		"range": 2.3,
		"pellets": 1,
		"spread": 0.0,
		"recoil": 0.0,
		"pitch": 1.0,
		"drive_by": false,
		"scale": Vector3.ONE,
		"color": Color.WHITE,
	},
	{
		"name": "PISTOLA",
		"unlocked": false,
		"is_melee": false,
		"damage": 38.0,
		"fire_rate": 0.22,
		"mag_size": 12,
		"ammo": 12,
		"reserve": 60,
		"reload_time": 1.3,
		"range": 95.0,
		"pellets": 1,
		"spread": 0.004,
		"recoil": 0.8,
		"pitch": 1.0,
		"drive_by": true,
		"scale": Vector3(1.0, 1.0, 1.0),
		"color": Color(0.14, 0.15, 0.17),
	},
	{
		"name": "SMG",
		"unlocked": false,
		"damage": 19.0,
		"fire_rate": 0.095,
		"mag_size": 30,
		"ammo": 30,
		"reserve": 150,
		"reload_time": 1.6,
		"range": 75.0,
		"pellets": 1,
		"spread": 0.026,
		"recoil": 0.45,
		"pitch": 1.22,
		"drive_by": true,
		"scale": Vector3(1.15, 1.15, 1.55),
		"color": Color(0.10, 0.12, 0.15),
	},
	{
		"name": "ESCOPETA",
		"unlocked": false,
		"damage": 18.0,
		"fire_rate": 0.78,
		"mag_size": 6,
		"ammo": 6,
		"reserve": 30,
		"reload_time": 1.9,
		"range": 34.0,
		"pellets": 7,
		"spread": 0.075,
		"recoil": 2.4,
		"pitch": 0.66,
		"drive_by": false,
		"scale": Vector3(1.2, 1.1, 2.25),
		"color": Color(0.28, 0.16, 0.09),
	},
]
var current_weapon_idx := 0
var current_ammo := 12
var reserve_ammo := 60
var fire_cooldown := 0.0
var reload_timer := 0.0
var is_reloading := false
var hitmarker_timer := 0.0
var aim_cop_cooldown := 0.0
var vehicle_hit_cooldown := 0.0
var punch_anim_timer := 0.0

var in_vehicle := false
var current_vehicle = null
var stiven_model: Node3D = null
var stiven_anim: AnimationPlayer = null
var gun_attached_to_hand := false
var hand_inv_scale := 1.0
var weapon_models: Dictionary = {}


func _ready() -> void:
	health = max_health
	_setup_stiven_model()
	_equip_weapon(0)
	spring_arm.add_excluded_object(get_rid())
	camera.make_current()
	arma.visible = false
	crosshair.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("reload"):
		_start_reload()

	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_1:
			_equip_weapon(0)
		elif event.physical_keycode == KEY_2:
			_equip_weapon(1)
		elif event.physical_keycode == KEY_3:
			_equip_weapon(2)
		elif event.physical_keycode == KEY_4:
			_equip_weapon(3)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_cycle_weapon(1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_cycle_weapon(-1)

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

	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_G:
		if _try_board_sitp_as_passenger():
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
	_update_combat_timers(delta)

	if in_vehicle:
		var drive_aiming := Input.is_action_pressed("aim") and not _is_melee_weapon()
		crosshair.visible = drive_aiming
		if current_vehicle != null and current_vehicle.mass <= 500.0:
			arma.visible = drive_aiming
			_update_moto_aim_arm(drive_aiming)
		if drive_aiming:
			_check_aiming_at_police()
			if Input.is_action_pressed("shoot"):
				_try_shoot()
		return

	if not is_on_floor():
		var current_gravity := jump_gravity if velocity.y > 0.0 else fall_gravity
		velocity.y -= current_gravity * delta

	if Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = jump_velocity

	var is_melee := _is_melee_weapon()
	var is_aiming := Input.is_action_pressed("aim") and not is_melee
	arma.visible = not is_melee
	crosshair.visible = is_aiming

	if is_melee:
		if Input.is_action_just_pressed("shoot"):
			_try_punch()
	elif is_aiming:
		_check_aiming_at_police()
		if Input.is_action_pressed("shoot"):
			_try_shoot()

	arma.position.z = lerpf(arma.position.z, (0.02 * hand_inv_scale) if gun_attached_to_hand else -0.42, 16.0 * delta)
	var base_gun_pitch := deg_to_rad(90.0) if gun_attached_to_hand else 0.0
	var target_gun_pitch := base_gun_pitch + (deg_to_rad(-35.0) if is_reloading else 0.0)
	arma.rotation.x = lerpf(arma.rotation.x, target_gun_pitch, 12.0 * delta)

	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	# Solo se usa el giro horizontal (Y) de la camara para que mirar al suelo no frene el avance.
	var direction := Vector3(input_dir.x, 0.0, input_dir.y).rotated(Vector3.UP, camera_pivot.rotation.y)

	var target_speed := walk_speed
	if punch_anim_timer > 0.0:
		target_speed = 0.0
	elif is_aiming:
		target_speed = aim_speed
	elif Input.is_action_pressed("sprint"):
		target_speed = sprint_speed

	var move_accel := acceleration * 1.8 if punch_anim_timer > 0.0 else acceleration
	var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(direction * target_speed, move_accel * delta)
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

	_try_step_curb(delta)
	move_and_slide()
	_check_vehicle_impact(delta)
	_update_stiven_animation(is_aiming)


func _try_step_curb(delta: float) -> void:
	if not is_on_floor():
		return
	var horiz := Vector3(velocity.x, 0.0, velocity.z)
	if horiz.length_squared() < 0.04:
		return
	var step_dir := horiz.normalized()
	var probe_motion := step_dir * maxf(horiz.length() * delta, 0.14)
	if not test_move(global_transform, probe_motion):
		return
	var step_h := 0.34
	if test_move(global_transform, Vector3(0.0, step_h, 0.0)):
		return
	var raised := global_transform
	raised.origin.y += step_h
	if test_move(raised, probe_motion):
		return
	var forward_raised := raised
	forward_raised.origin += probe_motion
	var down_col := KinematicCollision3D.new()
	if test_move(forward_raised, Vector3(0.0, -step_h, 0.0), down_col):
		var lift := step_h - down_col.get_travel().length()
		if lift > 0.02 and lift <= step_h:
			global_position.y += lift + 0.01


func _update_combat_timers(delta: float) -> void:
	if punch_anim_timer > 0.0:
		punch_anim_timer -= delta
	if vehicle_hit_cooldown > 0.0:
		vehicle_hit_cooldown -= delta
	if aim_cop_cooldown > 0.0:
		aim_cop_cooldown -= delta
	if fire_cooldown > 0.0:
		fire_cooldown -= delta

	if hitmarker_timer > 0.0:
		hitmarker_timer -= delta
		crosshair.color = Color(1.0, 0.25, 0.25)
	else:
		crosshair.color = Color.WHITE

	if is_reloading:
		reload_timer -= delta
		if reload_timer <= 0.0:
			var needed := mag_size - current_ammo
			var loaded := mini(needed, reserve_ammo)
			current_ammo += loaded
			reserve_ammo -= loaded
			weapons[current_weapon_idx]["ammo"] = current_ammo
			weapons[current_weapon_idx]["reserve"] = reserve_ammo
			is_reloading = false


func unlock_weapon(idx: int, equip_now := true) -> void:
	if idx < 0 or idx >= weapons.size():
		return
	weapons[idx]["unlocked"] = true
	if equip_now:
		_equip_weapon(idx)
	if idx >= 1:
		var sm := get_tree().get_first_node_in_group("story_manager")
		if sm != null and sm.has_method("show_help"):
			sm.show_help("firearms", "Mantén clic derecho para apuntar, clic izquierdo para disparar y [R] para recargar. Cambia de arma con [1]-[4] o la rueda del mouse.", 8.0)


func _equip_weapon(idx: int) -> void:
	if idx < 0 or idx >= weapons.size():
		return
	if not bool(weapons[idx].get("unlocked", true)):
		return
	if in_vehicle and not bool(weapons[idx]["drive_by"]):
		return
	weapons[current_weapon_idx]["ammo"] = current_ammo
	weapons[current_weapon_idx]["reserve"] = reserve_ammo
	current_weapon_idx = idx
	var w: Dictionary = weapons[idx]
	weapon_damage = float(w["damage"])
	fire_rate = float(w["fire_rate"])
	mag_size = int(w["mag_size"])
	reload_time = float(w["reload_time"])
	weapon_range = float(w["range"])
	current_ammo = int(w["ammo"])
	reserve_ammo = int(w["reserve"])
	is_reloading = false
	reload_timer = 0.0
	if arma != null:
		if weapon_models.is_empty():
			arma.scale = w["scale"]
			var wmat := StandardMaterial3D.new()
			wmat.albedo_color = w["color"]
			wmat.roughness = 0.45
			wmat.metallic = 0.4
			arma.material_override = wmat
		else:
			arma.scale = Vector3.ONE * hand_inv_scale
			for k in weapon_models.keys():
				var m: Node3D = weapon_models[k]
				if is_instance_valid(m):
					m.visible = (k == idx)


func _cycle_weapon(step: int) -> void:
	var n := weapons.size()
	for i in range(1, n + 1):
		var next_idx := posmod(current_weapon_idx + step * i, n)
		if not bool(weapons[next_idx].get("unlocked", true)):
			continue
		if not in_vehicle or bool(weapons[next_idx]["drive_by"]):
			_equip_weapon(next_idx)
			return


func get_weapon_name() -> String:
	return String(weapons[current_weapon_idx]["name"])


func _is_melee_weapon() -> bool:
	return bool(weapons[current_weapon_idx].get("is_melee", false))


func _try_punch() -> void:
	if fire_cooldown > 0.0:
		return
	fire_cooldown = fire_rate
	punch_anim_timer = 0.42
	visual.rotation.y = camera_pivot.rotation.y
	var lunge_dir := Vector3(-sin(visual.rotation.y), 0.0, -cos(visual.rotation.y))
	velocity.x = lunge_dir.x * 2.2
	velocity.z = lunge_dir.z * 2.2
	if stiven_anim != null and stiven_anim.has_animation("punch"):
		stiven_anim.stop()
		stiven_anim.play("punch", 0.08, 1.35)

	var fwd := Vector3(-sin(camera_pivot.rotation.y), 0.0, -cos(camera_pivot.rotation.y)).normalized()
	var hit_any := false
	for grp in ["pedestrians", "police", "vehicles"]:
		for node in get_tree().get_nodes_in_group(grp):
			if not (node is Node3D):
				continue
			var to_n: Vector3 = node.global_position - global_position
			to_n.y = 0.0
			var dist := to_n.length()
			var max_r := 3.0 if grp == "vehicles" else weapon_range
			if dist <= max_r and (dist < 0.5 or fwd.dot(to_n.normalized()) > 0.25):
				if node.has_method("take_damage"):
					node.take_damage(5.0 if grp == "vehicles" else weapon_damage)
					hit_any = true
					break
		if hit_any:
			break
	SoundFX.play_punch(hit_any)


func _start_reload() -> void:
	if is_reloading or current_ammo >= mag_size or reserve_ammo <= 0:
		return
	is_reloading = true
	reload_timer = reload_time
	SoundFX.play_reload()


func _check_aiming_at_police() -> void:
	if aim_cop_cooldown > 0.0:
		return
	var active_cam: Camera3D = current_vehicle.camera if (in_vehicle and current_vehicle != null) else camera
	var origin := active_cam.global_position
	var ray_dir := -active_cam.global_basis.z
	var query := PhysicsRayQueryParameters3D.create(origin, origin + ray_dir * 38.0)
	var excluded: Array[RID] = [get_rid()]
	if in_vehicle and current_vehicle != null:
		excluded.append(current_vehicle.get_rid())
	query.exclude = excluded
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		var col = hit["collider"]
		if col is Node and col.is_in_group("police"):
			var ws = get_tree().get_first_node_in_group("wanted_system")
			if ws != null and ws.wanted_level == 0:
				ws.report_crime(1)
				aim_cop_cooldown = 3.0
		elif col is Node3D and col.is_in_group("pedestrians") and not col.is_in_group("gang_urbanos"):
			if col.global_position.distance_to(global_position) < 20.0 and col.has_method("alert_danger"):
				col.alert_danger(global_position)
				aim_cop_cooldown = 0.25


func _try_shoot() -> void:
	if is_reloading or fire_cooldown > 0.0:
		return
	if current_ammo <= 0:
		_start_reload()
		return

	current_ammo -= 1
	weapons[current_weapon_idx]["ammo"] = current_ammo
	fire_cooldown = fire_rate
	var w: Dictionary = weapons[current_weapon_idx]
	SoundFX.play_gunshot(global_position, true, float(w["pitch"]))
	var ws_shot = get_tree().get_first_node_in_group("wanted_system")
	if ws_shot != null:
		ws_shot.report_crime(1, true)
	arma.position.z = (-0.06 if int(w["pellets"]) > 1 else -0.04) if gun_attached_to_hand else (-0.30 if int(w["pellets"]) > 1 else -0.34)
	camera_pivot.rotation.x = clampf(camera_pivot.rotation.x + deg_to_rad(float(w["recoil"])), deg_to_rad(-65.0), deg_to_rad(45.0))

	var active_cam: Camera3D = current_vehicle.camera if (in_vehicle and current_vehicle != null) else camera
	var origin := active_cam.global_position
	var base_dir := -active_cam.global_basis.z
	var cam_right := active_cam.global_basis.x
	var cam_up := active_cam.global_basis.y
	var excluded: Array[RID] = [get_rid()]
	if in_vehicle and current_vehicle != null:
		excluded.append(current_vehicle.get_rid())

	var pellets: int = int(w["pellets"])
	var spread: float = float(w["spread"])
	var space := get_world_3d().direct_space_state
	for _p in range(pellets):
		var ray_dir := (base_dir + cam_right * randf_range(-spread, spread) + cam_up * randf_range(-spread, spread)).normalized()
		var query := PhysicsRayQueryParameters3D.create(origin, origin + ray_dir * weapon_range)
		query.exclude = excluded
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			var hit_pos: Vector3 = hit["position"]
			var collider = hit["collider"]
			_spawn_impact_marker(hit_pos)
			if collider is RigidBody3D:
				collider.apply_impulse(ray_dir * 45.0, hit_pos - collider.global_position)
			if collider != null and collider.has_method("take_damage"):
				collider.take_damage(weapon_damage)
				hitmarker_timer = 0.12
	for ped in get_tree().get_nodes_in_group("pedestrians"):
		if ped is Node3D and ped.global_position.distance_to(global_position) < 35.0:
			if ped.has_method("alert_danger"):
				ped.alert_danger(global_position)


func _spawn_impact_marker(pos: Vector3) -> void:
	var spark := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.05
	sphere.height = 0.1
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.75, 0.2)
	sphere.material = mat
	spark.mesh = sphere
	get_tree().current_scene.add_child(spark)
	spark.global_position = pos
	get_tree().create_timer(0.25).timeout.connect(spark.queue_free)


func add_money(amount: int) -> void:
	money = maxi(0, money + amount)


func take_damage(amount: float) -> void:
	health = maxf(0.0, health - amount)
	if health <= 0.0:
		if in_vehicle and current_vehicle != null:
			current_vehicle.exit_vehicle()
		var ws = get_tree().get_first_node_in_group("wanted_system")
		if ws != null:
			ws.clear_wanted()
		health = max_health
		current_ammo = mag_size
		reserve_ammo = 48
		# Reaparece en el anden frente a la entrada real de la Clinica Michel Beltran (Calle 8B # 77-32).
		global_position = Vector3(197.89, 0.35, 146.53)
		velocity = Vector3.ZERO
		var out_yaw := atan2(0.44405, -0.89600)
		if visual != null:
			visual.rotation.y = out_yaw
		if camera_pivot != null:
			camera_pivot.rotation.y = out_yaw


func _check_vehicle_impact(delta: float) -> void:
	if in_vehicle or vehicle_hit_cooldown > 0.0:
		return
	for node in get_tree().get_nodes_in_group("vehicles"):
		if not (node is VehicleBody3D):
			continue
		var speed_ms: float = node.linear_velocity.length()
		var speed_kmh: float = speed_ms * 3.6
		if speed_kmh < 10.0:
			continue
		var local_p: Vector3 = node.to_local(global_position)
		var is_bus: bool = node.mass > 3000.0
		var is_car: bool = node.mass > 500.0
		var half_w := 1.70 if is_bus else (1.40 if is_car else 0.85)
		var half_l := (5.95 if is_bus else (2.65 if is_car else 1.55)) + clampf(speed_ms * delta, 0.0, 0.9)
		if absf(local_p.x) <= half_w and absf(local_p.z) <= half_l and absf(local_p.y) <= 2.2:
			vehicle_hit_cooldown = 0.9
			var dmg := 75.0 if speed_kmh >= 50.0 else (45.0 if speed_kmh >= 25.0 else 18.0)
			take_damage(dmg)
			var push_dir := Vector3(node.linear_velocity.x, 0.0, node.linear_velocity.z).normalized()
			velocity = push_dir * clampf(speed_ms * 0.9, 5.0, 14.0) + Vector3(0.0, 3.2, 0.0)
			return

func on_enter_vehicle() -> void:
	in_vehicle = true
	velocity = Vector3.ZERO
	arma.visible = false
	crosshair.visible = false
	collision_shape.set_deferred("disabled", true)
	if not bool(weapons[current_weapon_idx]["drive_by"]) and bool(weapons[1].get("unlocked", false)):
		_equip_weapon(1)
	if current_vehicle != null and stiven_model != null:
		if current_vehicle.mass <= 500.0:
			var moto_vis: Node3D = current_vehicle.get_node_or_null("Visual")
			if moto_vis != null:
				visual.visible = false
				stiven_model.get_parent().remove_child(stiven_model)
				moto_vis.add_child(stiven_model)
				stiven_model.position = Vector3(0.0, 0.24, -0.26)
				stiven_model.rotation_degrees = Vector3(12.0, 0.0, 0.0)
				_set_moto_rider_pose(true)
				return
		elif current_vehicle.passenger != self and current_vehicle.has_method("has_driver_seat_view") and current_vehicle.has_driver_seat_view():
			var car_vis: Node3D = current_vehicle.get_node_or_null("visual")
			if car_vis != null:
				visual.visible = false
				stiven_model.get_parent().remove_child(stiven_model)
				car_vis.add_child(stiven_model)
				stiven_model.position = current_vehicle.get_driver_seat_offset()
				stiven_model.rotation = Vector3.ZERO
				if stiven_anim != null:
					stiven_anim.stop()
				var skel := stiven_model.find_child("Skeleton3D", true, false) as Skeleton3D
				current_vehicle.apply_car_driver_pose(skel, true)
				return
	visual.visible = false


func on_exit_vehicle(spawn_pos: Vector3, face_yaw: float) -> void:
	if stiven_model != null and stiven_model.get_parent() != visual:
		_set_moto_rider_pose(false)
		arma.rotation_degrees = Vector3(90.0, 0.0, -90.0)
		for m in stiven_model.find_children("*", "MeshInstance3D", true, false):
			if m is MeshInstance3D:
				m.material_override = null
		stiven_model.get_parent().remove_child(stiven_model)
		visual.add_child(stiven_model)
		stiven_model.position = Vector3.ZERO
		stiven_model.rotation = Vector3(0.0, PI, 0.0)
	current_vehicle = null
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
		if node is Node3D and not node.is_exploded:
			var limit := 5.5 if node.is_in_group("sitp_buses") else enter_vehicle_range
			var dist := global_position.distance_to(node.global_position)
			if dist < limit and dist < best_dist + 2.5:
				best_dist = dist
				nearest = node
	if nearest != null:
		current_vehicle = nearest
		nearest.enter_vehicle(self)
		return true
	return false


func _try_board_sitp_as_passenger() -> bool:
	var nearest = null
	var best_dist := 6.0
	for node in get_tree().get_nodes_in_group("sitp_buses"):
		if node is Node3D and node.ai_active and node.driver == null and not node.is_disabled:
			var dist := global_position.distance_to(node.global_position)
			if dist < best_dist:
				best_dist = dist
				nearest = node
	if nearest != null:
		current_vehicle = nearest
		nearest.enter_as_passenger(self)
		return true
	return false


func _setup_stiven_model() -> void:
	if not ResourceLoader.exists(STIVEN_MODEL_PATH):
		return
	var scene: PackedScene = load(STIVEN_MODEL_PATH)
	if scene == null:
		return
	stiven_model = scene.instantiate()
	# Mixamo mira hacia +Z al importar en Godot; rotar 180 grados lo alinea con -Z (frente del jugador).
	stiven_model.rotation.y = PI
	visual.add_child(stiven_model)

	var old_body := visual.get_node_or_null("Cuerpo")
	if old_body != null:
		old_body.visible = false
	var old_visor := visual.get_node_or_null("Visor")
	if old_visor != null:
		old_visor.visible = false

	stiven_anim = stiven_model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if stiven_anim != null:
		for loop_name in ["idle", "walk", "run", "aim"]:
			if stiven_anim.has_animation(loop_name):
				stiven_anim.get_animation(loop_name).loop_mode = Animation.LOOP_LINEAR
		if stiven_anim.has_animation("idle"):
			stiven_anim.play("idle")

	# Engancha el arma al hueso de la mano derecha de Stiven con BoneAttachment3D.
	var skel := stiven_model.find_child("Skeleton3D", true, false) as Skeleton3D
	if skel != null and arma != null:
		var hand_bone := ""
		for i in range(skel.get_bone_count()):
			var bname := skel.get_bone_name(i)
			if bname.ends_with("RightHand"):
				hand_bone = bname
				break
		if hand_bone != "":
			var attach := BoneAttachment3D.new()
			attach.bone_name = hand_bone
			skel.add_child(attach)
			var skel_s := skel.global_basis.get_scale().x
			hand_inv_scale = 1.0 / maxf(skel_s, 0.001)
			arma.get_parent().remove_child(arma)
			attach.add_child(arma)
			arma.scale = Vector3.ONE * hand_inv_scale
			arma.position = Vector3(0.0, 0.05, 0.02) * hand_inv_scale
			arma.rotation_degrees = Vector3(90.0, 0.0, -90.0)
			gun_attached_to_hand = true
			_setup_weapon_models()


func _set_moto_rider_pose(riding: bool) -> void:
	if stiven_model == null:
		return
	var skel := stiven_model.find_child("Skeleton3D", true, false) as Skeleton3D
	if skel == null:
		return
	if not riding:
		skel.reset_bone_poses()
		if stiven_anim != null and stiven_anim.has_animation("idle"):
			stiven_anim.play("idle")
		return
	if stiven_anim != null:
		stiven_anim.stop()
	skel.reset_bone_poses()
	# Ejes locales reales del rig Mixamo en stiven.glb (+Z frente, +Y arriba).
	var bone_rots := {
		"Hips": Vector3(6.0, 0.0, 0.0),
		"Spine": Vector3(16.0, 0.0, 0.0),
		"Spine1": Vector3(14.0, 0.0, 0.0),
		"Head": Vector3(-28.0, 0.0, 0.0),
		"LeftUpLeg": Vector3(72.0, 0.0, 16.0),
		"RightUpLeg": Vector3(72.0, 0.0, -16.0),
		"LeftLeg": Vector3(-86.0, 0.0, 0.0),
		"RightLeg": Vector3(-86.0, 0.0, 0.0),
		"LeftArm": Vector3(36.0, 0.0, 62.0),
		"RightArm": Vector3(36.0, 0.0, -62.0),
		"LeftForeArm": Vector3(10.0, 0.0, 14.0),
		"RightForeArm": Vector3(10.0, 0.0, -14.0),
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


func _update_moto_aim_arm(is_aiming: bool) -> void:
	if stiven_model == null or current_vehicle == null:
		return
	var skel := stiven_model.find_child("Skeleton3D", true, false) as Skeleton3D
	if skel == null:
		return
	var r_arm_idx := -1
	var r_fore_idx := -1
	var r_hand_idx := -1
	var head_idx := -1
	for i in range(skel.get_bone_count()):
		var bname := skel.get_bone_name(i)
		var clean := bname.get_slice(":", 1) if ":" in bname else bname
		if "_" in clean:
			clean = clean.get_slice("_", clean.get_slice_count("_") - 1)
		if clean == "RightArm":
			r_arm_idx = i
		elif clean == "RightForeArm":
			r_fore_idx = i
		elif clean == "RightHand":
			r_hand_idx = i
		elif clean == "Head":
			head_idx = i

	if not is_aiming:
		if r_arm_idx >= 0:
			var q := Quaternion.from_euler(Vector3(deg_to_rad(36.0), 0.0, deg_to_rad(-62.0)))
			skel.set_bone_pose_rotation(r_arm_idx, skel.get_bone_rest(r_arm_idx).basis.get_rotation_quaternion() * q)
		if r_fore_idx >= 0:
			var qf := Quaternion.from_euler(Vector3(deg_to_rad(10.0), 0.0, deg_to_rad(-14.0)))
			skel.set_bone_pose_rotation(r_fore_idx, skel.get_bone_rest(r_fore_idx).basis.get_rotation_quaternion() * qf)
		if head_idx >= 0:
			var qh := Quaternion.from_euler(Vector3(deg_to_rad(-28.0), 0.0, 0.0))
			skel.set_bone_pose_rotation(head_idx, skel.get_bone_rest(head_idx).basis.get_rotation_quaternion() * qh)
		return

	# Direccion exacta a la que apunta la camara en espacio mundo.
	var aim_cam: Camera3D = current_vehicle.camera
	var aim_dir: Vector3 = -aim_cam.global_basis.z if aim_cam != null else current_vehicle.global_basis.z
	aim_dir.y = clampf(aim_dir.y, -0.35, 0.35)
	aim_dir = aim_dir.normalized()

	# Limita el angulo del brazo derecho a un arco anatomico natural (frente, derecha y diagonal izquierda).
	var bike_fwd: Vector3 = current_vehicle.global_basis.z
	bike_fwd.y = 0.0
	bike_fwd = bike_fwd.normalized()
	var bike_right: Vector3 = -current_vehicle.global_basis.x
	bike_right.y = 0.0
	bike_right = bike_right.normalized()
	var aim_flat := Vector3(aim_dir.x, 0.0, aim_dir.z).normalized()
	var rel_rad := atan2(aim_flat.dot(bike_right), aim_flat.dot(bike_fwd))
	var clamped_arm_rad := clampf(rel_rad, deg_to_rad(-65.0), deg_to_rad(125.0))
	var arm_world_dir := (bike_fwd * cos(clamped_arm_rad) + bike_right * sin(clamped_arm_rad) + Vector3(0.0, aim_dir.y * 0.6, 0.0)).normalized()

	# Rota RightArm en espacio real del esqueleto para que apunte horizontalmente sin doblarse raro.
	if r_arm_idx >= 0:
		var parent_idx := skel.get_bone_parent(r_arm_idx)
		var parent_global_basis: Basis = (skel.global_transform * skel.get_bone_global_pose(parent_idx)).basis.orthonormalized() if parent_idx >= 0 else skel.global_transform.basis.orthonormalized()
		var rest_q := skel.get_bone_rest(r_arm_idx).basis.get_rotation_quaternion()
		var rest_y_world := (parent_global_basis * Basis(rest_q)).y.normalized()
		var delta_world := Quaternion(rest_y_world, arm_world_dir)
		var target_world_basis := Basis(delta_world) * (parent_global_basis * Basis(rest_q))
		var local_q := (parent_global_basis.inverse() * target_world_basis).orthonormalized().get_rotation_quaternion()
		skel.set_bone_pose_rotation(r_arm_idx, local_q)
	if r_fore_idx >= 0:
		skel.set_bone_pose_rotation(r_fore_idx, skel.get_bone_rest(r_fore_idx).basis.get_rotation_quaternion())
	if head_idx >= 0:
		var head_yaw := clampf(-rel_rad, deg_to_rad(-55.0), deg_to_rad(55.0))
		var qh := Quaternion.from_euler(Vector3(deg_to_rad(-24.0), head_yaw, 0.0))
		skel.set_bone_pose_rotation(head_idx, skel.get_bone_rest(head_idx).basis.get_rotation_quaternion() * qh)

	# Alinea el arma directamente hacia aim_dir en espacio mundo (siempre derecha y nivelada).
	if arma != null and r_hand_idx >= 0:
		arma.look_at(arma.global_position + aim_dir, Vector3.UP)
		arma.scale = Vector3.ONE * hand_inv_scale


func _setup_weapon_models() -> void:
	if arma == null:
		return
	var specs := {
		1: {"path": "res://assets/weapons/pistol.glb", "rot": Vector3(0.0, 0.0, 0.0), "pos": Vector3(0.0, 0.03, 0.04)},
		2: {"path": "res://assets/weapons/smg.glb", "rot": Vector3(0.0, 180.0, 0.0), "pos": Vector3(0.0, 0.04, 0.02)},
		3: {"path": "res://assets/weapons/shotgun.glb", "rot": Vector3(0.0, 0.0, 0.0), "pos": Vector3(0.0, 0.02, -0.06)},
	}
	var loaded_any := false
	for k in specs.keys():
		var s: Dictionary = specs[k]
		var p: String = s["path"]
		if ResourceLoader.exists(p):
			var sc: PackedScene = load(p)
			if sc != null:
				var inst: Node3D = sc.instantiate()
				inst.rotation_degrees = s["rot"]
				inst.position = s["pos"]
				inst.visible = false
				arma.add_child(inst)
				weapon_models[k] = inst
				loaded_any = true
	if loaded_any:
		arma.mesh = null


func _update_stiven_animation(is_aiming: bool) -> void:
	if stiven_anim == null:
		return
	if punch_anim_timer > 0.0:
		return
	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	var target := "idle"
	if not is_on_floor():
		target = "jump"
	elif is_aiming:
		target = "aim"
	elif horiz_speed > 5.8:
		target = "run"
	elif horiz_speed > 0.35:
		target = "walk"
	if stiven_anim.has_animation(target) and stiven_anim.current_animation != target:
		if target == "jump":
			stiven_anim.play("jump", 0.08, 1.25)
		else:
			stiven_anim.play(target, 0.18, 1.0)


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
