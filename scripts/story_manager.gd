extends Node

const CONTACT_SCRIPT := preload("res://scripts/story_contact.gd")
const CUTSCENE_SCRIPT := preload("res://scripts/cutscene_player.gd")
const GANG_SCENE: PackedScene = preload("res://scenes/gang_member.tscn")
const DIALOGUES_PATH := "res://data/story_dialogues.json"
const INTRO_MOTO_START := Vector3(-118.60, 0.42, -189.80)
const INTRO_MOTO_ARRIVE := Vector3(-58.25, 0.42, -148.78)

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

var contacts: Dictionary = {}
var player = null
var moto_node: Node3D = null
var active_nearby_contact = null
var cutscene_player: Node = null
var mission_marker: Node3D = null
var mission_enemies: Array[Node3D] = []
var m1_collectors_spawned := false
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

	# Si el jugador salto la intro con [Espacio] antes de que Stiven llegara a su casa, lo deja estacionado frente al garaje.
	if moto_node.global_position.distance_to(INTRO_MOTO_ARRIVE) > 10.0:
		var ride_dir := (INTRO_MOTO_ARRIVE - INTRO_MOTO_START).normalized()
		moto_node.global_position = INTRO_MOTO_ARRIVE
		moto_node.rotation = Vector3(0.0, atan2(ride_dir.x, ride_dir.z), 0.0)
		if moto_node is RigidBody3D:
			moto_node.linear_velocity = Vector3.ZERO
			moto_node.angular_velocity = Vector3.ZERO

	# Mantiene la moto frenada e inmovil mientras ocurre la cinematica hablada de Stiven.
	moto_node.cutscene_locked = true
	moto_node.cutscene_autopilot = true
	moto_node.cutscene_steer_input = 0.0
	moto_node.cutscene_throttle = 0.0
	moto_node.cutscene_brake = moto_node.parking_brake * 2.0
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
			# Toma 1 (9.29s de voz): Plano medio 3/4 desde la via encuadrando a Stiven en su moto con su casa de arriendo al fondo.
			"fade_in": true,
			"hard_cut_out": true,
			"from_pos": mp + fwd * 2.55 + right * 1.65 + Vector3(0.0, 1.34, 0.0),
			"to_pos": mp + fwd * 2.10 + right * 1.35 + Vector3(0.0, 1.28, 0.0),
			"look_from": mp + Vector3(0.0, 1.18, 0.0) - right * 0.30,
			"look_to": mp + Vector3(0.0, 1.20, 0.0) - right * 0.18,
			"speaker": "Stiven",
			"text": "Otro mes más y la plata apenas alcanza... Entre el arriendo, la gasolina y los gastos de la moto, va a tocar trabajar bastante este mes.",
			"voice": "res://assets/audio/voices/stiven_c1_01.mp3",
			"voice_delay": 0.32,
			"duration": 10.1,
		},
		{
			# Toma 2 (4.22s de voz): Contraplano cercano desde la rampa del garaje hacia el perfil de Stiven y la Calle 8F al atardecer.
			"hard_cut_in": true,
			"hard_cut_out": true,
			"from_pos": mp + fwd * 1.55 - right * 1.80 + Vector3(0.0, 1.30, 0.0),
			"to_pos": mp + fwd * 1.30 - right * 1.60 + Vector3(0.0, 1.26, 0.0),
			"look_from": mp + Vector3(0.0, 1.20, 0.0) + fwd * 0.08,
			"look_to": mp + Vector3(0.0, 1.20, 0.0),
			"speaker": "Stiven",
			"text": "Si me atraso con el pago, ahí sí me meto en un problema serio.",
			"voice": "res://assets/audio/voices/stiven_c1_02.mp3",
			"voice_delay": 0.16,
			"duration": 4.85,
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
			"app_ping_delay": 0.28,
			"app_title": "DomiRápido  ·  ¡Nuevo pedido disponible!",
			"app_body": "Barrio Castilla · Ruta cercana (2 entregas)\nPago estimado: $30.000",
			"duration": 2.35,
		},
		{
			# Toma 4 (6.41s de voz): Stiven reacciona al pedido y la camara gira suavemente hasta acoplarse detras de la moto.
			"hard_cut_in": true,
			"follow_vehicle": moto_node,
			"blend_to_gameplay": true,
			"speaker": "Stiven",
			"text": "Mira, justo salió un nuevo pedido en la aplicación. Bueno... vamos a hacerlo de una vez.",
			"voice": "res://assets/audio/voices/stiven_c1_03.mp3",
			"voice_delay": 0.14,
			"duration": 7.45,
		},
	]
	cutscene_player.start_cutscene(c1_shots, _on_stiven_cutscene_finished, false)


func _on_stiven_cutscene_finished() -> void:
	if moto_node == null:
		return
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


func _physics_process(_delta: float) -> void:
	if not intro_moto_active or moto_node == null or cutscene_player == null or not cutscene_player.is_playing:
		return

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
	mission_stage = 0
	m1_collectors_spawned = false
	var m1: Dictionary = dialogues.get("m1_ultimo_turno", {})
	show_banner(String(m1.get("name", "ÚLTIMO TURNO")), String(m1.get("chapter", "CAPÍTULO 1: EL ARRIENDO")), 3.8)
	objective_text = String(m1.get("obj_board_moto", "Súbete a tu moto para empezar el turno."))
	if moto_node != null:
		_set_mission_marker(moto_node.global_position, Color(0.25, 0.85, 1.0))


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


func _update_active_mission() -> void:
	if active_mission_id != "m1_ultimo_turno" or player == null:
		return
	var m1: Dictionary = dialogues.get("m1_ultimo_turno", {})
	var ppos: Vector3 = player.global_position
	if player.in_vehicle and player.current_vehicle != null:
		ppos = player.current_vehicle.global_position

	if mission_stage == 0:
		if moto_node != null and mission_marker != null:
			mission_marker.global_position = Vector3(moto_node.global_position.x, 0.06, moto_node.global_position.z)
		if player.in_vehicle and player.current_vehicle != null and player.current_vehicle.mass <= 500.0:
			mission_stage = 1
			objective_text = String(m1.get("obj_delivery_1", "Entrega el primer domicilio."))
			_set_mission_marker(Vector3(58.0, 0.06, -42.0), Color(1.0, 0.85, 0.15))
	elif mission_stage == 1:
		if Vector2(ppos.x, ppos.z).distance_to(Vector2(58.0, -42.0)) < 5.0:
			if player.has_method("add_money"):
				player.add_money(15000)
			mission_stage = 2
			objective_text = String(m1.get("obj_delivery_2", "Lleva el segundo pedido."))
			_set_mission_marker(Vector3(176.0, 0.06, -86.0), Color(1.0, 0.85, 0.15))
	elif mission_stage == 2:
		if Vector2(ppos.x, ppos.z).distance_to(Vector2(176.0, -86.0)) < 5.0:
			if player.has_method("add_money"):
				player.add_money(15000)
			mission_stage = 3
			objective_text = String(m1.get("obj_delivery_3", "Último pedido del turno."))
			_set_mission_marker(Vector3(-25.0, 0.06, 35.0), Color(1.0, 0.85, 0.15))
			show_sms(String(m1.get("sms_casero_sender", "Don Raúl")), String(m1.get("sms_casero_text", "")), 7.5)
	elif mission_stage == 3:
		var dist3 := Vector2(ppos.x, ppos.z).distance_to(Vector2(-25.0, 35.0))
		if dist3 < 34.0 and not m1_collectors_spawned:
			m1_collectors_spawned = true
			_spawn_m1_collectors()
			play_dialogue([
				{"speaker": "", "text": String(m1.get("gotagota_shout", "")), "duration": 3.8},
				{"speaker": "", "text": String(m1.get("stiven_react", "")), "duration": 3.5},
			])
		if dist3 < 5.2:
			if player.has_method("add_money"):
				player.add_money(15000)
			mission_stage = 4
			_clear_mission_marker()
			objective_text = String(m1.get("obj_escape", "Escapa de los cobradores."))
	elif mission_stage == 4:
		var any_close := false
		for e in mission_enemies:
			if is_instance_valid(e) and not e.is_dead and e.global_position.distance_to(ppos) < 75.0:
				any_close = true
				break
		if not any_close:
			_complete_mission_1()


func _spawn_m1_collectors() -> void:
	var spots := [
		{"pos": Vector3(-19.0, 0.2, 31.0), "model": "res://assets/characters/gotagota_1.glb"},
		{"pos": Vector3(-30.0, 0.2, 39.0), "model": "res://assets/characters/gotagota_2.glb"},
	]
	for sp in spots:
		var c: Node3D = GANG_SCENE.instantiate()
		c.model_override = String(sp["model"])
		c.position = sp["pos"]
		c.provoked = true
		add_child(c)
		mission_enemies.append(c)


func _complete_mission_1() -> void:
	active_mission_id = ""
	mission_stage = 0
	objective_text = ""
	_clear_mission_marker()
	_clear_mission_enemies()
	if not completed_missions.has("m1_ultimo_turno"):
		completed_missions.append("m1_ultimo_turno")
	var m1: Dictionary = dialogues.get("m1_ultimo_turno", {})
	show_banner("MISIÓN CUMPLIDA", "%s  (+$45.000)" % String(m1.get("name", "ÚLTIMO TURNO")), 4.8)
	get_tree().create_timer(4.5).timeout.connect(func():
		unlock_contact("C", String(m1.get("complete_sms_text", "")))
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


func show_banner(title: String, sub: String, duration := 4.0) -> void:
	banner_title = title
	banner_subtitle = sub
	banner_timer = duration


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

	if cutscene_player != null and cutscene_player.is_playing:
		return

	_update_active_mission()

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
		nearby_contact_prompt = "[E] Hablar con %s" % active_nearby_contact.contact_name


func _unhandled_input(event: InputEvent) -> void:
	if cutscene_player != null and cutscene_player.is_playing:
		return
	if event.is_action_pressed("interact") and active_nearby_contact != null and active_subtitle == "":
		get_viewport().set_input_as_handled()
		_on_talk_to_contact(active_nearby_contact.contact_id)


func _on_talk_to_contact(_cid: String) -> void:
	# Siguiente paso: conectar Mision 2 (Paquete sin preguntas) al hablar con Carlos ("C").
	pass
