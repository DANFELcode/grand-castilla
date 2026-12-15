extends "res://scripts/car.gd"

const OFFICER_SCENE: PackedScene = preload("res://scenes/police_officer.tscn")

@export var pursuit_speed_kmh := 88.0

var pursuit_active := false
var siren_active := false
var deployed_officers := false
var stolen_by_player := false
var siren_phase := 0.0
var pursuit_stuck_timer := 0.0
var pursuit_reverse_timer := 0.0
var copilot_fire_timer := 1.0
var target_player: Node3D = null
var wanted_system = null

var red_light: OmniLight3D
var blue_light: OmniLight3D
var red_lamp_mat: StandardMaterial3D
var blue_lamp_mat: StandardMaterial3D
var siren_audio: AudioStreamPlayer3D


func _ready() -> void:
	max_engine_force = 4300.0
	max_speed_kmh = 128.0
	max_vehicle_health = 450.0
	super._ready()
	add_to_group("police_cars")
	_apply_police_livery()
	_setup_lightbar()
	var root := get_tree().current_scene
	if root != null:
		target_player = root.find_child("Player", true, false)
	wanted_system = get_tree().get_first_node_in_group("wanted_system")


func _apply_police_livery() -> void:
	var visual_root := get_node_or_null("visual")
	if visual_root == null:
		return

	var body_mesh := visual_root.get_node_or_null("Carroceria")
	if body_mesh is MeshInstance3D:
		var white_mat := StandardMaterial3D.new()
		white_mat.albedo_color = Color(0.95, 0.96, 0.96)
		white_mat.roughness = 0.3
		white_mat.metallic = 0.2
		body_mesh.material_override = white_mat

	var cabin_mesh := visual_root.get_node_or_null("Cabina")
	if cabin_mesh is MeshInstance3D:
		var green_mat := StandardMaterial3D.new()
		green_mat.albedo_color = Color(0.05, 0.36, 0.15)
		green_mat.roughness = 0.35
		cabin_mesh.material_override = green_mat

	# Franja verde institucional y linea reflectiva neon en los costados.
	var stripe_green := MeshInstance3D.new()
	var stripe_mesh := BoxMesh.new()
	stripe_mesh.size = Vector3(1.94, 0.26, 4.22)
	var g_mat := StandardMaterial3D.new()
	g_mat.albedo_color = Color(0.04, 0.42, 0.16)
	g_mat.roughness = 0.35
	stripe_mesh.material = g_mat
	stripe_green.mesh = stripe_mesh
	stripe_green.position = Vector3(0.0, 0.46, 0.0)
	visual_root.add_child(stripe_green)

	var stripe_neon := MeshInstance3D.new()
	var neon_mesh := BoxMesh.new()
	neon_mesh.size = Vector3(1.96, 0.08, 4.24)
	var n_mat := StandardMaterial3D.new()
	n_mat.albedo_color = Color(0.76, 0.94, 0.10)
	n_mat.roughness = 0.25
	neon_mesh.material = n_mat
	stripe_neon.mesh = neon_mesh
	stripe_neon.position = Vector3(0.0, 0.63, 0.0)
	visual_root.add_child(stripe_neon)


func _setup_lightbar() -> void:
	var visual_root := get_node_or_null("visual")
	if visual_root == null:
		return

	var bar_root := Node3D.new()
	bar_root.position = Vector3(0.0, 1.40, -0.15)
	visual_root.add_child(bar_root)

	var base := MeshInstance3D.new()
	var base_mesh := BoxMesh.new()
	base_mesh.size = Vector3(1.18, 0.10, 0.24)
	var base_mat := StandardMaterial3D.new()
	base_mat.albedo_color = Color(0.10, 0.10, 0.12)
	base_mesh.material = base_mat
	base.mesh = base_mesh
	bar_root.add_child(base)

	red_lamp_mat = StandardMaterial3D.new()
	red_lamp_mat.albedo_color = Color(0.55, 0.06, 0.06)
	red_lamp_mat.emission_enabled = true
	red_lamp_mat.emission = Color(1.0, 0.12, 0.12)
	red_lamp_mat.emission_energy_multiplier = 0.0

	var red_lamp := MeshInstance3D.new()
	var r_mesh := BoxMesh.new()
	r_mesh.size = Vector3(0.42, 0.13, 0.26)
	r_mesh.material = red_lamp_mat
	red_lamp.mesh = r_mesh
	red_lamp.position = Vector3(0.32, 0.02, 0.0)
	bar_root.add_child(red_lamp)

	blue_lamp_mat = StandardMaterial3D.new()
	blue_lamp_mat.albedo_color = Color(0.06, 0.18, 0.58)
	blue_lamp_mat.emission_enabled = true
	blue_lamp_mat.emission = Color(0.14, 0.42, 1.0)
	blue_lamp_mat.emission_energy_multiplier = 0.0

	var blue_lamp := MeshInstance3D.new()
	var b_mesh := BoxMesh.new()
	b_mesh.size = Vector3(0.42, 0.13, 0.26)
	b_mesh.material = blue_lamp_mat
	blue_lamp.mesh = b_mesh
	blue_lamp.position = Vector3(-0.32, 0.02, 0.0)
	bar_root.add_child(blue_lamp)

	red_light = OmniLight3D.new()
	red_light.light_color = Color(1.0, 0.15, 0.15)
	red_light.light_energy = 3.5
	red_light.omni_range = 15.0
	red_light.position = Vector3(0.35, 0.22, 0.0)
	red_light.visible = false
	bar_root.add_child(red_light)

	blue_light = OmniLight3D.new()
	blue_light.light_color = Color(0.18, 0.45, 1.0)
	blue_light.light_energy = 3.5
	blue_light.omni_range = 15.0
	blue_light.position = Vector3(-0.35, 0.22, 0.0)
	blue_light.visible = false
	bar_root.add_child(blue_light)

	siren_audio = AudioStreamPlayer3D.new()
	siren_audio.stream = SoundFX.siren_stream
	siren_audio.volume_db = -9.0
	siren_audio.max_distance = 110.0
	siren_audio.unit_size = 14.0
	bar_root.add_child(siren_audio)


func start_pursuit() -> void:
	pursuit_active = true
	siren_active = true
	deployed_officers = false


func enter_vehicle(player_node) -> void:
	stolen_by_player = true
	pursuit_active = false
	deployed_officers = true
	var ws = get_tree().get_first_node_in_group("wanted_system")
	if ws != null:
		ws.report_crime(3)
	super.enter_vehicle(player_node)


func _unhandled_input(event: InputEvent) -> void:
	if driver != null and event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_Q:
		siren_active = not siren_active
	super._unhandled_input(event)


func _process(delta: float) -> void:
	super._process(delta)
	_update_siren_lights(delta)


func _update_siren_lights(delta: float) -> void:
	if not siren_active or is_disabled:
		if red_light != null:
			red_light.visible = false
		if blue_light != null:
			blue_light.visible = false
		if red_lamp_mat != null:
			red_lamp_mat.emission_energy_multiplier = 0.0
		if blue_lamp_mat != null:
			blue_lamp_mat.emission_energy_multiplier = 0.0
		if siren_audio != null and siren_audio.playing:
			siren_audio.stop()
		return

	if siren_audio != null and not siren_audio.playing:
		siren_audio.play()

	siren_phase += delta * 11.0
	var red_on := sin(siren_phase) >= 0.0
	red_light.visible = red_on
	blue_light.visible = not red_on
	red_lamp_mat.emission_energy_multiplier = 5.5 if red_on else 0.2
	blue_lamp_mat.emission_energy_multiplier = 0.2 if red_on else 5.5


func _physics_process(delta: float) -> void:
	if driver == null and pursuit_active:
		_process_pursuit_ai(delta)
		return
	super._physics_process(delta)


func _process_pursuit_ai(delta: float) -> void:
	if wanted_system == null:
		wanted_system = get_tree().get_first_node_in_group("wanted_system")
	if target_player == null:
		var root := get_tree().current_scene
		if root != null:
			target_player = root.find_child("Player", true, false)

	if is_disabled or target_player == null or wanted_system == null or wanted_system.wanted_level <= 0:
		siren_active = false
		pursuit_active = false
		engine_force = 0.0
		brake = parking_brake
		return

	var evading: bool = wanted_system.is_evading
	var nav_target: Vector3 = wanted_system.last_known_pos if evading else target_player.global_position
	var to_player := nav_target - global_position
	to_player.y = 0.0
	var dist := to_player.length()

	var player_in_veh: bool = target_player.in_vehicle and target_player.current_vehicle != null
	var player_vel := Vector3.ZERO
	var player_speed_kmh := 0.0
	if player_in_veh:
		player_vel = target_player.current_vehicle.linear_velocity
		player_speed_kmh = target_player.current_vehicle.get_speed_kmh()
	else:
		player_vel = target_player.velocity
		player_speed_kmh = player_vel.length() * 3.6

	copilot_fire_timer -= delta
	if not evading and dist <= 30.0 and dist >= 4.0 and copilot_fire_timer <= 0.0:
		copilot_fire_timer = 1.25
		_copilot_shoot()

	# Si perdieron al jugador de vista, revisan la ultima posicion conocida y se detienen ahi.
	if evading and dist < 10.0:
		engine_force = 0.0
		brake = service_brake * 1.4
		steering = move_toward(steering, 0.0, steer_speed * delta)
		return

	# Si el jugador va a pie o lento cerca de la patrulla, frena y despliega policias; si huye rapido, intenta cerrarlo/embestirlo.
	if not evading and dist < 16.0 and (not player_in_veh or player_speed_kmh < 22.0):
		engine_force = 0.0
		brake = service_brake * 1.4
		steering = move_toward(steering, 0.0, steer_speed * delta)
		if not deployed_officers:
			_deploy_officers()
		return

	var forward_speed := linear_velocity.dot(global_basis.z)
	var speed_kmh := absf(forward_speed) * 3.6

	if pursuit_reverse_timer > 0.0:
		pursuit_reverse_timer -= delta
		steering = move_toward(steering, 0.42, steer_speed * delta)
		engine_force = -reverse_force * 0.75
		brake = 0.0
		return

	if speed_kmh < 2.5:
		pursuit_stuck_timer += delta
		if pursuit_stuck_timer > 1.8:
			pursuit_stuck_timer = 0.0
			pursuit_reverse_timer = 1.25
			return
	else:
		pursuit_stuck_timer = 0.0

	var lead_pos := nav_target if evading else (target_player.global_position + Vector3(player_vel.x, 0.0, player_vel.z) * (0.45 if player_in_veh else 0.0))
	var to_intercept := lead_pos - global_position
	to_intercept.y = 0.0
	var desired_dir := to_intercept.normalized() if to_intercept.length_squared() > 0.5 else to_player.normalized()
	var car_fwd := Vector3(global_basis.z.x, 0.0, global_basis.z.z).normalized()
	var cross_y := car_fwd.cross(desired_dir).y
	var dot_f := car_fwd.dot(desired_dir)
	var steer_err := atan2(cross_y, dot_f)

	var target_steer := clampf(steer_err * 1.15, -low_speed_steer, low_speed_steer)
	steering = move_toward(steering, target_steer, steer_speed * delta)

	var target_kmh := pursuit_speed_kmh if absf(steer_err) < 0.45 else 40.0
	if speed_kmh < target_kmh:
		engine_force = max_engine_force * 0.92
		brake = 0.0
	else:
		engine_force = 0.0
		brake = service_brake * 0.25


func _copilot_shoot() -> void:
	if target_player == null:
		return
	if target_player.in_vehicle and target_player.current_vehicle != null and target_player.current_vehicle.passenger == target_player:
		return

	var muzzle_pos := to_global(Vector3(-1.05, 1.18, 0.35))
	var target_pos := target_player.global_position + Vector3(0.0, 1.0, 0.0)
	var query := PhysicsRayQueryParameters3D.create(muzzle_pos, target_pos)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		var col = hit["collider"]
		if col != target_player and not (target_player.in_vehicle and col == target_player.current_vehicle):
			return

	SoundFX.play_gunshot(muzzle_pos, false)
	var flash := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.09
	sphere.height = 0.18
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.85, 0.25)
	sphere.material = mat
	flash.mesh = sphere
	get_tree().current_scene.add_child(flash)
	flash.global_position = muzzle_pos
	get_tree().create_timer(0.08).timeout.connect(flash.queue_free)

	if randf() >= 0.55:
		return
	if target_player.in_vehicle and target_player.current_vehicle != null and target_player.current_vehicle.has_method("take_damage"):
		var is_moto: bool = target_player.current_vehicle.mass <= 500.0
		target_player.current_vehicle.take_damage(10.0)
		if is_moto and target_player.in_vehicle and randf() < 0.30 and target_player.has_method("take_damage"):
			target_player.take_damage(5.0)
	elif target_player.has_method("take_damage"):
		target_player.take_damage(8.0)


func _deploy_officers() -> void:
	deployed_officers = true
	var root := get_tree().current_scene
	if root == null:
		return
	for side_x in [1.85, -1.85]:
		var cop := OFFICER_SCENE.instantiate()
		root.add_child(cop)
		cop.global_position = to_global(Vector3(side_x, 0.25, 0.1))
