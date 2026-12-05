extends Node

const POLICE_SCENE: PackedScene = preload("res://scenes/police_officer.tscn")
const POLICE_CAR_SCENE: PackedScene = preload("res://scenes/police_car.tscn")
const CAI_SPAWN_POS := Vector3(121.0, 0.35, -76.0)
const CAI_PATROL_CAR_POS := Vector3(127.0, 0.45, -67.0)
const STAR_THRESHOLDS: Array[int] = [0, 100, 260, 580, 1050, 1700]

@export var max_stars := 5
@export var cooldown_duration := 25.0

var crime_score := 0
var wanted_level := 0
var cooldown_timer := 0.0
var spawn_timer := 1.5
var is_evading := false
var player: Node3D = null


func _ready() -> void:
	add_to_group("wanted_system")
	var root := get_tree().current_scene
	if root != null:
		player = root.find_child("Player", true, false)
	call_deferred("_spawn_cai_guards")


func _physics_process(delta: float) -> void:
	if player == null:
		return

	if wanted_level <= 0:
		is_evading = false
		return

	spawn_timer -= delta
	if spawn_timer <= 0.0:
		spawn_timer = 3.2
		_maintain_police_force()

	if _is_police_close():
		cooldown_timer = cooldown_duration
		is_evading = false
		return

	is_evading = true
	cooldown_timer -= delta
	if cooldown_timer <= 0.0:
		clear_wanted()


func report_crime(severity: int, _legacy_flag: bool = false) -> void:
	var heat_gain := 100
	if severity == 1:
		heat_gain = 100 if wanted_level == 0 else 40
	elif severity == 2:
		heat_gain = 135
	elif severity >= 3:
		heat_gain = 260

	crime_score += heat_gain
	_recalculate_stars()
	cooldown_timer = cooldown_duration
	is_evading = false


func clear_wanted() -> void:
	crime_score = 0
	wanted_level = 0
	cooldown_timer = 0.0
	is_evading = false


func get_stars_text() -> String:
	if wanted_level <= 0:
		return ""
	return "★ ".repeat(wanted_level).strip_edges()


func _recalculate_stars() -> void:
	var level := 0
	for i in range(1, STAR_THRESHOLDS.size()):
		if crime_score >= STAR_THRESHOLDS[i]:
			level = i
	wanted_level = mini(level, max_stars)


func _spawn_cai_guards() -> void:
	var root := get_tree().current_scene
	if root == null:
		return
	for offset in [Vector3(-2.0, 0.0, 0.0), Vector3(2.0, 0.0, 1.5)]:
		var cop := POLICE_SCENE.instantiate()
		root.add_child(cop)
		cop.global_position = CAI_SPAWN_POS + offset

	var cai_car := POLICE_CAR_SCENE.instantiate()
	root.add_child(cai_car)
	cai_car.global_position = CAI_PATROL_CAR_POS


func _maintain_police_force() -> void:
	var cops := get_tree().get_nodes_in_group("police")
	var active := 0
	for c in cops:
		if c is Node3D:
			if c.global_position.distance_to(player.global_position) > 120.0:
				c.queue_free()
			else:
				active += 1

	var target := mini(2 + wanted_level * 2, 10)
	if active < target:
		var spawn_pos := _find_police_spawn()
		if spawn_pos != Vector3.ZERO:
			var cop := POLICE_SCENE.instantiate()
			get_tree().current_scene.add_child(cop)
			cop.global_position = spawn_pos

	_maintain_police_cars()


func _maintain_police_cars() -> void:
	if wanted_level < 2:
		return

	var active_cars := 0
	for car in get_tree().get_nodes_in_group("police_cars"):
		if car is Node3D:
			if car.driver == null and car.global_position.distance_to(player.global_position) > 145.0:
				car.queue_free()
			elif car.driver == null and not car.is_disabled:
				active_cars += 1
				if not car.pursuit_active:
					car.start_pursuit()

	var target_cars := mini(wanted_level - 1, 3)
	if active_cars >= target_cars:
		return

	var road_pos := _find_road_spawn_for_patrol()
	if road_pos == Vector3.ZERO:
		return

	var pcar := POLICE_CAR_SCENE.instantiate()
	get_tree().current_scene.add_child(pcar)
	pcar.global_position = road_pos + Vector3(0.0, 0.45, 0.0)
	var to_player := player.global_position - road_pos
	to_player.y = 0.0
	if to_player.length_squared() > 1.0:
		pcar.rotation.y = atan2(to_player.x, to_player.z)
	pcar.start_pursuit()


func _find_road_spawn_for_patrol() -> Vector3:
	var root := get_tree().current_scene
	var traffic = root.find_child("TrafficSpawner", true, false) if root != null else null
	if traffic != null and not traffic.road_nodes.is_empty():
		var count: int = traffic.road_nodes.size()
		for _i in range(25):
			var pt = traffic.road_nodes[randi() % count]
			var pos := Vector3(float(pt[0]), 0.0, float(pt[1]))
			var d := pos.distance_to(player.global_position)
			if d >= 38.0 and d <= 75.0:
				var clear := true
				for v in get_tree().get_nodes_in_group("vehicles"):
					if v is Node3D and v.global_position.distance_to(pos) < 12.0:
						clear = false
						break
				if clear:
					return pos
	return Vector3.ZERO


func _find_police_spawn() -> Vector3:
	if player.global_position.distance_to(CAI_SPAWN_POS) < 55.0:
		return CAI_SPAWN_POS + Vector3(randf_range(-3.0, 3.0), 0.0, randf_range(-3.0, 3.0))

	var space := player.get_world_3d().direct_space_state
	for _i in range(10):
		var ang := randf() * TAU
		var dist := randf_range(26.0, 52.0)
		var sx := player.global_position.x + cos(ang) * dist
		var sz := player.global_position.z + sin(ang) * dist
		var query := PhysicsRayQueryParameters3D.create(Vector3(sx, 25.0, sz), Vector3(sx, -1.0, sz))
		var hit := space.intersect_ray(query)
		if not hit.is_empty() and hit["position"].y >= -0.05 and hit["position"].y < 0.25:
			return Vector3(sx, hit["position"].y + 0.1, sz)
	return Vector3.ZERO


func _is_police_close() -> bool:
	for cop in get_tree().get_nodes_in_group("police"):
		if cop is Node3D and cop.global_position.distance_to(player.global_position) < 38.0:
			return true
	for car in get_tree().get_nodes_in_group("police_cars"):
		if car is Node3D and car.driver == null and not car.is_disabled and car.global_position.distance_to(player.global_position) < 48.0:
			return true
	return false
