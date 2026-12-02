extends "res://scripts/car.gd"

const REAR_CONTACT := Vector3(0.0, 0.0, -0.72)

@export var wheelbase := 1.44
@export var low_speed_radius := 6.5
@export var high_speed_radius := 28.0
@export var steer_response := 2.6
@export var max_lean_degrees := 30.0
@export var max_wheelie_degrees := 34.0
@export var parked_lean_degrees := 6.0

@onready var wheel_fl: VehicleWheel3D = $WheelFL
@onready var wheel_fr: VehicleWheel3D = $WheelFR
@onready var visual_root: Node3D = $Visual
@onready var manubrio: MeshInstance3D = $Visual/Manubrio

var steer_state := 0.0


func _ready() -> void:
	max_engine_force = 950.0
	reverse_force = 450.0
	max_speed_kmh = 125.0
	service_brake = 25.0
	handbrake_force = 35.0
	handbrake_slip = 1.65
	parking_brake = 15.0
	angular_damp = 1.5

	wheel_fl.use_as_traction = false
	wheel_fr.use_as_traction = false
	wheel_fl.wheel_friction_slip = 3.2
	wheel_fr.wheel_friction_slip = 3.2
	wheel_bl.wheel_friction_slip = 3.6
	wheel_br.wheel_friction_slip = 3.6

	super._ready()


func _physics_process(delta: float) -> void:
	super._physics_process(delta)

	var target_lean := deg_to_rad(parked_lean_degrees)
	var target_wheelie := 0.0

	if driver != null:
		var raw_input := Input.get_axis("move_right", "move_left")
		var rate := steer_response * 1.8 if is_zero_approx(raw_input) else steer_response
		steer_state = move_toward(steer_state, raw_input, rate * delta)

		var forward_speed := linear_velocity.dot(global_basis.z)
		var speed_kmh := absf(forward_speed) * 3.6
		var speed_ratio := clampf(speed_kmh / max_speed_kmh, 0.0, 1.0)

		var doing_wheelie := (
			forward_speed > 2.0
			and Input.is_action_pressed("sprint")
			and Input.is_action_pressed("move_forward")
			and not Input.is_action_pressed("handbrake")
		)

		var target_radius := lerpf(low_speed_radius, high_speed_radius, speed_ratio)
		var max_steer_angle := atan(wheelbase / target_radius)
		var steer_mult := 0.45 if doing_wheelie else (1.45 if Input.is_action_pressed("handbrake") else 1.0)
		steering = steer_state * max_steer_angle * steer_mult

		if doing_wheelie:
			target_wheelie = -deg_to_rad(max_wheelie_degrees)
			engine_force *= 1.18

		if forward_speed > 0.5:
			var lean_speed_factor := clampf(forward_speed / 10.0, 0.0, 1.0)
			var lean_scale := 0.35 if doing_wheelie else 1.0
			target_lean = -steer_state * lean_speed_factor * deg_to_rad(max_lean_degrees) * lean_scale
		else:
			target_lean = 0.0
	else:
		steer_state = move_toward(steer_state, 0.0, steer_response * 2.0 * delta)

	manubrio.rotation.y = steering
	var wheelie_rate := 5.5 if target_wheelie < 0.0 else 10.0
	visual_root.rotation.x = lerpf(visual_root.rotation.x, target_wheelie, wheelie_rate * delta)
	visual_root.rotation.z = lerpf(visual_root.rotation.z, target_lean, 8.0 * delta)
	# Mantiene la llanta trasera apoyada en el suelo al levantar el frente.
	visual_root.position = REAR_CONTACT - visual_root.basis * REAR_CONTACT
