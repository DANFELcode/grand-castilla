extends Node

const CONTACT_SCRIPT := preload("res://scripts/story_contact.gd")
const GANG_SCENE: PackedScene = preload("res://scenes/gang_member.tscn")

# Estado global de la historia (listo para conectar guiones y misiones).
var current_act := 1
var urbanos_hostile := false
var unlocked_contacts: Dictionary = {
	"C": false,
	"B": false,
	"J": false,
	"M": false,
}

# Cola de subtitulos estilo GTA y notificaciones de celular/SMS.
var dialogue_queue: Array[Dictionary] = []
var active_subtitle := ""
var subtitle_timer := 0.0
var sms_sender := ""
var sms_text := ""
var sms_timer := 0.0
var nearby_contact_prompt := ""

var contacts: Dictionary = {}
var player = null
var active_nearby_contact = null


func _ready() -> void:
	add_to_group("story_manager")
	var root := get_tree().current_scene
	if root != null:
		player = root.find_child("Player", true, false)
	_spawn_contacts()
	_spawn_los_urbanos()


func _spawn_contacts() -> void:
	var specs: Array[Dictionary] = [
		{
			"id": "C",
			"name": "Carlos",
			"model": "res://assets/characters/carlos.glb",
			"pos": Vector3(58.0, 0.05, -42.0),
			"color": Color(0.22, 0.84, 1.0),
			"police": false,
		},
		{
			"id": "B",
			"name": "Brayan",
			"model": "res://assets/characters/brayan.glb",
			"pos": Vector3(176.0, 0.05, -86.0),
			"color": Color(1.0, 0.56, 0.16),
			"police": false,
		},
		{
			"id": "J",
			"name": "Jhonny",
			"model": "res://assets/characters/jhonny.glb",
			"pos": Vector3(-45.0, 0.05, 48.0),
			"color": Color(0.98, 0.84, 0.18),
			"police": false,
		},
		{
			"id": "M",
			"name": "Mendez",
			"model": "res://assets/characters/mendez.glb",
			"pos": Vector3(114.0, 0.05, -69.0),
			"color": Color(0.24, 0.90, 0.36),
			"police": true,
		},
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
			show_sms(contacts[cid].contact_name, sms_msg)


func set_urbanos_hostile(hostile: bool) -> void:
	urbanos_hostile = hostile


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
	if subtitle_timer > 0.0:
		subtitle_timer -= delta
		if subtitle_timer <= 0.0:
			_advance_dialogue()

	if sms_timer > 0.0:
		sms_timer -= delta
		if sms_timer <= 0.0:
			sms_sender = ""
			sms_text = ""

	nearby_contact_prompt = ""
	active_nearby_contact = null
	if player == null or player.in_vehicle or active_subtitle != "":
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
	if event.is_action_pressed("interact") and active_nearby_contact != null and active_subtitle == "":
		get_viewport().set_input_as_handled()
		_on_talk_to_contact(active_nearby_contact.contact_id)


func _on_talk_to_contact(_cid: String) -> void:
	# Listo para conectar los guiones, dialogos y escenas de historia del usuario.
	pass
