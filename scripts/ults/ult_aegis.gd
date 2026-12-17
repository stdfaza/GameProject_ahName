class_name AegisReflection
extends UltimateBase

## AEGIS REFLECTION (ultimate TANK)
## FSM: ACTIVATE (0,35 dtk) -> ACTIVE (4,5 dtk) -> ENDING (ledakan perisai)
##   - Perisai bola radius 2,4 m di sekitar pemain. Selama ACTIVATE & ACTIVE
##     pemain kebal (semua damage lewat modify_incoming_damage = 0).
##   - Bola api yang masuk perisai dipantulkan ke PENEMBAKNYA (fireball.source),
##     atau ke musuh terdekat kalau penembaknya sudah mati.
##   - Anti infinite loop: proyektil yang sudah dipantulkan ditandai is_parried,
##     dan perisai hanya memproses proyektil yang belum pernah dipantulkan.
##   - Combo: tiap pantulan menambah damage pantulan berikutnya +10% (maks +100%).
##   - Serangan jarak dekat ditangkis: penyerang terpental & kena damage.
##   - Di akhir perisai meledak: damage area 7 m yang makin besar dengan jumlah pantulan.
## Pemain tetap bisa menembak selama ACTIVE (counterattack).

enum Phase { IDLE, ACTIVATE, ACTIVE, ENDING }

const ACTIVATE_TIME: float = 0.35
const ACTIVE_TIME: float = 4.5
const END_TIME: float = 0.35
const SHIELD_RADIUS: float = 2.4
const REFLECT_DAMAGE: float = 45.0
const REFLECT_SPEED: float = 55.0
const COMBO_STEP: float = 0.1
const COMBO_MAX: int = 10
const MELEE_COUNTER_DAMAGE: float = 35.0
const BURST_RADIUS: float = 7.0
const BURST_BASE: float = 60.0
const BURST_PER_REFLECT: float = 12.0
const BURST_CAP: float = 240.0

const COL_SHIELD := Color(0.35, 0.95, 1.0)
const COL_DEEP := Color(0.05, 0.3, 0.6)

const SHIELD_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 shield_color : source_color = vec4(0.35, 0.95, 1.0, 1.0);
uniform float intensity = 1.0;
uniform float hit_flash = 0.0;
void fragment() {
	// fresnel: tepi bola terang, tengah pandangan tetap bening
	float f = 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)));
	f = pow(f, 2.2);
	// pola heksagon kasar bergerak, dipotong 4 tingkat (kesan pixel art)
	vec2 g = UV * vec2(28.0, 14.0);
	float hex = step(0.82, fract(g.x + floor(g.y) * 0.5)) + step(0.82, fract(g.y));
	float v = f * 0.85 + hex * f * 0.6 + hit_flash * (0.25 + f);
	v = floor(v * 4.0) / 4.0;
	ALBEDO = shield_color.rgb;
	ALPHA = clamp(v * intensity, 0.0, 1.0);
}
"""

var phase: Phase = Phase.IDLE
var phase_t: float = 0.0
var reflects: int = 0
var sfx_cd: float = 0.0

var shield: MeshInstance3D
var shield_mat: ShaderMaterial
var ring: MeshInstance3D
var aura: CPUParticles3D
var light: OmniLight3D
var hit_flash: float = 0.0


func _ready() -> void:
	super()
	var sph := SphereMesh.new()
	sph.radius = 1.0
	sph.height = 2.0
	sph.radial_segments = 14
	sph.rings = 8
	var sh := Shader.new()
	sh.code = SHIELD_SHADER
	shield_mat = ShaderMaterial.new()
	shield_mat.shader = sh
	shield = mesh_instance(sph, shield_mat)
	shield.top_level = true

	ring = ground_ring(SHIELD_RADIUS + 0.4, 0.2, unshaded(Color(0.4, 1.0, 1.0, 0.85), true))

	aura = CPUParticles3D.new()
	aura.top_level = true
	aura.mesh = Fx.quad()
	aura.amount = 36
	aura.lifetime = 0.9
	aura.local_coords = false
	aura.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE_SURFACE
	aura.emission_sphere_radius = SHIELD_RADIUS
	aura.direction = Vector3.UP
	aura.spread = 20.0
	aura.initial_velocity_min = 0.6
	aura.initial_velocity_max = 2.0
	aura.gravity = Vector3(0, 1.0, 0)
	aura.scale_amount_min = 0.06
	aura.scale_amount_max = 0.12
	var g := Gradient.new()
	g.set_color(0, Color(0.8, 1.0, 1.0))
	g.set_color(1, COL_DEEP)
	aura.color_ramp = g
	aura.emitting = false
	add_child(aura)

	light = OmniLight3D.new()
	light.top_level = true
	light.light_color = COL_SHIELD
	light.omni_range = 7.0
	light.shadow_enabled = false
	add_child(light)
	_hide_all()


func is_active() -> bool:
	return phase != Phase.IDLE


func net_visual() -> int:
	return 2 if _shielding() else 0


func blocks_actions() -> bool:
	return phase == Phase.ACTIVATE


func get_progress() -> float:
	if phase == Phase.ACTIVATE:
		return 1.0
	if phase == Phase.ACTIVE:
		return 1.0 - phase_t / ACTIVE_TIME
	return 0.0


func start() -> void:
	if phase != Phase.IDLE:
		return
	super()
	reflects = 0
	_enter(Phase.ACTIVATE)


func cancel() -> void:
	if phase == Phase.IDLE:
		return
	if player.viewmodel:
		player.viewmodel.ult_hold(false)
	_hide_all()
	phase = Phase.IDLE
	finish(false)


func _shielding() -> bool:
	return phase == Phase.ACTIVATE or phase == Phase.ACTIVE


func modify_incoming_damage(amount: float, source_pos: Vector3) -> float:
	if not _shielding():
		return amount
	# damage diserap perisai, tampilkan percikan di sisi datangnya serangan
	var c := _center()
	var dir := (source_pos - c).normalized() if source_pos != Vector3.ZERO else -cam_forward()
	_spark(c + dir * SHIELD_RADIUS, dir)
	return 0.0


func on_melee_attack(attacker: Node3D) -> bool:
	if not _shielding() or attacker == null:
		return false
	var away := attacker.global_position - player.global_position
	away.y = 0.0
	if attacker.has_method("apply_knockback"):
		attacker.apply_knockback(away.normalized() * 28.0 + Vector3.UP * 4.0)
	if attacker.has_method("take_damage"):
		attacker.take_damage(MELEE_COUNTER_DAMAGE * player.get_damage_mult(), enemy_center(attacker))
	_spark(_center() + away.normalized() * SHIELD_RADIUS, away.normalized())
	player.add_style("SHIELD BASH", 20.0)
	return true


func _center() -> Vector3:
	return player.global_position + Vector3(0, 1.0, 0)


func _enter(p: Phase) -> void:
	phase = p
	phase_t = 0.0
	match p:
		Phase.ACTIVATE:
			shield.visible = true
			ring.visible = true
			light.visible = true
			aura.emitting = true
			player.play_fx("parry", -2.0)
			player.add_shake(0.25)
			player.combat_hud.screen_flash(Color(0.5, 1.0, 1.0), 0.4)
			if player.viewmodel:
				player.viewmodel.ult_hold(true, COL_SHIELD)
		Phase.ACTIVE:
			if player.viewmodel:
				player.viewmodel.ult_hold(false)
			player.combat_hud.center_text("AEGIS ONLINE", COL_SHIELD, 0.8)
		Phase.ENDING:
			aura.emitting = false
			_shield_burst()


func _process(delta: float) -> void:
	if phase == Phase.IDLE:
		return
	if not game_active():
		cancel()
		return
	phase_t += delta
	sfx_cd = maxf(0.0, sfx_cd - delta)
	hit_flash = maxf(0.0, hit_flash - delta * 5.0)
	var c := _center()
	shield.global_position = c
	ring.global_position = Vector3(c.x, player.global_position.y + 0.06, c.z)
	ring.rotation.y += delta * 2.0
	aura.global_position = c
	light.global_position = c + Vector3(0, 0.8, 0)
	shield_mat.set_shader_parameter("hit_flash", hit_flash)

	match phase:
		Phase.ACTIVATE:
			var k := clampf(phase_t / ACTIVATE_TIME, 0.0, 1.0)
			var e := 1.0 - pow(1.0 - k, 3.0)
			shield.scale = Vector3.ONE * SHIELD_RADIUS * lerpf(0.2, 1.08, e)
			shield_mat.set_shader_parameter("intensity", 0.4 + 1.2 * k)
			light.light_energy = 4.0 * k
			_reflect_projectiles(c)
			if phase_t >= ACTIVATE_TIME:
				_enter(Phase.ACTIVE)
		Phase.ACTIVE:
			var wobble := 1.0 + 0.015 * sin(phase_t * 9.0)
			shield.scale = Vector3.ONE * SHIELD_RADIUS * wobble
			# berkedip di 1 detik terakhir sebagai peringatan perisai hampir habis
			var warn := phase_t > ACTIVE_TIME - 1.0 and int(phase_t * 10.0) % 2 == 0
			shield_mat.set_shader_parameter("intensity", 0.6 if warn else 1.0)
			light.light_energy = 2.5 + hit_flash * 4.0
			_reflect_projectiles(c)
			if reflects > 0:
				player.combat_hud.center_text("REFLECT x%d" % reflects, COL_SHIELD, 0.2)
			if phase_t >= ACTIVE_TIME:
				_enter(Phase.ENDING)
		Phase.ENDING:
			var k := clampf(phase_t / END_TIME, 0.0, 1.0)
			shield.scale = Vector3.ONE * SHIELD_RADIUS * lerpf(1.0, 3.0, k)
			shield_mat.set_shader_parameter("intensity", 1.6 * (1.0 - k))
			light.light_energy = 8.0 * (1.0 - k)
			if phase_t >= END_TIME:
				_hide_all()
				phase = Phase.IDLE
				finish(false)


func _reflect_projectiles(c: Vector3) -> void:
	for fb in get_tree().get_nodes_in_group("fireballs"):
		if not is_instance_valid(fb) or ("is_parried" in fb and fb.is_parried):
			continue
		var to_fb: Vector3 = fb.global_position - c
		if to_fb.length() > SHIELD_RADIUS + 0.35:
			continue
		var target := _reflect_target(fb)
		var dir: Vector3
		if target:
			dir = (enemy_center(target) - fb.global_position).normalized()
		else:
			dir = -(fb.direction as Vector3)
		var combo := 1.0 + COMBO_STEP * mini(reflects, COMBO_MAX)
		fb.parry(dir)                                   # menandai is_parried -> tidak akan dipantulkan lagi
		fb.speed = REFLECT_SPEED
		fb.damage = REFLECT_DAMAGE * combo * player.get_damage_mult()
		fb.parry_bonus = false                          # tidak memakai bonus x3 parry ke boss
		reflects += 1
		hit_flash = 1.0
		_spark(c + to_fb.normalized() * SHIELD_RADIUS, to_fb.normalized())
		player.add_style("REFLECTED", 12.0)
		if reflects == 5 or reflects == 10 or reflects == 15:
			player.add_style("PERFECT AEGIS x%d" % reflects, 40.0)
			player.combat_hud.center_text("PERFECT AEGIS x%d" % reflects, Color(1, 1, 1), 0.6)


func _reflect_target(fb: Node) -> Node3D:
	var src = fb.source if "source" in fb else null
	if src and is_instance_valid(src) and src.is_in_group("enemies") and src.hp > 0.0:
		return src
	# penembak sudah mati: cari musuh hidup terdekat dari bola api
	var best: Node3D = null
	var best_d := 45.0
	for en in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(en) or en.hp <= 0.0:
			continue
		var d: float = en.global_position.distance_to(fb.global_position)
		if d < best_d:
			best_d = d
			best = en
	return best


func _spark(pos: Vector3, normal: Vector3) -> void:
	hit_flash = 1.0
	Fx.burst(world_parent(), pos, Color(0.9, 1.0, 1.0), 10, 10.0, 0.09, 0.3, -8.0, normal, 60.0, COL_SHIELD)
	if sfx_cd <= 0.0:
		sfx_cd = 0.06
		player.play_fx("hit", -2.0)


func _shield_burst() -> void:
	var c := _center()
	var dmg: float = minf(BURST_BASE + BURST_PER_REFLECT * reflects, BURST_CAP) * player.get_damage_mult()
	var hit := 0
	for en in enemies_in_radius(c, BURST_RADIUS):
		var away: Vector3 = en.global_position - c
		away.y = 0.0
		en.take_damage(dmg, enemy_center(en), Vector3.ZERO, false)
		if en.has_method("apply_knockback") and en.hp > 0.0:
			en.apply_knockback(away.normalized() * 20.0 + Vector3.UP * 5.0)
		hit += 1
	Shockwave.create(world_parent(), player.global_position, BURST_RADIUS + 2.0, 24.0, 0.0, COL_SHIELD)
	Fx.burst(world_parent(), c, Color(0.9, 1.0, 1.0), 40, 16.0, 0.16, 0.6, -6.0, Vector3.UP, 180.0, COL_SHIELD)
	Fx.light_flash(world_parent(), c, COL_SHIELD, 8.0, 14.0, 0.35)
	player.add_shake(0.45)
	player.combat_hud.screen_flash(Color(0.6, 1.0, 1.0), 0.35)
	player.play_fx("explode", -2.0)
	if hit > 0:
		player.combat_hud.hitmarker(true)
	player.combat_hud.center_text("AEGIS BURST  %d DMG" % int(dmg), COL_SHIELD, 0.9)


func _hide_all() -> void:
	shield.visible = false
	ring.visible = false
	light.visible = false
	aura.emitting = false
