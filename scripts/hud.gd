extends CanvasLayer

@onready var health_bar: ProgressBar = $HealthBar
@onready var ammo_label: Label = $AmmoLabel
@onready var speed_label: Label = $SpeedLabel
@onready var time_label: Label = $TimeLabel
@onready var wanted_label: Label = $WantedLabel

var player = null
var day_night = null
var wanted_system = null


func _ready() -> void:
	var root := get_tree().current_scene
	if root != null:
		player = root.find_child("Player", true, false)
	time_label.visible = false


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

	health_bar.max_value = player.max_health
	health_bar.value = player.health

	if player.in_vehicle and player.current_vehicle != null:
		speed_label.visible = true
		var kmh: int = roundi(player.current_vehicle.get_speed_kmh())
		speed_label.text = "%d km/h" % kmh
		var show_ammo: bool = Input.is_action_pressed("aim") or player.is_reloading
		ammo_label.visible = show_ammo
		if show_ammo:
			ammo_label.text = "RECARGANDO..." if player.is_reloading else ("%d / %d" % [player.current_ammo, player.reserve_ammo])
	else:
		speed_label.visible = false
		ammo_label.visible = true
		if player.is_reloading:
			ammo_label.text = "RECARGANDO..."
		else:
			ammo_label.text = "%d / %d" % [player.current_ammo, player.reserve_ammo]
