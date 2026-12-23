extends Node

const CONTACT_SCRIPT := preload("res://scripts/story_contact.gd")
const CUTSCENE_SCRIPT := preload("res://scripts/cutscene_player.gd")
const GANG_SCENE: PackedScene = preload("res://scenes/gang_member.tscn")
const DIALOGUES_PATH := "res://data/story_dialogues.json"
const INTRO_MOTO_START := Vector3(-118.60, 0.42, -189.80)
const INTRO_MOTO_ARRIVE := Vector3(-58.25, 0.42, -148.78)
const M1_DELIVERY_1_POS := Vector3(-99.61, 0.06, -54.06)
const M1_CUSTOMER_1_POS := Vector3(-101.06, 0.08, -52.02)
const M1_DELIVERY_2_POS := Vector3(-172.69, 0.06, 56.64)
const M1_CUSTOMER_2_POS := Vector3(-174.18, 0.08, 58.77)
const M1_COBRADOR_1_POS := Vector3(-56.99, 0.14, -151.86)
const M1_COBRADOR_2_POS := Vector3(-55.41, 0.14, -150.97)

# Estado global de la historia (listo para expandir capitulo por capitulo).
var current_act := 1
var urbanos_hostile := false
var completed_missions: Array[String] = []
var active_mission_id := ""
var mission_stage := 0
var unlocked_contacts: Dictionary = {
	"C": false,
	"B": false,
	"J": false,
	"M": false,
	"H": false,
}

# Textos expuestos al HUD.
var dialogues: Dictionary = {}
var dialogue_queue: Array[Dictionary] = []
var active_subtitle := ""
var subtitle_timer := 0.0
var sms_sender := ""
var sms_text := ""
var sms_timer := 0.0
var nearby_contact_prompt := ""
var objective_text := ""
var banner_title := ""
var banner_subtitle := ""
var banner_timer := 0.0
var banner_is_fail := false
var help_text := ""
var help_timer := 0.0
var help_queue: Array[Dictionary] = []
var shown_tips: Dictionary = {}
var mission_time_left := 0.0

var contacts: Dictionary = {}
var player = null
var moto_node: Node3D = null
var active_nearby_contact = null
var cutscene_player: Node = null
var mission_marker: Node3D = null
var mission_props: Array[Node3D] = []
var mission_enemies: Array[Node3D] = []
var m1_collectors_spawned := false
var m1_money_taken := false
var m1_earned_this_run := 0
var can_retry_m1 := false
var moto_drive_tip_clock := 0.0
var intro_moto_active := false


func _ready() -> void:
	add_to_group("story_manager")
	_load_dialogues()
	var root := get_tree().current_scene
	if root != null:
		player = root.find_child("Player", true, false)
		moto_node = root.find_child("Moto", true, false)
	cutscene_player = Node.new()
	cutscene_player.name = "CutscenePlayer"
	cutscene_player.set_script(CUTSCENE_SCRIPT)
	add_child(cutscene_player)
	_spawn_contacts()
	_spawn_los_urbanos()
	call_deferred("_start_game_intro")


func _load_dialogues() -> void:
	if not FileAccess.file_exists(DIALOGUES_PATH):
		return
	var txt := FileAccess.get_file_as_string(DIALOGUES_PATH)
	var parsed = JSON.parse_string(txt)
	if parsed is Dictionary:
		dialogues = parsed


func _start_game_intro() -> void:
	# Monta a Stiven en su moto sobre la Calle 8F rumbo a su casa de arriendo (Calle 8F # 79C-04).
	var ride_dir := (INTRO_MOTO_ARRIVE - INTRO_MOTO_START).normalized()
	var ride_yaw := atan2(ride_dir.x, ride_dir.z)
	if moto_node != null:
		moto_node.global_position = INTRO_MOTO_START
		moto_node.rotation = Vector3(0.0, ride_yaw, 0.0)
		if moto_node is RigidBody3D:
			moto_node.linear_velocity = Vector3.ZERO
			moto_node.angular_velocity = Vector3.ZERO
		if player != null and not player.in_vehicle:
			player.current_vehicle = moto_node
			moto_node.enter_vehicle(player)
		moto_node.cutscene_locked = true
		moto_node.cutscene_autopilot = true
		moto_node.cutscene_steer_input = 0.0
		moto_node.cutscene_throttle = 0.0
		moto_node.cutscene_brake = moto_node.parking_brake * 2.0
		intro_moto_active = true

	var film_shots: Array[Dictionary] = [
		{
			# Toma 1: Gran plano general recto y estable desde el suroccidente hacia los Cerros Orientales.
			"from_pos": Vector3(-280.0, 50.0, 260.0),
			"to_pos": Vector3(-110.0, 48.0, 120.0),
			"look_from": Vector3(-40.0, 8.0, 40.0),
			"look_to": Vector3(130.0, 8.0, -80.0),
			"speaker": "",
			"text": "",
			"duration": 10.5,
		},
		{
			# Toma 2: Travelling recto a media altura sobre el Parque de Castilla y las avenidas con trafico.
			"from_pos": Vector3(10.0, 20.0, 25.0),
			"to_pos": Vector3(95.0, 18.0, -55.0),
			"look_from": Vector3(85.0, 2.5, -45.0),
			"look_to": Vector3(155.0, 2.5, -90.0),
			"speaker": "",
			"text": "",
			"duration": 9.0,
		},
		{
			# Toma 3: Descenso suave sobre la Calle 8F mientras Stiven viene rodando tranquilo en su moto hacia su cuadra.
			"from_pos": Vector3(-74.0, 10.2, -155.0),
			"to_pos": Vector3(-84.5, 3.3, -162.5),
			"look_from": Vector3(-118.0, 1.5, -189.5),
			"look_to": Vector3(-98.0, 1.25, -175.0),
			"speaker": "",
			"text": "",
			"duration": 7.5,
		},
		{
			# Toma 4: Travelling vivo junto a Stiven llegando y frenando frente a su casa (79C-04) antes de su escena.
			"follow_vehicle": moto_node,
			"blend_to_gameplay": false,
			"fade_out_music": true,
			"speaker": "",
			"text": "",
			"duration": 8.4,
		},
	]
	cutscene_player.start_logo_opening(film_shots, _on_intro_finished)


func _on_intro_finished() -> void:
	intro_moto_active = false
	if moto_node == null:
		return

	# Asegura que Stiven este montado en la moto aunque se haya saltado en el primer instante.
	if player != null and (not player.in_vehicle or player.current_vehicle != moto_node):
		player.current_vehicle = moto_node
		moto_node.enter_vehicle(player)

	# Congela primero en Jolt y sincroniza directo con PhysicsServer3D para que nunca regrese al punto de inicio al saltar con [Espacio].
	moto_node.cutscene_locked = true
	moto_node.cutscene_autopilot = true
	moto_node.cutscene_steer_input = 0.0
	moto_node.cutscene_throttle = 0.0
	moto_node.cutscene_brake = moto_node.parking_brake * 2.0

	var ride_dir := (INTRO_MOTO_ARRIVE - INTRO_MOTO_START).normalized()
	var target_yaw := atan2(ride_dir.x, ride_dir.z)
	var target_pos: Vector3 = moto_node.global_position
	if target_pos.distance_to(INTRO_MOTO_ARRIVE) > 5.0:
		target_pos = INTRO_MOTO_ARRIVE

	if moto_node is RigidBody3D:
		moto_node.freeze = true
		var target_xform := Transform3D(Basis(Vector3.UP, target_yaw), target_pos)
		moto_node.global_transform = target_xform
		PhysicsServer3D.body_set_state(moto_node.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, target_xform)
		PhysicsServer3D.body_set_state(moto_node.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
		PhysicsServer3D.body_set_state(moto_node.get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	else:
		moto_node.global_position = target_pos
		moto_node.rotation = Vector3(0.0, target_yaw, 0.0)

	var mvis := moto_node.get_node_or_null("Visual") as Node3D
	if mvis != null:
		mvis.rotation = Vector3.ZERO
		mvis.position = Vector3.ZERO
	if player != null:
		player.global_position = target_pos + Vector3(0.0, 1.0, 0.0)

	# Limpia cualquier carro IA que se haya acercado justo frente al encuadre de la casa de Stiven.
	for tv in get_tree().get_nodes_in_group("traffic_vehicles"):
		if tv is Node3D and tv != moto_node and (tv as Node3D).global_position.distance_to(target_pos) < 8.5:
			tv.queue_free()

	_start_stiven_chapter1_cutscene()


func _start_stiven_chapter1_cutscene() -> void:
	if moto_node == null or cutscene_player == null:
		_on_stiven_cutscene_finished()
		return

	var mp: Vector3 = moto_node.global_position
	var fwd := Vector3(moto_node.global_basis.z.x, 0.0, moto_node.global_basis.z.z).normalized()
	if fwd.length_squared() < 0.001:
		fwd = (INTRO_MOTO_ARRIVE - INTRO_MOTO_START).normalized()
	# En Calle 8F: -right apunta hacia la casa blanca de doble garaje de Stiven (79C-04) y +right hacia el centro de la via.
	var right := fwd.cross(Vector3.UP).normalized()

	var c1_shots: Array[Dictionary] = [
		{
			# Toma 1 (7.89s de voz): Plano medio 3/4 desde la via encuadrando a Stiven en su moto con su casa de arriendo al fondo.
			"fade_in": true,
			"hard_cut_out": true,
			"from_pos": mp + fwd * 2.55 + right * 1.65 + Vector3(0.0, 1.34, 0.0),
			"to_pos": mp + fwd * 2.10 + right * 1.35 + Vector3(0.0, 1.28, 0.0),
			"look_from": mp + Vector3(0.0, 1.18, 0.0) - right * 0.30,
			"look_to": mp + Vector3(0.0, 1.20, 0.0) - right * 0.18,
			"speaker": "Stiven",
			"text": "Otro mes más y la plata apenas alcanza... Entre el arriendo, la gasolina y los gastos de la moto, va a tocar trabajar bastante este mes.",
			"voice": "res://assets/audio/voices/stiven_c1_01.mp3",
			"voice_delay": 0.28,
			"duration": 8.65,
		},
		{
			# Toma 2 (3.37s de voz): Contraplano cercano desde la rampa del garaje hacia el perfil de Stiven y la Calle 8F al atardecer.
			"hard_cut_in": true,
			"hard_cut_out": true,
			"from_pos": mp + fwd * 1.55 - right * 1.80 + Vector3(0.0, 1.30, 0.0),
			"to_pos": mp + fwd * 1.30 - right * 1.60 + Vector3(0.0, 1.26, 0.0),
			"look_from": mp + Vector3(0.0, 1.20, 0.0) + fwd * 0.08,
			"look_to": mp + Vector3(0.0, 1.20, 0.0),
			"speaker": "Stiven",
			"text": "Si me atraso con el pago, ahí sí me meto en un problema serio.",
			"voice": "res://assets/audio/voices/stiven_c1_02.mp3",
			"voice_delay": 0.14,
			"duration": 4.05,
		},
		{
			# Toma 3: Plano detalle por encima del hombro mientras suena el celular y entra la notificacion del nuevo pedido.
			"hard_cut_in": true,
			"hard_cut_out": true,
			"from_pos": mp - fwd * 0.96 + right * 0.82 + Vector3(0.0, 1.44, 0.0),
			"to_pos": mp - fwd * 0.82 + right * 0.72 + Vector3(0.0, 1.40, 0.0),
			"look_from": mp + fwd * 0.45 + Vector3(0.0, 1.14, 0.0),
			"look_to": mp + fwd * 0.50 + Vector3(0.0, 1.14, 0.0),
			"speaker": "",
			"text": "",
			"app_ping": true,
			"app_ping_delay": 0.24,
			"app_title": "APP DE DOMICILIOS",
			"app_body": "Nuevo pedido en Castilla\n2 entregas  |  $30.000",
			"duration": 2.15,
		},
		{
			# Toma 4 (4.73s de voz): Stiven reacciona al pedido y la camara gira suavemente hasta acoplarse detras de la moto.
			"hard_cut_in": true,
			"follow_vehicle": moto_node,
			"blend_to_gameplay": true,
			"speaker": "Stiven",
			"text": "Bueno, justo salió un nuevo pedido en la aplicación, vamos a hacerlo de una vez.",
			"voice": "res://assets/audio/voices/stiven_c1_03.mp3",
			"voice_delay": 0.14,
			"duration": 5.95,
		},
	]
	cutscene_player.start_cutscene(c1_shots, _on_stiven_cutscene_finished, false)


func _on_stiven_cutscene_finished() -> void:
	if moto_node != null:
		if moto_node is RigidBody3D:
			moto_node.freeze = false
		moto_node.cutscene_autopilot = false
		moto_node.cutscene_locked = false
		moto_node.cutscene_steer_input = 0.0
		moto_node.cutscene_throttle = 0.0
		moto_node.cutscene_brake = 0.0
		if moto_node.has_method("_sync_camera_behind_car"):
			moto_node._sync_camera_behind_car()
		var vcam: Camera3D = moto_node.get("camera") as Camera3D
		if vcam != null:
			vcam.make_current()
	_start_mission_1()


func _physics_process(_delta: float) -> void:
	if not intro_moto_active or moto_node == null or cutscene_player == null or not cutscene_player.is_playing:
		return

	# Mantiene despejado el corredor residencial de la Calle 8F durante la llegada de Stiven en la intro para que ningun carro IA lo choque.
	for tv in get_tree().get_nodes_in_group("traffic_vehicles"):
		if tv is Node3D and tv != moto_node:
			var tvp: Vector3 = (tv as Node3D).global_position
			if tvp.distance_to(moto_node.global_position) < 34.0 or (tvp.x > -145.0 and tvp.x < 10.0 and tvp.z > -210.0 and tvp.z < -110.0):
				tv.queue_free()

	# Durante el logo y las 2 primeras tomas aereas mantiene la moto quieta lista para arrancar en Toma 3.
	if cutscene_player.is_logo_intro or cutscene_player.current_shot < 2:
		moto_node.cutscene_steer_input = 0.0
		moto_node.cutscene_throttle = 0.0
		moto_node.cutscene_brake = moto_node.parking_brake * 2.0
		return

	var seg := INTRO_MOTO_ARRIVE - INTRO_MOTO_START
	seg.y = 0.0
	var seg_len := seg.length()
	var seg_dir := seg / maxf(seg_len, 0.01)

	var rel := moto_node.global_position - INTRO_MOTO_START
	rel.y = 0.0
	var along := clampf(rel.dot(seg_dir), 0.0, seg_len)
	var lookahead := INTRO_MOTO_START + seg_dir * minf(along + 7.5, seg_len + 4.0)
	var to_lh := lookahead - moto_node.global_position
	to_lh.y = 0.0
	if to_lh.length_squared() > 0.05:
		var local_left: float = moto_node.global_basis.x.dot(to_lh.normalized())
		moto_node.cutscene_steer_input = clampf(local_left * 2.0, -0.35, 0.35)
	else:
		moto_node.cutscene_steer_input = 0.0

	var rem := seg_len - along
	var cur_kmh: float = moto_node.get_speed_kmh()
	var target_kmh := 21.5
	if rem < 16.0:
		target_kmh = lerpf(0.0, 21.5, clampf((rem - 1.2) / 14.8, 0.0, 1.0))

	if rem <= 1.2 or target_kmh <= 0.5:
		moto_node.cutscene_throttle = 0.0
		moto_node.cutscene_brake = moto_node.service_brake * 0.9
	elif cur_kmh < target_kmh - 0.6:
		moto_node.cutscene_brake = 0.0
		moto_node.cutscene_throttle = clampf((target_kmh - cur_kmh) / 11.0, 0.22, 0.68)
	elif cur_kmh > target_kmh + 2.0:
		moto_node.cutscene_throttle = 0.0
		moto_node.cutscene_brake = moto_node.service_brake * 0.45
	else:
		moto_node.cutscene_brake = 0.0
		moto_node.cutscene_throttle = 0.14


func _start_mission_1() -> void:
	active_mission_id = "m1_ultimo_turno"
	can_retry_m1 = false
	m1_collectors_spawned = false
	m1_money_taken = false
	m1_earned_this_run = 0
	_clear_mission_props()
	_clear_mission_enemies()

	var m1: Dictionary = dialogues.get("m1_ultimo_turno", {})
	show_banner(String(m1.get("name", "ÚLTIMO TURNO")), String(m1.get("chapter", "CAPÍTULO 1: EL ARRIENDO")), 3.8, false)

	var already_on_moto: bool = player != null and player.in_vehicle and player.current_vehicle != null and player.current_vehicle.mass <= 500.0
	if already_on_moto:
		mission_stage = 1
		mission_time_left = 90.0
		objective_text = String(m1.get("obj_delivery_1", "Entrega el primer pedido en Castilla."))
		_set_mission_marker(M1_DELIVERY_1_POS, Color(1.0, 0.85, 0.15))
		_spawn_waiting_customer(M1_CUSTOMER_1_POS, M1_DELIVERY_1_POS, "res://assets/characters/ped_04.glb")
	else:
		mission_stage = 0
		mission_time_left = 0.0
		objective_text = String(m1.get("obj_board_moto", "Súbete a tu moto [F] para empezar los domicilios."))
		if moto_node != null:
			_set_mission_marker(moto_node.global_position, Color(0.25, 0.85, 1.0))

	get_tree().create_timer(1.2).timeout.connect(func():
		show_help(
			"moto_drive",
			"Usa [W] para acelerar, [S] para frenar o dar reversa y [A] / [D] para girar. Sigue la ruta amarilla en el radar hasta el punto de entrega.",
			8.5
		)
	)


func _set_mission_marker(pos: Vector3, col := Color(1.0, 0.85, 0.15)) -> void:
	_clear_mission_marker()
	mission_marker = Node3D.new()
	mission_marker.name = "MissionMarker"
	mission_marker.add_to_group("mission_blips")
	mission_marker.set_meta("blip_color", col)
	mission_marker.position = Vector3(pos.x, 0.06, pos.z)

	var ring := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.6
	cyl.bottom_radius = 1.6
	cyl.height = 0.08
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(col.r, col.g, col.b, 0.55)
	cyl.material = mat
	ring.mesh = cyl
	mission_marker.add_child(ring)

	var beam := MeshInstance3D.new()
	var bcyl := CylinderMesh.new()
	bcyl.top_radius = 0.12
	bcyl.bottom_radius = 0.35
	bcyl.height = 10.0
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.albedo_color = Color(col.r, col.g, col.b, 0.24)
	bcyl.material = bmat
	beam.mesh = bcyl
	beam.position.y = 5.0
	mission_marker.add_child(beam)
	add_child(mission_marker)


func _clear_mission_marker() -> void:
	if mission_marker != null and is_instance_valid(mission_marker):
		mission_marker.queue_free()
	mission_marker = null


func _clear_mission_enemies() -> void:
	for e in mission_enemies:
		if is_instance_valid(e):
			e.queue_free()
	mission_enemies.clear()


func _clear_mission_props() -> void:
	for p in mission_props:
		if is_instance_valid(p):
			p.queue_free()
	mission_props.clear()


func _spawn_static_actor(model_path: String, pos: Vector3, look_at_pt: Vector3) -> Node3D:
	var holder := Node3D.new()
	holder.position = pos
	add_child(holder)
	mission_props.append(holder)
	var chosen := model_path
	if not ResourceLoader.exists(chosen):
		chosen = "res://assets/characters/ped_01.glb"
	if ResourceLoader.exists(chosen):
		var sc: PackedScene = load(chosen) as PackedScene
		if sc != null:
			var inst := sc.instantiate() as Node3D
			var dir := look_at_pt - pos
			dir.y = 0.0
			if dir.length_squared() > 0.001:
				# Mixamo mira hacia +Z local al importar en Godot.
				inst.rotation.y = atan2(dir.x, dir.z)
			holder.add_child(inst)
			var anim := inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
			if anim != null and anim.has_animation("idle"):
				anim.get_animation("idle").loop_mode = Animation.LOOP_LINEAR
				anim.play("idle")
	return holder


func _spawn_waiting_customer(cust_pos: Vector3, street_pos: Vector3, model_path: String) -> void:
	_clear_mission_props()
	_spawn_static_actor(model_path, cust_pos, street_pos)


func _spawn_m1_door_collectors() -> void:
	_clear_mission_props()
	_spawn_static_actor("res://assets/characters/gotagota_1.glb", M1_COBRADOR_1_POS, INTRO_MOTO_ARRIVE)
	_spawn_static_actor("res://assets/characters/gotagota_2.glb", M1_COBRADOR_2_POS, INTRO_MOTO_ARRIVE)


func _update_active_mission(delta: float) -> void:
	if active_mission_id != "m1_ultimo_turno" or player == null:
		return

	if moto_node != null and bool(moto_node.get("is_exploded")):
		_fail_mission_1("La moto quedó destruida.")
		return

	if mission_stage == 1 or mission_stage == 2:
		mission_time_left = maxf(0.0, mission_time_left - delta)
		if mission_time_left <= 0.0:
			_fail_mission_1("Se agotó el tiempo para entregar el pedido.")
			return

	var m1: Dictionary = dialogues.get("m1_ultimo_turno", {})
	var ppos: Vector3 = player.global_position
	var cur_spd_kmh := 0.0
	if player.in_vehicle and player.current_vehicle != null:
		ppos = player.current_vehicle.global_position
		if player.current_vehicle.has_method("get_speed_kmh"):
			cur_spd_kmh = float(player.current_vehicle.get_speed_kmh())

	if mission_stage == 0:
		if moto_node != null and mission_marker != null:
			mission_marker.global_position = Vector3(moto_node.global_position.x, 0.06, moto_node.global_position.z)
		if player.in_vehicle and player.current_vehicle != null and player.current_vehicle.mass <= 500.0:
			mission_stage = 1
			mission_time_left = 90.0
			objective_text = String(m1.get("obj_delivery_1", "Entrega el primer pedido en Castilla."))
			_set_mission_marker(M1_DELIVERY_1_POS, Color(1.0, 0.85, 0.15))
			_spawn_waiting_customer(M1_CUSTOMER_1_POS, M1_DELIVERY_1_POS, "res://assets/characters/ped_04.glb")
	elif mission_stage == 1:
		var d1 := Vector2(ppos.x, ppos.z).distance_to(Vector2(M1_DELIVERY_1_POS.x, M1_DELIVERY_1_POS.z))
		if d1 < 24.0:
			show_help("delivery_brake", "Frena dentro del marcador amarillo frente al cliente para entregar el pedido.", 6.5)
		if d1 < 4.6 and cur_spd_kmh < 24.0:
			SoundFX.play_pickup_chime()
			if player.has_method("add_money"):
				player.add_money(15000)
				m1_earned_this_run += 15000
			mission_stage = 2
			mission_time_left = 95.0
			objective_text = String(m1.get("obj_delivery_2", "Lleva el segundo pedido al otro lado del Parque de Castilla."))
			_set_mission_marker(M1_DELIVERY_2_POS, Color(1.0, 0.85, 0.15))
			_spawn_waiting_customer(M1_CUSTOMER_2_POS, M1_DELIVERY_2_POS, "res://assets/characters/ped_09.glb")
	elif mission_stage == 2:
		var d2 := Vector2(ppos.x, ppos.z).distance_to(Vector2(M1_DELIVERY_2_POS.x, M1_DELIVERY_2_POS.z))
		if d2 < 4.6 and cur_spd_kmh < 24.0:
			SoundFX.play_pickup_chime()
			if player.has_method("add_money"):
				player.add_money(15000)
				m1_earned_this_run += 15000
			mission_stage = 3
			mission_time_left = 0.0
			objective_text = String(m1.get("obj_return_home", "Ya terminaste los dos pedidos. Vuelve a tu casa."))
			_set_mission_marker(Vector3(INTRO_MOTO_ARRIVE.x, 0.06, INTRO_MOTO_ARRIVE.z), Color(1.0, 0.85, 0.15))
			_spawn_m1_door_collectors()
			m1_collectors_spawned = true
	elif mission_stage == 3:
		var d_home := Vector2(ppos.x, ppos.z).distance_to(Vector2(INTRO_MOTO_ARRIVE.x, INTRO_MOTO_ARRIVE.z))
		if d_home < 9.8:
			mission_stage = 4
			_clear_mission_marker()
			objective_text = ""
			_start_m1_gotagota_cutscene()


func _start_m1_gotagota_cutscene() -> void:
	if not m1_collectors_spawned:
		_spawn_m1_door_collectors()
		m1_collectors_spawned = true

	var ride_dir := (INTRO_MOTO_ARRIVE - INTRO_MOTO_START).normalized()
	var target_yaw := atan2(ride_dir.x, ride_dir.z)

	# Estaciona y estabiliza a Stiven frente a su casa (en la moto si viene conduciendo, o de pie frente a ellos).
	var on_moto: bool = player != null and player.in_vehicle and player.current_vehicle == moto_node and moto_node != null
	if on_moto:
		moto_node.cutscene_locked = true
		moto_node.cutscene_autopilot = true
		moto_node.cutscene_steer_input = 0.0
		moto_node.cutscene_throttle = 0.0
		moto_node.cutscene_brake = moto_node.parking_brake * 2.0
		if moto_node is RigidBody3D:
			moto_node.freeze = true
			var xf := Transform3D(Basis(Vector3.UP, target_yaw), INTRO_MOTO_ARRIVE)
			moto_node.global_transform = xf
			PhysicsServer3D.body_set_state(moto_node.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, xf)
			PhysicsServer3D.body_set_state(moto_node.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
			PhysicsServer3D.body_set_state(moto_node.get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
		var mvis := moto_node.get_node_or_null("Visual") as Node3D
		if mvis != null:
			mvis.rotation = Vector3.ZERO
			mvis.position = Vector3.ZERO
		player.global_position = INTRO_MOTO_ARRIVE + Vector3(0.0, 1.0, 0.0)
	elif player != null:
		if player.in_vehicle and player.current_vehicle != null:
			player.current_vehicle.exit_vehicle()
		player.global_position = Vector3(-58.05, 0.14, -149.35)
		var to_cob: Vector3 = M1_COBRADOR_1_POS - (player as Node3D).global_position
		if player.get("visual") != null:
			player.visual.rotation.y = atan2(-to_cob.x, -to_cob.z)

	for tv in get_tree().get_nodes_in_group("traffic_vehicles"):
		if tv is Node3D and tv != moto_node and (tv as Node3D).global_position.distance_to(INTRO_MOTO_ARRIVE) < 12.0:
			tv.queue_free()

	var mp := INTRO_MOTO_ARRIVE
	var fwd := ride_dir
	var right := fwd.cross(Vector3.UP).normalized()
	var cob_center := (M1_COBRADOR_1_POS + M1_COBRADOR_2_POS) * 0.5 + Vector3(0.0, 1.32, 0.0)

	var m1: Dictionary = dialogues.get("m1_ultimo_turno", {})
	var raw_shots: Array = m1.get("cutscene_shots", [])
	var s0: Dictionary = raw_shots[0] if raw_shots.size() > 0 else {}
	var s1: Dictionary = raw_shots[1] if raw_shots.size() > 1 else {}
	var s2: Dictionary = raw_shots[2] if raw_shots.size() > 2 else {}
	var s3: Dictionary = raw_shots[3] if raw_shots.size() > 3 else {}

	var shots_out: Array[Dictionary] = [
		{
			# Toma 1: Detras del hombro de Stiven llegando, revelando a los dos cobradores gota a gota esperandolo en su puerta.
			"fade_in": true,
			"hard_cut_out": true,
			"from_pos": mp - fwd * 1.45 + right * 1.55 + Vector3(0.0, 1.46, 0.0),
			"to_pos": mp - fwd * 1.15 + right * 1.30 + Vector3(0.0, 1.42, 0.0),
			"look_from": cob_center,
			"look_to": cob_center + Vector3(0.0, 0.04, 0.0),
			"speaker": String(s0.get("speaker", "Cobrador")),
			"text": String(s0.get("text", "Buenas noches, Stiven. Menos mal llegó, ya nos íbamos a quedar esperándolo.")),
			"voice": String(s0.get("voice", "")),
			"duration": float(s0.get("duration", 5.4)),
		},
		{
			# Toma 2: Contraplano desde el lado del garaje hacia Stiven tenso sobre la moto.
			"hard_cut_in": true,
			"hard_cut_out": true,
			"from_pos": M1_COBRADOR_1_POS + fwd * 1.15 + Vector3(0.0, 1.48, 0.0),
			"to_pos": M1_COBRADOR_1_POS + fwd * 0.95 + Vector3(0.0, 1.45, 0.0),
			"look_from": mp + Vector3(0.0, 1.18, 0.0),
			"look_to": mp + Vector3(0.0, 1.20, 0.0),
			"speaker": String(s1.get("speaker", "Stiven")),
			"text": String(s1.get("text", "Qué hubo... Apenas vengo de hacer dos pedidos, todavía no tengo la cuota completa.")),
			"voice": String(s1.get("voice", "")),
			"duration": float(s1.get("duration", 5.0)),
		},
		{
			# Toma 3: Plano medio-cerrado sobre los dos cobradores quitandole los $30.000 del turno y amenazando la moto.
			"hard_cut_in": true,
			"hard_cut_out": true,
			"from_pos": mp + fwd * 0.35 + right * 0.45 + Vector3(0.0, 1.38, 0.0),
			"to_pos": mp + fwd * 0.50 + right * 0.25 + Vector3(0.0, 1.36, 0.0),
			"look_from": cob_center,
			"look_to": M1_COBRADOR_1_POS + Vector3(0.0, 1.38, 0.0),
			"speaker": String(s2.get("speaker", "Cobrador")),
			"text": String(s2.get("text", "Con esos treinta mil de hoy apenas cubre los intereses. Mañana pasamos por el resto... y si no está la plata, nos llevamos la moto.")),
			"voice": String(s2.get("voice", "")),
			"duration": float(s2.get("duration", 7.4)),
			"on_enter": Callable(self, "_take_m1_money"),
		},
	]

	if on_moto:
		shots_out.append({
			"hard_cut_in": true,
			"follow_vehicle": moto_node,
			"blend_to_gameplay": true,
			"speaker": String(s3.get("speaker", "Stiven")),
			"text": String(s3.get("text", "Así no voy a salir de esta nunca... Si me quitan la moto, ahí sí me quedo sin con qué trabajar.")),
			"voice": String(s3.get("voice", "")),
			"duration": float(s3.get("duration", 5.6)),
		})
	else:
		shots_out.append({
			"hard_cut_in": true,
			"from_pos": mp + fwd * 2.1 + right * 1.3 + Vector3(0.0, 1.4, 0.0),
			"to_pos": mp + fwd * 1.85 + right * 1.15 + Vector3(0.0, 1.36, 0.0),
			"look_from": Vector3(-58.05, 1.35, -149.35),
			"look_to": Vector3(-58.05, 1.35, -149.35),
			"speaker": String(s3.get("speaker", "Stiven")),
			"text": String(s3.get("text", "Así no voy a salir de esta nunca... Si me quitan la moto, ahí sí me quedo sin con qué trabajar.")),
			"voice": String(s3.get("voice", "")),
			"duration": float(s3.get("duration", 5.6)),
		})

	cutscene_player.start_cutscene(shots_out, _complete_mission_1, false)


func _take_m1_money() -> void:
	if m1_money_taken:
		return
	m1_money_taken = true
	if player != null and player.has_method("add_money"):
		player.add_money(-30000)


func _fail_mission_1(reason: String) -> void:
	active_mission_id = ""
	mission_stage = 0
	mission_time_left = 0.0
	objective_text = ""
	_clear_mission_marker()
	_clear_mission_props()
	_clear_mission_enemies()
	if m1_earned_this_run > 0 and player != null and player.has_method("add_money"):
		player.add_money(-m1_earned_this_run)
		m1_earned_this_run = 0
	can_retry_m1 = true
	show_banner("MISIÓN FALLIDA", reason, 4.8, true)
	help_text = "Presiona [Enter] para reintentar la misión Último Turno."
	help_timer = 16.0
	SoundFX.play_help_beep()


func _retry_mission_1() -> void:
	can_retry_m1 = false
	help_text = ""
	help_timer = 0.0
	if moto_node != null:
		moto_node.is_disabled = false
		moto_node.is_exploded = false
		moto_node.vehicle_health = 180.0
		for child in moto_node.find_children("*", "MeshInstance3D", true, false):
			if child is MeshInstance3D:
				child.material_override = null
		var ride_dir := (INTRO_MOTO_ARRIVE - INTRO_MOTO_START).normalized()
		var yaw := atan2(ride_dir.x, ride_dir.z)
		var xf := Transform3D(Basis(Vector3.UP, yaw), INTRO_MOTO_ARRIVE)
		moto_node.global_transform = xf
		if moto_node is RigidBody3D:
			moto_node.freeze = false
			PhysicsServer3D.body_set_state(moto_node.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, xf)
			PhysicsServer3D.body_set_state(moto_node.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
			PhysicsServer3D.body_set_state(moto_node.get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
		if player != null and (not player.in_vehicle or player.current_vehicle != moto_node):
			if player.in_vehicle and player.current_vehicle != null:
				player.current_vehicle.exit_vehicle()
			player.current_vehicle = moto_node
			moto_node.enter_vehicle(player)
	_start_mission_1()


func _complete_mission_1() -> void:
	_take_m1_money()
	if moto_node != null:
		if moto_node is RigidBody3D:
			moto_node.freeze = false
		moto_node.cutscene_autopilot = false
		moto_node.cutscene_locked = false
		moto_node.cutscene_steer_input = 0.0
		moto_node.cutscene_throttle = 0.0
		moto_node.cutscene_brake = 0.0
		if player != null and player.in_vehicle and player.current_vehicle == moto_node:
			if moto_node.has_method("_sync_camera_behind_car"):
				moto_node._sync_camera_behind_car()
			var vcam: Camera3D = moto_node.get("camera") as Camera3D
			if vcam != null:
				vcam.make_current()

	active_mission_id = ""
	mission_stage = 0
	mission_time_left = 0.0
	objective_text = ""
	_clear_mission_marker()
	_clear_mission_props()
	_clear_mission_enemies()
	if not completed_missions.has("m1_ultimo_turno"):
		completed_missions.append("m1_ultimo_turno")
	SoundFX.play_mission_passed()
	var m1: Dictionary = dialogues.get("m1_ultimo_turno", {})
	show_banner("MISIÓN CUMPLIDA", "%s  ·  Los cobradores se llevaron los $30.000 del turno" % String(m1.get("name", "ÚLTIMO TURNO")), 5.2, false)
	get_tree().create_timer(4.8).timeout.connect(func():
		unlock_contact("C")
		show_help(
			"contact_carlos",
			"Nuevo contacto disponible: Carlos [C] aparece ahora en el radar. Acércate a pie hasta su ubicación y presiona [F] para hablar con él.",
			8.5
		)
	)


func _spawn_contacts() -> void:
	var specs: Array[Dictionary] = [
		{"id": "C", "name": "Carlos", "model": "res://assets/characters/carlos.glb", "pos": Vector3(58.0, 0.05, -42.0), "color": Color(0.22, 0.84, 1.0), "police": false},
		{"id": "B", "name": "Brayan", "model": "res://assets/characters/brayan.glb", "pos": Vector3(176.0, 0.05, -86.0), "color": Color(1.0, 0.56, 0.16), "police": false},
		{"id": "J", "name": "Jhonny", "model": "res://assets/characters/jhonny.glb", "pos": Vector3(-45.0, 0.05, 48.0), "color": Color(0.98, 0.84, 0.18), "police": false},
		{"id": "M", "name": "Mendez", "model": "res://assets/characters/mendez.glb", "pos": Vector3(114.0, 0.05, -69.0), "color": Color(0.24, 0.90, 0.36), "police": true},
		{"id": "H", "name": "Don Hernan", "model": "res://assets/characters/don_hernan.glb", "pos": Vector3(-302.0, 0.05, 304.0), "color": Color(0.95, 0.24, 0.24), "police": false},
	]
	for s in specs:
		var cid: String = s["id"]
		var node := Node3D.new()
		node.name = "Contact_" + cid
		node.set_script(CONTACT_SCRIPT)
		node.setup(cid, s["name"], s["model"], s["color"], bool(unlocked_contacts.get(cid, false)), bool(s["police"]))
		node.position = s["pos"]
		add_child(node)
		contacts[cid] = node


func _spawn_los_urbanos() -> void:
	# 12 pandilleros de Los Urbanos sobre el parque verde exacto de Calle 7C/7D (verificado en mapa aereo).
	var park_spots: Array[Vector3] = [
		Vector3(-318.0, 0.2, 294.0),
		Vector3(-310.0, 0.2, 299.0),
		Vector3(-302.0, 0.2, 304.0),
		Vector3(-294.0, 0.2, 309.0),
		Vector3(-286.0, 0.2, 314.0),
		Vector3(-314.0, 0.2, 302.0),
		Vector3(-298.0, 0.2, 296.0),
		Vector3(-258.0, 0.2, 315.0),
		Vector3(-248.0, 0.2, 322.0),
		Vector3(-238.0, 0.2, 312.0),
		Vector3(-226.0, 0.2, 298.0),
		Vector3(-252.0, 0.2, 302.0),
	]
	for i in range(park_spots.size()):
		var gm: Node3D = GANG_SCENE.instantiate()
		gm.name = "Urbano_%d" % (i + 1)
		gm.position = park_spots[i]
		add_child(gm)


func unlock_contact(cid: String, sms_msg := "") -> void:
	unlocked_contacts[cid] = true
	if contacts.has(cid):
		contacts[cid].set_unlocked(true)
		if sms_msg != "":
			show_sms(contacts[cid].contact_name, sms_msg, 7.0)


func set_urbanos_hostile(hostile: bool) -> void:
	urbanos_hostile = hostile


func show_banner(title: String, sub: String, duration := 4.0, is_fail := false) -> void:
	banner_title = title
	banner_subtitle = sub
	banner_timer = duration
	banner_is_fail = is_fail


func show_help(tip_id: String, text: String, duration := 7.5) -> void:
	if tip_id != "" and shown_tips.has(tip_id):
		return
	if tip_id != "":
		shown_tips[tip_id] = true
	if help_timer > 0.2:
		help_queue.append({"text": text, "duration": duration})
		return
	help_text = text
	help_timer = duration
	SoundFX.play_help_beep()


func play_dialogue(lines: Array[Dictionary]) -> void:
	dialogue_queue = lines.duplicate(true)
	subtitle_timer = 0.0
	_advance_dialogue()


func _advance_dialogue() -> void:
	if dialogue_queue.is_empty():
		active_subtitle = ""
		subtitle_timer = 0.0
		return
	var entry: Dictionary = dialogue_queue.pop_front()
	var speaker: String = entry.get("speaker", "")
	var text: String = entry.get("text", "")
	active_subtitle = ("%s: %s" % [speaker, text]) if speaker != "" else text
	subtitle_timer = float(entry.get("duration", 4.0))


func show_sms(sender: String, text: String, duration := 6.0) -> void:
	sms_sender = sender
	sms_text = text
	sms_timer = duration


func _process(delta: float) -> void:
	if banner_timer > 0.0:
		banner_timer -= delta
		if banner_timer <= 0.0:
			banner_title = ""
			banner_subtitle = ""

	if subtitle_timer > 0.0:
		subtitle_timer -= delta
		if subtitle_timer <= 0.0:
			_advance_dialogue()

	if sms_timer > 0.0:
		sms_timer -= delta
		if sms_timer <= 0.0:
			sms_sender = ""
			sms_text = ""

	if help_timer > 0.0:
		help_timer -= delta
		if help_timer <= 0.0:
			if not help_queue.is_empty():
				var nxt: Dictionary = help_queue.pop_front()
				help_text = String(nxt.get("text", ""))
				help_timer = float(nxt.get("duration", 7.5))
				SoundFX.play_help_beep()
			else:
				help_text = ""

	if cutscene_player != null and cutscene_player.is_playing:
		return

	_update_contextual_tutorials(delta)
	_update_active_mission(delta)

	nearby_contact_prompt = ""
	active_nearby_contact = null
	if player == null or player.in_vehicle or active_subtitle != "" or active_mission_id != "":
		return

	var best_dist := 3.4
	for cid in contacts.keys():
		var c = contacts[cid]
		if c != null and c.unlocked:
			var d: float = player.global_position.distance_to(c.global_position)
			if d < best_dist:
				best_dist = d
				active_nearby_contact = c
	if active_nearby_contact != null:
		nearby_contact_prompt = "[F] Hablar con %s" % active_nearby_contact.contact_name


func _update_contextual_tutorials(delta: float) -> void:
	if player == null:
		return
	if player.in_vehicle and player.current_vehicle != null:
		if not shown_tips.has("moto_tricks") and player.current_vehicle.mass <= 500.0:
			var kmh: float = float(player.current_vehicle.get_speed_kmh()) if player.current_vehicle.has_method("get_speed_kmh") else 0.0
			if kmh > 20.0:
				moto_drive_tip_clock += delta
				if moto_drive_tip_clock >= 3.2:
					show_help(
						"moto_tricks",
						"Mantén [Espacio] para usar el freno de mano en curvas cerradas, [Shift] + [W] para picar la moto, [H] para las luces y [F] para bajar o subir a un vehículo.",
						8.5
					)
	elif not shown_tips.has("on_foot"):
		show_help(
			"on_foot",
			"Mueve la cámara con el mouse. Usa [W][A][S][D] para caminar, mantén [Shift] para correr, [Espacio] para saltar y clic izquierdo para golpear.",
			8.0
		)

	if not shown_tips.has("wanted_stars"):
		var ws := get_tree().get_first_node_in_group("wanted_system")
		if ws != null and int(ws.get("wanted_level")) > 0:
			show_help(
				"wanted_stars",
				"Las estrellas indican tu nivel de búsqueda policial. Aléjate de las patrullas en el radar hasta que dejen de parpadear.",
				8.0
			)


func _unhandled_input(event: InputEvent) -> void:
	if cutscene_player != null and cutscene_player.is_playing:
		return
	if can_retry_m1 and event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_ENTER:
		get_viewport().set_input_as_handled()
		_retry_mission_1()
		return
	if event.is_action_pressed("interact") and active_nearby_contact != null and active_subtitle == "":
		get_viewport().set_input_as_handled()
		_on_talk_to_contact(active_nearby_contact.contact_id)


func _on_talk_to_contact(_cid: String) -> void:
	# Siguiente paso: conectar Mision 2 (Paquete sin preguntas) al hablar con Carlos ("C").
	pass
