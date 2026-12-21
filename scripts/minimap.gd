extends Control

const ROAD_DATA_PATH := "res://data/castilla_roads.json"
const CAI_POS := Vector2(121.0, -76.0)
const CLINIC_POS := Vector2(198.44, 145.41)
const HOME_POS := Vector2(-56.70, -151.83)

@export var radar_range := 125.0

var player: Node3D = null
var wanted_system = null
var road_segments: Array = []


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_load_roads()


func _load_roads() -> void:
	if not FileAccess.file_exists(ROAD_DATA_PATH):
		return
	var text := FileAccess.get_file_as_string(ROAD_DATA_PATH)
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return
	var nodes: Array = parsed.get("nodes", [])
	var neighbors: Array = parsed.get("neighbors", [])
	var map_segs: Array = parsed.get("minimap_segments", [])
	if not map_segs.is_empty():
		for s in map_segs:
			road_segments.append([Vector2(float(s[0]), float(s[1])), Vector2(float(s[2]), float(s[3]))])
		return
	var seen: Dictionary = {}
	for i in range(nodes.size()):
		var p0: Array = nodes[i]
		var a := Vector2(float(p0[0]), float(p0[1]))
		for nb in neighbors[i]:
			var lo := mini(i, int(nb))
			var hi := maxi(i, int(nb))
			var key := lo * 10000 + hi
			if seen.has(key):
				continue
			seen[key] = true
			var p1: Array = nodes[int(nb)]
			road_segments.append([a, Vector2(float(p1[0]), float(p1[1]))])


func _process(_delta: float) -> void:
	queue_redraw()


func _world_to_radar(world_xz: Vector2, origin_xz: Vector2, cam_yaw: float, center: Vector2, scale_px: float) -> Vector2:
	var rel := world_xz - origin_xz
	# Rota el mapa con -cam_yaw para que "arriba" (-Y en pantalla) coincida siempre con la direccion de la camara.
	var c := cos(-cam_yaw)
	var s := sin(-cam_yaw)
	var rx := rel.x * c - rel.y * s
	var ry := rel.x * s + rel.y * c
	return center + Vector2(rx, ry) * scale_px


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	draw_rect(rect, Color(0.08, 0.10, 0.12, 0.86), true)

	if player == null:
		return

	var cam := get_viewport().get_camera_3d()
	var cam_yaw := 0.0
	if cam != null:
		var fwd := -cam.global_basis.z
		cam_yaw = atan2(fwd.x, -fwd.z)

	var origin_xz := Vector2(player.global_position.x, player.global_position.z)
	var center := size * 0.5
	var scale_px := (minf(size.x, size.y) * 0.5) / radar_range

	# Calles reales de Castilla.
	var road_col := Color(0.55, 0.58, 0.62, 0.85)
	var max_seg_dist := radar_range * 1.9
	for seg in road_segments:
		var a: Vector2 = seg[0]
		var b: Vector2 = seg[1]
		if a.distance_to(origin_xz) > max_seg_dist and b.distance_to(origin_xz) > max_seg_dist:
			continue
		var pa := _world_to_radar(a, origin_xz, cam_yaw, center, scale_px)
		var pb := _world_to_radar(b, origin_xz, cam_yaw, center, scale_px)
		draw_line(pa, pb, road_col, 3.2, true)

	# Marcador del CAI Castilla (verde) y Clinica Michel Beltran IPS (cruz roja).
	var cai_pt := _world_to_radar(CAI_POS, origin_xz, cam_yaw, center, scale_px)
	if rect.grow(-4.0).has_point(cai_pt):
		draw_rect(Rect2(cai_pt - Vector2(3.5, 3.5), Vector2(7.0, 7.0)), Color(0.12, 0.78, 0.30), true)

	var clinic_pt := _world_to_radar(CLINIC_POS, origin_xz, cam_yaw, center, scale_px)
	if rect.grow(-5.0).has_point(clinic_pt):
		draw_rect(Rect2(clinic_pt - Vector2(4.5, 4.5), Vector2(9.0, 9.0)), Color(0.96, 0.96, 0.96), true)
		draw_line(clinic_pt + Vector2(-3.0, 0.0), clinic_pt + Vector2(3.0, 0.0), Color(0.88, 0.14, 0.14), 2.0)
		draw_line(clinic_pt + Vector2(0.0, -3.0), clinic_pt + Vector2(0.0, 3.0), Color(0.88, 0.14, 0.14), 2.0)

	# Icono de Casa de Stiven (Calle 8F # 79C-04) estilo Safehouse de GTA.
	var home_pt := _world_to_radar(HOME_POS, origin_xz, cam_yaw, center, scale_px)
	if rect.grow(-6.0).has_point(home_pt):
		var h_poly := PackedVector2Array([
			home_pt + Vector2(0.0, -5.5),
			home_pt + Vector2(5.2, -1.0),
			home_pt + Vector2(3.8, -1.0),
			home_pt + Vector2(3.8, 4.5),
			home_pt + Vector2(-3.8, 4.5),
			home_pt + Vector2(-3.8, -1.0),
			home_pt + Vector2(-5.2, -1.0),
		])
		draw_colored_polygon(h_poly, Color(0.22, 0.88, 0.38))
		draw_polyline(h_poly, Color(0.05, 0.08, 0.06), 1.4, true)

	# Buses SITP (azul).
	for bus in get_tree().get_nodes_in_group("sitp_buses"):
		if bus is Node3D:
			var bp := _world_to_radar(Vector2(bus.global_position.x, bus.global_position.z), origin_xz, cam_yaw, center, scale_px)
			if rect.grow(-4.0).has_point(bp):
				draw_rect(Rect2(bp - Vector2(3.0, 3.0), Vector2(6.0, 6.0)), Color(0.20, 0.58, 1.0), true)

	# Policias a pie y patrullas (parpadeo rojo/azul si hay estrellas).
	var flash_red := (Time.get_ticks_msec() / 220) % 2 == 0
	var wanted_active: bool = wanted_system != null and wanted_system.wanted_level > 0
	var cop_col := (Color(1.0, 0.22, 0.22) if flash_red else Color(0.22, 0.52, 1.0)) if wanted_active else Color(0.30, 0.65, 1.0)

	for cop in get_tree().get_nodes_in_group("police"):
		if cop is Node3D:
			var cp := _world_to_radar(Vector2(cop.global_position.x, cop.global_position.z), origin_xz, cam_yaw, center, scale_px)
			if rect.grow(-3.0).has_point(cp):
				draw_circle(cp, 3.2, cop_col)

	for pcar in get_tree().get_nodes_in_group("police_cars"):
		if pcar is Node3D and not pcar.stolen_by_player and not pcar.is_disabled:
			var pp := _world_to_radar(Vector2(pcar.global_position.x, pcar.global_position.z), origin_xz, cam_yaw, center, scale_px)
			if rect.grow(-4.0).has_point(pp):
				draw_rect(Rect2(pp - Vector2(4.0, 4.0), Vector2(8.0, 8.0)), cop_col, true)

	# Contactos de historia desbloqueados (iniciales C, B, J, M estilo GTA pegadas al borde si estan lejos).
	var font := ThemeDB.fallback_font
	for c in get_tree().get_nodes_in_group("story_contacts"):
		if c is Node3D and c.visible and c.unlocked:
			var cp2 := _world_to_radar(Vector2(c.global_position.x, c.global_position.z), origin_xz, cam_yaw, center, scale_px)
			cp2.x = clampf(cp2.x, 11.0, size.x - 11.0)
			cp2.y = clampf(cp2.y, 11.0, size.y - 11.0)
			var col: Color = c.blip_color
			draw_circle(cp2, 8.5, Color(0.05, 0.06, 0.08, 0.92))
			draw_arc(cp2, 8.5, 0.0, TAU, 18, col, 1.8, true)
			if font != null:
				draw_string(font, cp2 + Vector2(-4.5, 4.5), String(c.contact_id), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, col)

	# Marcadores y objetivos de misiones (dorado, siempre visible pegado al borde si esta lejos).
	for m in get_tree().get_nodes_in_group("mission_blips"):
		if m is Node3D and m.visible:
			var mp := _world_to_radar(Vector2(m.global_position.x, m.global_position.z), origin_xz, cam_yaw, center, scale_px)
			mp.x = clampf(mp.x, 7.0, size.x - 7.0)
			mp.y = clampf(mp.y, 7.0, size.y - 7.0)
			var col: Color = m.get_meta("blip_color", Color(1.0, 0.85, 0.15))
			draw_circle(mp, 5.2, Color(0.0, 0.0, 0.0, 0.85))
			draw_circle(mp, 3.8, col)

	# Flecha del jugador en el centro.
	var tri := PackedVector2Array([
		center + Vector2(0.0, -7.5),
		center + Vector2(5.5, 5.5),
		center + Vector2(0.0, 2.5),
		center + Vector2(-5.5, 5.5),
	])
	draw_colored_polygon(tri, Color.WHITE)

	# Borde del radar (parpadea rojo/azul durante persecuciones como en GTA V).
	var border_col := (Color(1.0, 0.22, 0.22, 0.9) if flash_red else Color(0.22, 0.55, 1.0, 0.9)) if wanted_active else Color(0.85, 0.88, 0.92, 0.65)
	draw_rect(rect.grow(-1.0), border_col, false, 2.5)
