class_name SynthAudio
extends RefCounted

## Efek suara sintetis.
## Perbaikan bug: AudioStreamWAV 8-bit di Godot memakai sampel SIGNED (-128..127).
## Versi lama menulis nilai unsigned (0..255) sehingga semua suara pecah/kasar.
## Suara juga di-cache: sebelumnya dibuat ulang setiap kali menembak.

static var _cache: Dictionary = {}


static func get_sfx(kind: String) -> AudioStreamWAV:
	if not _cache.has(kind):
		_cache[kind] = make_sfx(kind)
	return _cache[kind]


static func _s8(v: float) -> int:
	# float -1..1 -> byte two's complement
	return int(round(clampf(v, -1.0, 1.0) * 127.0)) & 0xFF


static func make_sfx(kind: String) -> AudioStreamWAV:
	var sample_rate: int = 22050
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_8_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	
	var data: PackedByteArray = PackedByteArray()
	var duration: float = 0.2
	var looping: bool = false
	
	match kind:
		"shoot":
			duration = 0.15
			var count: int = int(sample_rate * duration)
			data.resize(count)
			for i in range(count):
				var t: float = float(i) / count
				var env: float = (1.0 - t) * (1.0 - t)
				var freq: float = 300.0 * (1.0 - t * 0.8)
				var noise: float = (randf() * 2.0 - 1.0) * 0.7
				var sine: float = sin(float(i) * freq * TAU / sample_rate) * 0.3
				var s: float = (noise + sine) * env
				data[i] = _s8(s)
		"shotgun":
			duration = 0.25
			var count: int = int(sample_rate * duration)
			data.resize(count)
			for i in range(count):
				var t: float = float(i) / count
				var env: float = pow(1.0 - t, 1.5)
				var noise: float = (randf() * 2.0 - 1.0) * 0.9
				var s: float = noise * env
				data[i] = _s8(s)
		"knife":
			duration = 0.12
			var count: int = int(sample_rate * duration)
			data.resize(count)
			for i in range(count):
				var t: float = float(i) / count
				var env: float = sin(t * PI)
				var freq: float = 800.0 + (1.0 - t) * 600.0
				var noise: float = (randf() * 2.0 - 1.0) * 0.5
				var tone: float = sin(float(i) * freq * TAU / sample_rate) * 0.5
				var s: float = (tone + noise) * env
				data[i] = _s8(s)
		"push":
			duration = 0.22
			var count: int = int(sample_rate * duration)
			data.resize(count)
			for i in range(count):
				var t: float = float(i) / count
				var env: float = (1.0 - t)
				var freq: float = 180.0 * (1.0 - t * 0.5)
				var tone: float = sin(float(i) * freq * TAU / sample_rate)
				var s: float = tone * env
				data[i] = _s8(s)
		"parry":
			duration = 0.35
			var count: int = int(sample_rate * duration)
			data.resize(count)
			for i in range(count):
				var t: float = float(i) / count
				var env: float = (1.0 - t)
				var tone1: float = sin(float(i) * 880.0 * TAU / sample_rate) * 0.5
				var tone2: float = sin(float(i) * 1760.0 * TAU / sample_rate) * 0.5
				var s: float = (tone1 + tone2) * env
				data[i] = _s8(s)
		"explode":
			duration = 0.4
			var count: int = int(sample_rate * duration)
			data.resize(count)
			for i in range(count):
				var t: float = float(i) / count
				var env: float = pow(1.0 - t, 2.0)
				var noise: float = (randf() * 2.0 - 1.0)
				var s: float = noise * env
				data[i] = _s8(s)
		"dash":
			duration = 0.15
			var count: int = int(sample_rate * duration)
			data.resize(count)
			for i in range(count):
				var t: float = float(i) / count
				var env: float = (1.0 - t)
				var freq: float = 400.0 * (1.0 + t)
				var tone: float = (randf() * 0.5 + sin(float(i) * freq * TAU / sample_rate) * 0.5)
				var s: float = tone * env
				data[i] = _s8(s)
		"heal":
			duration = 0.2
			var count: int = int(sample_rate * duration)
			data.resize(count)
			for i in range(count):
				var t: float = float(i) / count
				var env: float = (1.0 - t)
				var freq: float = 440.0 + t * 440.0
				var tone: float = sin(float(i) * freq * TAU / sample_rate)
				var s: float = tone * env
				data[i] = _s8(s)
		"pickup":
			duration = 0.25
			var count: int = int(sample_rate * duration)
			data.resize(count)
			for i in range(count):
				var t: float = float(i) / count
				var env: float = (1.0 - t)
				var freq: float = 523.25 + t * 523.25
				var tone: float = sin(float(i) * freq * TAU / sample_rate)
				var s: float = tone * env
				data[i] = _s8(s)
		"hit":
			# klik pendek dan tajam saat peluru mengenai musuh
			duration = 0.06
			var count: int = int(sample_rate * duration)
			data.resize(count)
			for i in range(count):
				var t: float = float(i) / count
				var env: float = pow(1.0 - t, 3.0)
				var tone: float = sin(float(i) * 1400.0 * TAU / sample_rate)
				data[i] = _s8((tone * 0.7 + (randf() * 2.0 - 1.0) * 0.3) * env)
		"kill":
			# hantaman berat + desis api
			duration = 0.32
			var count: int = int(sample_rate * duration)
			data.resize(count)
			for i in range(count):
				var t: float = float(i) / count
				var env: float = pow(1.0 - t, 2.2)
				var freq: float = 140.0 * (1.0 - t * 0.6)
				var tone: float = sin(float(i) * freq * TAU / sample_rate)
				var noise: float = (randf() * 2.0 - 1.0) * (0.3 + t * 0.4)
				data[i] = _s8((tone * 0.8 + noise) * env)
		"slash":
			duration = 0.14
			var count: int = int(sample_rate * duration)
			data.resize(count)
			var prev: float = 0.0
			for i in range(count):
				var t: float = float(i) / count
				var env: float = sin(t * PI) * (1.0 - t * 0.5)
				var noise: float = randf() * 2.0 - 1.0
				prev = lerpf(prev, noise, 0.25 + t * 0.6)   # noise yang "menyapu" naik
				data[i] = _s8(prev * env * 1.2)
		"hurt":
			duration = 0.18
			var count: int = int(sample_rate * duration)
			data.resize(count)
			for i in range(count):
				var t: float = float(i) / count
				var env: float = pow(1.0 - t, 1.6)
				var freq: float = 220.0 * (1.0 - t * 0.5)
				var sq: float = 1.0 if sin(float(i) * freq * TAU / sample_rate) > 0.0 else -1.0
				data[i] = _s8((sq * 0.45 + (randf() * 2.0 - 1.0) * 0.35) * env)
		"charge":
			# sapuan nada naik + desis yang makin rapat (1 detik, pas dengan CHARGE_TIME)
			duration = 1.0
			var count: int = int(sample_rate * duration)
			data.resize(count)
			var phase: float = 0.0
			for i in range(count):
				var t: float = float(i) / count
				var freq: float = 120.0 + t * t * 900.0
				phase += freq * TAU / sample_rate
				var env: float = 0.25 + t * 0.75
				var tone: float = sin(phase) * 0.6 + sin(phase * 2.01) * 0.25
				var noise: float = (randf() * 2.0 - 1.0) * 0.15 * t
				data[i] = _s8((tone + noise) * env * 0.8)
		"beam":
			# dengung energi kasar yang di-loop selama laser aktif
			duration = 0.5
			looping = true
			var count: int = int(sample_rate * duration)
			data.resize(count)
			var lp: float = 0.0
			for i in range(count):
				var tt: float = float(i) / sample_rate
				# frekuensi kelipatan 2 Hz supaya sambungan loop mulus
				var hum: float = sin(tt * 110.0 * TAU) * 0.45 + sin(tt * 220.0 * TAU) * 0.2
				var buzz: float = 0.25 if sin(tt * 56.0 * TAU) > 0.0 else -0.25
				lp = lerpf(lp, randf() * 2.0 - 1.0, 0.3)
				data[i] = _s8(hum + buzz * 0.6 + lp * 0.35)
		"deny":
			duration = 0.16
			var count: int = int(sample_rate * duration)
			data.resize(count)
			for i in range(count):
				var t: float = float(i) / count
				var env: float = 1.0 - t
				var sq: float = 1.0 if sin(float(i) * 140.0 * TAU / sample_rate) > 0.0 else -1.0
				data[i] = _s8(sq * 0.5 * env)
		"siren":
			# sirene peringatan dua nada, di-loop selama nuklir jatuh
			duration = 0.8
			looping = true
			var count: int = int(sample_rate * duration)
			data.resize(count)
			var ph: float = 0.0
			for i in range(count):
				var t: float = float(i) / count
				var freq: float = 520.0 if t < 0.5 else 390.0
				ph += freq * TAU / sample_rate
				var sq: float = 1.0 if sin(ph) > 0.0 else -1.0
				data[i] = _s8(sq * 0.35 + sin(ph) * 0.25)
		"ready":
			duration = 0.35
			var count: int = int(sample_rate * duration)
			data.resize(count)
			for i in range(count):
				var t: float = float(i) / count
				var env: float = 1.0 - t
				var freq: float = 660.0 if t < 0.4 else 990.0
				data[i] = _s8(sin(float(i) * freq * TAU / sample_rate) * 0.6 * env)
		_:
			duration = 0.1
			var count: int = int(sample_rate * duration)
			data.resize(count)
			for i in range(count):
				data[i] = 0

	wav.data = data
	if looping:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = data.size()
	return wav
