extends CanvasLayer

const MINIMAP_SCRIPT := preload("res://scripts/minimap.gd")

@onready var health_bar: ProgressBar = $HealthBar
@onready var ammo_label: Label = $AmmoLabel
@onready var speed_label: Label = $SpeedLabel
@onready var time_label: Label = $TimeLabel
@onready var wanted_label: Label = $WantedLabel

var player = null
var day_night = null
var wanted_system = null
var minimap: Control = null
var money_label: Label = null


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
		if player.is_reloading:
			ammo_label.text = "%s  RECARGANDO..." % w_name
		else:
			ammo_label.text = "%s  %d / %d" % [w_name, player.current_ammo, player.reserve_ammo]
