extends CharacterBody3D

@export var chase_speed := 5.2
@export var patrol_speed := 1.7
@export var max_health := 100.0
@export var shoot_range := 24.0
@export var fire_interval := 1.1

@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var visual: Node3D = $Visual
@onready var cuerpo: MeshInstance3D = $Visual/Cuerpo
@onready var visor: MeshInstance3D = $Visual/Visor

var health := 100.0
var is_dead := false
var fire_timer := 0.5
var flash_timer := 0.0
var hit_cooldown := 0.0
var wall_steer_timer := 0.0
var wall_dir := Vector3.ZERO
var home_pos := Vector3.ZERO
var patrol_target := Vector3.ZERO
var patrol_wait_timer := 0.0
var has_home := false
var player = null
var wanted_system = null
var body_mat: StandardMaterial3D
var cop_anim: AnimationPlayer = null

static var police_male_paths: Array[String] = []
static var police_female_paths: Array[String] = []
static var police_paths_scanned := false


func _ready() -> void:
	add_to_group("police")
	health = max_health

	body_mat = StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.06, 0.28, 0.14)
	cuerpo.material_override = body_mat

	var visor_mat := StandardMaterial3D.new()
	visor_mat.albedo_color = Color(0.88, 0.92, 0.15)
	visor.material_override = visor_mat

	_setup_police_model()

	var root := get_tree().current_scene
	if root != null:
		player = root.find_child("Player", true, false)
	wanted_system = get_tree().get_first_node_in_group("wanted_system")


func _setup_police_model() -> void:
	if not police_paths_scanned:
		police_paths_scanned = true
		var dir := DirAccess.open("res://assets/characters")
		if dir != null:
			dir.list_dir_begin()
			var fname := dir.get_next()
			while fname != "":
				if fname.begins_with("police_") and fname.ends_with(".glb"):
					var full := "res://assets/characters/" + fname
					if fname.begins_with("police_f") or fname == "police_2.glb":
						police_female_paths.append(full)
					else:
						police_male_paths.append(full)
				fname = dir.get_next()
			dir.list_dir_end()
	var pool: Array[String] = police_male_paths
	if not police_female_paths.is_empty() and (police_male_paths.is_empty() or randf() < 0.10):
		pool = police_female_paths
	if pool.is_empty():
		return
	var chosen := pool[randi() % pool.size()]
	var scene: PackedScene = load(chosen)
	if scene == null:
		return
	var model: Node3D = scene.instantiate()
	model.rotation.y = PI
	visual.add_child(model)
	cuerpo.visible = false
	visor.visible = false
	cop_anim = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if cop_anim != null:
		for loop_name in ["idle", "walk", "run", "aim"]:
			if cop_anim.has_animation(loop_name):
				cop_anim.get_animation(loop_name).loop_mode = Animation.LOOP_LINEAR
		if cop_anim.has_animation("idle"):
			cop_anim.play("idle")

	# Chaleco reflectivo neon en el torso (Spine2) y pistola en la mano derecha (RightHand).
	var skel := model.find_child("Skeleton3D", true, false) as Skeleton3D
	if skel != null:
		for i in range(skel.get_bone_count()):
			var bname := skel.get_bone_name(i)
			if bname.ends_with("Spine2"):
				var vest_att := BoneAttachment3D.new()
				vest_att.bone_name = bname
				skel.add_child(vest_att)
				var vest := MeshInstance3D.new()
				var vm := BoxMesh.new()
				vm.size = Vector3(0.36, 0.34, 0.25)
				var vmat := StandardMaterial3D.new()
				vmat.albedo_color = Color(0.76, 0.94, 0.10)
				vmat.roughness = 0.42
				vm.material = vmat
				vest.mesh = vm
				vest.position = Vector3(0.0, 0.05, 0.0)
				vest_att.add_child(vest)
			elif bname.ends_with("RightHand"):
				var gun_att := BoneAttachment3D.new()
				gun_att.bone_name = bname
				skel.add_child(gun_att)
				if ResourceLoader.exists("res://assets/weapons/pistol.glb"):
					var p_sc: PackedScene = load("res://assets/weapons/pistol.glb")
					if p_sc != null:
						var p_inst: Node3D = p_sc.instantiate()
						p_inst.position = Vector3(0.02, 0.10, -0.02)
						p_inst.rotation_degrees = Vector3(90.0, 0.0, 0.0)
						gun_att.add_child(p_inst)
						continue
				var gun := MeshInstance3D.new()
				var gm := BoxMesh.new()
				gm.size = Vector3(0.05, 0.12, 0.24)
				var gmat := StandardMaterial3D.new()
				gmat.albedo_color = Color(0.10, 0.11, 0.13)
				gmat.metallic = 0.5
				gmat.roughness = 0.4
				gm.material = gmat
				gun.mesh = gm
				gun.position = Vector3(0.02, 0.10, -0.02)
				gun.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
				gun_att.add_child(gun)


func _update_cop_anim(is_aiming: bool) -> void:
	if cop_anim == null:
		return
	var spd := Vector2(velocity.x, velocity.z).length()
	var target := "aim" if is_aiming else ("run" if spd > 3.2 else ("walk" if spd > 0.25 else "idle"))
	if cop_anim.has_animation(target) and cop_anim.current_animation != target:
		cop_anim.play(target, 0.18)


func _physics_process(delta: float) -> void:
	if hit_cooldown > 0.0:
		hit_cooldown -= delta

	if flash_timer > 0.0:
		flash_timer -= delta
		body_mat.albedo_color = Color(0.95, 0.2, 0.2)
	elif is_dead:
		body_mat.albedo_color = Color(0.04, 0.14, 0.07)
	else:
		body_mat.albedo_color = Color(0.06, 0.28, 0.14)

	if is_dead:
		visual.rotation.x = lerpf(visual.rotation.x, deg_to_rad(-78.0), 8.0 * delta)
		return

	if not is_on_floor():
		velocity += get_gravity() * delta

	if wanted_system == null:
		wanted_system = get_tree().get_first_node_in_group("wanted_system")

	var chasing: bool = wanted_system != null and wanted_system.wanted_level > 0 and player != null
	if not chasing:
		_process_patrol(delta)
		return

	var evading: bool = wanted_system.is_evading
	var target_pos: Vector3 = wanted_system.last_known_pos if evading else player.global_position
	var to_target := target_pos - global_position
	to_target.y = 0.0
	var dist := to_target.length()
	var dir := to_target.normalized() if dist > 0.1 else Vector3.FORWARD

	if wall_steer_timer > 0.0:
		wall_steer_timer -= delta
		dir = wall_dir

	var can_shoot := (not evading) and dist <= shoot_range and _has_line_of_sight(player.global_position)
	if (can_shoot and dist <= 15.0) or (evading and dist <= 2.2):
		velocity.x = move_toward(velocity.x, 0.0, 12.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 12.0 * delta)
	else:
		var move_spd := 3.6 if evading else chase_speed
		velocity.x = move_toward(velocity.x, dir.x * move_spd, 12.0 * delta)
		velocity.z = move_toward(velocity.z, dir.z * move_spd, 12.0 * delta)

	move_and_slide()
	_check_vehicle_impact(delta)

	if is_on_wall():
		var wn := get_wall_normal()
		var side := Vector3(-wn.z, 0.0, wn.x).normalized()
		if side.dot(to_target) < 0.0:
			side = -side
		wall_dir = side
		wall_steer_timer = 0.9

	var face_dir := to_target.normalized() if can_shoot else dir
	if face_dir.length_squared() > 0.001:
		visual.rotation.y = lerp_angle(visual.rotation.y, atan2(-face_dir.x, -face_dir.z), 10.0 * delta)

	fire_timer -= delta
	if can_shoot and fire_timer <= 0.0:
		fire_timer = fire_interval
		_shoot_at_player()
	_update_cop_anim(can_shoot)


func _process_patrol(delta: float) -> void:
	if not has_home:
		home_pos = global_position
		has_home = true
		_pick_patrol_target()

	if patrol_wait_timer > 0.0:
		patrol_wait_timer -= delta
		velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
		move_and_slide()
		_check_vehicle_impact(delta)
		_update_cop_anim(false)
		return

	var to_target := patrol_target - global_position
	to_target.y = 0.0
	if to_target.length() < 1.2:
		patrol_wait_timer = randf_range(2.0, 4.5)
		_pick_patrol_target()
		return

	var dir := to_target.normalized()
	velocity.x = move_toward(velocity.x, dir.x * patrol_speed, 8.0 * delta)
	velocity.z = move_toward(velocity.z, dir.z * patrol_speed, 8.0 * delta)
	move_and_slide()
	_check_vehicle_impact(delta)
	_update_cop_anim(false)

	if is_on_wall():
		_pick_patrol_target()

	visual.rotation.y = lerp_angle(visual.rotation.y, atan2(-dir.x, -dir.z), 6.0 * delta)


func _pick_patrol_target() -> void:
	var ang := randf() * TAU
	var dist := randf_range(4.0, 13.0)
	patrol_target = home_pos + Vector3(cos(ang) * dist, 0.0, sin(ang) * dist)


func _has_line_of_sight(target_pos: Vector3) -> bool:
	var from := global_position + Vector3(0.0, 1.45, 0.0)
	var to := target_pos + Vector3(0.0, 1.2, 0.0)
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return true
	var col = hit["collider"]
	return col == player or (col is VehicleBody3D and player.in_vehicle)


func _shoot_at_player() -> void:
	if player == null:
		return
	# Si el jugador va como pasajero en un SITP con civiles, la policia no dispara al bus: lo embosca para evacuarlo.
	if player.in_vehicle and player.current_vehicle != null and player.current_vehicle.passenger == player:
		return

	_spawn_muzzle_flash()
	SoundFX.play_gunshot(global_position, false)
	if randf() >= 0.65:
		return
	if player.in_vehicle and player.current_vehicle != null and player.current_vehicle.has_method("take_damage"):
		# En carro/bus la carroceria absorbe los disparos; solo en moto (sin techo) quedas expuesto.
		var is_moto: bool = player.current_vehicle.mass <= 500.0
		player.current_vehicle.take_damage(10.0)
		if is_moto and player.in_vehicle and randf() < 0.35 and player.has_method("take_damage"):
			player.take_damage(6.0)
	elif player.has_method("take_damage"):
		player.take_damage(10.0)


func _spawn_muzzle_flash() -> void:
	var flash := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.09
	sphere.height = 0.18
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.85, 0.25)
	sphere.material = mat
	flash.mesh = sphere
	get_tree().current_scene.add_child(flash)
	flash.global_position = global_position + Vector3(0.0, 1.35, 0.0) - visual.global_basis.z * 0.55
	get_tree().create_timer(0.08).timeout.connect(flash.queue_free)


func take_damage(amount: float, _attacker_pos: Vector3 = Vector3.ZERO, by_player: bool = true) -> void:
	if is_dead:
		return
	health -= amount
	flash_timer = 0.14
	if by_player and wanted_system != null:
		wanted_system.report_crime(2)
	if health <= 0.0:
		is_dead = true
		remove_from_group("police")
		velocity = Vector3.ZERO
		collision_shape.set_deferred("disabled", true)
		if cop_anim != null:
			cop_anim.stop()
		if by_player and wanted_system != null:
			wanted_system.report_crime(3)
		get_tree().create_timer(15.0).timeout.connect(queue_free)


func _check_vehicle_impact(delta: float) -> void:
	if hit_cooldown > 0.0:
		return
	for node in get_tree().get_nodes_in_group("vehicles"):
		if not (node is VehicleBody3D):
			continue
		var speed_ms: float = node.linear_velocity.length()
		var speed_kmh: float = speed_ms * 3.6
		if speed_kmh < 8.0:
			continue
		var local_p: Vector3 = node.to_local(global_position)
		var is_bus: bool = node.mass > 3000.0
		var is_car: bool = node.mass > 500.0
		var half_w := 1.70 if is_bus else (1.40 if is_car else 0.85)
		var half_l := (5.95 if is_bus else (2.65 if is_car else 1.55)) + clampf(speed_ms * delta, 0.0, 0.9)
		if absf(local_p.x) <= half_w and absf(local_p.z) <= half_l and absf(local_p.y) <= 2.2:
			hit_cooldown = 0.7
			var hit_by_player: bool = node.driver != null
			take_damage(100.0 if speed_kmh >= 25.0 else 40.0, node.global_position, hit_by_player)
			return
