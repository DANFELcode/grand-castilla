extends CharacterBody3D

enum State { WALKING, FLEEING, DEAD }

const CLOTHES_COLORS: Array[Color] = [
	Color(0.18, 0.28, 0.48),
	Color(0.52, 0.16, 0.18),
	Color(0.20, 0.36, 0.24),
	Color(0.22, 0.22, 0.25),
	Color(0.68, 0.52, 0.20),
	Color(0.75, 0.75, 0.72),
	Color(0.38, 0.26, 0.18),
]

static var ped_model_paths: Array[String] = []
static var ped_paths_scanned := false

@export var walk_speed := 1.6
@export var flee_speed := 4.6
@export var max_health := 100.0

@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var visual: Node3D = $Visual
@onready var cuerpo: MeshInstance3D = $Visual/Cuerpo

var state := State.WALKING
var health := 100.0
var move_dir := Vector3.FORWARD
var wander_timer := 0.0
var flee_timer := 0.0
var flash_timer := 0.0
var vehicle_hit_cooldown := 0.0
var road_check_timer := 0.0
var base_color := Color.WHITE
var mat: StandardMaterial3D
var npc_anim: AnimationPlayer = null


func _ready() -> void:
	add_to_group("pedestrians")
	health = max_health
	base_color = CLOTHES_COLORS[randi() % CLOTHES_COLORS.size()]
	mat = StandardMaterial3D.new()
	mat.albedo_color = base_color
	cuerpo.material_override = mat
	_setup_npc_model()
	_pick_random_direction()


func _setup_npc_model() -> void:
	if not ped_paths_scanned:
		ped_paths_scanned = true
		var dir := DirAccess.open("res://assets/characters")
		if dir != null:
			dir.list_dir_begin()
			var fname := dir.get_next()
			while fname != "":
				if fname.begins_with("ped_") and fname.ends_with(".glb"):
					ped_model_paths.append("res://assets/characters/" + fname)
				fname = dir.get_next()
			dir.list_dir_end()
	if ped_model_paths.is_empty():
		return
	var chosen := ped_model_paths[randi() % ped_model_paths.size()]
	var scene: PackedScene = load(chosen)
	if scene == null:
		return
	var model: Node3D = scene.instantiate()
	model.rotation.y = PI
	visual.add_child(model)
	cuerpo.visible = false
	var old_visor := visual.get_node_or_null("Visor")
	if old_visor != null:
		old_visor.visible = false
	npc_anim = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if npc_anim != null:
		for loop_name in ["idle", "walk", "run"]:
			if npc_anim.has_animation(loop_name):
				npc_anim.get_animation(loop_name).loop_mode = Animation.LOOP_LINEAR
		if npc_anim.has_animation("walk"):
			npc_anim.play("walk")


func _physics_process(delta: float) -> void:
	if vehicle_hit_cooldown > 0.0:
		vehicle_hit_cooldown -= delta
	if flash_timer > 0.0:
		flash_timer -= delta
		mat.albedo_color = Color(0.95, 0.2, 0.2)
	elif state == State.DEAD:
		mat.albedo_color = base_color * 0.45
	else:
		mat.albedo_color = base_color

	if state == State.DEAD:
		visual.rotation.x = lerpf(visual.rotation.x, deg_to_rad(-78.0), 8.0 * delta)
		return

	if global_position.y < -5.0:
		queue_free()
		return

	if global_position.x < -465.0 or global_position.x > 345.0 or global_position.z < -335.0 or global_position.z > 445.0:
		var to_center := Vector3(-global_position.x, 0.0, -global_position.z)
		if to_center.length_squared() > 1.0:
			move_dir = to_center.normalized()

	if not is_on_floor():
		velocity += get_gravity() * delta

	var speed := walk_speed
	if state == State.FLEEING:
		speed = flee_speed
		flee_timer -= delta
		if flee_timer <= 0.0:
			state = State.WALKING
			_pick_random_direction()
	else:
		wander_timer -= delta
		if wander_timer <= 0.0:
			_pick_random_direction()
	
	road_check_timer -= delta
	if road_check_timer <= 0.0:
		road_check_timer = 0.22
		_avoid_roads()
		
	velocity.x = move_toward(velocity.x, move_dir.x * speed, 10.0 * delta)
	velocity.z = move_toward(velocity.z, move_dir.z * speed, 10.0 * delta)
	move_and_slide()
	_check_vehicle_impact(delta)
	if npc_anim != null:
		var spd := Vector2(velocity.x, velocity.z).length()
		var anim_name := "run" if state == State.FLEEING else ("walk" if spd > 0.25 else "idle")
		if npc_anim.has_animation(anim_name) and npc_anim.current_animation != anim_name:
			npc_anim.play(anim_name, 0.2)

	if is_on_wall():
		var wall_n := get_wall_normal()
		var bounce := Vector3(wall_n.x, 0.0, wall_n.z).normalized()
		if bounce.length_squared() > 0.01:
			move_dir = bounce.rotated(Vector3.UP, randf_range(-0.6, 0.6)).normalized()
			wander_timer = randf_range(3.0, 6.0)

	if move_dir.length_squared() > 0.001:
		var target_yaw := atan2(-move_dir.x, -move_dir.z)
		visual.rotation.y = lerp_angle(visual.rotation.y, target_yaw, 8.0 * delta)


func alert_danger(threat_pos: Vector3) -> void:
	if state == State.DEAD:
		return
	var away := global_position - threat_pos
	away.y = 0.0
	if away.length_squared() > 0.01:
		move_dir = away.normalized().rotated(Vector3.UP, randf_range(-0.35, 0.35))
	else:
		_pick_random_direction()
	state = State.FLEEING
	flee_timer = randf_range(8.0, 12.0)


func take_damage(amount: float, attacker_pos: Vector3 = Vector3.ZERO, by_player: bool = true) -> void:
	if state == State.DEAD:
		return
	health -= amount
	flash_timer = 0.14
	var ws = get_tree().get_first_node_in_group("wanted_system") if by_player else null
	if health <= 0.0:
		state = State.DEAD
		velocity = Vector3.ZERO
		collision_shape.set_deferred("disabled", true)
		if npc_anim != null:
			npc_anim.stop()
		if ws != null:
			ws.report_crime(2, false)
		get_tree().create_timer(15.0).timeout.connect(queue_free)
	else:
		if ws != null:
			ws.report_crime(1, true)
		alert_danger(attacker_pos)


func _pick_random_direction() -> void:
	var ang := randf() * TAU
	move_dir = Vector3(cos(ang), 0.0, sin(ang))
	wander_timer = randf_range(4.0, 9.0)

func _check_vehicle_impact(delta: float) -> void:
	if vehicle_hit_cooldown > 0.0:
		return
	for node in get_tree().get_nodes_in_group("vehicles"):
		if not (node is VehicleBody3D):
			continue
		var speed_ms: float = node.linear_velocity.length()
		var speed_kmh: float = speed_ms * 3.6
		if speed_kmh < 6.0:
			continue
		var local_p: Vector3 = node.to_local(global_position)
		var is_bus: bool = node.mass > 3000.0
		var is_car: bool = node.mass > 500.0
		var half_w := 1.70 if is_bus else (1.40 if is_car else 0.85)
		var speed_lead := clampf(speed_ms * delta, 0.0, 0.9)
		var half_l := (5.95 if is_bus else (2.65 if is_car else 1.55)) + speed_lead
		if absf(local_p.x) <= half_w and absf(local_p.z) <= half_l and absf(local_p.y) <= 2.2:
			vehicle_hit_cooldown = 0.7
			var dmg := 100.0 if speed_kmh >= 25.0 else 35.0
			var hit_by_player: bool = node.driver != null
			take_damage(dmg, node.global_position, hit_by_player)
			var push_dir := Vector3(node.linear_velocity.x, 0.0, node.linear_velocity.z).normalized()
			global_position += push_dir * (0.9 if dmg >= 100.0 else 0.5)
			return
			
			
func _is_point_on_asphalt(space: PhysicsDirectSpaceState3D, pt: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(
		Vector3(pt.x, global_position.y + 1.4, pt.z),
		Vector3(pt.x, global_position.y - 1.6, pt.z)
	)
	query.exclude = [get_rid()]
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return false
	var col = hit["collider"]
	var surf_name := ""
	if col is Node:
		surf_name = col.name + (col.get_parent().name if col.get_parent() != null else "")
	return "Asfalto_Vias" in surf_name


func _avoid_roads() -> void:
	var space := get_world_3d().direct_space_state
	# 1) Si el peaton termino pisando el asfalto (por ejemplo tras huir de un disparo), busca el anden mas cercano y vuelve a el.
	if _is_point_on_asphalt(space, global_position):
		for dist in [2.6, 5.2, 8.0]:
			for step_i in range(8):
				var test_dir := Vector3.FORWARD.rotated(Vector3.UP, float(step_i) * (TAU / 8.0))
				if not _is_point_on_asphalt(space, global_position + test_dir * dist):
					move_dir = test_dir
					wander_timer = randf_range(2.0, 4.0)
					return
		return

	# 2) Si el paso siguiente cae sobre asfalto vehicular, gira 100% hacia una direccion que siga por el anden.
	if _is_point_on_asphalt(space, global_position + move_dir * 1.6):
		var side_sign := 1.0 if randf() < 0.5 else -1.0
		for deg in [90.0 * side_sign, -90.0 * side_sign, 135.0 * side_sign, -135.0 * side_sign, 180.0]:
			var cand := move_dir.rotated(Vector3.UP, deg_to_rad(deg)).normalized()
			if not _is_point_on_asphalt(space, global_position + cand * 1.9):
				move_dir = cand
				wander_timer = randf_range(3.0, 6.5)
				return
		move_dir = -move_dir
		wander_timer = randf_range(2.5, 4.5)


func _is_vehicle_approaching() -> bool:
	for v in get_tree().get_nodes_in_group("vehicles"):
		if v is VehicleBody3D and v.global_position.distance_to(global_position) < 24.0:
			return true
	return false
