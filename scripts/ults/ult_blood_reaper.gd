class_name BloodReaper
extends UltimateBase

## BLOOD REAPER (ultimate BERSERKER)
## FSM: ACTIVATE (0,5 dtk) -> DRAIN (4 dtk) -> ENDING (0,5 dtk)
##   ACTIVATE : aura merah meledak dari tubuh, lingkaran darah mengembang di tanah.
##   DRAIN    : tiap 0,25 dtk semua musuh dalam radius 9 m kena damage. 40% damage
##              menjadi HP pemain (maks 8 HP per tick, 70 HP per ultimate) dan
##              boleh melebihi HP maks sampai 130% (overheal, meluruh setelahnya).
##              Pemain bebas bergerak & menyerang selama fase ini.
##   ENDING   : aura runtuh ke dalam lalu meledak keluar.
## Visual darah yang mengalir ke pemain memakai pool 40 mesh yang dipakai ulang.

enum Phase { IDLE, ACTIVATE, DRAIN, ENDING }

const ACTIVATE_TIME: float = 0.5
const DRAIN_TIME: float = 4.0
const END_TIME: float = 0.5
const RADIUS: float = 9.0
const TICK: float = 0.25
const DAMAGE_PER_TICK: float = 14.0
const LIFESTEAL: float = 0.4
const HEAL_CAP_TICK: float = 8.0
const HEAL_CAP_TOTAL: float = 70.0
const OVERHEAL_RATIO: float = 1.3
const ORB_POOL: int = 40
const ORB_TIME: float = 0.4

const COL_BLOOD := Color(0.85, 0.05, 0.05)
const COL_BRIGHT := Color(1.0, 0.25, 0.2)
const COL_DARK := Color(0.25, 0.0, 0.02)

var phase: Phase = Phase.IDLE
var phase_t: float = 0.0
var tick_t: float = 0.0
var healed: float = 0.0
var drained: int = 0
var kills: int = 0

var ring_outer: MeshInstance3D
var ring_inner: MeshInstance3D
var disc: MeshInstance3D
var disc_mat: StandardMaterial3D
var aura: CPUParticles3D
var light: OmniLight3D
var orbs: Array[MeshInstance3D] = []
var orb_data: Array = []           # {from, t, active}
var sfx: AudioStreamPlayer


func _ready() -> void:
	super()
	var ring_mat := unshaded(Color(1.0, 0.15, 0.1, 0.9), true)
	ring_outer = ground_ring(RADIUS, 0.35, ring_mat)
	ring_inner = ground_ring(RADIUS * 0.62, 0.18, unshaded(Color(0.9, 0.1, 0.1, 0.6), true))
	var dm := CylinderMesh.new()
	dm.top_radius = RADIUS
	dm.bottom_radius = RADIUS
	dm.height = 0.02
	dm.radial_segments = 32
	disc_mat = unshaded(Color(0.5, 0.0, 0.02, 0.22), false)
	disc = mesh_instance(dm, disc_mat)
	disc.top_level = true

	aura = CPUParticles3D.new()
	aura.top_level = true
	aura.mesh = Fx.quad()
	aura.amount = 48
	aura.lifetime = 0.8
	aura.local_coords = false
	aura.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	aura.emission_sphere_radius = 1.3
	aura.direction = Vector3.UP
	aura.spread = 25.0
	aura.initial_velocity_min = 1.5
	aura.initial_velocity_max = 4.0
	aura.gravity = Vector3(0, 2.0, 0)
	aura.scale_amount_min = 0.08
	aura.scale_amount_max = 0.18
	var g := Gradient.new()
	g.set_color(0, COL_BRIGHT)
	g.set_color(1, COL_DARK)
	aura.color_ramp = g
	aura.emitting = false
	add_child(aura)

	light = OmniLight3D.new()
	light.top_level = true
	light.light_color = Color(1.0, 0.1, 0.05)
	light.omni_range = RADIUS + 3.0
	light.shadow_enabled = false
	add_child(light)

	var orb_mesh := BoxMesh.new()
	orb_mesh.size = Vector3(0.22, 0.22, 0.22)
	var orb_mat := unshaded(COL_BRIGHT)
	for i in range(ORB_POOL):
		var o := mesh_instance(orb_mesh, orb_mat)
		o.top_level = true
		o.visible = false
		orbs.append(o)
		orb_data.append({"from": Vector3.ZERO, "t": 0.0, "active": false, "wobble": 0.0})

	sfx = AudioStreamPlayer.new()
	sfx.stream = SynthAudio.get_sfx("charge")
	sfx.pitch_scale = 0.6
	add_child(sfx)
	_hide_all()


func is_active() -> bool:
	return phase != Phase.IDLE


func net_visual() -> int:
	return 3


func blocks_actions() -> bool:
	return phase == Phase.ACTIVATE


func move_mult() -> float:
	return 0.7 if phase == Phase.ACTIVATE else 1.0


func get_progress() -> float:
	if phase == Phase.ACTIVATE:
		return 1.0
	if phase == Phase.DRAIN:
		return 1.0 - phase_t / DRAIN_TIME
	return 0.0


func start() -> void:
	if phase != Phase.IDLE:
		return
	super()
	healed = 0.0
	drained = 0
	kills = 0
	_enter(Phase.ACTIVATE)


func cancel() -> void:
	if phase == Phase.IDLE:
		return
	if player.viewmodel:
		player.viewmodel.ult_hold(false)
	_hide_all()
	phase = Phase.IDLE
	finish(false)


func _enter(p: Phase) -> void:
	phase = p
	phase_t = 0.0
	match p:
		Phase.ACTIVATE:
			ring_outer.visible = true
			ring_inner.visible = true
			disc.visible = true
			light.visible = true
			aura.emitting = true
			sfx.play()
			player.add_shake(0.3)
			player.combat_hud.screen_flash(Color(0.8, 0.0, 0.0), 0.45)
			player.combat_hud.set_tint(Color(0.6, 0.0, 0.0), 0.12)
			if player.viewmodel:
				player.viewmodel.ult_hold(true, Color(1.0, 0.1, 0.05))
		Phase.DRAIN:
			tick_t = 0.0
			player.play_fx("kill", -3.0)
			Fx.burst(world_parent(), player.global_position + Vector3(0, 1, 0), COL_BRIGHT, 24, 12.0, 0.18, 0.6, -6.0)
			if player.viewmodel:
				player.viewmodel.ult_hold(false)
		Phase.ENDING:
			aura.emitting = false
			player.combat_hud.set_tint(Color(0.6, 0.0, 0.0), 0.0)
			player.play_fx("push", -2.0)
			player.add_shake(0.25)
			Shockwave.create(world_parent(), player.global_position, RADIUS + 3.0, 26.0, 0.0, COL_BRIGHT)
			if kills >= 2:
				player.add_style("BLOOD HARVEST x%d" % kills, 30.0 + kills * 10.0)


func _process(delta: float) -> void:
	_update_orbs(delta)
	if phase == Phase.IDLE:
		return
	if not game_active():
		cancel()
		return
	phase_t += delta
	var center := player.global_position
	_place_rings(center)

	match phase:
		Phase.ACTIVATE:
			var k := clampf(phase_t / ACTIVATE_TIME, 0.0, 1.0)
			var e := 1.0 - pow(1.0 - k, 3.0)           # ease-out: lingkaran mengembang cepat
			_scale_rings(lerpf(0.05, 1.0, e))
			light.light_energy = 6.0 * k
			if phase_t >= ACTIVATE_TIME:
				_enter(Phase.DRAIN)
		Phase.DRAIN:
			_scale_rings(1.0 + 0.03 * sin(phase_t * 10.0))
			light.light_energy = 3.5 + 1.5 * sin(phase_t * 8.0)
			disc_mat.albedo_color.a = 0.18 + 0.08 * sin(phase_t * 6.0)
			tick_t -= delta
			if tick_t <= 0.0:
				tick_t += TICK
				_drain_tick(center)
			if phase_t >= DRAIN_TIME:
				_enter(Phase.ENDING)
		Phase.ENDING:
			var k := clampf(phase_t / END_TIME, 0.0, 1.0)
			_scale_rings(lerpf(1.0, 0.0, k * k))
			light.light_energy = 5.0 * (1.0 - k)
			if phase_t >= END_TIME:
				_hide_all()
				phase = Phase.IDLE
				finish(false)


func _place_rings(center: Vector3) -> void:
	var ground := Vector3(center.x, center.y + 0.06, center.z)
	ring_outer.global_position = ground
	ring_inner.global_position = ground + Vector3(0, 0.01, 0)
	disc.global_position = ground - Vector3(0, 0.02, 0)
	ring_outer.rotation.y += get_process_delta_time() * 0.8
	ring_inner.rotation.y -= get_process_delta_time() * 1.6
	aura.global_position = center + Vector3(0, 1.0, 0)
	light.global_position = center + Vector3(0, 1.5, 0)


func _scale_rings(s: float) -> void:
	var v := Vector3(s, 1.0, s)
	ring_outer.scale = v
	ring_inner.scale = Vector3(s * (1.0 + 0.05 * sin(phase_t * 14.0)), 1.0, s)
	disc.scale = v


func _drain_tick(center: Vector3) -> void:
	var dmg: float = DAMAGE_PER_TICK * player.get_damage_mult()
	var dealt := 0.0
	for en in enemies_in_radius(center, RADIUS):
		var hp_before: float = en.hp
		var pos := enemy_center(en)
		en.take_damage(dmg, pos, Vector3.ZERO, false)
		dealt += minf(dmg, maxf(hp_before, 0.0))
		drained += 1
		_launch_orb(pos)
		Fx.burst(world_parent(), pos, COL_BLOOD, 4, 4.0, 0.12, 0.35, -10.0, Vector3.UP, 80.0, COL_DARK)
		if en.hp <= 0.0:
			_on_reap_kill(en, pos)
	if dealt > 0.0:
		var heal_amt := minf(dealt * LIFESTEAL, HEAL_CAP_TICK)
		heal_amt = minf(heal_amt, HEAL_CAP_TOTAL - healed)
		if heal_amt > 0.0:
			healed += heal_amt
			player.heal_over(heal_amt, player.max_hp * OVERHEAL_RATIO)
		player.combat_hud.hitmarker(false)


func _on_reap_kill(en: Node3D, pos: Vector3) -> void:
	kills += 1
	var s: float = 2.0 if ("is_boss" in en and en.is_boss) else 1.0
	Fx.burst(world_parent(), pos, COL_BRIGHT, int(26 * s), 13.0 * s, 0.2 * s, 0.7, -16.0, Vector3.UP, 180.0, COL_DARK)
	Fx.burst(world_parent(), pos, COL_BLOOD, int(12 * s), 5.0, 0.3 * s, 1.0, -22.0, Vector3.UP, 60.0, COL_DARK)
	Fx.light_flash(world_parent(), pos, COL_BRIGHT, 5.0, 8.0, 0.3)
	for i in range(3):
		_launch_orb(pos + Vector3(randf_range(-0.5, 0.5), randf_range(0, 0.6), randf_range(-0.5, 0.5)))
	player.add_style("REAPED", 30.0)
	player.combat_hud.hitmarker(true)


func _launch_orb(from: Vector3) -> void:
	for i in range(orbs.size()):
		if not orb_data[i]["active"]:
			orb_data[i] = {"from": from, "t": 0.0, "active": true, "wobble": randf_range(-1.5, 1.5)}
			orbs[i].visible = true
			orbs[i].global_position = from
			return


func _update_orbs(delta: float) -> void:
	if player == null:
		return
	var target := player.global_position + Vector3(0, 1.1, 0)
	for i in range(orbs.size()):
		var d: Dictionary = orb_data[i]
		if not d["active"]:
			continue
		d["t"] += delta / ORB_TIME
		var t: float = d["t"]
		if t >= 1.0:
			d["active"] = false
			orbs[i].visible = false
			continue
		var from: Vector3 = d["from"]
		# lintasan melengkung (naik lalu menukik ke dada pemain), makin cepat di akhir
		var e := t * t
		var p := from.lerp(target, e)
		var side := (target - from).cross(Vector3.UP).normalized()
		p += Vector3.UP * sin(t * PI) * 1.4 + side * sin(t * PI) * float(d["wobble"])
		orbs[i].global_position = p
		orbs[i].scale = Vector3.ONE * (1.0 - t * 0.6)


func _hide_all() -> void:
	ring_outer.visible = false
	ring_inner.visible = false
	disc.visible = false
	light.visible = false
	aura.emitting = false
	if player and player.combat_hud:
		player.combat_hud.set_tint(Color(0.6, 0.0, 0.0), 0.0)
