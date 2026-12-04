extends CanvasLayer

@onready var health_bar: ProgressBar = $HealthBar
@onready var ammo_label: Label = $AmmoLabel
@onready var speed_label: Label = $SpeedLabel
@onready var time_label: Label = $TimeLabel

var player = null
var day_night = null


func _ready() -> void:
	var root := get_tree().current_scene
	if root != null:
		player = root.find_child("Player", true, false)
	time_label.visible = false


func _process(_delta: float) -> void:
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
		ammo_label.visible = false
		speed_label.visible = true
		var kmh: int = roundi(player.current_vehicle.get_speed_kmh())
		speed_label.text = "%d km/h" % kmh
	else:
		speed_label.visible = false
		ammo_label.visible = true
		if player.is_reloading:
			ammo_label.text = "RECARGANDO..."
		else:
			ammo_label.text = "%d / %d" % [player.current_ammo, player.reserve_ammo]
