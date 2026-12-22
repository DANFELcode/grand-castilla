extends Node

const CAR_SCENE: PackedScene = preload("res://scenes/car.tscn")
const SITP_BUS_SCENE: PackedScene = preload("res://scenes/sitp_bus.tscn")
const ROAD_DATA_PATH := "res://data/castilla_roads.json"

@export var max_traffic := 14
@export var min_spawn_dist := 30.0
@export var max_spawn_dist := 102.0
@export var despawn_dist := 122.0

var player: Node3D = null
var road_nodes: Array = []
var road_neighbors: Array = []
var edge_widths: Array = []
var edge_oneway: Array = []
var edge_bus_ok: Array = []
var is_intersection: Array = []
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
		edge_widths = parsed.get("edge_widths", [])
		edge_oneway = parsed.get("edge_oneway", [])
		edge_bus_ok = parsed.get("edge_bus_ok", [])
		is_intersection = parsed.get("is_intersection", [])


static func compute_lane_offset(width: float, oneway: bool, is_bus: bool) -> float:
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


func _physics_process(delta: float) -> void:
	if player == null or road_nodes.is_empty():
		return

	check_timer -= delta
	if check_timer > 0.0:
		return
	check_timer = 1.1

	var anchor_pos := player.global_position
	if player.get("in_vehicle") and player.get("current_vehicle") != null:
		anchor_pos = player.current_vehicle.global_position

	var active := 0
	for v in get_tree().get_nodes_in_group("traffic_vehicles"):
		if v is Node3D:
			if v.global_position.distance_to(anchor_pos) > despawn_dist:
				v.queue_free()
			else:
				active += 1

	var to_spawn := mini(2, max_traffic - active)
	for _i in range(to_spawn):
		_try_spawn_car(anchor_pos)


func _try_spawn_car(anchor_pos: Vector3) -> void:
	var total := road_nodes.size()
	if total == 0:
		return

	var bus_count := get_tree().get_nodes_in_group("sitp_buses").size()
	var want_bus := bus_count < 2 and randf() < 0.16

	for _attempt in range(28):
		var start_idx := randi() % total
		var nbs: Array = road_neighbors[start_idx]
		if nbs.is_empty():
			continue

		# Evita spawnear justo encima del centro de una interseccion para que aparezca alineado en recta.
		if start_idx < is_intersection.size() and bool(is_intersection[start_idx]):
			continue

		var candidate_ks: Array[int] = []
		for k in range(nbs.size()):
			if want_bus:
				if start_idx < edge_bus_ok.size() and k < edge_bus_ok[start_idx].size() and bool(edge_bus_ok[start_idx][k]):
					candidate_ks.append(k)
			else:
				candidate_ks.append(k)
		if candidate_ks.is_empty():
			continue

		var chosen_k: int = candidate_ks[randi() % candidate_ks.size()]
		var next_idx: int = int(nbs[chosen_k])

		var p0: Array = road_nodes[start_idx]
		var p1: Array = road_nodes[next_idx]
		var pos_a := Vector3(float(p0[0]), 0.45, float(p0[1]))
		var pos_b := Vector3(float(p1[0]), 0.45, float(p1[1]))
		var seg := pos_b - pos_a
		seg.y = 0.0
		var seg_len := seg.length()
		if seg_len < (14.0 if want_bus else 9.0):
			continue
		var dir := seg / seg_len

		var width := 7.4
		if start_idx < edge_widths.size() and chosen_k < edge_widths[start_idx].size():
			width = float(edge_widths[start_idx][chosen_k])
		var oneway := false
		if start_idx < edge_oneway.size() and chosen_k < edge_oneway[start_idx].size():
			oneway = bool(edge_oneway[start_idx][chosen_k])

		var lane_off := compute_lane_offset(width, oneway, want_bus)
		var right := dir.cross(Vector3.UP).normalized()
		# Spawnea en el tramo medio del segmento lejos de las esquinas.
		var spawn_pos := pos_a.lerp(pos_b, 0.38) + right * lane_off

		var dist := spawn_pos.distance_to(anchor_pos)
		if dist < min_spawn_dist or dist > max_spawn_dist:
			continue

		# Evita spawnear trafico encima del tramo residencial de Calle 8F mientras corre la cinematica de apertura.
		var sm := get_tree().get_first_node_in_group("story_manager")
		if sm != null and sm.cutscene_player != null and sm.cutscene_player.is_playing:
			if spawn_pos.x < -30.0 and spawn_pos.z < -130.0:
				continue

		if not _is_spawn_corridor_clear(spawn_pos, dir, want_bus):
			continue

		var car := SITP_BUS_SCENE.instantiate() if want_bus else CAR_SCENE.instantiate()
		get_tree().current_scene.add_child(car)
		car.global_position = spawn_pos
		car.rotation = Vector3(0.0, atan2(dir.x, dir.z), 0.0)
		if not want_bus:
			car.apply_traffic_paint()
		car.start_traffic_ai(road_nodes, road_neighbors, start_idx, next_idx, edge_widths, edge_oneway, edge_bus_ok, is_intersection)
		return


func _is_spawn_corridor_clear(pos: Vector3, dir: Vector3, is_bus: bool) -> bool:
	var min_radial := 24.0 if is_bus else 16.5
	for v in get_tree().get_nodes_in_group("vehicles"):
		if not (v is Node3D):
			continue
		var v_node: Node3D = v as Node3D
		var other_rb := v as RigidBody3D
		var other_bus: bool = other_rb != null and other_rb.mass > 3000.0
		var req := maxf(min_radial, 24.0 if other_bus else 16.5)
		var delta_p: Vector3 = v_node.global_position - pos
		delta_p.y = 0.0
		var d := delta_p.length()
		if d < req:
			return false
		# Mayor margen longitudinal en el mismo carril para que un bus nunca aparezca pegado detras o delante de otro carro.
		var along := absf(delta_p.dot(dir))
		var lat := absf(delta_p.dot(dir.cross(Vector3.UP)))
		if lat < 3.2 and along < (28.0 if (is_bus or other_bus) else 20.0):
			return false
	return true
