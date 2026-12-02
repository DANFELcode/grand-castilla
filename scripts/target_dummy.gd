extends StaticBody3D

@export var max_health := 100.0
@export var respawn_delay := 3.0

@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var cuerpo: MeshInstance3D = $Cuerpo

var health := 100.0
var is_down := false
var flash_timer := 0.0
var mat: StandardMaterial3D


func _ready() -> void:
	health = max_health
	# Material propio por instancia para que al recibir dano no parpadeen todos los maniquies juntos.
	mat = StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.78, 0.65)
	cuerpo.material_override = mat


func _process(delta: float) -> void:
	if flash_timer > 0.0:
		flash_timer -= delta
		mat.albedo_color = Color(0.95, 0.2, 0.2)
	elif is_down:
		mat.albedo_color = Color(0.35, 0.35, 0.35)
	else:
		mat.albedo_color = Color(0.85, 0.78, 0.65)

	var target_pitch := deg_to_rad(-75.0) if is_down else 0.0
	rotation.x = lerpf(rotation.x, target_pitch, 10.0 * delta)


func take_damage(amount: float) -> void:
	if is_down:
		return

	health -= amount
	flash_timer = 0.12

	if health <= 0.0:
		is_down = true
		collision_shape.set_deferred("disabled", true)
		get_tree().create_timer(respawn_delay).timeout.connect(_revive)


func _revive() -> void:
	health = max_health
	is_down = false
	collision_shape.set_deferred("disabled", false)
