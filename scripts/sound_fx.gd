extends Node

const MIX_RATE := 22050

var gunshot_stream: AudioStreamWAV
var explosion_stream: AudioStreamWAV
var reload_stream: AudioStreamWAV
var punch_stream: AudioStreamWAV
var engine_stream: AudioStreamWAV
var siren_stream: AudioStreamWAV
var ambient_stream: AudioStreamWAV
var ambient_player: AudioStreamPlayer


func _ready() -> void:
	gunshot_stream = _build_gunshot()
	explosion_stream = _build_explosion()
	reload_stream = _build_reload()
	punch_stream = _build_punch()
	engine_stream = _build_engine_loop()
	siren_stream = _build_siren_loop()
	ambient_stream = _build_city_ambient()

	ambient_player = AudioStreamPlayer.new()
	ambient_player.stream = ambient_stream
	ambient_player.volume_db = -22.0
	add_child(ambient_player)
	ambient_player.play()


func play_gunshot(pos: Vector3, is_player: bool = false, pitch_mult: float = 1.0) -> void:
	if is_player:
		var p := AudioStreamPlayer.new()
		p.stream = gunshot_stream
		p.volume_db = -2.5 if pitch_mult < 0.8 else -4.0
		p.pitch_scale = randf_range(0.95, 1.05) * pitch_mult
		add_child(p)
		p.finished.connect(p.queue_free)
		p.play()
		return

	var p3d := AudioStreamPlayer3D.new()
	p3d.stream = gunshot_stream
	p3d.volume_db = -2.0
	p3d.max_distance = 75.0
	p3d.unit_size = 10.0
	p3d.pitch_scale = randf_range(0.85, 0.98)
	var root := get_tree().current_scene
	if root == null:
		p3d.queue_free()
		return
	root.add_child(p3d)
	p3d.global_position = pos
	p3d.finished.connect(p3d.queue_free)
	p3d.play()


func play_reload() -> void:
	var p := AudioStreamPlayer.new()
	p.stream = reload_stream
	p.volume_db = -8.0
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


func play_punch(landed: bool = false) -> void:
	var p := AudioStreamPlayer.new()
	p.stream = punch_stream
	p.volume_db = -2.0 if landed else -10.0
	p.pitch_scale = randf_range(0.88, 1.05) if landed else randf_range(1.25, 1.45)
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


func play_explosion(pos: Vector3) -> void:
	var p3d := AudioStreamPlayer3D.new()
	p3d.stream = explosion_stream
	p3d.volume_db = 4.0
	p3d.max_distance = 130.0
	p3d.unit_size = 18.0
	var root := get_tree().current_scene
	if root == null:
		p3d.queue_free()
		return
	root.add_child(p3d)
	p3d.global_position = pos
	p3d.finished.connect(p3d.queue_free)
	p3d.play()


func _make_wav(samples: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var n := samples.size()
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in range(n):
		var s := int(clampf(samples[i], -1.0, 1.0) * 32767.0)
		data[i * 2] = s & 0xFF
		data[i * 2 + 1] = (s >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = data
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = n
	return wav


func _build_gunshot() -> AudioStreamWAV:
	var dur := 0.24
	var n := int(MIX_RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var lp := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var env := exp(-t * 22.0)
		var boom := sin(TAU * (155.0 * exp(-t * 18.0)) * t) * exp(-t * 16.0) * 0.65
		var noise := randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.35)
		var crack := (noise * 0.45 + lp * 0.55) * env * 0.85
		samples[i] = clampf((boom + crack) * 0.9, -1.0, 1.0)
	return _make_wav(samples, false)


func _build_explosion() -> AudioStreamWAV:
	var dur := 1.1
	var n := int(MIX_RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var lp := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var env := exp(-t * 3.8)
		var sub := sin(TAU * (62.0 * exp(-t * 3.0)) * t) * exp(-t * 4.5) * 0.85
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.14)
		var rumble := lp * env * 0.95
		samples[i] = clampf((sub + rumble) * 0.95, -1.0, 1.0)
	return _make_wav(samples, false)


func _build_punch() -> AudioStreamWAV:
	var dur := 0.14
	var n := int(MIX_RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var lp := 0.0
	var phase := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		# Ataque suave de 12ms sin chasquido agudo para que suene a golpe sordo y no a disparo.
		var atk := minf(t / 0.012, 1.0)
		var freq := lerpf(92.0, 48.0, clampf(t / 0.10, 0.0, 1.0))
		phase += TAU * freq / float(MIX_RATE)
		var thud := sin(phase) * atk * exp(-t * 26.0) * 0.85
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.04)
		var whoosh := lp * atk * exp(-t * 22.0) * 0.22
		samples[i] = clampf((thud + whoosh) * 0.9, -1.0, 1.0)
	return _make_wav(samples, false)


func _build_reload() -> AudioStreamWAV:
	var dur := 0.42
	var n := int(MIX_RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var val := 0.0
		if t < 0.06:
			val += sin(TAU * 1350.0 * t) * exp(-t * 70.0) * 0.45
			val += randf_range(-1.0, 1.0) * exp(-t * 95.0) * 0.25
		elif t >= 0.24 and t < 0.36:
			var lt := t - 0.24
			val += sin(TAU * 980.0 * lt) * exp(-lt * 45.0) * 0.50
			val += randf_range(-1.0, 1.0) * exp(-lt * 60.0) * 0.30
		samples[i] = clampf(val, -1.0, 1.0)
	return _make_wav(samples, false)


func _build_engine_loop() -> AudioStreamWAV:
	# Multiplo exacto de 60 Hz para loop sin clics.
	var dur := 0.5
	var n := int(MIX_RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var f := 56.0
		var v := sin(TAU * f * t) * 0.45
		v += sin(TAU * f * 2.0 * t) * 0.26
		v += sin(TAU * f * 3.0 * t) * 0.14
		v += sin(TAU * f * 4.0 * t) * 0.08
		samples[i] = clampf(v * 0.65, -1.0, 1.0)
	return _make_wav(samples, true)


func _build_siren_loop() -> AudioStreamWAV:
	var dur := 1.4
	var n := int(MIX_RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var phase := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var sweep := 0.5 - 0.5 * cos(TAU * t / dur)
		var freq := lerpf(620.0, 1280.0, sweep)
		phase += TAU * freq / float(MIX_RATE)
		var s := sin(phase) * 0.55 + sin(phase * 2.0) * 0.18
		samples[i] = clampf(s * 0.65, -1.0, 1.0)
	return _make_wav(samples, true)


func _build_city_ambient() -> AudioStreamWAV:
	var dur := 3.0
	var n := int(MIX_RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var lp := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.02)
		var hum := sin(TAU * 48.0 * t) * 0.08 + sin(TAU * 72.0 * t) * 0.04
		var fade := 1.0
		if i < 400:
			fade = float(i) / 400.0
		elif i > n - 400:
			fade = float(n - i) / 400.0
		samples[i] = clampf((lp * 0.85 + hum) * fade, -1.0, 1.0)
	return _make_wav(samples, true)
