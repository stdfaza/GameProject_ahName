class_name HyperBeam
extends UltimateBase

## HYPER BEAM (ultimate MARKSMAN): laser energi besar
## (inspirasi ultimate Gord & Kamehameha).
##
## FSM skill:  IDLE -> CHARGING (1 dtk) -> FIRING (3 dtk) -> ENDING (0,4 dtk) -> IDLE
##   CHARGING : partikel energi tersedot ke bola cahaya di depan tangan, bola membesar.
##   FIRING   : kilatan layar, beam menembus musuh dan berhenti di pilar/lantai.
##              Damage diberikan per TICK (0,1 dtk), sehingga tiap musuh paling
##              banyak kena 10 kali per detik, tidak berulang dalam satu frame.
##   ENDING   : beam menipis, bola energi runtuh, uap energi keluar.
##
## Hit detection: beam dianggap silinder (segmen + radius). Jarak terdekat antara
## segmen beam dan sumbu kapsul collider musuh dihitung dengan
## Geometry3D.get_closest_points_between_segments (akurat untuk musuh besar/kecil).
##
## Visual dibuat dari mesh low-poly (8 sisi) + tekstur piksel bergerak + partikel
## kotak, supaya tetap senada dengan gaya pixel art game.

enum Phase { IDLE, CHARGING, FIRING, ENDING }

const CHARGE_TIME: float = 1.0
const FIRE_TIME: float = 3.0
const END_TIME: float = 0.4
const TICK_INTERVAL: float = 0.1
const DAMAGE_PER_TICK: float = 22.0      # 220 DPS per musuh, dikali style multiplier
const HIT_RADIUS: float = 1.0          # sama dengan radius visual lapisan luar
const VISUAL_RADIUS: float = 1.0
const NOZZLE_LEN: float = 2.5          # corong yang melebar dari tangan sebelum beam penuh
const MAX_LENGTH: float = 70.0
const AIM_FOLLOW: float = 8.0            # beam mengikuti bidikan dengan sedikit "berat"

const COL_CORE := Color(0.95, 1.0, 1.0)
const COL_ENERGY := Color(0.35, 0.9, 1.0)
const COL_DEEP := Color(0.1, 0.35, 0.9)

var phase: Phase = Phase.IDLE
var phase_t: float = 0.0
var tick_t: float = 0.0
var aim_dir: Vector3 = Vector3.FORWARD
var origin: Vector3 = Vector3.ZERO
var beam_end: Vector3 = Vector3.ZERO
var beam_len: float = 10.0
var hit_normal: Vector3 = Vector3.UP
var hit_world: bool = false
var kills: int = 0
var ring_offsets: Array[float] = []

# visual
var sphere_core: MeshInstance3D
var sphere_glow: MeshInstance3D
var charge_rings: Array[MeshInstance3D] = []
var gather: CPUParticles3D
var beam_pivot: Node3D
var beam_core: MeshInstance3D
var beam_mid: MeshInstance3D
var beam_outer: MeshInstance3D
var nozzle_core: MeshInstance3D
var nozzle_mid: MeshInstance3D
var nozzle_outer: MeshInstance3D
var outer_mat: StandardMaterial3D
var mid_mat: StandardMaterial3D
var travel_rings: Array[MeshInstance3D] = []
var beam_particles: CPUParticles3D
var impact: MeshInstance3D
var origin_light: OmniLight3D
var impact_light: OmniLight3D
var sfx_charge: AudioStreamPlayer
var sfx_beam: AudioStreamPlayer


func _ready() -> void:
	super()
	_build_visuals()
	_set_all_visible(false)


# =====================================================================
# API
# =====================================================================

func is_active() -> bool:
	return phase != Phase.IDLE


func blocks_actions() -> bool:  # override
	## Menembak, pisau, parry, dan ganti senjata dikunci selama skill.
	return phase == Phase.CHARGING or phase == Phase.FIRING


func move_mult() -> float:
	## Pemain tetap bisa bergerak, hanya melambat (tidak mengunci kontrol).
	match phase:
		Phase.CHARGING:
			return 0.6
		Phase.FIRING:
			return 0.45
	return 1.0


func net_visual() -> int:
	return 4 if phase == Phase.CHARGING else 1


func get_progress() -> float:
	## 0..1 sisa durasi tembakan (untuk skill bar).
	match phase:
		Phase.CHARGING:
			return 1.0
		Phase.FIRING:
			return 1.0 - phase_t / FIRE_TIME
	return 0.0


func start() -> void:
	if phase != Phase.IDLE:
		return
	super()
	kills = 0
	aim_dir = _cam_forward()
	_enter(Phase.CHARGING)


func cancel() -> void:
	if phase == Phase.IDLE:
		return
	if player and player.viewmodel and (phase == Phase.CHARGING or phase == Phase.FIRING):
		player.viewmodel.ult_hold(false)
	_set_all_visible(false)
	sfx_charge.stop()
	sfx_beam.stop()
	phase = Phase.IDLE
	finish(false)


# =====================================================================
# FSM
# =====================================================================

func _enter(p: Phase) -> void:
	phase = p
	phase_t = 0.0
	match p:
		Phase.CHARGING:
			sphere_core.visible = true
			sphere_glow.visible = true
			for r in charge_rings:
				r.visible = true
			gather.emitting = true
			origin_light.visible = true
			sfx_charge.play()
			if player.viewmodel:
				player.viewmodel.ult_hold(true)
		Phase.FIRING:
			gather.emitting = false
			for r in charge_rings:
				r.visible = false
			beam_pivot.visible = true
			beam_particles.emitting = true
			impact_light.visible = true
			tick_t = 0.0                     # tick pertama langsung di frame tembak
			sfx_charge.stop()
			sfx_beam.play()
			player.play_fx("explode", -2.0)
			player.combat_hud.screen_flash(Color(0.75, 1.0, 1.0), 0.7)
			player.add_shake(0.5)
			player.fov_kick = 12.0
			player.add_view_punch(Vector3(0.05, 0.0, 0.0))
			var game := get_tree().current_scene
			if game and game.has_method("hitstop"):
				game.hitstop(0.06, 0.15)     # "tahan napas" sepersekian detik sebelum beam lepas
		Phase.ENDING:
			beam_particles.emitting = false
			sfx_beam.stop()
			player.play_fx("push", -2.0)
			Fx.burst(get_parent(), origin, COL_ENERGY, 22, 7.0, 0.14, 0.6, 3.0, Vector3.UP, 180.0, COL_DEEP)
			if player.viewmodel:
				player.viewmodel.ult_hold(false)
			if kills >= 3:
				player.add_style("HYPER MASSACRE x%d" % kills, 40.0 + kills * 10.0)


func _process(delta: float) -> void:
	if phase == Phase.IDLE:
		return
	if not game_active():
		cancel()
		return

	phase_t += delta
	_update_origin(delta)

	match phase:
		Phase.CHARGING:
			_update_charging()
			if phase_t >= CHARGE_TIME:
				_enter(Phase.FIRING)
		Phase.FIRING:
			_update_beam(delta, 1.0)
			tick_t -= delta
			if tick_t <= 0.0:
				tick_t += TICK_INTERVAL
				_damage_tick()
			player.add_shake(0.12)
			if phase_t >= FIRE_TIME:
				_enter(Phase.ENDING)
		Phase.ENDING:
			var k := 1.0 - phase_t / END_TIME
			_update_beam(delta, maxf(k, 0.0))
			sphere_core.scale = Vector3.ONE * 0.27 * maxf(k, 0.0)
			sphere_glow.scale = Vector3.ONE * 0.48 * maxf(k, 0.0)
			origin_light.light_energy = 5.0 * maxf(k, 0.0)
			if phase_t >= END_TIME:
				_set_all_visible(false)
				phase = Phase.IDLE
				finish(false)


func _cam_forward() -> Vector3:
	return -camera.global_transform.basis.z


func _update_origin(delta: float) -> void:
	var b := camera.global_transform.basis
	var fwd := -b.z
	# bola energi melayang di depan tangan, sedikit di bawah crosshair
	origin = camera.global_position + fwd * 1.15 - b.y * 0.28
	if phase == Phase.CHARGING:
		aim_dir = fwd
	else:
		aim_dir = aim_dir.slerp(fwd, 1.0 - exp(-AIM_FOLLOW * delta)).normalized()
	global_position = origin


func _update_charging() -> void:
	var k := clampf(phase_t / CHARGE_TIME, 0.0, 1.0)
	var e := pow(k, 0.7)
	var jitter := 1.0 + 0.08 * sin(phase_t * 70.0)
	sphere_core.global_position = origin
	sphere_glow.global_position = origin
	sphere_core.scale = Vector3.ONE * lerpf(0.03, 0.26, e) * jitter
	sphere_glow.scale = Vector3.ONE * lerpf(0.08, 0.5, e) * (2.0 - jitter)
	gather.global_position = origin
	for i in range(charge_rings.size()):
		var r := charge_rings[i]
		# cincin menyusut ke arah bola, makin cepat menjelang tembak
		var s := lerpf(1.6, 0.3, fmod(k * (1.5 + i) + i * 0.33, 1.0))
		r.global_position = origin
		r.look_at(origin + aim_dir, _safe_up(aim_dir))
		r.rotate_object_local(Vector3.RIGHT, PI * 0.5)
		r.rotate_object_local(Vector3.UP, phase_t * (6.0 + i * 3.0))
		r.scale = Vector3.ONE * s
	origin_light.global_position = origin
	origin_light.light_energy = 1.0 + 4.0 * k
	player.add_shake(0.04 + 0.14 * k)
	player.fov_kick = lerpf(player.fov_kick, -5.0 * k, 0.2)   # sedikit "menahan napas"
	if player.viewmodel:
		player.viewmodel.ult_charge_level(k)


func _update_beam(delta: float, width: float) -> void:
	# --- panjang beam: berhenti di dunia (pilar/lantai), menembus musuh ---
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(origin, origin + aim_dir * MAX_LENGTH, 1)
	q.exclude = [player.get_rid()]
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		beam_end = origin + aim_dir * MAX_LENGTH
		hit_world = false
		hit_normal = -aim_dir
	else:
		beam_end = hit.position
		hit_world = true
		hit_normal = hit.normal
	beam_len = maxf(0.5, origin.distance_to(beam_end))

	# --- lebar: meledak sedikit berlebih di awal lalu stabil, berdenyut bertingkat ---
	var w := width
	if phase == Phase.FIRING:
		if phase_t < 0.12:
			w = lerpf(0.2, 1.25, phase_t / 0.12)
		elif phase_t < 0.3:
			w = lerpf(1.25, 1.0, (phase_t - 0.12) / 0.18)
		w *= 1.0 + 0.07 * floorf(sin(phase_t * 55.0) * 2.0) / 2.0
		# beam menipis di 0,4 detik terakhir sebagai tanda energi hampir habis
		w *= clampf((FIRE_TIME - phase_t) / 0.4, 0.55, 1.0)

	beam_pivot.global_position = origin
	beam_pivot.look_at(origin + aim_dir, _safe_up(aim_dir))
	_place_layer(nozzle_core, beam_core, VISUAL_RADIUS * 0.32 * w)
	_place_layer(nozzle_mid, beam_mid, VISUAL_RADIUS * 0.62 * w)
	_place_layer(nozzle_outer, beam_outer, VISUAL_RADIUS * 1.0 * w)
	outer_mat.uv1_scale = Vector3(1.0, beam_len / 3.0, 1.0)
	outer_mat.uv1_offset.y -= delta * 7.0
	mid_mat.uv1_scale = Vector3(1.0, beam_len / 2.0, 1.0)
	mid_mat.uv1_offset.y -= delta * 11.0

	# cincin energi yang meluncur sepanjang beam (ciri khas Kamehameha)
	for i in range(travel_rings.size()):
		ring_offsets[i] = fmod(ring_offsets[i] + delta * 38.0, maxf(beam_len, 1.0))
		var r := travel_rings[i]
		r.position = Vector3(0, 0, -ring_offsets[i])
		var cone := lerpf(0.3, 1.0, clampf(ring_offsets[i] / NOZZLE_LEN, 0.0, 1.0))
		r.scale = Vector3.ONE * (1.25 + 0.25 * sin(phase_t * 20.0 + i)) * w * cone

	beam_particles.position = Vector3(0, 0, -beam_len * 0.5)
	beam_particles.emission_box_extents = Vector3(0.7 * w, 0.7 * w, beam_len * 0.5)

	sphere_core.global_position = origin
	sphere_glow.global_position = origin
	if phase == Phase.FIRING:
		sphere_core.scale = Vector3.ONE * (0.27 + 0.03 * sin(phase_t * 60.0))
		sphere_glow.scale = Vector3.ONE * (0.48 + 0.06 * sin(phase_t * 33.0))
		origin_light.light_energy = 5.0
	origin_light.global_position = origin

	impact.global_position = beam_end
	impact.visible = hit_world and w > 0.05
	impact.scale = Vector3.ONE * (0.8 + 0.3 * randf()) * w
	impact_light.global_position = beam_end + hit_normal * 0.6
	impact_light.light_energy = 6.0 * w if hit_world else 0.0


func _place_layer(nozzle: MeshInstance3D, body: MeshInstance3D, radius: float) -> void:
	# corong: dari tangan (z=0) sepanjang NOZZLE_LEN, lalu badan silinder sampai ujung
	var n_len := minf(NOZZLE_LEN, beam_len)
	nozzle.position = Vector3(0, 0, -n_len * 0.5)
	nozzle.scale = Vector3(radius, n_len, radius)
	var b_len := beam_len - n_len
	body.visible = b_len > 0.05
	body.position = Vector3(0, 0, -n_len - b_len * 0.5)
	body.scale = Vector3(radius, maxf(b_len, 0.01), radius)


func _damage_tick() -> void:
	var dmg: float = DAMAGE_PER_TICK * player.get_damage_mult()
	var any_hit := false
	for en in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(en) or ("hp" in en and en.hp <= 0.0):
			continue
		var cap := enemy_capsule(en)
		var pts := Geometry3D.get_closest_points_between_segments(origin, beam_end, cap[0], cap[1])
		if pts[0].distance_to(pts[1]) > HIT_RADIUS + float(cap[2]):
			continue
		any_hit = true
		var hit_pos: Vector3 = pts[1]
		en.take_damage(dmg, hit_pos, aim_dir * 1.5, false)
		Fx.burst(get_parent(), hit_pos, COL_CORE, 4, 8.0, 0.1, 0.25, -6.0, -aim_dir, 70.0, COL_ENERGY)
		if "hp" in en and en.hp <= 0.0:
			_on_laser_kill(en, hit_pos)

	# beam juga menghapus bola api musuh yang dilaluinya
	for fb in get_tree().get_nodes_in_group("fireballs"):
		if "is_parried" in fb and fb.is_parried:
			continue
		var cp := Geometry3D.get_closest_point_to_segment(fb.global_position, origin, beam_end)
		if cp.distance_to(fb.global_position) <= HIT_RADIUS + 0.3:
			Fx.burst(get_parent(), fb.global_position, Color(1.0, 0.8, 0.4), 6, 6.0, 0.1, 0.3)
			if fb.has_method("net_destroy"):
				fb.net_destroy()
			else:
				fb.queue_free()

	if hit_world:
		Fx.burst(get_parent(), beam_end, COL_CORE, 6, 11.0, 0.12, 0.35, -14.0, hit_normal, 65.0, COL_ENERGY)
	if any_hit:
		player.combat_hud.hitmarker(false)


func _on_laser_kill(en: Node3D, pos: Vector3) -> void:
	kills += 1
	# musuh "menguap": ledakan energi putih-cyan di atas animasi kematian biasa
	var big := 2.0 if ("is_boss" in en and en.is_boss) else 1.0
	Fx.burst(get_parent(), pos, COL_CORE, int(22 * big), 15.0 * big, 0.16 * big, 0.55, -4.0, Vector3.UP, 180.0, COL_ENERGY)
	Fx.burst(get_parent(), pos, COL_ENERGY, int(14 * big), 6.0, 0.24 * big, 0.9, 6.0, Vector3.UP, 60.0, COL_DEEP)
	Fx.light_flash(get_parent(), pos, COL_ENERGY, 6.0, 9.0, 0.3)
	player.add_style("VAPORIZED", 30.0)
	player.combat_hud.hitmarker(true)


func _safe_up(dir: Vector3) -> Vector3:
	return Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.BACK


func _set_all_visible(v: bool) -> void:
	sphere_core.visible = v
	sphere_glow.visible = v
	for r in charge_rings:
		r.visible = v
	beam_pivot.visible = v
	impact.visible = v
	origin_light.visible = v
	impact_light.visible = v
	gather.emitting = false
	beam_particles.emitting = false


# =====================================================================
# PEMBANGUNAN VISUAL (sekali di _ready, dipakai ulang tiap aktivasi)
# =====================================================================

func _unshaded(col: Color, additive: bool = false, tex: Texture2D = null) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	if additive:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	if tex:
		m.albedo_texture = tex
	return m


func _pixel_energy_texture(w: int, h: int, seed_val: int) -> ImageTexture:
	## Tekstur piksel kecil untuk aliran energi (digulir sepanjang beam).
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		var band := 0.55 + 0.45 * sin(float(y) / h * TAU * 3.0)
		for x in range(w):
			var v := clampf(band * rng.randf_range(0.5, 1.0), 0.0, 1.0)
			v = floorf(v * 4.0) / 4.0          # 4 tingkat warna saja (kesan pixel art)
			img.set_pixel(x, y, Color(v, v, v, v))
	return ImageTexture.create_from_image(img)


func _mesh_instance(mesh: Mesh, mat: Material, parent: Node) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _cylinder_mesh(near_radius: float = 1.0) -> CylinderMesh:
	# near_radius < 1 = corong. Sisi atas mesh (+Y) menjadi ujung dekat tangan
	# setelah diputar 90 derajat. Tanpa corong, beam radius 1 m di jarak 1,15 m
	# akan menutupi separuh layar.
	var cm := CylinderMesh.new()
	cm.top_radius = near_radius
	cm.bottom_radius = 1.0
	cm.height = 1.0
	cm.radial_segments = 8            # sisi sedikit = tampilan kotak-kotak, low-poly
	cm.rings = 1
	return cm


func _build_visuals() -> void:
	# --- bola energi ---
	var sph := SphereMesh.new()
	sph.radius = 1.0
	sph.height = 2.0
	sph.radial_segments = 10
	sph.rings = 6
	sphere_core = _mesh_instance(sph, _unshaded(COL_CORE), self)
	sphere_core.top_level = true
	sphere_glow = _mesh_instance(sph, _unshaded(Color(0.3, 0.8, 1.0, 0.55), true), self)
	sphere_glow.top_level = true

	# --- cincin pengisian ---
	var tor := TorusMesh.new()
	tor.inner_radius = 0.9
	tor.outer_radius = 1.0
	tor.rings = 16
	tor.ring_segments = 4
	for i in range(2):
		var r := _mesh_instance(tor, _unshaded(Color(0.5, 0.95, 1.0, 0.8), true), self)
		r.top_level = true
		charge_rings.append(r)

	# --- partikel energi tersedot ---
	gather = CPUParticles3D.new()
	gather.top_level = true
	gather.mesh = Fx.quad()
	gather.amount = 40
	gather.lifetime = 0.45
	gather.local_coords = true
	gather.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	gather.emission_sphere_radius = 2.4
	gather.gravity = Vector3.ZERO
	gather.initial_velocity_min = 0.0
	gather.initial_velocity_max = 0.5
	gather.radial_accel_min = -32.0      # negatif = tertarik ke pusat bola
	gather.radial_accel_max = -26.0
	gather.scale_amount_min = 0.06
	gather.scale_amount_max = 0.12
	var gg := Gradient.new()
	gg.set_color(0, Color(0.2, 0.6, 1.0))
	gg.set_color(1, COL_CORE)
	gather.color_ramp = gg
	gather.emitting = false
	add_child(gather)

	# --- beam ---
	beam_pivot = Node3D.new()
	beam_pivot.top_level = true
	add_child(beam_pivot)
	var cyl := _cylinder_mesh()
	outer_mat = _unshaded(Color(0.25, 0.75, 1.0, 0.55), true, _pixel_energy_texture(8, 32, 7))
	mid_mat = _unshaded(Color(0.55, 0.95, 1.0, 0.9), true, _pixel_energy_texture(8, 32, 21))
	var cone := _cylinder_mesh(0.3)
	var core_mat := _unshaded(COL_CORE)
	beam_outer = _mesh_instance(cyl, outer_mat, beam_pivot)
	beam_mid = _mesh_instance(cyl, mid_mat, beam_pivot)
	beam_core = _mesh_instance(cyl, core_mat, beam_pivot)
	nozzle_outer = _mesh_instance(cone, outer_mat, beam_pivot)
	nozzle_mid = _mesh_instance(cone, mid_mat, beam_pivot)
	nozzle_core = _mesh_instance(cone, core_mat, beam_pivot)
	for mi in [beam_outer, beam_mid, beam_core, nozzle_outer, nozzle_mid, nozzle_core]:
		mi.rotation_degrees = Vector3(90, 0, 0)   # sumbu silinder (Y) -> sepanjang -Z

	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.85
	ring_mesh.outer_radius = 1.0
	ring_mesh.rings = 12
	ring_mesh.ring_segments = 4
	var ring_mat := _unshaded(Color(0.6, 1.0, 1.0, 0.7), true)
	for i in range(5):
		var r := _mesh_instance(ring_mesh, ring_mat, beam_pivot)
		r.rotation_degrees = Vector3(90, 0, 0)
		travel_rings.append(r)
		ring_offsets.append(i * 6.0)

	beam_particles = CPUParticles3D.new()
	beam_particles.mesh = Fx.quad()
	beam_particles.amount = 56
	beam_particles.lifetime = 0.35
	beam_particles.local_coords = false
	beam_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	beam_particles.emission_box_extents = Vector3(0.7, 0.7, 5.0)
	beam_particles.direction = Vector3(0, 1, 0)
	beam_particles.spread = 180.0
	beam_particles.initial_velocity_min = 2.0
	beam_particles.initial_velocity_max = 6.0
	beam_particles.gravity = Vector3.ZERO
	beam_particles.scale_amount_min = 0.08
	beam_particles.scale_amount_max = 0.16
	var bg := Gradient.new()
	bg.set_color(0, COL_CORE)
	bg.set_color(1, COL_DEEP)
	beam_particles.color_ramp = bg
	beam_particles.emitting = false
	beam_pivot.add_child(beam_particles)

	# --- titik tumbukan ---
	impact = _mesh_instance(sph, _unshaded(Color(0.7, 1.0, 1.0, 0.85), true), self)
	impact.top_level = true

	# --- cahaya ---
	origin_light = OmniLight3D.new()
	origin_light.light_color = COL_ENERGY
	origin_light.omni_range = 9.0
	origin_light.shadow_enabled = false
	origin_light.top_level = true
	add_child(origin_light)
	impact_light = OmniLight3D.new()
	impact_light.light_color = COL_ENERGY
	impact_light.omni_range = 10.0
	impact_light.shadow_enabled = false
	impact_light.top_level = true
	add_child(impact_light)

	# --- audio ---
	sfx_charge = AudioStreamPlayer.new()
	sfx_charge.stream = SynthAudio.get_sfx("charge")
	add_child(sfx_charge)
	sfx_beam = AudioStreamPlayer.new()
	sfx_beam.stream = SynthAudio.get_sfx("beam")
	sfx_beam.volume_db = -3.0
	add_child(sfx_beam)
