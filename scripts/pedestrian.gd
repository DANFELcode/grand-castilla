extends CharacterBody3D

enum State { WALKING, WAITING_CROSS, PAUSED, FLEEING, DEAD }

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
static var shared_nodes: Array = []
static var shared_neighbors: Array = []
static var shared_widths: Array = []
static var shared_intersections: Array = []
static var shared_ped_nodes: Array = []
static var shared_ped_neighbors: Array = []

@export var walk_speed := 1.48
@export var flee_speed := 4.55
@export var max_health := 100.0
@export var model_override := ""

@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var visual: Node3D = $Visual
@onready var cuerpo: MeshInstance3D = $Visual/Cuerpo

var state := State.WALKING
var health := 100.0
var move_dir := Vector3.FORWARD
var flee_timer := 0.0
var flash_timer := 0.0
var vehicle_hit_cooldown := 0.0
var road_check_timer := 0.0
var base_color := Color.WHITE
var mat: StandardMaterial3D
var npc_anim: AnimationPlayer = null

# Estado de navegacion inteligente por andenes, senderos de parque y zonas verdes reales.
var has_route := false
var is_footpath_route := false
var is_jogger := false
var is_park_visitor := false
var park_poly: Array = []
var park_bbox: Array = []
var park_target := Vector3.ZERO
var curr_node_idx := -1
var next_node_idx := -1
var side_sign := 1.0
var lane_bias := 0.0
var current_edge_width := 7.4
var crossing_timer := 0.0
var wait_cross_timer := 0.0
var wait_look_dir := Vector3.FORWARD
var pending_next_u := -1
var pending_next_v := -1
var pending_next_side := 1.0
var pause_timer := 0.0
var pause_look_yaw := 0.0
var blocks_until_pause := 3
var stuck_timer := 0.0
var last_progress_pos := Vector3.ZERO
var threat_memory_pos := Vector3.ZERO


static func set_shared_road_graph(
	nodes_data: Array,
	neighbors_data: Array,
	widths_data: Array,
	inter_data: Array,
	p_ped_nodes: Array = [],
	p_ped_neighbors: Array = []
) -> void:
	shared_nodes = nodes_data
	shared_neighbors = neighbors_data
	shared_widths = widths_data
	shared_intersections = inter_data
	shared_ped_nodes = p_ped_nodes
	shared_ped_neighbors = p_ped_neighbors


func _ready() -> void:
	add_to_group("pedestrians")
	health = max_health
	# Ritmo de caminata individual natural (algunos vecinos van tranquilos, otros con paso mas ligero).
	walk_speed = randf_range(1.26, 1.72)
	flee_speed = randf_range(4.35, 4.95)
	blocks_until_pause = randi_range(2, 5)
	base_color = CLOTHES_COLORS[randi() % CLOTHES_COLORS.size()]
	mat = StandardMaterial3D.new()
	mat.albedo_color = base_color
	cuerpo.material_override = mat
	_setup_npc_model()
	last_progress_pos = global_position
	call_deferred("_ensure_route_attached")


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
	if ped_model_paths.is_empty() and model_override == "":
		return
	var chosen := model_override if (model_override != "" and ResourceLoader.exists(model_override)) else ped_model_paths[randi() % ped_model_paths.size()]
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
			npc_anim.play("walk", -1.0, clampf(walk_speed / 1.48, 0.86, 1.16))


func start_sidewalk_ai(u_idx: int, v_idx: int, p_side: float, p_bias: float = 0.0) -> void:
	if shared_nodes.is_empty() or u_idx < 0 or v_idx < 0 or u_idx >= shared_nodes.size() or v_idx >= shared_nodes.size():
		return
	curr_node_idx = u_idx
	next_node_idx = v_idx
	side_sign = 1.0 if p_side >= 0.0 else -1.0
	lane_bias = p_bias
	current_edge_width = _lookup_edge_width(curr_node_idx, next_node_idx)
	has_route = true
	var a := _node_pos(curr_node_idx)
	var b := _node_pos(next_node_idx)
	var d := b - a
	d.y = 0.0
	if d.length_squared() > 0.01:
		move_dir = d.normalized()
		visual.rotation.y = atan2(-move_dir.x, -move_dir.z)

	# Pequeña proporcion empieza haciendo una pausa natural frente a un local o casa antes de caminar.
	if state == State.WALKING and randf() < 0.12:
		_enter_natural_pause(randf_range(2.5, 5.5))


func start_footpath_ai(u_idx: int, v_idx: int, p_bias: float = 0.0, jogger: bool = false) -> void:
	if shared_ped_nodes.is_empty() or u_idx < 0 or v_idx < 0 or u_idx >= shared_ped_nodes.size() or v_idx >= shared_ped_nodes.size():
		return
	is_footpath_route = true
	is_jogger = jogger
	if is_jogger:
		walk_speed = randf_range(2.45, 2.85)
	curr_node_idx = u_idx
	next_node_idx = v_idx
	side_sign = 1.0
	lane_bias = p_bias
	current_edge_width = 0.0
	has_route = true
	var a := _ped_node_pos(curr_node_idx)
	var b := _ped_node_pos(next_node_idx)
	var d := b - a
	d.y = 0.0
	if d.length_squared() > 0.01:
		move_dir = d.normalized()
		visual.rotation.y = atan2(-move_dir.x, -move_dir.z)


func start_park_visitor_ai(poly_data: Array, bbox_data: Array, chat_partner_pos: Vector3, chat_dur: float) -> void:
	is_park_visitor = true
	has_route = true
	park_poly = poly_data
	park_bbox = bbox_data
	walk_speed = randf_range(1.15, 1.44)
	_pick_next_park_waypoint()
	if chat_dur > 0.1:
		state = State.PAUSED
		pause_timer = chat_dur
		var look_d := chat_partner_pos - global_position
		look_d.y = 0.0
		if look_d.length_squared() > 0.01:
			pause_look_yaw = atan2(-look_d.x, -look_d.z)
			visual.rotation.y = pause_look_yaw


func _ped_node_pos(idx: int) -> Vector3:
	var arr: Array = shared_ped_nodes[idx]
	return Vector3(float(arr[0]), global_position.y, float(arr[1]))


func _pick_next_park_waypoint() -> void:
	if park_bbox.size() < 4 or park_poly.size() < 3:
		park_target = global_position
		return
	for _i in range(16):
		var rx := randf_range(float(park_bbox[0]) + 2.5, float(park_bbox[2]) - 2.5)
		var rz := randf_range(float(park_bbox[1]) + 2.5, float(park_bbox[3]) - 2.5)
		var cand2 := Vector2(rx, rz)
		var d := cand2.distance_to(Vector2(global_position.x, global_position.z))
		if d < 7.0 or d > 36.0:
			continue
		if _is_inside_park_poly(cand2):
			park_target = Vector3(rx, global_position.y, rz)
			return
	park_target = Vector3((float(park_bbox[0]) + float(park_bbox[2])) * 0.5, global_position.y, (float(park_bbox[1]) + float(park_bbox[3])) * 0.5)


func _is_inside_park_poly(pt: Vector2) -> bool:
	var inside := false
	var n := park_poly.size()
	var j := n - 1
	for i in range(n):
		var pi: Array = park_poly[i]
		var pj: Array = park_poly[j]
		var xi := float(pi[0])
		var yi := float(pi[1])
		var xj := float(pj[0])
		var yj := float(pj[1])
		if ((yi > pt.y) != (yj > pt.y)) and (pt.x < (xj - xi) * (pt.y - yi) / (yj - yi + 1e-9) + xi):
			inside = not inside
		j = i
	return inside


func _ensure_route_attached() -> void:
	if has_route or shared_nodes.is_empty() or state == State.DEAD:
		return
	# Si el peaton nacio fuera del spawner (ej. conductor bajando de un carro), se engancha al anden mas cercano.
	var best_u := -1
	var best_v := -1
	var best_d2 := 1e12
	var best_side := 1.0
	var p := Vector2(global_position.x, global_position.z)
	for u in range(shared_nodes.size()):
		var p0: Array = shared_nodes[u]
		var a := Vector2(float(p0[0]), float(p0[1]))
		if a.distance_squared_to(p) > 6400.0:
			continue
		var nbs: Array = shared_neighbors[u]
		for nb in nbs:
			var v: int = int(nb)
			if v <= u:
				continue
			var p1: Array = shared_nodes[v]
			var b := Vector2(float(p1[0]), float(p1[1]))
			var ab := b - a
			var len2 := ab.length_squared()
			if len2 < 4.0:
				continue
			var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
			var proj := a + ab * t
			var d2 := p.distance_squared_to(proj)
			if d2 < best_d2:
				best_d2 = d2
				var seg_dir3 := Vector3(ab.x, 0.0, ab.y).normalized()
				var right3 := seg_dir3.cross(Vector3.UP)
				var rel3 := Vector3(p.x - proj.x, 0.0, p.y - proj.y)
				var s_sign := 1.0 if rel3.dot(right3) >= 0.0 else -1.0
				if randf() < 0.5:
					best_u = u
					best_v = v
					best_side = s_sign
				else:
					best_u = v
					best_v = u
					best_side = -s_sign
	if best_u >= 0:
		start_sidewalk_ai(best_u, best_v, best_side, randf_range(-0.24, 0.24))
		if state == State.FLEEING:
			_orient_route_away_from(threat_memory_pos)


func _node_pos(idx: int) -> Vector3:
	var arr: Array = shared_nodes[idx]
	return Vector3(float(arr[0]), global_position.y, float(arr[1]))


func _lookup_edge_width(u_idx: int, v_idx: int) -> float:
	if u_idx >= 0 and u_idx < shared_neighbors.size():
		var nbs: Array = shared_neighbors[u_idx]
		var k := nbs.find(v_idx)
		if k >= 0 and u_idx < shared_widths.size() and k < shared_widths[u_idx].size():
			return float(shared_widths[u_idx][k])
	return 7.4


func _enter_natural_pause(dur: float) -> void:
	state = State.PAUSED
	pause_timer = dur
	# Mira ligeramente hacia la vitrina/fachada o hacia la calle mientras espera.
	var look_side := move_dir.cross(Vector3.UP).normalized() * (side_sign if randf() < 0.65 else -side_sign)
	var look_vec := (move_dir * 0.35 + look_side * 0.94).normalized()
	if look_vec.length_squared() > 0.01:
		pause_look_yaw = atan2(-look_vec.x, -look_vec.z)


func _physics_process(delta: float) -> void:
	if vehicle_hit_cooldown > 0.0:
		vehicle_hit_cooldown -= delta
	if crossing_timer > 0.0:
		crossing_timer -= delta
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

	if not is_on_floor():
		velocity += get_gravity() * delta

	# Estado 1: Esperando en el borde del anden a que pasen los carros antes de cruzar la esquina.
	if state == State.WAITING_CROSS:
		wait_cross_timer -= delta
		velocity.x = move_toward(velocity.x, 0.0, 12.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 12.0 * delta)
		move_and_slide()
		_check_vehicle_impact(delta)
		_update_anim(0.0)
		if wait_look_dir.length_squared() > 0.01:
			visual.rotation.y = lerp_angle(visual.rotation.y, atan2(-wait_look_dir.x, -wait_look_dir.z), 6.0 * delta)
		var corner_pt := _node_pos(pending_next_u) if pending_next_u >= 0 else global_position
		if _is_crosswalk_clear(corner_pt):
			_commit_pending_transition(true)
		elif wait_cross_timer <= 0.0:
			# Si la avenida sigue con mucho flujo, dobla por el mismo anden sin tirarse a los carros.
			_turn_without_crossing()
		return

	# Estado 2: Pausa cotidiana breve en el anden (mirando un local o el celular sin caminar en circulos).
	if state == State.PAUSED:
		pause_timer -= delta
		velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
		move_and_slide()
		_check_vehicle_impact(delta)
		_update_anim(0.0)
		visual.rotation.y = lerp_angle(visual.rotation.y, pause_look_yaw, 4.5 * delta)
		if pause_timer <= 0.0:
			state = State.WALKING
		return

	var speed := walk_speed
	if state == State.FLEEING:
		speed = flee_speed
		flee_timer -= delta
		if flee_timer <= 0.0:
			state = State.WALKING
	elif crossing_timer > 0.0:
		# Al cruzar una bocacalle caminan un poco mas ligero, como en la vida real.
		speed = walk_speed * 1.18

	if has_route:
		if is_park_visitor:
			_steer_inside_park(delta)
		elif is_footpath_route:
			_steer_along_footpath()
		else:
			_steer_along_sidewalk(delta)
	else:
		road_check_timer -= delta
		if road_check_timer <= 0.0:
			road_check_timer = 0.25
			_fallback_avoid_roads()

	var desired_dir := _apply_social_steering(move_dir)

	# Si roza una columna, matera o esquina, se desliza paralelo hacia adelante en vez de rebotar hacia atras.
	if is_on_wall():
		var wall_n := get_wall_normal()
		wall_n.y = 0.0
		if wall_n.length_squared() > 0.01:
			wall_n = wall_n.normalized()
			var slide := desired_dir - wall_n * desired_dir.dot(wall_n)
			if slide.length_squared() > 0.02:
				desired_dir = slide.normalized()
			else:
				desired_dir = wall_n.cross(Vector3.UP).normalized()

	# Detector de atasco real (> 2.4s sin avanzar): toma la direccion despejada de esa misma cuadra sin rebotar cada frame.
	if global_position.distance_squared_to(last_progress_pos) > 0.45:
		last_progress_pos = global_position
		stuck_timer = 0.0
	else:
		stuck_timer += delta
		if stuck_timer > 2.4:
			stuck_timer = 0.0
			last_progress_pos = global_position
			if is_park_visitor:
				_pick_next_park_waypoint()
			elif has_route:
				var tmp := curr_node_idx
				curr_node_idx = next_node_idx
				next_node_idx = tmp
				side_sign = -side_sign
				if not is_footpath_route:
					current_edge_width = _lookup_edge_width(curr_node_idx, next_node_idx)

	velocity.x = move_toward(velocity.x, desired_dir.x * speed, 9.5 * delta)
	velocity.z = move_toward(velocity.z, desired_dir.z * speed, 9.5 * delta)
	move_and_slide()
	_check_vehicle_impact(delta)

	var actual_spd := Vector2(velocity.x, velocity.z).length()
	_update_anim(actual_spd)

	if actual_spd > 0.18:
		var face_dir := Vector3(velocity.x, 0.0, velocity.z).normalized()
		var target_yaw := atan2(-face_dir.x, -face_dir.z)
		visual.rotation.y = lerp_angle(visual.rotation.y, target_yaw, 7.5 * delta)


func _steer_along_sidewalk(_delta: float) -> void:
	var a := _node_pos(curr_node_idx)
	var b := _node_pos(next_node_idx)
	var seg := b - a
	seg.y = 0.0
	var seg_len := seg.length()
	if seg_len < 1.0:
		_choose_next_corner_block()
		return

	var seg_dir := seg / seg_len
	var seg_right := seg_dir.cross(Vector3.UP).normalized()
	var sw_offset := current_edge_width * 0.5 + 1.05 + lane_bias

	var rel := global_position - a
	rel.y = 0.0
	var along := rel.dot(seg_dir)
	var corner_margin := current_edge_width * 0.5 + 1.15

	if along >= seg_len - corner_margin:
		_choose_next_corner_block()
		return

	# Punto guia 4.4m adelante sobre la linea natural del anden.
	var look_s := clampf(along + 4.4, 0.8, maxf(1.2, seg_len - corner_margin + 0.6))
	var target_pt := a + seg_dir * look_s + seg_right * (side_sign * sw_offset)

	# Si no esta cruzando una esquina y por un empujon piso el borde del asfalto, corrige suavemente hacia adentro del anden.
	if crossing_timer <= 0.0:
		road_check_timer -= _delta
		if road_check_timer <= 0.0:
			road_check_timer = 0.28
			var space := get_world_3d().direct_space_state
			if _is_point_on_asphalt(space, global_position + move_dir * 1.15):
				lane_bias = clampf(lane_bias + 0.22, -0.20, 0.38)

	var to_target := target_pt - global_position
	to_target.y = 0.0
	if to_target.length_squared() > 0.02:
		move_dir = to_target.normalized()
	else:
		move_dir = seg_dir


func _steer_along_footpath() -> void:
	var a := _ped_node_pos(curr_node_idx)
	var b := _ped_node_pos(next_node_idx)
	var seg := b - a
	seg.y = 0.0
	var seg_len := seg.length()
	if seg_len < 0.8:
		_choose_next_footpath_node()
		return
	var seg_dir := seg / seg_len
	var seg_right := seg_dir.cross(Vector3.UP).normalized()
	var along := (global_position - a).dot(seg_dir)
	if along >= seg_len - 1.1:
		_choose_next_footpath_node()
		return
	var target_pt := a + seg_dir * minf(along + 3.8, seg_len) + seg_right * lane_bias
	var to_t := target_pt - global_position
	to_t.y = 0.0
	move_dir = to_t.normalized() if to_t.length_squared() > 0.02 else seg_dir


func _choose_next_footpath_node() -> void:
	if next_node_idx < 0 or next_node_idx >= shared_ped_neighbors.size():
		return
	var nbs: Array = shared_ped_neighbors[next_node_idx]
	if nbs.is_empty():
		return
	var a := _ped_node_pos(curr_node_idx)
	var b := _ped_node_pos(next_node_idx)
	var in_dir := (b - a).normalized()
	var cands: Array[int] = []
	var forward_cands: Array[int] = []
	for nb in nbs:
		var cid: int = int(nb)
		if cid == curr_node_idx:
			continue
		cands.append(cid)
		if in_dir.dot((_ped_node_pos(cid) - b).normalized()) > 0.25:
			forward_cands.append(cid)
	var chosen := curr_node_idx
	if state == State.FLEEING and not cands.is_empty():
		var best_d := -1.0
		for cid in cands:
			var d2 := _ped_node_pos(cid).distance_squared_to(threat_memory_pos)
			if d2 > best_d:
				best_d = d2
				chosen = cid
	elif not forward_cands.is_empty() and randf() < 0.75:
		chosen = forward_cands[randi() % forward_cands.size()]
	elif not cands.is_empty():
		chosen = cands[randi() % cands.size()]
	curr_node_idx = next_node_idx
	next_node_idx = chosen
	if state == State.WALKING and not is_jogger:
		blocks_until_pause -= 1
		if blocks_until_pause <= 0:
			blocks_until_pause = randi_range(3, 6)
			if randf() < 0.30:
				_enter_natural_pause(randf_range(4.0, 8.5))


func _steer_inside_park(delta: float) -> void:
	var to_t := park_target - global_position
	to_t.y = 0.0
	if to_t.length() < 1.4:
		_pick_next_park_waypoint()
		if state == State.WALKING and randf() < 0.55:
			_enter_natural_pause(randf_range(4.5, 9.5))
		return
	road_check_timer -= delta
	if road_check_timer <= 0.0:
		road_check_timer = 0.30
		var space := get_world_3d().direct_space_state
		if _is_point_on_asphalt(space, global_position + to_t.normalized() * 1.6):
			_pick_next_park_waypoint()
			return
	move_dir = to_t.normalized()


func _choose_next_corner_block() -> void:
	var nbs: Array = shared_neighbors[next_node_idx]
	if nbs.is_empty():
		return

	var a := _node_pos(curr_node_idx)
	var b := _node_pos(next_node_idx)
	var in_dir := (b - a)
	in_dir.y = 0.0
	if in_dir.length_squared() > 0.01:
		in_dir = in_dir.normalized()

	var candidates: Array[int] = []
	var straight_idx := -1
	var same_side_turn_idx := -1

	for nb in nbs:
		var cand: int = int(nb)
		if cand == curr_node_idx:
			continue
		candidates.append(cand)
		var c_pos := _node_pos(cand)
		var out_dir := (c_pos - b)
		out_dir.y = 0.0
		if out_dir.length_squared() > 0.01:
			out_dir = out_dir.normalized()
			var dot_v := in_dir.dot(out_dir)
			var cross_y := in_dir.cross(out_dir).y
			if dot_v > 0.68:
				straight_idx = cand
			# Doblar rodeando la misma manzana sin pisar la calle: derecha si iba en anden derecho, izquierda si iba en anden izquierdo.
			if (side_sign > 0.0 and cross_y < -0.28) or (side_sign < 0.0 and cross_y > 0.28):
				same_side_turn_idx = cand

	if candidates.is_empty():
		# Solo si llegara a un extremo sin otra salida, cambia al anden opuesto y regresa.
		var old_u := curr_node_idx
		curr_node_idx = next_node_idx
		next_node_idx = old_u
		side_sign = -side_sign
		current_edge_width = _lookup_edge_width(curr_node_idx, next_node_idx)
		return

	var chosen_v: int = candidates[randi() % candidates.size()]
	if state == State.FLEEING:
		# Al huir, elige siempre la calle que mas lo aleje del peligro.
		var best_score := -1e9
		for cand in candidates:
			var sc := _node_pos(cand).distance_squared_to(threat_memory_pos)
			if sc > best_score:
				best_score = sc
				chosen_v = cand
	elif straight_idx >= 0 and randf() < 0.58:
		# La mayoria de peatones reales caminan varias cuadras derecho hacia un destino en lugar de doblar en cada esquina.
		chosen_v = straight_idx
	elif same_side_turn_idx >= 0 and randf() < 0.55:
		chosen_v = same_side_turn_idx

	var out_dir_final := (_node_pos(chosen_v) - b)
	out_dir_final.y = 0.0
	if out_dir_final.length_squared() > 0.01:
		out_dir_final = out_dir_final.normalized()
	var turn_cross := in_dir.cross(out_dir_final).y

	var same_block_corner := (side_sign > 0.0 and turn_cross < -0.28) or (side_sign < 0.0 and turn_cross > 0.28)
	var new_side := side_sign
	if not same_block_corner and absf(turn_cross) > 0.28:
		# Cruza una sola calle en linea recta por la esquina (nunca en diagonal por mitad de la interseccion).
		new_side = -side_sign

	pending_next_u = next_node_idx
	pending_next_v = chosen_v
	pending_next_side = new_side

	if same_block_corner or state == State.FLEEING:
		_commit_pending_transition(not same_block_corner)
		return

	# Va a cruzar una calle en la esquina: mira si vienen vehiculos antes de bajar del anden.
	if _is_crosswalk_clear(b):
		_commit_pending_transition(true)
	else:
		state = State.WAITING_CROSS
		wait_cross_timer = randf_range(4.5, 7.5)
		wait_look_dir = out_dir_final


func _turn_without_crossing() -> void:
	# Busca la esquina contigua de su misma manzana para seguir caminando sin cruzar frente al trafico pesado.
	var nbs: Array = shared_neighbors[pending_next_u] if pending_next_u >= 0 else []
	var a := _node_pos(curr_node_idx)
	var b := _node_pos(next_node_idx)
	var in_dir := (b - a).normalized()
	for nb in nbs:
		var cand: int = int(nb)
		if cand == curr_node_idx:
			continue
		var out_d := (_node_pos(cand) - b).normalized()
		var cr := in_dir.cross(out_d).y
		if (side_sign > 0.0 and cr < -0.22) or (side_sign < 0.0 and cr > 0.22):
			pending_next_v = cand
			pending_next_side = side_sign
			state = State.WALKING
			_commit_pending_transition(false)
			return
	state = State.WALKING
	_commit_pending_transition(true)


func _commit_pending_transition(crossed_street: bool) -> void:
	curr_node_idx = pending_next_u
	next_node_idx = pending_next_v
	side_sign = pending_next_side
	current_edge_width = _lookup_edge_width(curr_node_idx, next_node_idx)
	if crossed_street:
		crossing_timer = 4.2
	if state == State.WAITING_CROSS:
		state = State.WALKING

	if state == State.WALKING and not crossed_street:
		blocks_until_pause -= 1
		if blocks_until_pause <= 0:
			blocks_until_pause = randi_range(3, 6)
			if randf() < 0.25:
				_enter_natural_pause(randf_range(3.0, 6.5))


func _is_crosswalk_clear(corner_pos: Vector3) -> bool:
	for v in get_tree().get_nodes_in_group("vehicles"):
		if not (v is VehicleBody3D):
			continue
		var vb := v as VehicleBody3D
		var d := vb.global_position.distance_to(corner_pos)
		if d > 19.0:
			continue
		var spd_kmh := vb.linear_velocity.length() * 3.6
		if d < 6.2 and spd_kmh > 1.5:
			return false
		if spd_kmh > 5.0:
			var to_corner := (corner_pos - vb.global_position).normalized()
			var v_dir := vb.linear_velocity.normalized()
			if v_dir.dot(to_corner) > 0.35:
				return false
	return true


func _apply_social_steering(base_dir: Vector3) -> Vector3:
	if base_dir.length_squared() < 0.001:
		return base_dir
	var right := base_dir.cross(Vector3.UP).normalized()
	var avoid_lat := 0.0

	for other in get_tree().get_nodes_in_group("pedestrians"):
		if other == self or not (other is Node3D):
			continue
		var op: Vector3 = (other as Node3D).global_position
		var rel := op - global_position
		rel.y = 0.0
		var d2 := rel.length_squared()
		if d2 < 0.01 or d2 > 5.2:
			continue
		var fwd_d := rel.dot(base_dir)
		if fwd_d < -0.2 or fwd_d > 2.2:
			continue
		var lat_d := rel.dot(right)
		if absf(lat_d) < 0.85:
			# Se abre suavemente hacia el lado interior del anden para cruzarse con naturalidad sin chocarse.
			var push_sign := -1.0 if lat_d >= 0.0 else 1.0
			if has_route and crossing_timer <= 0.0:
				push_sign = side_sign if absf(lat_d) < 0.18 else push_sign
			avoid_lat += push_sign * (0.52 / maxf(sqrt(d2), 0.45))

	var root := get_tree().current_scene
	var pl := (root.find_child("Player", true, false) as Node3D) if root != null else null
	if pl != null and not bool(pl.get("in_vehicle")):
		var rel_p := pl.global_position - global_position
		rel_p.y = 0.0
		var dp2 := rel_p.length_squared()
		if dp2 > 0.01 and dp2 < 6.0 and rel_p.dot(base_dir) > -0.2:
			var lat_p := rel_p.dot(right)
			if absf(lat_p) < 0.95:
				avoid_lat += (-1.0 if lat_p >= 0.0 else 1.0) * 0.60

	if is_zero_approx(avoid_lat):
		return base_dir
	return (base_dir + right * clampf(avoid_lat, -0.68, 0.68)).normalized()


func _orient_route_away_from(threat_pos: Vector3) -> void:
	if not has_route:
		return
	if is_park_visitor:
		var away := (global_position - threat_pos)
		away.y = 0.0
		if away.length_squared() > 0.01:
			park_target = global_position + away.normalized() * 24.0
		return
	var a := _ped_node_pos(curr_node_idx) if is_footpath_route else _node_pos(curr_node_idx)
	var b := _ped_node_pos(next_node_idx) if is_footpath_route else _node_pos(next_node_idx)
	if a.distance_squared_to(threat_pos) > b.distance_squared_to(threat_pos):
		var tmp := curr_node_idx
		curr_node_idx = next_node_idx
		next_node_idx = tmp
		side_sign = -side_sign
		if not is_footpath_route:
			current_edge_width = _lookup_edge_width(curr_node_idx, next_node_idx)


func _update_anim(spd: float) -> void:
	if npc_anim == null:
		return
	var anim_name := "idle"
	var anim_rate := 1.0
	if state == State.FLEEING and spd > 0.45:
		anim_name = "run"
		anim_rate = clampf(spd / 4.5, 0.9, 1.15)
	elif is_jogger and spd > 1.8:
		anim_name = "run"
		anim_rate = clampf(spd / 3.8, 0.64, 0.78)
	elif spd > 0.25:
		anim_name = "walk"
		anim_rate = clampf(spd / 1.48, 0.85, 1.22)
	if npc_anim.has_animation(anim_name):
		if npc_anim.current_animation != anim_name:
			npc_anim.play(anim_name, 0.22, anim_rate)
		else:
			npc_anim.speed_scale = anim_rate


func alert_danger(threat_pos: Vector3) -> void:
	if state == State.DEAD:
		return
	threat_memory_pos = threat_pos
	if has_route:
		_orient_route_away_from(threat_pos)
	else:
		var away := global_position - threat_pos
		away.y = 0.0
		if away.length_squared() > 0.01:
			move_dir = away.normalized()
	state = State.FLEEING
	flee_timer = randf_range(7.5, 11.5)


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


func _check_vehicle_impact(delta: float) -> void:
	if vehicle_hit_cooldown > 0.0:
		return
	for node in get_tree().get_nodes_in_group("vehicles"):
		if not (node is VehicleBody3D):
			continue
		var vb := node as VehicleBody3D
		var speed_ms: float = vb.linear_velocity.length()
		var speed_kmh: float = speed_ms * 3.6
		if speed_kmh < 6.0:
			continue
		var local_p: Vector3 = vb.to_local(global_position)
		var is_bus: bool = vb.mass > 3000.0
		var is_car: bool = vb.mass > 500.0
		var half_w := 1.70 if is_bus else (1.40 if is_car else 0.85)
		var speed_lead := clampf(speed_ms * delta, 0.0, 0.9)
		var half_l := (5.95 if is_bus else (2.65 if is_car else 1.55)) + speed_lead
		if absf(local_p.x) <= half_w and absf(local_p.z) <= half_l and absf(local_p.y) <= 2.2:
			vehicle_hit_cooldown = 0.7
			var dmg := 100.0 if speed_kmh >= 25.0 else 35.0
			var hit_by_player: bool = vb.driver != null
			take_damage(dmg, vb.global_position, hit_by_player)
			var push_dir := Vector3(vb.linear_velocity.x, 0.0, vb.linear_velocity.z).normalized()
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


func _fallback_avoid_roads() -> void:
	var space := get_world_3d().direct_space_state
	if _is_point_on_asphalt(space, global_position + move_dir * 1.6):
		for deg in [90.0, -90.0, 135.0, -135.0, 180.0]:
			var cand := move_dir.rotated(Vector3.UP, deg_to_rad(deg)).normalized()
			if not _is_point_on_asphalt(space, global_position + cand * 1.9):
				move_dir = cand
				return
