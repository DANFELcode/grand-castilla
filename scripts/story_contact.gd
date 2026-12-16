extends Node3D

var contact_id := "C"
var contact_name := "Carlos"
var model_path := ""
var blip_color := Color(0.20, 0.82, 1.0)
var unlocked := false
var is_police_uniform := false

var visual_root: Node3D = null
var marker_ring: MeshInstance3D = null
var anim: AnimationPlayer = null
var player: Node3D = null


func setup(cid: String, cname: String, mpath: String, col: Color, start_unlocked: bool, police_uniform := false) -> void:
	contact_id = cid
	contact_name = cname
	model_path = mpath
	blip_color = col
	unlocked = start_unlocked
	is_police_uniform = police_uniform


func _ready() -> void:
	add_to_group("story_contacts")
	visual_root = Node3D.new()
	add_child(visual_root)
	_load_model()
	_setup_marker_ring()
	set_unlocked(unlocked)
	var root := get_tree().current_scene
	if root != null:
		player = root.find_child("Player", true, false)


func _load_model() -> void:
	if model_path == "" or not ResourceLoader.exists(model_path):
		return
	var sc: PackedScene = load(model_path)
	if sc == null:
		return
	var model: Node3D = sc.instantiate()
	model.rotation.y = PI
	visual_root.add_child(model)
	anim = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim != null and anim.has_animation("idle"):
		anim.get_animation("idle").loop_mode = Animation.LOOP_LINEAR
		anim.play("idle")

	if is_police_uniform:
		var skel := model.find_child("Skeleton3D", true, false) as Skeleton3D
		if skel != null:
			for i in range(skel.get_bone_count()):
				var bname := skel.get_bone_name(i)
				if bname.ends_with("Spine2"):
					var vest_att := BoneAttachment3D.new()
					vest_att.bone_name = bname
					skel.add_child(vest_att)
					var vest := MeshInstance3D.new()
					var vm := BoxMesh.new()
					vm.size = Vector3(0.36, 0.34, 0.25)
					var vmat := StandardMaterial3D.new()
					vmat.albedo_color = Color(0.76, 0.94, 0.10)
					vmat.roughness = 0.42
					vm.material = vmat
					vest.mesh = vm
					vest.position = Vector3(0.0, 0.05, 0.0)
					vest_att.add_child(vest)
					break


func _setup_marker_ring() -> void:
	marker_ring = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.72
	cyl.bottom_radius = 0.72
	cyl.height = 0.04
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(blip_color.r, blip_color.g, blip_color.b, 0.42)
	cyl.material = mat
	marker_ring.mesh = cyl
	marker_ring.position = Vector3(0.0, 0.03, 0.0)
	add_child(marker_ring)


func set_unlocked(value: bool) -> void:
	unlocked = value
	visible = value


func _process(delta: float) -> void:
	if not unlocked or player == null:
		return
	var to_p := player.global_position - global_position
	to_p.y = 0.0
	if to_p.length() < 8.5 and to_p.length() > 0.2:
		var target_yaw := atan2(-to_p.x, -to_p.z)
		visual_root.rotation.y = lerp_angle(visual_root.rotation.y, target_yaw, 5.0 * delta)
	if marker_ring != null:
		var pulse := 0.92 + 0.08 * sin(Time.get_ticks_msec() * 0.005)
		marker_ring.scale = Vector3(pulse, 1.0, pulse)
