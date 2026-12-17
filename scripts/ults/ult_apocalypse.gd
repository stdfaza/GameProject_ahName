class_name Apocalypse
extends UltimateBase

## APOCALYPSE (ultimate MAGE)
## FSM: TARGETING -> WARNING (2,4 dtk) -> IMPACT -> BURN (4 dtk) -> selesai
##   TARGETING : lingkaran merah radius 10 m mengikuti titik yang dibidik crosshair
##               di lantai. Klik kiri / Q = jatuhkan, klik kanan = batal (energi
##               dikembalikan). Otomatis dijatuhkan setelah 6 dtk.
##   WARNING   : lingkaran terkunci & berkedip, layar menggelap, sirene,
##               nuklir terlihat jatuh dari langit (makin cepat). Musuh masih
##               punya waktu untuk bergerak keluar lingkaran.
##   IMPACT    : ledakan. Damage dengan falloff jarak: pusat 500, tepi 150.
##               Musuh terpental keluar. Bola api, 2 gelombang kejut, api, asap, puing.
##   BURN      : sisa api di area (70% radius), 10 damage per 0,5 dtk.
## Pemain tidak terkena ledakannya sendiri. Hanya fase TARGETING yang mengunci
## senjata (klik kiri dipakai untuk memilih titik).

enum Phase { IDLE, TARGETING, WARNING, BURN }

const MAX_TARGET_TIME: float = 6.0
const TARGET_RANGE: float = 65.0
const WARNING_TIME: float = 2.4
const BURN_TIME: float = 4.0
const RADIUS: float = 10.0
const DMG_CENTER: float = 500.0
const DMG_EDGE: float = 150.0
const BURN_RADIUS_RATIO: float = 0.7
const BURN_TICK: float = 0.5
const BURN_DAMAGE: float = 10.0
const ARENA_LIMIT: float = 78.0
const MISSILE_HEIGHT: float = 70.0

const COL_TARGET := Color(1.0, 0.12, 0.08)
const COL_FIRE := Color(1.0, 0.55, 0.1)
const COL_HOT := Color(1.0, 0.92, 0.6)

var phase: Phase = Phase.IDLE
var phase_t: float = 0.0
var burn_t: float = 0.0
var target: Vector3 = Vector3.ZERO
var missile_start: Vector3 = Vector3.ZERO

var ring: MeshInstance3D
var ring_inner: MeshInstance3D
var ring_mat: StandardMaterial3D
var disc: MeshInstance3D
var disc_mat: StandardMaterial3D
var cross_bars: Array[MeshInstance3D] = []
var missile: Node3D
var missile_trail: CPUParticles3D
var missile_light: OmniLight3D
var fireball_mesh: MeshInstance3D
var fireball_mat: StandardMaterial3D
var scorch: MeshInstance3D
var scorch_mat: StandardMaterial3D
var burn_fire: CPUParticles3D
var burn_light: OmniLight3D
var sfx_siren: AudioStreamPlayer
var fireball_t: float = -1.0


func _ready() -> void:
	super()
	ring_mat = unshaded(Color(1.0, 0.12, 0.08, 0.9), true)
	ring = ground_ring(RADIUS, 0.35, ring_mat)
	ring_inner = ground_ring(RADIUS * 0.35, 0.15, ring_mat)
	var dm := CylinderMesh.new()
	dm.top_radius = RADIUS
	dm.bottom_radius = RADIUS
	dm.height = 0.02
	dm.radial_segments = 32
	disc_mat = unshaded(Color(0.6, 0.02, 0.0, 0.18))
	disc = mesh_instance(dm, disc_mat)
	disc.top_level = true
	var bar := BoxMesh.new()
	bar.size = Vector3(RADIUS * 0.5, 0.03, 0.18)
	for i in range(4):
		var b := mesh_instance(bar, ring_mat)
		b.top_level = true
		cross_bars.append(b)

	# --- nuklir: badan, sirip, hulu ledak bercahaya ---
	missile = Node3D.new()
	missile.top_level = true
	add_child(missile)
	var body := CylinderMesh.new()
	body.top_radius = 0.45
	body.bottom_radius = 0.55
	body.height = 3.2
	body.radial_segments = 8
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.18, 0.16, 0.16)
	metal.emission_enabled = true
	metal.emission = Color(0.4, 0.1, 0.02)
	metal.emission_energy_multiplier = 0.6
	var m_body := mesh_instance(body, metal, missile)
	m_body.rotation_degrees = Vector3(90, 0, 0)
	var tip := CylinderMesh.new()
	tip.top_radius = 0.0
	tip.bottom_radius = 0.45
	tip.height = 1.2
	tip.radial_segments = 8
	var m_tip := mesh_instance(tip, unshaded(COL_HOT), missile)
	m_tip.rotation_degrees = Vector3(-90, 0, 0)
	m_tip.position = Vector3(0, 0, -2.2)
	var fin := BoxMesh.new()
	fin.size = Vector3(1.6, 0.08, 0.7)
	for a in [0.0, 90.0]:
		var f := mesh_instance(fin, metal, missile)
		f.position = Vector3(0, 0, 1.3)
		f.rotation_degrees = Vector3(0, 0, a)
	missile_trail = CPUParticles3D.new()
	missile_trail.mesh = Fx.quad()
	missile_trail.amount = 60
	missile_trail.lifetime = 0.7
	missile_trail.local_coords = false
	missile_trail.position = Vector3(0, 0, 1.8)
	missile_trail.direction = Vector3(0, 0, 1)
	missile_trail.spread = 18.0
	missile_trail.initial_velocity_min = 3.0
	missile_trail.initial_velocity_max = 7.0
	missile_trail.gravity = Vector3(0, 1.5, 0)
	missile_trail.scale_amount_min = 0.25
	missile_trail.scale_amount_max = 0.5
	missile_trail.scale_amount_curve = _shrink()
	var tg := Gradient.new()
	tg.set_color(0, COL_HOT)
	tg.add_point(0.35, COL_FIRE)
	tg.set_color(tg.get_point_count() - 1, Color(0.15, 0.12, 0.12))
	missile_trail.color_ramp = tg
	missile_trail.emitting = false
	missile.add_child(missile_trail)
	missile_light = OmniLight3D.new()
	missile_light.light_color = COL_FIRE
	missile_light.light_energy = 4.0
	missile_light.omni_range = 14.0
	missile_light.shadow_enabled = false
	missile.add_child(missile_light)

	# --- bola ledakan ---
	var sph := SphereMesh.new()
	sph.radius = 1.0
	sph.height = 2.0
	sph.radial_segments = 12
	sph.rings = 7
	fireball_mat = unshaded(Color(1.0, 0.6, 0.15, 1.0), true)
	fireball_mesh = mesh_instance(sph, fireball_mat)
	fireball_mesh.top_level = true

	# --- area terbakar ---
	var sm := CylinderMesh.new()
	sm.top_radius = RADIUS * 0.85
	sm.bottom_radius = RADIUS * 0.85
	sm.height = 0.02
	sm.radial_segments = 24
	scorch_mat = unshaded(Color(0.12, 0.03, 0.02, 0.75))
	scorch = mesh_instance(sm, scorch_mat)
	scorch.top_level = true
	burn_fire = CPUParticles3D.new()
	burn_fire.top_level = true
	burn_fire.mesh = Fx.quad()
	burn_fire.amount = 70
	burn_fire.lifetime = 0.9
	burn_fire.local_coords = false
	burn_fire.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	burn_fire.emission_box_extents = Vector3(RADIUS * BURN_RADIUS_RATIO, 0.1, RADIUS * BURN_RADIUS_RATIO)
	burn_fire.direction = Vector3.UP
	burn_fire.spread = 15.0
	burn_fire.initial_velocity_min = 1.5
	burn_fire.initial_velocity_max = 4.5
	burn_fire.gravity = Vector3(0, 2.0, 0)
	burn_fire.scale_amount_min = 0.2
	burn_fire.scale_amount_max = 0.45
	burn_fire.scale_amount_curve = _shrink()
	var bg := Gradient.new()
	bg.set_color(0, COL_HOT)
	bg.add_point(0.4, COL_FIRE)
	bg.set_color(bg.get_point_count() - 1, Color(0.25, 0.05, 0.02))
	burn_fire.color_ramp = bg
	burn_fire.emitting = false
	add_child(burn_fire)
	burn_light = OmniLight3D.new()
	burn_light.top_level = true
	burn_light.light_color = COL_FIRE
	burn_light.omni_range = RADIUS * 1.4
	burn_light.shadow_enabled = false
	add_child(burn_light)

	sfx_siren = AudioStreamPlayer.new()
	sfx_siren.stream = SynthAudio.get_sfx("siren")
	sfx_siren.volume_db = -4.0
	add_child(sfx_siren)
	_hide_all()


func _shrink() -> Curve:
	var c := Curve.new()
	c.add_point(Vector2(0, 0.6))
	c.add_point(Vector2(0.3, 1.0))
	c.add_point(Vector2(1, 0.0))
	return c


# =====================================================================
# API
# =====================================================================

func is_active() -> bool:
	return phase != Phase.IDLE


func blocks_actions() -> bool:
	return phase == Phase.TARGETING


func move_mult() -> float:
	return 0.85 if phase == Phase.TARGETING else 1.0


func get_progress() -> float:
	match phase:
		Phase.TARGETING:
			return 1.0
		Phase.WARNING:
			return 1.0 - phase_t / WARNING_TIME
		Phase.BURN:
			return 1.0 - phase_t / BURN_TIME
	return 0.0


func start() -> void:
	if phase != Phase.IDLE:
		return
	super()
	target = _aim_point()
	_enter(Phase.TARGETING)


func cancel() -> void:
	if phase == Phase.IDLE:
		return
	var refund := phase == Phase.TARGETING
	if player.viewmodel:
		player.viewmodel.ult_hold(false)
	_hide_all()
	phase = Phase.IDLE
	finish(refund)


func handle_input() -> void:
	if phase != Phase.TARGETING:
		return
	if Input.is_action_just_pressed("knife"):
		player.combat_hud.center_text("APOCALYPSE CANCELLED", Color(1, 0.6, 0.5), 0.6)
		cancel()
	elif Input.is_action_just_pressed("shoot") or (phase_t > 0.15 and Input.is_action_just_pressed("ultimate")):
		_enter(Phase.WARNING)


# =====================================================================
# FSM
# =====================================================================

func _enter(p: Phase) -> void:
	phase = p
	phase_t = 0.0
	match p:
		Phase.TARGETING:
			ring.visible = true
			ring_inner.visible = true
			disc.visible = true
			for b in cross_bars:
				b.visible = true
			if player.viewmodel:
				player.viewmodel.ult_hold(true, COL_TARGET)
		Phase.WARNING:
			if player.viewmodel:
				player.viewmodel.ult_hold(false)
			player.play_fx("ready", -2.0)
			player.combat_hud.center_text("INCOMING", COL_TARGET, WARNING_TIME)
			player.combat_hud.set_tint(Color(0.15, 0.0, 0.0), 0.35)
			sfx_siren.play()
			missile_start = target + Vector3(-14.0, MISSILE_HEIGHT, -9.0)
			if NetGame.on():
				NetGame.instance.broadcast_fx("nuke_warning", target)   # teman ikut melihat peringatan
			missile.global_position = missile_start
			missile.visible = true
			missile_trail.emitting = true
		Phase.BURN:
			_impact()


func _process(delta: float) -> void:
	_update_fireball(delta)
	if phase == Phase.IDLE:
		return
	if not game_active():
		cancel()
		return
	phase_t += delta

	match phase:
		Phase.TARGETING:
			# lingkaran mengikuti crosshair dengan halus
			target = target.lerp(_aim_point(), 1.0 - exp(-18.0 * delta))
			_place_marker(1.0 + 0.04 * sin(phase_t * 8.0))
			ring_mat.albedo_color.a = 0.75 + 0.2 * sin(phase_t * 8.0)
			player.combat_hud.center_text("KLIK KIRI / Q: JATUHKAN    KLIK KANAN: BATAL", Color(1.0, 0.7, 0.6), 0.2)
			if phase_t >= MAX_TARGET_TIME:
				_enter(Phase.WARNING)
		Phase.WARNING:
			var k := clampf(phase_t / WARNING_TIME, 0.0, 1.0)
			_place_marker(1.0 - 0.04 * k)
			# kedip makin cepat menjelang tumbukan
			var blink := int(phase_t * (4.0 + k * 14.0)) % 2 == 0
			ring_mat.albedo_color.a = 1.0 if blink else 0.35
			disc_mat.albedo_color.a = 0.15 + 0.25 * k
			# jatuh dengan percepatan (ease-in kubik)
			var e := k * k * k
			missile.global_position = missile_start.lerp(target, e)
			if missile.global_position.distance_to(target) > 0.2:
				missile.look_at(target, Vector3.UP)
			player.combat_hud.set_tint(Color(0.15, 0.0, 0.0), 0.35 + 0.15 * k)
			player.add_shake(0.04 + 0.1 * k)
			if phase_t >= WARNING_TIME:
				_enter(Phase.BURN)
		Phase.BURN:
			burn_t -= delta
			if burn_t <= 0.0:
				burn_t += BURN_TICK
				_burn_tick()
			var fade := clampf((BURN_TIME - phase_t) / 0.8, 0.0, 1.0)
			scorch_mat.albedo_color.a = 0.75 * fade
			burn_light.light_energy = (3.0 + 1.0 * sin(phase_t * 12.0)) * fade
			if phase_t >= BURN_TIME - 0.8:
				burn_fire.emitting = false
			if phase_t >= BURN_TIME:
				_hide_all()
				phase = Phase.IDLE
				finish(false)


func _aim_point() -> Vector3:
	var from := camera.global_position
	var dir := cam_forward()
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * TARGET_RANGE, 1)
	q.exclude = [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var p: Vector3
	if hit.is_empty():
		# tidak kena apa-apa (melihat ke langit): titik terjauh, diproyeksikan ke lantai
		p = from + dir * TARGET_RANGE
	else:
		p = hit.position
		if (hit.normal as Vector3).y < 0.6:
			# kena dinding/pilar: mundur sedikit dari permukaan
			p += (hit.normal as Vector3) * 1.0
	p.y = 0.0
	p.x = clampf(p.x, -ARENA_LIMIT, ARENA_LIMIT)
	p.z = clampf(p.z, -ARENA_LIMIT, ARENA_LIMIT)
	return p


func _place_marker(s: float) -> void:
	var g := target + Vector3(0, 0.07, 0)
	ring.global_position = g
	ring.scale = Vector3(s, 1, s)
	ring.rotation.y += get_process_delta_time() * 0.6
	ring_inner.global_position = g
	ring_inner.rotation.y -= get_process_delta_time() * 1.5
	disc.global_position = g - Vector3(0, 0.03, 0)
	for i in range(cross_bars.size()):
		var a := ring.rotation.y + i * PI * 0.5
		var b := cross_bars[i]
		b.global_position = g + Vector3(cos(a), 0, sin(a)) * RADIUS * 0.62
		b.rotation = Vector3(0, -a, 0)


func _impact() -> void:
	sfx_siren.stop()
	missile.visible = false
	missile_trail.emitting = false
	ring.visible = false
	ring_inner.visible = false
	disc.visible = false
	for b in cross_bars:
		b.visible = false
	player.combat_hud.set_tint(Color(0.15, 0.0, 0.0), 0.0)
	var wp := world_parent()

	# --- damage dengan falloff jarak ---
	var mult: float = player.get_damage_mult()
	var kills := 0
	var hits := 0
	for en in enemies_in_radius(target, RADIUS):
		var d := Vector2(en.global_position.x - target.x, en.global_position.z - target.z).length()
		var k := clampf(1.0 - d / RADIUS, 0.0, 1.0)
		var dmg := lerpf(DMG_EDGE, DMG_CENTER, k) * mult
		var c := enemy_center(en)
		en.take_damage(dmg, c, Vector3.ZERO, false)
		hits += 1
		if en.hp <= 0.0:
			kills += 1
			Fx.burst(wp, c, COL_HOT, 16, 14.0, 0.18, 0.6, -12.0)
		elif en.has_method("apply_knockback"):
			var away: Vector3 = en.global_position - target
			away.y = 0.0
			en.apply_knockback(away.normalized() * (12.0 + 14.0 * k) + Vector3.UP * 6.0)

	# --- visual ledakan ---
	var center := target + Vector3(0, 1.0, 0)
	fireball_t = 0.0
	fireball_mesh.visible = true
	fireball_mesh.global_position = center
	Shockwave.create(wp, target, RADIUS * 2.4, 34.0, 0.0, COL_FIRE)
	Shockwave.create(wp, target, RADIUS * 1.6, 20.0, 0.0, COL_HOT)
	Fx.burst(wp, center, COL_HOT, 40, 24.0, 0.35, 0.7, -10.0, Vector3.UP, 180.0, COL_FIRE)
	Fx.burst(wp, center, COL_FIRE, 36, 14.0, 0.5, 1.1, -6.0, Vector3.UP, 75.0, Color(0.3, 0.05, 0.02))
	Fx.burst(wp, center, Color(0.25, 0.22, 0.22), 30, 5.0, 0.7, 2.2, 2.5, Vector3.UP, 50.0, Color(0.08, 0.07, 0.07))   # asap
	Fx.burst(wp, target + Vector3(0, 0.3, 0), Color(0.3, 0.16, 0.08), 26, 18.0, 0.22, 1.2, -26.0, Vector3.UP, 60.0, Color(0.1, 0.05, 0.03))  # puing
	Fx.light_flash(wp, center + Vector3(0, 3, 0), COL_HOT, 14.0, 40.0, 0.6)

	# --- umpan balik kamera, nyaman: makin jauh makin lemah ---
	var dist := player.global_position.distance_to(target)
	player.add_shake(clampf(1.1 - dist / 45.0, 0.35, 1.0))
	player.combat_hud.screen_flash(Color(1.0, 0.75, 0.4), clampf(0.75 - dist / 120.0, 0.35, 0.75))
	player.fov_kick = 8.0
	player.play_fx("explode")
	if hits > 0:
		player.combat_hud.hitmarker(kills > 0)
	if kills >= 2:
		player.add_style("APOCALYPSE x%d" % kills, 40.0 + kills * 12.0)
		player.combat_hud.center_text("APOCALYPSE x%d" % kills, COL_FIRE, 1.0)
	var game := get_tree().current_scene
	if game and game.has_method("hitstop"):
		game.hitstop(0.08, 0.1)

	# --- area terbakar ---
	scorch.visible = true
	scorch.global_position = target + Vector3(0, 0.04, 0)
	scorch_mat.albedo_color.a = 0.75
	burn_fire.global_position = target + Vector3(0, 0.2, 0)
	burn_fire.emitting = true
	burn_light.visible = true
	burn_light.global_position = target + Vector3(0, 2.0, 0)
	burn_t = BURN_TICK


func _burn_tick() -> void:
	var dmg: float = BURN_DAMAGE * player.get_damage_mult()
	for en in enemies_in_radius(target, RADIUS * BURN_RADIUS_RATIO):
		var c := enemy_center(en)
		en.take_damage(dmg, c, Vector3.ZERO, false)
		Fx.burst(world_parent(), c, COL_FIRE, 4, 3.0, 0.15, 0.4, 2.0)


func _update_fireball(delta: float) -> void:
	if fireball_t < 0.0:
		return
	fireball_t += delta
	var t := fireball_t
	if t < 0.35:
		var e := 1.0 - pow(1.0 - t / 0.35, 3.0)
		fireball_mesh.scale = Vector3.ONE * RADIUS * 0.9 * e
		fireball_mat.albedo_color = COL_HOT
	elif t < 1.0:
		var k := (t - 0.35) / 0.65
		fireball_mesh.scale = Vector3.ONE * RADIUS * (0.9 + 0.25 * k)
		fireball_mat.albedo_color = COL_HOT.lerp(Color(0.6, 0.12, 0.02, 0.0), k)
	else:
		fireball_mesh.visible = false
		fireball_t = -1.0


func _hide_all() -> void:
	ring.visible = false
	ring_inner.visible = false
	disc.visible = false
	for b in cross_bars:
		b.visible = false
	missile.visible = false
	missile_trail.emitting = false
	scorch.visible = false
	burn_fire.emitting = false
	burn_light.visible = false
	sfx_siren.stop()
	if player and player.combat_hud:
		player.combat_hud.set_tint(Color(0.15, 0.0, 0.0), 0.0)
