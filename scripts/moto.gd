extends "res://scripts/car.gd"

const REAR_CONTACT := Vector3(0.0, 0.0, -0.72)

@export var wheelbase := 1.44
@export var low_speed_radius := 5.8
@export var high_speed_radius := 27.5
@export var steer_response := 3.2
@export var max_lean_degrees := 32.0
@export var max_wheelie_degrees := 34.0
@export var parked_lean_degrees := 6.0


@onready var visual_root: Node3D = $Visual
@onready var manubrio: MeshInstance3D = $Visual/Manubrio

var steer_state := 0.0


func _ready() -> void:
	max_engine_force = 950.0
	reverse_force = 450.0
	max_speed_kmh = 125.0
	service_brake = 32.0
	handbrake_force = 42.0
	handbrake_slip = 4.0
	parking_brake = 15.0
	angular_damp = 3.0

	wheel_fl.use_as_traction = false
	wheel_fr.use_as_traction = false
	wheel_fl.wheel_friction_slip = 4.6
	wheel_fr.wheel_friction_slip = 4.6
	wheel_bl.wheel_friction_slip = 7.4
	wheel_br.wheel_friction_slip = 7.4

	super._ready()
	base_rear_slip = 7.4
	_attach_vehicle_model("res://assets/vehicles/moto.glb", 0.0)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)

	var target_lean := deg_to_rad(parked_lean_degrees)
	var target_wheelie := 0.0

	if driver != null:
		var raw_input := cutscene_steer_input if cutscene_autopilot else Input.get_axis("move_right", "move_left")
		var rate := steer_response * 2.2 if is_zero_approx(raw_input) else steer_response
		steer_state = move_toward(steer_state, raw_input, rate * delta)

		var forward_speed := linear_velocity.dot(global_basis.z)
		var abs_speed := absf(forward_speed)
		var speed_kmh := abs_speed * 3.6
		var speed_ratio := clampf(speed_kmh / max_speed_kmh, 0.0, 1.0)

		var using_handbrake := (not cutscene_autopilot) and Input.is_action_pressed("handbrake")
		var doing_wheelie := (
			not cutscene_autopilot
			and forward_speed > 2.0
			and Input.is_action_pressed("sprint")
			and Input.is_action_pressed("move_forward")
			and not using_handbrake
		)

		# Giro cerrado y agil incluso a alta velocidad (radio 5.4m -> 19.5m), sostenido por alto agarre trasero (7.4 vs 4.6).
		var target_radius := lerpf(low_speed_radius, high_speed_radius, speed_ratio)
		var max_steer_angle := atan(wheelbase / target_radius)
		var steer_mult := 0.45 if doing_wheelie else (1.32 if using_handbrake else 1.0)
		var desired_steer := steer_state * max_steer_angle * steer_mult

		# Solo aplica contravolante si la cola supera 14° de derrape, dejando libres las curvas cerradas rapidas sin trompo de 360°.
		if forward_speed > 5.0:
			var left_flat := Vector3(global_basis.x.x, 0.0, global_basis.x.z).normalized()
			var horiz_vel := Vector3(linear_velocity.x, 0.0, linear_velocity.z)
			if left_flat.length_squared() > 0.5 and horiz_vel.length_squared() > 16.0:
				var slip_angle := atan2(horiz_vel.dot(left_flat), forward_speed)
				if absf(slip_angle) > deg_to_rad(8.0):
					var excess := slip_angle - signf(slip_angle) * deg_to_rad(8.0)
					desired_steer += clampf(excess * 1.15, -0.32, 0.32)

		steering = clampf(desired_steer, -0.55, 0.55)

		if speed_kmh > 65.0 and absf(steer_state) > 0.6 and engine_force > 0.0 and not doing_wheelie:
			engine_force *= lerpf(1.0, 0.78, absf(steer_state))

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
