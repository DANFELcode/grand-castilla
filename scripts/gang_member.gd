extends CharacterBody3D

const URBANO_MODELS: Array[String] = [
	"res://assets/characters/urbano_1.glb",
	"res://assets/characters/urbano_2.glb",
	"res://assets/characters/urbano_3.glb",
	"res://assets/characters/urbano_4.glb",
]

@export var patrol_speed := 1.4
@export var chase_speed := 4.8
@export var max_health := 110.0
@export var shoot_range := 22.0
@export var fire_interval := 1.05
@export var model_override := ""

@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var visual: Node3D = $Visual

var health := 110.0
var is_dead := false
var provoked := false
var fire_timer := 0.6
var hit_cooldown := 0.0
var patrol_wait := 0.0
var home_pos := Vector3.ZERO
var patrol_target := Vector3.ZERO
var has_home := false
var player = null
var story_manager = null
var anim: AnimationPlayer = null
var gun_node: Node3D = null


func _ready() -> void:
	add_to_group("gang_urbanos")
	health = max_health
	_setup_model()
	var root := get_tree().current_scene
	if root != null:
		player = root.find_child("Player", true, false)
	story_manager = get_tree().get_first_node_in_group("story_manager")


func _setup_model() -> void:
	var path := model_override if model_override != "" else URBANO_MODELS[randi() % URBANO_MODELS.size()]
	if not ResourceLoader.exists(path):
		return
	var scene: PackedScene = load(path)
	if scene == null:
		return
	var model: Node3D = scene.instantiate()
	model.rotation.y = PI
	visual.add_child(model)
	anim = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim != null:
		for loop_name in ["idle", "walk", "run", "aim"]:
			if anim.has_animation(loop_name):
				anim.get_animation(loop_name).loop_mode = Animation.LOOP_LINEAR
		if anim.has_animation("idle"):
			anim.play("idle")
	var skel := model.find_child("Skeleton3D", true, false) as Skeleton3D
	if skel != null and ResourceLoader.exists("res://assets/weapons/pistol.glb"):
		for i in range(skel.get_bone_count()):
			var bname := skel.get_bone_name(i)
			if bname.ends_with("RightHand"):
				var att := BoneAttachment3D.new()
				att.bone_name = bname
				skel.add_child(att)
				var p_sc: PackedScene = load("res://assets/weapons/pistol.glb")
				if p_sc != null:
					gun_node = p_sc.instantiate()
					gun_node.position = Vector3(0.02, 0.08, 0.0)
					gun_node.rotation_degrees = Vector3(90.0, 0.0, -90.0)
					gun_node.visible = true
					att.add_child(gun_node)
				break


func _is_hostile() -> bool:
	if provoked:
		return true
	if story_manager != null and story_manager.urbanos_hostile:
		return true
	return false


func alert_gang() -> void:
	provoked = true


func _physics_process(delta: float) -> void:
	if is_dead:
		return
	if not has_home:
		home_pos = global_position
		patrol_target = home_pos
		has_home = true

	if not is_on_floor():
		velocity.y -= 18.0 * delta

	if fire_timer > 0.0:
		fire_timer -= delta
	_check_vehicle_impact(delta)
	if is_dead:
		return

	var hostile := _is_hostile()
	if gun_node != null:
		gun_node.visible = true

	if not hostile or player == null:
		_do_park_patrol(delta)
		return

	var target_pos: Vector3 = player.global_position
	var to_target := target_pos - global_position
	to_target.y = 0.0
	var dist := to_target.length()

	if dist > 48.0:
		provoked = false
		_do_park_patrol(delta)
		return

	var dir := to_target.normalized() if dist > 0.01 else Vector3.FORWARD
	visual.rotation.y = lerp_angle(visual.rotation.y, atan2(-dir.x, -dir.z), 9.0 * delta)

	if dist > shoot_range * 0.72:
		velocity.x = dir.x * chase_speed
		velocity.z = dir.z * chase_speed
		_play_anim("run")
	else:
		velocity.x = move_toward(velocity.x, 0.0, 12.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 12.0 * delta)
		_play_anim("aim")
		if dist <= shoot_range and fire_timer <= 0.0:
			fire_timer = fire_interval + randf_range(-0.15, 0.25)
			_shoot_at_player()

	move_and_slide()


func _do_park_patrol(delta: float) -> void:
	if patrol_wait > 0.0:
		patrol_wait -= delta
		velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
		_play_anim("idle")
		move_and_slide()
		return

	var to_pt := patrol_target - global_position
	to_pt.y = 0.0
	if to_pt.length() < 1.6 or is_on_wall():
		patrol_wait = randf_range(2.0, 5.5)
		var ang := randf() * TAU
		var rad := randf_range(4.0, 16.0)
		patrol_target = home_pos + Vector3(cos(ang) * rad, 0.0, sin(ang) * rad)
		velocity.x = 0.0
		velocity.z = 0.0
		_play_anim("idle")
		move_and_slide()
		return

	var dir := to_pt.normalized()
	velocity.x = dir.x * patrol_speed
	velocity.z = dir.z * patrol_speed
	visual.rotation.y = lerp_angle(visual.rotation.y, atan2(-dir.x, -dir.z), 6.0 * delta)
	_play_anim("walk")
	move_and_slide()


func _shoot_at_player() -> void:
	SoundFX.play_gunshot(global_position, false, 1.04)
	if player == null:
		return
	var origin := global_position + Vector3(0.0, 1.45, 0.0)
	var aim_pos: Vector3 = player.global_position + Vector3(0.0, 1.1, 0.0)
	var query := PhysicsRayQueryParameters3D.create(origin, aim_pos)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		var col = hit["collider"]
		if col == player and randf() < 0.55:
			player.take_damage(9.0)
		elif col is VehicleBody3D and player.in_vehicle and player.current_vehicle == col:
			col.take_damage(10.0)


func take_damage(amount: float, _from_pos := Vector3.ZERO, by_player := true) -> void:
	if is_dead:
		return
	health -= amount
	if by_player:
		provoked = true
		for ally in get_tree().get_nodes_in_group("gang_urbanos"):
			if ally is Node3D and ally.global_position.distance_to(global_position) < 34.0 and ally.has_method("alert_gang"):
				ally.alert_gang()
	if health <= 0.0:
		is_dead = true
		velocity = Vector3.ZERO
		collision_shape.set_deferred("disabled", true)
		if anim != null:
			anim.stop()
		visual.rotation.x = deg_to_rad(90.0)
		visual.position.y = 0.25
		if by_player and player != null and player.has_method("add_money"):
			player.add_money(randi_range(15000, 35000))
		get_tree().create_timer(12.0).timeout.connect(queue_free)


func _play_anim(name: String) -> void:
	if anim != null and anim.has_animation(name) and anim.current_animation != name:
		anim.play(name, 0.2)


func _check_vehicle_impact(delta: float) -> void:
	if hit_cooldown > 0.0:
		hit_cooldown -= delta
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
			hit_cooldown = 0.8
			var by_player: bool = (node.driver != null)
			var dmg := 120.0 if speed_kmh >= 24.0 else 45.0
			take_damage(dmg, node.global_position, by_player)
			return
