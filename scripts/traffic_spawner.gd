extends Node

const CAR_SCENE: PackedScene = preload("res://scenes/car.tscn")
const SITP_BUS_SCENE: PackedScene = preload("res://scenes/sitp_bus.tscn")
const ROAD_DATA_PATH := "res://data/castilla_roads.json"

@export var max_traffic := 14
@export var min_spawn_dist := 24.0
@export var max_spawn_dist := 95.0
@export var despawn_dist := 115.0

var player: Node3D = null
var road_nodes: Array = []
var road_neighbors: Array = []
var check_timer := 0.5


func _ready() -> void:
	var root := get_tree().current_scene
	if root != null:
		player = root.find_child("Player", true, false)
	_load_road_graph()


func _load_road_graph() -> void:
	if not FileAccess.file_exists(ROAD_DATA_PATH):
		return
	var text := FileAccess.get_file_as_string(ROAD_DATA_PATH)
	var parsed = JSON.parse_string(text)
	if parsed is Dictionary:
		road_nodes = parsed.get("nodes", [])
		road_neighbors = parsed.get("neighbors", [])


func _physics_process(delta: float) -> void:
	if player == null or road_nodes.is_empty():
		return

	check_timer -= delta
	if check_timer > 0.0:
		return
	check_timer = 1.2

	var active := 0
	for v in get_tree().get_nodes_in_group("traffic_vehicles"):
		if v is Node3D:
			if v.global_position.distance_to(player.global_position) > despawn_dist:
				v.queue_free()
			else:
				active += 1

	var to_spawn := mini(3, max_traffic - active)
	for _i in range(to_spawn):
		_try_spawn_car()


func _try_spawn_car() -> void:
	var total := road_nodes.size()
	for _attempt in range(18):
		var start_idx := randi() % total
		var nbs: Array = road_neighbors[start_idx]
		if nbs.is_empty():
			continue

		var p0: Array = road_nodes[start_idx]
		var spawn_pos := Vector3(p0[0], 0.45, p0[1])
		var dist := spawn_pos.distance_to(player.global_position)
		if dist < min_spawn_dist or dist > max_spawn_dist:
			continue

		var next_idx: int = nbs[randi() % nbs.size()]
		var p1: Array = road_nodes[next_idx]
		var next_pos := Vector3(p1[0], 0.45, p1[1])
		var dir := next_pos - spawn_pos
		dir.y = 0.0
		if dir.length_squared() < 4.0:
			continue
		dir = dir.normalized()

		# Desplaza ligeramente al carril derecho para evitar choques frontales en avenidas.
		var right := dir.cross(Vector3.UP).normalized()
		spawn_pos += right * 1.4

		# Evita spawnear trafico encima del tramo residencial de Calle 8F mientras corre la cinematica de apertura.
		var sm := get_tree().get_first_node_in_group("story_manager")
		if sm != null and sm.cutscene_player != null and sm.cutscene_player.is_playing:
			if spawn_pos.x < -30.0 and spawn_pos.z < -130.0:
				continue

		if _is_too_close_to_vehicle(spawn_pos):
			continue

		var bus_count := get_tree().get_nodes_in_group("sitp_buses").size()
		var spawn_bus := bus_count < 2 and randf() < 0.16
		var car := SITP_BUS_SCENE.instantiate() if spawn_bus else CAR_SCENE.instantiate()
		get_tree().current_scene.add_child(car)
		car.global_position = spawn_pos
		car.rotation = Vector3(0.0, atan2(dir.x, dir.z), 0.0)
		car.apply_traffic_paint()
		car.start_traffic_ai(road_nodes, road_neighbors, start_idx, next_idx)
		return


func _is_too_close_to_vehicle(pos: Vector3) -> bool:
	for v in get_tree().get_nodes_in_group("vehicles"):
		if v is Node3D and v.global_position.distance_to(pos) < 15.0:
			return true
	return false
