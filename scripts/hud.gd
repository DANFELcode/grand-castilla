extends CanvasLayer

const MINIMAP_SCRIPT := preload("res://scripts/minimap.gd")
const FONT_BAHNS := "res://assets/fonts/bahnschrift.ttf"

@onready var health_bar: ProgressBar = $HealthBar
@onready var ammo_label: Label = $AmmoLabel
@onready var speed_label: Label = $SpeedLabel
@onready var time_label: Label = $TimeLabel
@onready var wanted_label: Label = $WantedLabel

var player = null
var day_night = null
var wanted_system = null
var story_manager = null
var minimap: Control = null
var money_label: Label = null
var subtitle_label: Label = null
var prompt_label: Label = null
var objective_label: Label = null
var banner_title_label: Label = null
var banner_sub_label: Label = null
var sms_panel: PanelContainer = null
var sms_label: Label = null
var help_panel: PanelContainer = null
var help_label: Label = null
var timer_panel: PanelContainer = null
var timer_label: Label = null


func _ready() -> void:
	var root := get_tree().current_scene
	if root != null:
		player = root.find_child("Player", true, false)
	time_label.visible = false
	_setup_minimap_and_money()


func _setup_minimap_and_money() -> void:
	ammo_label.offset_left = -360.0
	ammo_label.offset_right = -24.0
	wanted_label.offset_left = -360.0
	wanted_label.offset_right = -24.0

	minimap = Control.new()
	minimap.set_script(MINIMAP_SCRIPT)
	minimap.anchor_top = 1.0
	minimap.anchor_bottom = 1.0
	minimap.offset_left = 23.0
	minimap.offset_top = -196.0
	minimap.offset_right = 243.0
	minimap.offset_bottom = -54.0
	add_child(minimap)

	money_label = Label.new()
	money_label.anchor_left = 1.0
	money_label.anchor_right = 1.0
	money_label.offset_left = -280.0
	money_label.offset_top = 88.0
	money_label.offset_right = -22.0
	money_label.offset_bottom = 128.0
	money_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	money_label.add_theme_color_override("font_color", Color(0.32, 0.90, 0.38))
	money_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
	money_label.add_theme_constant_override("outline_size", 6)
	money_label.add_theme_font_size_override("font_size", 26)
	add_child(money_label)

	# Subtitulos de dialogos estilo GTA (parte inferior central).
	subtitle_label = Label.new()
	subtitle_label.anchor_left = 0.5
	subtitle_label.anchor_right = 0.5
	subtitle_label.anchor_top = 1.0
	subtitle_label.anchor_bottom = 1.0
	subtitle_label.offset_left = -420.0
	subtitle_label.offset_right = 420.0
	subtitle_label.offset_top = -92.0
	subtitle_label.offset_bottom = -28.0
	subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle_label.add_theme_color_override("font_color", Color(0.97, 0.97, 0.94))
	subtitle_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
	subtitle_label.add_theme_constant_override("outline_size", 6)
	subtitle_label.add_theme_font_size_override("font_size", 21)
	subtitle_label.visible = false
	add_child(subtitle_label)

	# Aviso contextual [E] Hablar con ...
	prompt_label = Label.new()
	prompt_label.offset_left = 24.0
	prompt_label.offset_top = 64.0
	prompt_label.offset_right = 380.0
	prompt_label.offset_bottom = 104.0
	prompt_label.add_theme_color_override("font_color", Color(1.0, 0.94, 0.65))
	prompt_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
	prompt_label.add_theme_constant_override("outline_size", 5)
	prompt_label.add_theme_font_size_override("font_size", 20)
	prompt_label.visible = false
	add_child(prompt_label)

	# Objetivo actual de mision (abajo al centro, estilo GTA).
	objective_label = Label.new()
	objective_label.anchor_left = 0.5
	objective_label.anchor_right = 0.5
	objective_label.anchor_top = 1.0
	objective_label.anchor_bottom = 1.0
	objective_label.offset_left = -430.0
	objective_label.offset_right = 430.0
	objective_label.offset_top = -54.0
	objective_label.offset_bottom = -14.0
	objective_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	objective_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	objective_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.52))
	objective_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
	objective_label.add_theme_constant_override("outline_size", 5)
	objective_label.add_theme_font_size_override("font_size", 19)
	objective_label.visible = false
	add_child(objective_label)

	# Banner dorado de inicio/fin de mision (estilo GTA).
	banner_title_label = Label.new()
	banner_title_label.anchor_left = 0.5
	banner_title_label.anchor_right = 0.5
	banner_title_label.anchor_top = 0.22
	banner_title_label.anchor_bottom = 0.22
	banner_title_label.offset_left = -400.0
	banner_title_label.offset_right = 400.0
	banner_title_label.offset_top = -32.0
	banner_title_label.offset_bottom = 32.0
	banner_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_title_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.24))
	banner_title_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
	banner_title_label.add_theme_constant_override("outline_size", 10)
	banner_title_label.add_theme_font_size_override("font_size", 46)
	banner_title_label.visible = false
	add_child(banner_title_label)

	banner_sub_label = Label.new()
	banner_sub_label.anchor_left = 0.5
	banner_sub_label.anchor_right = 0.5
	banner_sub_label.anchor_top = 0.22
	banner_sub_label.anchor_bottom = 0.22
	banner_sub_label.offset_left = -380.0
	banner_sub_label.offset_right = 380.0
	banner_sub_label.offset_top = 34.0
	banner_sub_label.offset_bottom = 72.0
	banner_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_sub_label.add_theme_color_override("font_color", Color(0.96, 0.96, 0.94))
	banner_sub_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
	banner_sub_label.add_theme_constant_override("outline_size", 6)
	banner_sub_label.add_theme_font_size_override("font_size", 22)
	banner_sub_label.visible = false
	add_child(banner_sub_label)

	# Notificacion tipo celular/SMS sobre el minimapa.
	sms_panel = PanelContainer.new()
	sms_panel.anchor_top = 1.0
	sms_panel.anchor_bottom = 1.0
	sms_panel.offset_left = 23.0
	sms_panel.offset_top = -305.0
	sms_panel.offset_right = 335.0
	sms_panel.offset_bottom = -212.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.08, 0.11, 0.88)
	sb.border_color = Color(0.22, 0.82, 1.0, 0.9)
	sb.border_width_left = 4
	sb.corner_radius_top_right = 6
	sb.corner_radius_bottom_right = 6
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	sms_panel.add_theme_stylebox_override("panel", sb)
	sms_panel.visible = false
	sms_label = Label.new()
	sms_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sms_label.add_theme_color_override("font_color", Color(0.94, 0.96, 0.98))
	sms_label.add_theme_font_size_override("font_size", 15)
	sms_panel.add_child(sms_label)
	add_child(sms_panel)

	var f_clean: Font = load(FONT_BAHNS) if ResourceLoader.exists(FONT_BAHNS) else null

	# Cuadro de ayuda de controles estilo GTA San Andreas / GTA V (arriba a la izquierda, sobrio y mate).
	help_panel = PanelContainer.new()
	help_panel.offset_left = 23.0
	help_panel.offset_top = 54.0
	help_panel.offset_right = 368.0
	help_panel.offset_bottom = 132.0
	var help_sb := StyleBoxFlat.new()
	help_sb.bg_color = Color(0.02, 0.02, 0.03, 0.85)
	help_sb.border_width_left = 1
	help_sb.border_width_top = 1
	help_sb.border_width_right = 1
	help_sb.border_width_bottom = 1
	help_sb.border_color = Color(0.32, 0.32, 0.34, 0.65)
	help_sb.content_margin_left = 13.0
	help_sb.content_margin_right = 13.0
	help_sb.content_margin_top = 10.0
	help_sb.content_margin_bottom = 10.0
	help_panel.add_theme_stylebox_override("panel", help_sb)
	help_panel.visible = false

	help_label = Label.new()
	help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if f_clean != null:
		help_label.add_theme_font_override("font", f_clean)
	help_label.add_theme_color_override("font_color", Color(0.95, 0.95, 0.93))
	help_label.add_theme_font_size_override("font_size", 15)
	help_panel.add_child(help_label)
	add_child(help_panel)

	# Cronometro contra el reloj de mision (abajo a la derecha encima del velocimetro, estilo GTA).
	timer_panel = PanelContainer.new()
	timer_panel.anchor_left = 1.0
	timer_panel.anchor_right = 1.0
	timer_panel.anchor_top = 1.0
	timer_panel.anchor_bottom = 1.0
	timer_panel.offset_left = -215.0
	timer_panel.offset_right = -24.0
	timer_panel.offset_top = -104.0
	timer_panel.offset_bottom = -64.0
	var timer_sb := StyleBoxFlat.new()
	timer_sb.bg_color = Color(0.02, 0.02, 0.03, 0.84)
	timer_sb.border_width_top = 2
	timer_sb.border_color = Color(0.96, 0.80, 0.18, 0.9)
	timer_sb.content_margin_left = 12.0
	timer_sb.content_margin_right = 12.0
	timer_sb.content_margin_top = 6.0
	timer_sb.content_margin_bottom = 6.0
	timer_panel.add_theme_stylebox_override("panel", timer_sb)
	timer_panel.visible = false

	timer_label = Label.new()
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if f_clean != null:
		timer_label.add_theme_font_override("font", f_clean)
	timer_label.add_theme_font_size_override("font_size", 19)
	timer_label.add_theme_color_override("font_color", Color(0.96, 0.96, 0.94))
	timer_panel.add_child(timer_label)
	add_child(timer_panel)


func _format_cop(amount: int) -> String:
	var s := str(absi(amount))
	var out := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		if count > 0 and count % 3 == 0:
			out = "." + out
		out = s[i] + out
		count += 1
	return ("-$" if amount < 0 else "$") + out


func _process(_delta: float) -> void:
	if wanted_system == null:
		wanted_system = get_tree().get_first_node_in_group("wanted_system")
	if story_manager == null:
		story_manager = get_tree().get_first_node_in_group("story_manager")

	if story_manager != null:
		var in_cutscene: bool = story_manager.cutscene_player != null and story_manager.cutscene_player.is_playing
		visible = not in_cutscene
		if in_cutscene:
			return
		var sub_txt: String = story_manager.active_subtitle
		subtitle_label.visible = sub_txt != ""
		subtitle_label.text = sub_txt
		var prm_txt: String = story_manager.nearby_contact_prompt
		var has_help: bool = story_manager.help_text != ""
		help_panel.visible = has_help
		if has_help:
			help_label.text = story_manager.help_text
		prompt_label.offset_top = 148.0 if has_help else 64.0
		prompt_label.offset_bottom = 188.0 if has_help else 104.0
		prompt_label.visible = prm_txt != ""
		prompt_label.text = prm_txt
		var obj_txt: String = story_manager.objective_text
		objective_label.visible = obj_txt != "" and sub_txt == ""
		objective_label.text = obj_txt
		var has_banner: bool = story_manager.banner_title != ""
		banner_title_label.visible = has_banner
		banner_sub_label.visible = has_banner and story_manager.banner_subtitle != ""
		if has_banner:
			var is_fail: bool = bool(story_manager.get("banner_is_fail"))
			banner_title_label.add_theme_color_override("font_color", Color(0.90, 0.18, 0.18) if is_fail else Color(1.0, 0.84, 0.24))
			banner_title_label.text = story_manager.banner_title
			banner_sub_label.text = story_manager.banner_subtitle
		var m_time: float = float(story_manager.get("mission_time_left"))
		var show_timer: bool = m_time > 0.0
		timer_panel.visible = show_timer
		if show_timer:
			var secs := maxi(0, ceili(m_time))
			var mm := secs / 60
			var ss := secs % 60
			timer_label.text = "TIEMPO   %02d:%02d" % [mm, ss]
			var low_time := m_time <= 15.0
			timer_label.add_theme_color_override("font_color", Color(0.98, 0.26, 0.24) if low_time else Color(0.96, 0.96, 0.94))
		var has_sms: bool = story_manager.sms_text != ""
		sms_panel.visible = has_sms
		if has_sms:
			sms_label.text = "SMS - %s\n%s" % [story_manager.sms_sender, story_manager.sms_text]

	if wanted_system != null and wanted_system.wanted_level > 0:
		wanted_label.visible = true
		wanted_label.text = wanted_system.get_stars_text()
		# Parpadea suavemente mientras se enfria la busqueda (evadiendo).
		wanted_label.modulate.a = 0.45 + 0.55 * absf(sin(Time.get_ticks_msec() * 0.008)) if wanted_system.is_evading else 1.0
	else:
		wanted_label.visible = false
		
	if day_night == null:
		day_night = get_tree().get_first_node_in_group("day_night")
		time_label.visible = day_night != null

	if day_night != null:
		time_label.text = day_night.get_time_string()

	if player == null:
		return

	if minimap != null:
		minimap.player = player
		minimap.wanted_system = wanted_system

	if money_label != null:
		money_label.text = _format_cop(player.money)

	health_bar.max_value = player.max_health
	health_bar.value = player.health

	var w_name: String = player.get_weapon_name() if player.has_method("get_weapon_name") else ""
	if player.in_vehicle and player.current_vehicle != null:
		speed_label.visible = true
		var kmh: int = roundi(player.current_vehicle.get_speed_kmh())
		var is_pass: bool = player.current_vehicle.passenger == player
		speed_label.text = ("SITP (PASAJERO)  %d km/h  [G] Bajar" % kmh) if is_pass else ("%d km/h" % kmh)
		var show_ammo: bool = Input.is_action_pressed("aim") or player.is_reloading
		ammo_label.visible = show_ammo
		if show_ammo:
			ammo_label.text = "%s  RECARGANDO..." % w_name if player.is_reloading else ("%s  %d / %d" % [w_name, player.current_ammo, player.reserve_ammo])
	else:
		speed_label.visible = false
		ammo_label.visible = true
		if w_name == "PUNOS":
			ammo_label.text = "PUÑOS"
		elif player.is_reloading:
			ammo_label.text = "%s  RECARGANDO..." % w_name
		else:
			ammo_label.text = "%s  %d / %d" % [w_name, player.current_ammo, player.reserve_ammo]
