extends Node3D

@export var start_hour := 17.15
@export var day_length_seconds := 2880.0
@export var fast_forward_multiplier := 300.0

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var sun_light: DirectionalLight3D = $DirectionalLight3D

var time_of_day := 17.15
var is_night := false
var lamps_container: Node3D


func _ready() -> void:
	add_to_group("day_night")
	time_of_day = start_hour
	_spawn_street_lights()
	_spawn_landmark_signs()
	_spawn_bogota_horizon()
	_update_lighting()


func _process(delta: float) -> void:
	var speed_mult := fast_forward_multiplier if Input.is_physical_key_pressed(KEY_T) else 1.0
	time_of_day = fmod(time_of_day + (24.0 / day_length_seconds) * speed_mult * delta, 24.0)
	_update_lighting()


func get_time_string() -> String:
	var hours := int(floor(time_of_day)) % 24
	var minutes := int(floor((time_of_day - floor(time_of_day)) * 60.0))
	return "%02d:%02d" % [hours, minutes]


func _update_lighting() -> void:
	var angle := ((time_of_day - 6.0) / 24.0) * TAU
	var elev := sin(angle)

	sun_light.rotation = Vector3(-angle, deg_to_rad(-32.0), 0.0)

	var day_factor := clampf((elev + 0.08) / 0.35, 0.0, 1.0)
	var sunset_factor := clampf(1.0 - absf(elev - 0.05) / 0.25, 0.0, 1.0)

	sun_light.visible = elev > -0.08
	sun_light.light_energy = lerpf(0.0, 1.25, clampf(elev + 0.08, 0.0, 1.0))
	sun_light.light_color = Color(1.0, 0.96, 0.90).lerp(Color(1.0, 0.52, 0.22), sunset_factor)

	var env := world_env.environment
	if env != null:
		env.background_energy_multiplier = lerpf(0.25, 1.0, day_factor)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.42, 0.48, 0.65).lerp(Color(0.75, 0.78, 0.85), day_factor)
		env.ambient_light_sky_contribution = lerpf(0.20, 0.85, day_factor)
		env.ambient_light_energy = lerpf(0.90, 1.0, day_factor)
		if env.sky != null and env.sky.sky_material is ProceduralSkyMaterial:
			var sky_mat: ProceduralSkyMaterial = env.sky.sky_material
			var day_horizon := Color(0.66, 0.70, 0.75)
			var dusk_horizon := Color(0.95, 0.48, 0.24)
			var night_horizon := Color(0.18, 0.22, 0.34)
			var horizon := night_horizon.lerp(day_horizon, day_factor).lerp(dusk_horizon, sunset_factor * 0.85)
			sky_mat.sky_horizon_color = horizon
			env.fog_enabled = true
			env.fog_light_color = horizon
			env.fog_density = 0.0024
			env.fog_aerial_perspective = 0.65
			env.fog_sky_affect = 0.35
			sky_mat.ground_horizon_color = horizon

	var should_light_poles := elev < 0.12
	if should_light_poles != is_night:
		is_night = should_light_poles
		if lamps_container != null:
			lamps_container.visible = is_night


func _spawn_street_lights() -> void:
	var poles_node := find_child("Postes_Alumbrado*", true, false)
	if not (poles_node is MeshInstance3D) or poles_node.mesh == null:
		return

	lamps_container = Node3D.new()
	lamps_container.name = "AlumbradoPublico"
	add_child(lamps_container)

	var faces: PackedVector3Array = poles_node.mesh.get_faces()
	var positions: Array[Vector3] = []

	for v in faces:
		if v.y < 7.05:
			continue
		var world_p: Vector3 = poles_node.to_global(v)
		var lamp_pos := Vector3(world_p.x, 6.75, world_p.z)
		var duplicate_found := false
		for existing in positions:
			if existing.distance_squared_to(lamp_pos) < 324.0:
				duplicate_found = true
				break
		if not duplicate_found:
			positions.append(lamp_pos)

	for pos in positions:
		var omni := OmniLight3D.new()
		omni.position = pos
		omni.light_color = Color(1.0, 0.76, 0.42)
		omni.light_energy = 2.2
		omni.omni_range = 24.0
		omni.omni_attenuation = 1.3
		omni.distance_fade_enabled = true
		omni.distance_fade_begin = 95.0
		omni.distance_fade_length = 25.0
		lamps_container.add_child(omni)

	lamps_container.visible = false


func _spawn_landmark_signs() -> void:
	var signs: Array[Dictionary] = [
		{"text": "CAI CASTILLA\nPOLICIA NACIONAL", "pos": Vector3(121.0, 5.4, -76.0), "color": Color(0.20, 0.92, 0.38)},
		{"text": "PARQUE DE CASTILLA", "pos": Vector3(45.0, 5.2, -35.0), "color": Color(0.95, 0.96, 0.92)},
		{"text": "CARULLA CASTILLA", "pos": Vector3(185.0, 8.2, -95.0), "color": Color(0.28, 0.88, 0.32)},
		{"text": "CLINICA MICHEL BELTRAN\n(IPS - CALLE 8B # 77-32)", "pos": Vector3(173.0, 5.4, 140.0), "color": Color(0.95, 0.32, 0.32)},
		{"text": "PARQUE CALLE 7C / 7D\n(TERRITORIO LOS URBANOS)", "pos": Vector3(-305.0, 5.2, 302.0), "color": Color(1.0, 0.72, 0.22)},
	]
	for s in signs:
		var lbl := Label3D.new()
		lbl.text = String(s["text"])
		lbl.font_size = 72
		lbl.outline_size = 16
		lbl.modulate = s["color"]
		lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		lbl.no_depth_test = false
		lbl.position = s["pos"]
		add_child(lbl)


func _spawn_bogota_horizon() -> void:
	var horizon_root := Node3D.new()
	horizon_root.name = "BogotaHorizon"
	add_child(horizon_root)

	# 1) Suelo lejano continuo (3800 x 3800 m) justo debajo del barrio para eliminar el vacio.
	var ground := MeshInstance3D.new()
	var gmesh := PlaneMesh.new()
	gmesh.size = Vector2(3800.0, 3800.0)
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.24, 0.25, 0.26)
	gmat.roughness = 0.95
	gmesh.material = gmat
	ground.mesh = gmesh
	ground.position = Vector3(-60.0, -0.35, 60.0)
	horizon_root.add_child(ground)

	# 2) Anillo urbano lejano (Kennedy / Tintal / Mandalay) en 1 solo draw call (MultiMesh).
	var rng := RandomNumberGenerator.new()
	rng.seed = 202607
	var transforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var palette: Array[Color] = [
		Color(0.56, 0.34, 0.25),
		Color(0.62, 0.44, 0.32),
		Color(0.68, 0.65, 0.60),
		Color(0.46, 0.45, 0.44),
		Color(0.52, 0.30, 0.22),
	]
	for _i in range(420):
		var bx := rng.randf_range(-1150.0, 1020.0)
		var bz := rng.randf_range(-1050.0, 1150.0)
		# Respeta todo el terreno real de Castilla (Terreno_Base: X -530..410, Z -400..510) con margen de 25m.
		if bx > -555.0 and bx < 435.0 and bz > -425.0 and bz < 535.0:
			continue
		var w := rng.randf_range(16.0, 44.0)
		var d := rng.randf_range(16.0, 44.0)
		var h := rng.randf_range(9.0, 38.0)
		var b := Basis().scaled(Vector3(w, h, d))
		transforms.append(Transform3D(b, Vector3(bx, h * 0.5 - 0.35, bz)))
		colors.append(palette[rng.randi() % palette.size()])

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var bmat := StandardMaterial3D.new()
	bmat.vertex_color_use_as_albedo = true
	bmat.roughness = 0.88
	box.material = bmat
	mm.mesh = box
	mm.instance_count = transforms.size()
	for idx in range(transforms.size()):
		mm.set_instance_transform(idx, transforms[idx])
		mm.set_instance_color(idx, colors[idx])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	horizon_root.add_child(mmi)

	# 3) Cerros Orientales de Bogota en el horizonte este (Monserrate / Guadalupe).
	var hill_mat := StandardMaterial3D.new()
	hill_mat.albedo_color = Color(0.18, 0.26, 0.22)
	hill_mat.roughness = 0.95
	for i in range(12):
		var hill := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = rng.randf_range(35.0, 95.0)
		cone.bottom_radius = rng.randf_range(240.0, 390.0)
		var hh := rng.randf_range(130.0, 260.0)
		cone.height = hh
		cone.radial_segments = 10
		cone.material = hill_mat
		hill.mesh = cone
		hill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var hz := -1150.0 + float(i) * 210.0 + rng.randf_range(-45.0, 45.0)
		var hx := 1050.0 + rng.randf_range(-80.0, 140.0)
		hill.position = Vector3(hx, hh * 0.5 - 10.0, hz)
		horizon_root.add_child(hill)

	# 4) Limite fisico perimetral invisible en el borde real de Terreno_Base (-530..410, -400..510) sin tapar ninguna calle.
	var bounds_body := StaticBody3D.new()
	bounds_body.name = "MapPerimeterBounds"
	horizon_root.add_child(bounds_body)
	var walls: Array[Dictionary] = [
		{"pos": Vector3(-60.0, 8.0, -398.0), "size": Vector3(950.0, 18.0, 4.0)},
		{"pos": Vector3(-60.0, 8.0, 508.0), "size": Vector3(950.0, 18.0, 4.0)},
		{"pos": Vector3(-528.0, 8.0, 55.0), "size": Vector3(4.0, 18.0, 920.0)},
		{"pos": Vector3(408.0, 8.0, 55.0), "size": Vector3(4.0, 18.0, 920.0)},
	]
	for wspec in walls:
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = wspec["size"]
		cs.shape = sh
		cs.position = wspec["pos"]
		bounds_body.add_child(cs)
