extends Node

const PEDESTRIAN_SCENE: PackedScene = preload("res://scenes/pedestrian.tscn")

@export var max_pedestrians := 24
@export var min_spawn_dist := 16.0
@export var max_spawn_dist := 85.0
@export var despawn_dist := 115.0

var player: Node3D = null
var check_timer := 0.2


func _ready() -> void:
	var root := get_tree().current_scene
	if root != null:
		player = root.find_child("Player", true, false)


func _physics_process(delta: float) -> void:
	if player == null:
		return

	check_timer -= delta
	if check_timer > 0.0:
		return
	check_timer = 0.6

	var peds := get_tree().get_nodes_in_group("pedestrians")
	var active_count := 0
	for p in peds:
		if p is Node3D and not p.is_in_group("gang_urbanos"):
			if p.global_position.distance_to(player.global_position) > despawn_dist:
				p.queue_free()
			else:
				active_count += 1

	var to_spawn := mini(6, max_pedestrians - active_count)
	for _i in range(to_spawn):
		_try_spawn_pedestrian()


func _try_spawn_pedestrian() -> void:
	var space := player.get_world_3d().direct_space_state
	for _attempt in range(14):
		var ang := randf() * TAU
		var dist := randf_range(min_spawn_dist, max_spawn_dist)
		var sx := player.global_position.x + cos(ang) * dist
		var sz := player.global_position.z + sin(ang) * dist
		if sx < -515.0 or sx > 395.0 or sz < -385.0 or sz > 495.0:
			continue
		var query := PhysicsRayQueryParameters3D.create(Vector3(sx, 25.0, sz), Vector3(sx, -1.0, sz))
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			var pos: Vector3 = hit["position"]
			var col = hit["collider"]
			var surf_name := ""
			if col is Node:
				surf_name = col.name + (col.get_parent().name if col.get_parent() != null else "")
			if pos.y >= -0.05 and pos.y < 0.25 and not ("Asfalto_Vias" in surf_name):
				# Evita spawnear peatones en separadores verdes angostos rodeados de asfalto (como la Av. Calle 8).
				var safe_sides := 0
				for off in [Vector2(2.2, 0.0), Vector2(-2.2, 0.0), Vector2(0.0, 2.2), Vector2(0.0, -2.2)]:
					var q2 := PhysicsRayQueryParameters3D.create(Vector3(sx + off.x, 12.0, sz + off.y), Vector3(sx + off.x, -1.0, sz + off.y))
					var h2 := space.intersect_ray(q2)
					if not h2.is_empty():
						var c2 = h2["collider"]
						var s2 := ""
						if c2 is Node:
							s2 = c2.name + (c2.get_parent().name if c2.get_parent() != null else "")
						if not ("Asfalto_Vias" in s2) and h2["position"].y < 0.35:
							safe_sides += 1
				if safe_sides < 2:
					continue
				var ped := PEDESTRIAN_SCENE.instantiate()
				get_tree().current_scene.add_child(ped)
				ped.global_position = Vector3(pos.x, pos.y + 0.08, pos.z)
				return
