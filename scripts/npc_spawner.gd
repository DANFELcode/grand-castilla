extends Node

const PEDESTRIAN_SCENE: PackedScene = preload("res://scenes/pedestrian.tscn")
const PEDESTRIAN_SCRIPT := preload("res://scripts/pedestrian.gd")
const ROAD_DATA_PATH := "res://data/castilla_roads.json"

@export var max_pedestrians := 34
@export var min_spawn_dist := 16.0
@export var max_spawn_dist := 88.0
@export var despawn_dist := 120.0

var player: Node3D = null
var road_nodes: Array = []
var road_neighbors: Array = []
var edge_widths: Array = []
var is_intersection: Array = []
var ped_nodes: Array = []
var ped_neighbors: Array = []
var park_zones: Array = []
var check_timer := 0.25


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
		is_intersection = parsed.get("is_intersection", [])
		ped_nodes = parsed.get("ped_nodes", [])
		ped_neighbors = parsed.get("ped_neighbors", [])
		park_zones = parsed.get("park_zones", [])
		PEDESTRIAN_SCRIPT.set_shared_road_graph(road_nodes, road_neighbors, edge_widths, is_intersection, ped_nodes, ped_neighbors)


func _get_anchor_pos() -> Vector3:
	if player == null:
		return Vector3.ZERO
	if player.get("in_vehicle") and player.get("current_vehicle") != null:
		return (player.current_vehicle as Node3D).global_position
	return player.global_position


func _physics_process(delta: float) -> void:
	if player == null:
		return

	check_timer -= delta
	if check_timer > 0.0:
		return
	check_timer = 0.65

	var anchor := _get_anchor_pos()
	var peds := get_tree().get_nodes_in_group("pedestrians")
	var active_count := 0
	for p in peds:
		if p is Node3D and not p.is_in_group("gang_urbanos"):
			if (p as Node3D).global_position.distance_to(anchor) > despawn_dist:
				p.queue_free()
			else:
				active_count += 1

	var to_spawn := mini(6, max_pedestrians - active_count)
	for _i in range(to_spawn):
		_try_spawn_pedestrian(anchor, active_count + _i)


func _try_spawn_pedestrian(anchor: Vector3, current_total: int = 0) -> void:
	# Si el jugador esta cerca de un parque o sendero peatonal, puebla tanto los senderos/zonas verdes del parque como los andenes de las calles.
	if not park_zones.is_empty() and randf() < 0.24 and current_total + 1 < max_pedestrians:
		if _try_spawn_in_park_zone(anchor):
			return
	if not ped_nodes.is_empty() and randf() < 0.30:
		if _try_spawn_on_footpath(anchor):
			return

	if road_nodes.is_empty():
		return
	var space := player.get_world_3d().direct_space_state
	var total := road_nodes.size()

	for _attempt in range(22):
		var u_idx := randi() % total
		var nbs: Array = road_neighbors[u_idx]
		if nbs.is_empty():
			continue
		var k := randi() % nbs.size()
		var v_idx: int = int(nbs[k])

		var p0: Array = road_nodes[u_idx]
		var p1: Array = road_nodes[v_idx]
		var pos_a := Vector3(float(p0[0]), 0.0, float(p0[1]))
		var pos_b := Vector3(float(p1[0]), 0.0, float(p1[1]))
		var seg := pos_b - pos_a
		var seg_len := seg.length()
		if seg_len < 10.0:
			continue
		var seg_dir := seg / seg_len
		var seg_right := seg_dir.cross(Vector3.UP).normalized()

		var width := 7.4
		if u_idx < edge_widths.size() and k < edge_widths[u_idx].size():
			width = float(edge_widths[u_idx][k])

		# Evita los separadores centrales de avenidas dobles muy anchas; usa el anden exterior real.
		var side_sign := 1.0 if randf() < 0.5 else -1.0
		var lane_bias := randf_range(-0.28, 0.28)
		var sw_offset := width * 0.5 + 1.05 + lane_bias
		var t_along := randf_range(0.18, 0.82)
		var cand := pos_a.lerp(pos_b, t_along) + seg_right * (side_sign * sw_offset)

		if cand.x < -510.0 or cand.x > 390.0 or cand.z < -380.0 or cand.z > 490.0:
			continue
		var dist := cand.distance_to(anchor)
		if dist < min_spawn_dist or dist > max_spawn_dist:
			continue

		# Verifica que el punto caiga sobre anden solido a nivel de calle y no dentro de una casa ni sobre asfalto.
		var query := PhysicsRayQueryParameters3D.create(Vector3(cand.x, 14.0, cand.z), Vector3(cand.x, -1.0, cand.z))
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		var hit_pos: Vector3 = hit["position"]
		if hit_pos.y < -0.05 or hit_pos.y > 0.34:
			continue
		var col = hit["collider"]
		var surf_name := ""
		if col is Node:
			surf_name = col.name + (col.get_parent().name if col.get_parent() != null else "")
		if "Asfalto_Vias" in surf_name:
			continue

		# Evita amontonar peatones en el mismo metro de anden.
		var too_close := false
		for existing in get_tree().get_nodes_in_group("pedestrians"):
			if existing is Node3D and (existing as Node3D).global_position.distance_squared_to(hit_pos) < 5.8:
				too_close = true
				break
		if too_close:
			continue

		var ped := PEDESTRIAN_SCENE.instantiate()
		get_tree().current_scene.add_child(ped)
		ped.global_position = Vector3(hit_pos.x, hit_pos.y + 0.06, hit_pos.z)
		ped.start_sidewalk_ai(u_idx, v_idx, side_sign, lane_bias)
		return


func _try_spawn_on_footpath(anchor: Vector3) -> bool:
	var space := player.get_world_3d().direct_space_state
	var total_p := ped_nodes.size()
	for _attempt in range(20):
		var u_idx := randi() % total_p
		var nbs: Array = ped_neighbors[u_idx]
		if nbs.is_empty():
			continue
		var v_idx: int = int(nbs[randi() % nbs.size()])
		var p0: Array = ped_nodes[u_idx]
		var p1: Array = ped_nodes[v_idx]
		var pos_a := Vector3(float(p0[0]), 0.0, float(p0[1]))
		var pos_b := Vector3(float(p1[0]), 0.0, float(p1[1]))
		var seg := pos_b - pos_a
		var seg_len := seg.length()
		if seg_len < 4.5:
			continue
		var seg_dir := seg / seg_len
		var seg_right := seg_dir.cross(Vector3.UP).normalized()
		var lane_bias := randf_range(-0.48, 0.48)
		var cand := pos_a.lerp(pos_b, randf_range(0.15, 0.85)) + seg_right * lane_bias

		var dist := cand.distance_to(anchor)
		if dist < min_spawn_dist or dist > max_spawn_dist:
			continue

		var query := PhysicsRayQueryParameters3D.create(Vector3(cand.x, 14.0, cand.z), Vector3(cand.x, -1.0, cand.z))
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		var hit_pos: Vector3 = hit["position"]
		if hit_pos.y < -0.10 or hit_pos.y > 0.34:
			continue
		var col = hit["collider"]
		var surf_name := ""
		if col is Node:
			surf_name = col.name + (col.get_parent().name if col.get_parent() != null else "")
		if "Asfalto_Vias" in surf_name:
			continue

		if _is_crowded(hit_pos, 2.2):
			continue

		var ped := PEDESTRIAN_SCENE.instantiate()
		get_tree().current_scene.add_child(ped)
		ped.global_position = Vector3(hit_pos.x, hit_pos.y + 0.06, hit_pos.z)
		var is_jogger := randf() < 0.22
		ped.start_footpath_ai(u_idx, v_idx, lane_bias, is_jogger)
		return true
	return false


func _try_spawn_in_park_zone(anchor: Vector3) -> bool:
	var space := player.get_world_3d().direct_space_state
	var near_parks: Array = []
	for pz in park_zones:
		var c: Array = pz["center"]
		var bb: Array = pz["bbox"]
		var half_span := maxf(float(bb[2]) - float(bb[0]), float(bb[3]) - float(bb[1])) * 0.5
		if Vector2(anchor.x - float(c[0]), anchor.z - float(c[1])).length() <= max_spawn_dist + half_span:
			near_parks.append(pz)
	if near_parks.is_empty():
		return false

	var chosen_park: Dictionary = near_parks[randi() % near_parks.size()]
	var bbox: Array = chosen_park["bbox"]
	var poly: Array = chosen_park["poly"]

	for _attempt in range(18):
		var rx := randf_range(float(bbox[0]) + 2.5, float(bbox[2]) - 2.5)
		var rz := randf_range(float(bbox[1]) + 2.5, float(bbox[3]) - 2.5)
		var cand := Vector3(rx, 0.0, rz)
		var dist := cand.distance_to(anchor)
		if dist < min_spawn_dist or dist > max_spawn_dist:
			continue
		if not _point_in_poly(Vector2(rx, rz), poly):
			continue

		var query := PhysicsRayQueryParameters3D.create(Vector3(rx, 14.0, rz), Vector3(rx, -1.0, rz))
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		var hit_pos: Vector3 = hit["position"]
		if hit_pos.y < -0.10 or hit_pos.y > 0.30:
			continue
		var col = hit["collider"]
		var surf_name := ""
		if col is Node:
			surf_name = col.name + (col.get_parent().name if col.get_parent() != null else "")
		if not ("Zonas_Verdes" in surf_name or "Senderos_Peatonales" in surf_name or "Canchas_Deportivas" in surf_name):
			continue
		if _is_crowded(hit_pos, 3.2):
			continue

		# 42% de probabilidad de dos vecinos conversando frente a frente en el parque; 58% paseando por el parque.
		if randf() < 0.42:
			var ang := randf() * TAU
			var offset := Vector3(cos(ang), 0.0, sin(ang)) * 1.15
			var q2 := PhysicsRayQueryParameters3D.create(hit_pos + offset + Vector3(0.0, 4.0, 0.0), hit_pos + offset - Vector3(0.0, 1.0, 0.0))
			var h2 := space.intersect_ray(q2)
			var h2_pos: Vector3 = h2.get("position", Vector3(0.0, 99.0, 0.0))
			var c2_node: Node = h2.get("collider", null) as Node
			var s2: String = ""
			if c2_node != null:
				s2 = c2_node.name + (c2_node.get_parent().name if c2_node.get_parent() != null else "")
			if not h2.is_empty() and h2_pos.y < 0.30 and not ("Asfalto_Vias" in s2):
				var p1 := PEDESTRIAN_SCENE.instantiate()
				var p2 := PEDESTRIAN_SCENE.instantiate()
				get_tree().current_scene.add_child(p1)
				get_tree().current_scene.add_child(p2)
				var pos1 := Vector3(hit_pos.x, hit_pos.y + 0.06, hit_pos.z)
				var pos2 := Vector3(h2["position"].x, h2["position"].y + 0.06, h2["position"].z)
				p1.global_position = pos1
				p2.global_position = pos2
				var chat_dur := randf_range(14.0, 28.0)
				p1.start_park_visitor_ai(poly, bbox, pos2, chat_dur)
				p2.start_park_visitor_ai(poly, bbox, pos1, chat_dur)
				return true

		var ped := PEDESTRIAN_SCENE.instantiate()
		get_tree().current_scene.add_child(ped)
		ped.global_position = Vector3(hit_pos.x, hit_pos.y + 0.06, hit_pos.z)
		ped.start_park_visitor_ai(poly, bbox, Vector3.ZERO, 0.0)
		return true
	return false


func _is_crowded(pt: Vector3, min_dist: float) -> bool:
	var min_d2 := min_dist * min_dist
	for existing in get_tree().get_nodes_in_group("pedestrians"):
		if existing is Node3D and (existing as Node3D).global_position.distance_squared_to(pt) < min_d2:
			return true
	return false


static func _point_in_poly(pt: Vector2, poly: Array) -> bool:
	var inside := false
	var n := poly.size()
	if n < 3:
		return false
	var j := n - 1
	for i in range(n):
		var pi: Array = poly[i]
		var pj: Array = poly[j]
		var xi := float(pi[0])
		var yi := float(pi[1])
		var xj := float(pj[0])
		var yj := float(pj[1])
		if ((yi > pt.y) != (yj > pt.y)) and (pt.x < (xj - xi) * (pt.y - yi) / (yj - yi + 1e-9) + xi):
			inside = not inside
		j = i
	return inside
