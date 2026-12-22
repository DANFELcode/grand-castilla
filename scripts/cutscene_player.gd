extends Node

signal cutscene_finished

const FONT_IMPACT := "res://assets/fonts/impact.ttf"
const FONT_OLDENGL := "res://assets/fonts/OLDENGL.TTF"
const FONT_BAHNS := "res://assets/fonts/bahnschrift.ttf"

var is_playing := false
var is_logo_intro := false
var is_spline_mode := false
var spline_positions: Array[Vector3] = []
var spline_looks: Array[Vector3] = []
var spline_duration := 30.0
var spline_elapsed := 0.0
var shots: Array[Dictionary] = []
var current_shot := 0
var shot_elapsed := 0.0
var total_elapsed := 0.0
var music_started := false
var music_fading_out := false
var on_done_cb: Callable = Callable()
var play_music := false
var skip_cooldown := 0.0
var triggered_shot_idx := -1
var pending_voice_delay := -1.0
var pending_voice_stream: AudioStream = null
var pending_app_ping_delay := -1.0

var cam: Camera3D = null
var voice_player: AudioStreamPlayer = null
var ui_layer: CanvasLayer = null
var black_bg: ColorRect = null
var top_bar: ColorRect = null
var bot_bar: ColorRect = null
var logo_box: Control = null
var grand_label: Label = null
var castilla_label: Label = null
var loc_label: Label = null
var sub_label: Label = null
var skip_label: Label = null
var app_card: PanelContainer = null
var app_title_label: Label = null
var app_body_label: Label = null
var player: Node = null


func _ready() -> void:
	cam = Camera3D.new()
	cam.fov = 58.0
	cam.far = 950.0
	add_child(cam)

	voice_player = AudioStreamPlayer.new()
	voice_player.volume_db = 3.5
	add_child(voice_player)

	ui_layer = CanvasLayer.new()
	ui_layer.layer = 20
	ui_layer.visible = false
	add_child(ui_layer)

	black_bg = ColorRect.new()
	black_bg.color = Color(0.0, 0.0, 0.0, 1.0)
	black_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui_layer.add_child(black_bg)

	top_bar = ColorRect.new()
	top_bar.color = Color(0.0, 0.0, 0.0, 0.96)
	top_bar.anchor_left = 0.0
	top_bar.anchor_right = 1.0
	top_bar.offset_bottom = 68.0
	ui_layer.add_child(top_bar)

	bot_bar = ColorRect.new()
	bot_bar.color = Color(0.0, 0.0, 0.0, 0.96)
	bot_bar.anchor_left = 0.0
	bot_bar.anchor_right = 1.0
	bot_bar.anchor_top = 1.0
	bot_bar.anchor_bottom = 1.0
	bot_bar.offset_top = -84.0
	ui_layer.add_child(bot_bar)

	# Contenedor centrado del logo estilo GTA San Andreas (Impact + Old English).
	logo_box = Control.new()
	logo_box.anchor_left = 0.5
	logo_box.anchor_right = 0.5
	logo_box.anchor_top = 0.5
	logo_box.anchor_bottom = 0.5
	logo_box.offset_left = -460.0
	logo_box.offset_right = 460.0
	logo_box.offset_top = -170.0
	logo_box.offset_bottom = 170.0
	logo_box.pivot_offset = Vector2(460.0, 170.0)
	ui_layer.add_child(logo_box)

	var f_impact: Font = load(FONT_IMPACT) if ResourceLoader.exists(FONT_IMPACT) else null
	var f_gothic: Font = load(FONT_OLDENGL) if ResourceLoader.exists(FONT_OLDENGL) else null
	var f_clean: Font = load(FONT_BAHNS) if ResourceLoader.exists(FONT_BAHNS) else null

	grand_label = Label.new()
	grand_label.text = "GRAND"
	grand_label.offset_left = 0.0
	grand_label.offset_right = 920.0
	grand_label.offset_top = 18.0
	grand_label.offset_bottom = 140.0
	grand_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if f_impact != null:
		grand_label.add_theme_font_override("font", f_impact)
	grand_label.add_theme_font_size_override("font_size", 96)
	grand_label.add_theme_color_override("font_color", Color(0.96, 0.95, 0.92))
	grand_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 1.0))
	grand_label.add_theme_constant_override("outline_size", 18)
	grand_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	grand_label.add_theme_constant_override("shadow_offset_x", 5)
	grand_label.add_theme_constant_override("shadow_offset_y", 7)
	logo_box.add_child(grand_label)

	castilla_label = Label.new()
	castilla_label.text = "Castilla"
	castilla_label.offset_left = 0.0
	castilla_label.offset_right = 920.0
	castilla_label.offset_top = 98.0
	castilla_label.offset_bottom = 260.0
	castilla_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if f_gothic != null:
		castilla_label.add_theme_font_override("font", f_gothic)
	castilla_label.add_theme_font_size_override("font_size", 118)
	castilla_label.add_theme_color_override("font_color", Color(0.95, 0.78, 0.34))
	castilla_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 1.0))
	castilla_label.add_theme_constant_override("outline_size", 18)
	castilla_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
	castilla_label.add_theme_constant_override("shadow_offset_x", 6)
	castilla_label.add_theme_constant_override("shadow_offset_y", 8)
	logo_box.add_child(castilla_label)

	loc_label = Label.new()
	loc_label.text = "K E N N E D Y   ·   B O G O T Á   D . C ."
	loc_label.offset_left = 0.0
	loc_label.offset_right = 920.0
	loc_label.offset_top = 258.0
	loc_label.offset_bottom = 304.0
	loc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if f_clean != null:
		loc_label.add_theme_font_override("font", f_clean)
	loc_label.add_theme_font_size_override("font_size", 20)
	loc_label.add_theme_color_override("font_color", Color(0.82, 0.80, 0.74))
	loc_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 1.0))
	loc_label.add_theme_constant_override("outline_size", 6)
	logo_box.add_child(loc_label)

	sub_label = Label.new()
	sub_label.anchor_left = 0.5
	sub_label.anchor_right = 0.5
	sub_label.anchor_top = 1.0
	sub_label.anchor_bottom = 1.0
	sub_label.offset_left = -460.0
	sub_label.offset_right = 460.0
	sub_label.offset_top = -78.0
	sub_label.offset_bottom = -10.0
	sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if f_clean != null:
		sub_label.add_theme_font_override("font", f_clean)
	sub_label.add_theme_color_override("font_color", Color(0.96, 0.96, 0.93))
	sub_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 1.0))
	sub_label.add_theme_constant_override("outline_size", 6)
	sub_label.add_theme_font_size_override("font_size", 21)
	ui_layer.add_child(sub_label)

	skip_label = Label.new()
	skip_label.anchor_left = 1.0
	skip_label.anchor_right = 1.0
	skip_label.anchor_top = 0.0
	skip_label.anchor_bottom = 0.0
	skip_label.offset_left = -210.0
	skip_label.offset_right = -20.0
	skip_label.offset_top = 20.0
	skip_label.offset_bottom = 52.0
	skip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	skip_label.text = "[Espacio] Saltar"
	skip_label.add_theme_color_override("font_color", Color(0.65, 0.68, 0.72, 0.7))
	skip_label.add_theme_font_size_override("font_size", 15)
	ui_layer.add_child(skip_label)

	# Notificacion flotante de aplicacion de domicilios en el celular de Stiven.
	app_card = PanelContainer.new()
	app_card.anchor_left = 1.0
	app_card.anchor_right = 1.0
	app_card.anchor_top = 0.0
	app_card.anchor_bottom = 0.0
	app_card.offset_left = -356.0
	app_card.offset_right = -24.0
	app_card.offset_top = 84.0
	app_card.offset_bottom = 170.0
	app_card.visible = false
	var card_sb := StyleBoxFlat.new()
	card_sb.bg_color = Color(0.07, 0.09, 0.12, 0.94)
	card_sb.border_width_left = 5
	card_sb.border_width_top = 1
	card_sb.border_width_right = 1
	card_sb.border_width_bottom = 1
	card_sb.border_color = Color(0.18, 0.86, 0.46, 0.95)
	card_sb.corner_radius_top_left = 10
	card_sb.corner_radius_top_right = 10
	card_sb.corner_radius_bottom_left = 10
	card_sb.corner_radius_bottom_right = 10
	card_sb.content_margin_left = 16.0
	card_sb.content_margin_right = 14.0
	card_sb.content_margin_top = 11.0
	card_sb.content_margin_bottom = 11.0
	card_sb.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	card_sb.shadow_size = 8
	app_card.add_theme_stylebox_override("panel", card_sb)

	var card_vb := VBoxContainer.new()
	card_vb.add_theme_constant_override("separation", 4)
	app_card.add_child(card_vb)

	app_title_label = Label.new()
	app_title_label.text = "DomiRápido  ·  ¡Nuevo pedido disponible!"
	if f_clean != null:
		app_title_label.add_theme_font_override("font", f_clean)
	app_title_label.add_theme_font_size_override("font_size", 16)
	app_title_label.add_theme_color_override("font_color", Color(0.24, 0.94, 0.54))
	card_vb.add_child(app_title_label)

	app_body_label = Label.new()
	app_body_label.text = "Barrio Castilla · Ruta doble (2 entregas)\nPago garantizado: $30.000"
	if f_clean != null:
		app_body_label.add_theme_font_override("font", f_clean)
	app_body_label.add_theme_font_size_override("font_size", 14)
	app_body_label.add_theme_color_override("font_color", Color(0.90, 0.92, 0.95))
	card_vb.add_child(app_body_label)
	ui_layer.add_child(app_card)


func start_logo_with_spline(pos_pts: Array[Vector3], look_pts: Array[Vector3], duration: float, done_cb: Callable = Callable()) -> void:
	spline_positions = pos_pts
	spline_looks = look_pts
	spline_duration = maxf(duration, 2.0)
	spline_elapsed = 0.0
	is_spline_mode = pos_pts.size() >= 2 and look_pts.size() >= 2
	start_logo_opening([], done_cb)
	if is_spline_mode:
		cam.make_current()
		_apply_spline(0.0)


func start_logo_opening(followup_shots: Array[Dictionary] = [], done_cb: Callable = Callable()) -> void:
	var root := get_tree().current_scene
	if root != null:
		player = root.find_child("Player", true, false)
	if player != null:
		player.set_physics_process(false)
		player.set_process_unhandled_input(false)

	shots = followup_shots
	current_shot = 0
	shot_elapsed = 0.0
	is_playing = true
	is_logo_intro = true
	total_elapsed = 0.0
	music_started = false
	music_fading_out = false
	play_music = true
	skip_cooldown = 0.35
	triggered_shot_idx = -1
	pending_voice_delay = -1.0
	pending_voice_stream = null
	pending_app_ping_delay = -1.0
	on_done_cb = done_cb

	if voice_player != null and voice_player.playing:
		voice_player.stop()
	if app_card != null:
		app_card.visible = false

	cam.fov = 58.0
	top_bar.offset_bottom = 68.0
	bot_bar.offset_top = -84.0
	SoundFX.set_ambient_muted(true)
	black_bg.visible = true
	black_bg.modulate.a = 1.0
	top_bar.visible = false
	bot_bar.visible = false
	sub_label.visible = false
	logo_box.visible = true
	grand_label.modulate.a = 0.0
	castilla_label.modulate.a = 0.0
	loc_label.modulate.a = 0.0
	logo_box.scale = Vector2.ONE
	ui_layer.visible = true
	if not shots.is_empty():
		cam.make_current()
		_apply_shot(0.0)


func start_cutscene(shot_list: Array[Dictionary], done_cb: Callable = Callable(), with_music := false) -> void:
	if shot_list.is_empty():
		if done_cb.is_valid():
			done_cb.call()
		return
	var root := get_tree().current_scene
	if root != null:
		player = root.find_child("Player", true, false)
	if player != null:
		player.set_physics_process(false)
		player.set_process_unhandled_input(false)

	shots = shot_list
	current_shot = 0
	shot_elapsed = 0.0
	total_elapsed = 0.0
	on_done_cb = done_cb
	play_music = with_music
	music_fading_out = false
	is_logo_intro = false
	is_playing = true
	skip_cooldown = 0.35
	triggered_shot_idx = -1
	pending_voice_delay = -1.0
	pending_voice_stream = null
	pending_app_ping_delay = -1.0

	if voice_player != null and voice_player.playing:
		voice_player.stop()
	if app_card != null:
		app_card.visible = false

	cam.fov = 58.0
	top_bar.offset_bottom = 68.0
	bot_bar.offset_top = -84.0
	var first_fade_in := bool(shots[0].get("fade_in", false))
	black_bg.visible = first_fade_in
	black_bg.modulate.a = 1.0 if first_fade_in else 0.0
	logo_box.visible = false
	top_bar.visible = true
	bot_bar.visible = true
	sub_label.visible = true
	ui_layer.visible = true
	cam.make_current()
	if play_music:
		SoundFX.play_intro_music()
	triggered_shot_idx = 0
	_on_enter_shot(shots[0])
	_apply_shot(0.0)


func stop_cutscene() -> void:
	if not is_playing:
		return
	is_playing = false
	is_logo_intro = false
	pending_voice_delay = -1.0
	pending_voice_stream = null
	pending_app_ping_delay = -1.0
	if voice_player != null and voice_player.playing:
		voice_player.stop()
	if app_card != null:
		app_card.visible = false
	ui_layer.visible = false
	cam.fov = 58.0
	top_bar.offset_bottom = 68.0
	bot_bar.offset_top = -84.0
	SoundFX.set_ambient_muted(false)
	if play_music and not music_fading_out:
		SoundFX.stop_intro_music(0.45)
	if player != null:
		player.set_physics_process(true)
		player.set_process_unhandled_input(true)
		if player.get("in_vehicle") and player.get("current_vehicle") != null:
			var vcam: Camera3D = player.current_vehicle.get("camera") as Camera3D
			if vcam != null:
				vcam.make_current()
		else:
			var pcam: Camera3D = player.find_child("Camera3D", true, false) as Camera3D
			if pcam != null:
				pcam.make_current()
	cutscene_finished.emit()
	if on_done_cb.is_valid():
		var cb := on_done_cb
		on_done_cb = Callable()
		cb.call()


func _unhandled_input(event: InputEvent) -> void:
	if not is_playing or skip_cooldown > 0.0:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_SPACE or event.physical_keycode == KEY_ENTER:
			get_viewport().set_input_as_handled()
			stop_cutscene()


func _process(delta: float) -> void:
	if not is_playing:
		return
	if skip_cooldown > 0.0:
		skip_cooldown = maxf(skip_cooldown - delta, 0.0)
	total_elapsed += delta

	if pending_voice_delay >= 0.0:
		pending_voice_delay -= delta
		if pending_voice_delay <= 0.0:
			pending_voice_delay = -1.0
			if voice_player != null and pending_voice_stream != null:
				voice_player.stream = pending_voice_stream
				voice_player.play()
			pending_voice_stream = null

	if pending_app_ping_delay >= 0.0:
		pending_app_ping_delay -= delta
		if pending_app_ping_delay <= 0.0:
			pending_app_ping_delay = -1.0
			_trigger_app_notification()

	if is_logo_intro:
		# 0.0s - 3.5s: silencio total en pantalla negra.
		if total_elapsed >= 3.5 and not music_started:
			music_started = true
			SoundFX.play_intro_music()

		# 6.0s - 8.5s: aparece lentamente el logo GRAND Castilla (escala fija 1:1 para cero temblor).
		if total_elapsed >= 6.0 and total_elapsed < 15.8:
			var fade_in := clampf((total_elapsed - 6.0) / 2.5, 0.0, 1.0)
			grand_label.modulate.a = fade_in
			castilla_label.modulate.a = fade_in
		if total_elapsed >= 8.8 and total_elapsed < 15.8:
			loc_label.modulate.a = clampf((total_elapsed - 8.8) / 1.8, 0.0, 1.0)

		# 15.8s - 18.2s: el logo se desvanece suavemente.
		if total_elapsed >= 15.8 and total_elapsed < 18.2:
			var fade_out := 1.0 - clampf((total_elapsed - 15.8) / 2.4, 0.0, 1.0)
			grand_label.modulate.a = fade_out
			castilla_label.modulate.a = fade_out
			loc_label.modulate.a = fade_out

		# 18.2s - 20.8s: se levanta despacio el telon negro revelando la primera toma aerea (sin cortar la musica).
		if total_elapsed >= 18.2:
			if is_spline_mode:
				top_bar.visible = true
				bot_bar.visible = true
				spline_elapsed += delta
				_apply_spline(clampf(spline_elapsed / spline_duration, 0.0, 1.0))
			elif not shots.is_empty():
				top_bar.visible = true
				bot_bar.visible = true
				shot_elapsed += delta
				var s0: Dictionary = shots[0]
				var dur0: float = maxf(float(s0.get("duration", 8.0)), 0.5)
				_apply_shot(clampf(shot_elapsed / dur0, 0.0, 1.0))
			black_bg.modulate.a = 1.0 - clampf((total_elapsed - 18.2) / 2.6, 0.0, 1.0)
		if total_elapsed >= 20.8:
			if not is_spline_mode and shots.is_empty():
				stop_cutscene()
			else:
				is_logo_intro = false
				logo_box.visible = false
				black_bg.visible = true
				black_bg.modulate.a = 0.0
				sub_label.visible = not is_spline_mode
				if not is_spline_mode and not shots.is_empty():
					triggered_shot_idx = 0
					_on_enter_shot(shots[0])
		return

	if is_spline_mode:
		spline_elapsed += delta
		var u := clampf(spline_elapsed / spline_duration, 0.0, 1.0)
		_apply_spline(u)
		if u >= 1.0:
			is_spline_mode = false
			stop_cutscene()
		return

	shot_elapsed += delta
	var s: Dictionary = shots[current_shot]
	var dur: float = maxf(float(s.get("duration", 4.0)), 0.5)
	if shot_elapsed >= dur:
		shot_elapsed = 0.0
		current_shot += 1
		if current_shot >= shots.size():
			stop_cutscene()
			return
		s = shots[current_shot]
		dur = maxf(float(s.get("duration", 4.0)), 0.5)
		if triggered_shot_idx != current_shot:
			triggered_shot_idx = current_shot
			_on_enter_shot(s)
	_apply_shot(clampf(shot_elapsed / dur, 0.0, 1.0))

	# Fundido suave tipo cine (0.75s) o corte directo de escena ("hard_cut_in" / "hard_cut_out").
	var is_gameplay_blend := bool(s.get("blend_to_gameplay", false))
	var wants_music_fade := is_gameplay_blend or bool(s.get("fade_out_music", false))
	if wants_music_fade and play_music and not music_fading_out and shot_elapsed >= maxf(dur - 2.6, 0.5):
		music_fading_out = true
		SoundFX.stop_intro_music(2.4)

	var fade_d := 0.75
	var alpha := 0.0
	var do_fade_in := (current_shot > 0 and not bool(s.get("hard_cut_in", false))) or (current_shot == 0 and bool(s.get("fade_in", false)))
	var do_fade_out := not is_gameplay_blend and not bool(s.get("hard_cut_out", false))
	if do_fade_in and shot_elapsed < fade_d:
		alpha = 1.0 - clampf(shot_elapsed / fade_d, 0.0, 1.0)
	elif do_fade_out and shot_elapsed > dur - fade_d:
		alpha = clampf((shot_elapsed - (dur - fade_d)) / fade_d, 0.0, 1.0)
	black_bg.visible = alpha > 0.005
	black_bg.modulate.a = alpha


func _apply_shot(t: float) -> void:
	var s: Dictionary = shots[current_shot]
	var speaker: String = String(s.get("speaker", ""))
	var txt: String = String(s.get("text", ""))
	sub_label.text = ("%s: %s" % [speaker, txt]) if speaker != "" else txt

	# Toma viva siguiendo a Stiven en su moto y acoplandose sin cortes a la camara real de juego.
	if s.has("follow_vehicle") and is_instance_valid(s["follow_vehicle"]):
		var veh: Node3D = s["follow_vehicle"]
		var vpos: Vector3 = veh.global_position
		var vfwd := Vector3(veh.global_basis.z.x, 0.0, veh.global_basis.z.z).normalized()
		if vfwd.length_squared() < 0.001:
			vfwd = Vector3(0.802, 0.0, 0.597).normalized()
		var vright := vfwd.cross(Vector3.UP).normalized()

		# Primera mitad: travelling bajo por el costado de la calle encuadrando a Stiven y su casa blanca de fondo.
		var track_pos := vpos + vfwd * 4.3 + vright * 2.45 + Vector3(0.0, 1.42, 0.0)
		var track_look := vpos + Vector3(0.0, 1.18, 0.0) - vright * 0.65

		if not bool(s.get("blend_to_gameplay", false)) or t <= 0.46:
			cam.fov = 58.0
			cam.global_position = track_pos
			cam.look_at(track_look, Vector3.UP)
			return

		if veh.has_method("_sync_camera_behind_car"):
			veh._sync_camera_behind_car()
		var vcam: Camera3D = veh.get("camera") as Camera3D
		var u := clampf((t - 0.46) / 0.54, 0.0, 1.0)
		var b := u * u * (3.0 - 2.0 * u)

		var end_pos: Vector3 = vcam.global_position if vcam != null else (vpos - vfwd * 4.1 + Vector3(0.0, 2.3, 0.0))
		var end_look: Vector3 = (vcam.global_position - vcam.global_basis.z * 12.0) if vcam != null else (vpos + vfwd * 10.0 + Vector3(0.0, 1.1, 0.0))

		# Arco suave por el lado abierto de la calle (perfil completo de Stiven frente a su casa -> espalda del jugador).
		cam.global_position = track_pos.lerp(end_pos, b) + vright * (sin(b * PI) * 2.35)
		cam.look_at(track_look.lerp(end_look, b), Vector3.UP)
		if vcam != null:
			cam.global_basis = cam.global_basis.slerp(vcam.global_basis, b * b)
			cam.fov = lerpf(58.0, vcam.fov, b)
		top_bar.offset_bottom = lerpf(68.0, 0.0, b)
		bot_bar.offset_top = lerpf(-84.0, 0.0, b)
		if app_card != null and app_card.visible:
			app_card.modulate.a = 1.0 - b
		return

	# Movimiento lineal constante de camara de cine (evita frenones artificiales entre tomas).
	var from_p: Vector3 = s["from_pos"]
	var to_p: Vector3 = s["to_pos"]
	var look_f: Vector3 = s["look_from"]
	var look_t: Vector3 = s["look_to"]
	cam.fov = 58.0
	cam.global_position = from_p.lerp(to_p, t)
	cam.look_at(look_f.lerp(look_t, t), Vector3.UP)


func _on_enter_shot(s: Dictionary) -> void:
	pending_voice_delay = -1.0
	pending_voice_stream = null
	pending_app_ping_delay = -1.0
	if voice_player != null and voice_player.playing:
		voice_player.stop()

	var voice_path: String = String(s.get("voice", ""))
	if voice_path != "":
		var stream := _load_voice_stream(voice_path)
		if stream != null and voice_player != null:
			voice_player.volume_db = float(s.get("voice_db", 3.5))
			var v_delay: float = float(s.get("voice_delay", 0.18))
			if v_delay <= 0.01:
				voice_player.stream = stream
				voice_player.play()
			else:
				pending_voice_stream = stream
				pending_voice_delay = v_delay

	if bool(s.get("app_ping", false)):
		if app_title_label != null and s.has("app_title"):
			app_title_label.text = String(s["app_title"])
		if app_body_label != null and s.has("app_body"):
			app_body_label.text = String(s["app_body"])
		pending_app_ping_delay = float(s.get("app_ping_delay", 0.25))


func _trigger_app_notification() -> void:
	SoundFX.play_app_notification()
	if app_card == null:
		return
	app_card.visible = true
	app_card.modulate.a = 0.0
	app_card.offset_left = -316.0
	app_card.offset_right = 16.0
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(app_card, "modulate:a", 1.0, 0.24)
	tw.tween_property(app_card, "offset_left", -356.0, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(app_card, "offset_right", -24.0, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _load_voice_stream(path: String) -> AudioStream:
	if FileAccess.file_exists(path):
		var raw := FileAccess.get_file_as_bytes(path)
		if not raw.is_empty():
			var mp3 := AudioStreamMP3.new()
			mp3.data = raw
			return mp3
	if ResourceLoader.exists(path):
		return load(path) as AudioStream
	return null


func _apply_spline(u: float) -> void:
	# Suaviza solo el arranque y el aterrizaje final; en el medio mantiene velocidad constante natural.
	var eased := u * u * (3.0 - 2.0 * u)
	var pos := _eval_catmull_rom(spline_positions, eased)
	var look := _eval_catmull_rom(spline_looks, eased)
	cam.global_position = pos
	cam.look_at(look, Vector3.UP)


func _eval_catmull_rom(pts: Array[Vector3], u: float) -> Vector3:
	var n := pts.size()
	if n == 0:
		return Vector3.ZERO
	if n == 1:
		return pts[0]
	var segs := n - 1
	var scaled := clampf(u, 0.0, 1.0) * float(segs)
	var i := mini(int(floorf(scaled)), segs - 1)
	var t := scaled - float(i)
	var p0: Vector3 = pts[maxi(i - 1, 0)]
	var p1: Vector3 = pts[i]
	var p2: Vector3 = pts[mini(i + 1, n - 1)]
	var p3: Vector3 = pts[mini(i + 2, n - 1)]
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * (
		(2.0 * p1)
		+ (-p0 + p2) * t
		+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
		+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
	)
