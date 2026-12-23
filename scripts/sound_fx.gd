extends Node

const MIX_RATE := 22050

var gunshot_stream: AudioStreamWAV
var explosion_stream: AudioStreamWAV
var reload_stream: AudioStreamWAV
var punch_stream: AudioStreamWAV
var app_notif_stream: AudioStreamWAV
var help_beep_stream: AudioStreamWAV
var pickup_chime_stream: AudioStreamWAV
var mission_passed_stream: AudioStreamWAV
var engine_stream: AudioStreamWAV
var siren_stream: AudioStreamWAV
var ambient_stream: AudioStreamWAV
var ambient_player: AudioStreamPlayer
var intro_music_stream: AudioStream
var intro_music_player: AudioStreamPlayer


func _ready() -> void:
	gunshot_stream = _build_gunshot()
	explosion_stream = _build_explosion()
	reload_stream = _build_reload()
	punch_stream = _build_punch()
	app_notif_stream = _build_app_notification()
	help_beep_stream = _build_help_beep()
	pickup_chime_stream = _build_pickup_chime()
	mission_passed_stream = _build_mission_passed()
	engine_stream = _build_engine_loop()
	siren_stream = _build_siren_loop()
	ambient_stream = _build_city_ambient()
	if ResourceLoader.exists("res://assets/audio/intro_music.ogg"):
		intro_music_stream = load("res://assets/audio/intro_music.ogg")
	else:
		intro_music_stream = _build_intro_music()

	ambient_player = AudioStreamPlayer.new()
	ambient_player.stream = ambient_stream
	ambient_player.volume_db = -22.0
	add_child(ambient_player)
	ambient_player.play()

	intro_music_player = AudioStreamPlayer.new()
	intro_music_player.stream = intro_music_stream
	intro_music_player.volume_db = -10.0
	add_child(intro_music_player)


func play_intro_music() -> void:
	if ambient_player != null:
		ambient_player.volume_db = -48.0
	if intro_music_player != null:
		intro_music_player.volume_db = -4.0
		if not intro_music_player.playing:
			intro_music_player.play()


func set_ambient_muted(muted: bool) -> void:
	if ambient_player != null:
		ambient_player.volume_db = -60.0 if muted else -22.0


func stop_intro_music(fade_time: float = 2.2) -> void:
	if ambient_player != null:
		var tw_amb := create_tween()
		tw_amb.tween_property(ambient_player, "volume_db", -22.0, minf(fade_time, 2.0))
	if intro_music_player != null and intro_music_player.playing:
		var tw := create_tween()
		tw.tween_property(intro_music_player, "volume_db", -42.0, maxf(fade_time, 0.15))
		tw.finished.connect(func():
			if is_instance_valid(intro_music_player):
				intro_music_player.stop()
		)


func play_app_notification() -> void:
	var p := AudioStreamPlayer.new()
	p.stream = app_notif_stream
	p.volume_db = -1.5
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


func play_help_beep() -> void:
	var p := AudioStreamPlayer.new()
	p.stream = help_beep_stream
	p.volume_db = -8.5
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


func play_pickup_chime() -> void:
	var p := AudioStreamPlayer.new()
	p.stream = pickup_chime_stream
	p.volume_db = -3.0
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


func play_mission_passed() -> void:
	var p := AudioStreamPlayer.new()
	p.stream = mission_passed_stream
	p.volume_db = -1.5
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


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


func _build_app_notification() -> AudioStreamWAV:
	# Doble campana limpia de app de domicilios (La5 880 Hz -> Mi6 1318.5 Hz con armonico cristalino).
	var dur := 0.52
	var n := int(MIX_RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var val := 0.0
		if t >= 0.0 and t < 0.28:
			var atk1 := minf(t / 0.006, 1.0)
			var env1 := atk1 * exp(-t * 14.5)
			val += (sin(TAU * 880.0 * t) * 0.72 + sin(TAU * 1760.0 * t) * 0.20) * env1
		if t >= 0.11:
			var t2 := t - 0.11
			var atk2 := minf(t2 / 0.006, 1.0)
			var env2 := atk2 * exp(-t2 * 9.5)
			val += (sin(TAU * 1318.51 * t2) * 0.76 + sin(TAU * 2637.02 * t2) * 0.18) * env2
		samples[i] = clampf(val * 0.72, -1.0, 1.0)
	return _make_wav(samples, false)


func _build_help_beep() -> AudioStreamWAV:
	# Clic seco y sobrio estilo cuadro de ayuda de GTA San Andreas / GTA V.
	var dur := 0.075
	var n := int(MIX_RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var atk := minf(t / 0.004, 1.0)
		var f := 460.0 if t < 0.032 else 580.0
		samples[i] = clampf(sin(TAU * f * t) * atk * exp(-t * 36.0) * 0.55, -1.0, 1.0)
	return _make_wav(samples, false)


func _build_pickup_chime() -> AudioStreamWAV:
	# Confirmacion limpia al completar una entrega.
	var dur := 0.30
	var n := int(MIX_RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var v := 0.0
		if t < 0.14:
			v += sin(TAU * 587.33 * t) * minf(t / 0.006, 1.0) * exp(-t * 16.0) * 0.65
		if t >= 0.08:
			var t2 := t - 0.08
			v += (sin(TAU * 880.0 * t2) * 0.70 + sin(TAU * 1760.0 * t2) * 0.18) * minf(t2 / 0.006, 1.0) * exp(-t2 * 11.0) * 0.68
		samples[i] = clampf(v, -1.0, 1.0)
	return _make_wav(samples, false)


func _build_mission_passed() -> AudioStreamWAV:
	# Acorde grave-calido de cierre de mision estilo West Coast / GTA (Fa menor 9).
	var dur := 1.35
	var n := int(MIX_RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var notes: Array[float] = [174.61, 207.65, 261.63, 311.13, 392.00]
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var atk := minf(t / 0.04, 1.0)
		var env := atk * exp(-t * 2.1)
		var v := 0.0
		for k in range(notes.size()):
			var f: float = notes[k]
			var entry := clampf((t - float(k) * 0.045) / 0.03, 0.0, 1.0)
			v += (sin(TAU * f * t) * 0.70 + sin(TAU * f * 2.0 * t) * 0.22) * entry * 0.18
		samples[i] = clampf(tanh(v * env * 1.4), -1.0, 1.0)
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


func _build_intro_music() -> AudioStreamWAV:
	# Beat West-Coast G-Funk / pandillero en Fa menor (82 BPM, pesado y pausado, 4 compases en loop):
	# bajo funk grave + bombo 808 + caja seca + hi-hat + lead agudo con portamento estilo GTA SA.
	var bpm := 82.0
	var beat_dur := 60.0 / bpm
	var step_dur := beat_dur * 0.25 # semicorchea
	var total_steps := 64 # 4 compases
	var total_dur := step_dur * float(total_steps)
	var n := int(MIX_RATE * total_dur)
	var samples := PackedFloat32Array()
	samples.resize(n)

	# Bajo en Fa menor: F1(43.65), Ab1(51.91), Bb1(58.27), C2(65.41), Db2(69.30), Eb2(77.78), G1(49.00)
	var bass_pattern: Array[float] = [
		43.65, 0.0, 0.0, 43.65, 0.0, 0.0, 51.91, 0.0, 58.27, 0.0, 0.0, 51.91, 49.00, 0.0, 43.65, 0.0,
		69.30, 0.0, 0.0, 69.30, 0.0, 0.0, 65.41, 0.0, 58.27, 0.0, 0.0, 51.91, 58.27, 0.0, 65.41, 0.0,
		43.65, 0.0, 0.0, 43.65, 0.0, 0.0, 51.91, 0.0, 58.27, 0.0, 65.41, 0.0, 58.27, 0.0, 51.91, 0.0,
		58.27, 0.0, 0.0, 58.27, 0.0, 0.0, 65.41, 0.0, 49.00, 0.0, 0.0, 65.41, 58.27, 0.0, 51.91, 0.0,
	]
	# Lead G-Funk agudo con glide (F5=698.46, Eb5=622.25, Db5=554.37, C5=523.25, Bb4=466.16, Ab4=415.30)
	var lead_notes: Array[float] = [
		0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 698.46, 698.46, 622.25, 622.25, 523.25, 523.25, 466.16, 466.16,
		554.37, 554.37, 523.25, 523.25, 466.16, 466.16, 415.30, 415.30, 523.25, 523.25, 523.25, 0.0, 0.0, 0.0, 0.0, 0.0,
		0.0, 0.0, 0.0, 0.0, 698.46, 698.46, 783.99, 698.46, 622.25, 622.25, 523.25, 523.25, 466.16, 466.16, 415.30, 415.30,
		466.16, 466.16, 523.25, 523.25, 554.37, 554.37, 523.25, 466.16, 415.30, 415.30, 349.23, 349.23, 0.0, 0.0, 0.0, 0.0,
	]
	# Acordes electric piano (Fm7, Dbmaj7, Fm7, Bbm7/C7)
	var stab_chords: Array = [
		[174.61, 207.65, 261.63, 311.13],
		[138.59, 174.61, 207.65, 261.63],
		[174.61, 207.65, 261.63, 311.13],
		[116.54, 174.61, 207.65, 261.63],
	]

	var bass_phase := 0.0
	var bass_freq := 43.65
	var lead_phase := 0.0
	var lead_freq := 523.25
	var lead_env := 0.0
	var sn_lp := 0.0
	var hh_prev := 0.0

	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var step_f := t / step_dur
		var step := int(step_f) % total_steps
		var step_t := (step_f - floorf(step_f)) * step_dur
		var bar_step := step % 16
		var bar := step / 16

		# 1) Bombo 808 en pasos 0, 7, 10 (groove West Coast)
		var kick := 0.0
		if bar_step == 0 or bar_step == 7 or bar_step == 10:
			var kf := lerpf(135.0, 42.0, clampf(step_t / 0.08, 0.0, 1.0))
			kick = sin(TAU * kf * step_t) * exp(-step_t * 14.0) * 0.58

		# 2) Caja seca boom-bap en pasos 4 y 12
		var snare := 0.0
		if bar_step == 4 or bar_step == 12:
			var noise := randf_range(-1.0, 1.0)
			sn_lp = lerpf(sn_lp, noise, 0.45)
			var body := sin(TAU * 185.0 * step_t) * exp(-step_t * 28.0) * 0.35
			snare = (sn_lp * exp(-step_t * 20.0) * 0.48 + body)

		# 3) Hi-hat cerrado cada corchea (pasos pares) con acento
		var hh := 0.0
		if bar_step % 2 == 0:
			var raw := randf_range(-1.0, 1.0)
			var hp := raw - hh_prev
			hh_prev = raw
			var accent := 0.14 if (bar_step % 4 == 0) else 0.08
			hh = hp * exp(-step_t * 75.0) * accent

		# 4) Bajo funk con armonicos calidos
		var target_bf := bass_pattern[step]
		var bass := 0.0
		if target_bf > 0.0:
			bass_freq = lerpf(bass_freq, target_bf, 0.015)
			bass_phase += TAU * bass_freq / float(MIX_RATE)
			var b_env := minf(step_t / 0.012, 1.0) * exp(-step_t * 4.5)
			bass = (sin(bass_phase) * 0.65 + sin(bass_phase * 2.0) * 0.25 + sin(bass_phase * 3.0) * 0.10) * b_env * 0.42

		# 5) Stabs de piano electrico menor en paso 0 y 10 de cada compas
		var keys := 0.0
		if bar_step == 0 or bar_step == 10:
			var ch: Array = stab_chords[bar]
			var k_env := minf(step_t / 0.015, 1.0) * exp(-step_t * 6.5)
			for f_note in ch:
				keys += sin(TAU * float(f_note) * t) * 0.075
			keys *= k_env

		# 6) Sintetizador G-Funk agudo con portamento suave (vibra GTA San Andreas)
		var target_lf := lead_notes[step]
		if target_lf > 0.0:
			lead_freq = lerpf(lead_freq, target_lf, 0.0045)
			lead_env = lerpf(lead_env, 1.0, 0.008)
		else:
			lead_env = lerpf(lead_env, 0.0, 0.006)
		var vibrato := 1.0 + sin(TAU * 5.2 * t) * 0.005
		lead_phase += TAU * (lead_freq * vibrato) / float(MIX_RATE)
		var lead := (sin(lead_phase) * 0.72 + sin(lead_phase * 2.0) * 0.18) * lead_env * 0.18

		var mix := kick + snare + hh + bass + keys + lead
		samples[i] = clampf(tanh(mix * 1.15), -1.0, 1.0)
	return _make_wav(samples, true)
