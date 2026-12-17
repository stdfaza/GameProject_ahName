class_name ViewModel
extends Node3D

## Senjata di tangan pemain (first-person viewmodel).
## Model dibangun dari mesh primitif (low-poly, sama seperti pilar arena)
## karena project belum punya asset senjata. Semua animasi prosedural:
##   - recoil memakai spring (cepat menendang, kembali halus, tidak patah-patah)
##   - sway mengikuti gerak mouse, bob mengikuti langkah
##   - ganti senjata: turun -> tukar model -> naik
##   - shotgun dipompa, silinder revolver berputar, coil cryo menyala
##   - tangan kiri: tebasan pisau dan pukulan parry
## Seluruh model diskalakan 0.35 dan didekatkan ke kamera: tampilan di layar
## sama, tetapi jaraknya < radius kapsul pemain sehingga tidak menembus dinding.

const VM_SCALE: float = 0.35
const BASE_GUN := Vector3(0.36, -0.33, -0.62)
const ARM_HIDDEN_POS := Vector3(-0.35, -0.85, -0.35)
const ARM_HIDDEN_ROT := Vector3(-70, 0, 0)

# Spring recoil
const SPRING_K: float = 220.0
const SPRING_D: float = 22.0

var player: CharacterBody3D
var current_weapon: int = 1

var gun_root: Node3D
var weapons: Dictionary = {}          # id -> Node3D
var muzzles: Dictionary = {}          # id -> Marker3D
var shotgun_pump: Node3D
var revolver_cylinder: Node3D
var cryo_coils: Array[MeshInstance3D] = []
var cryo_glow_mat: StandardMaterial3D

var arm_root: Node3D
var knife_blade: Node3D
var palm_mat: StandardMaterial3D
var slash_arc: MeshInstance3D
var slash_mat: StandardMaterial3D

var muzzle_sprite: Sprite3D
var muzzle_light: OmniLight3D
var muzzle_timer: float = 0.0

# keadaan animasi
var rec_pos := Vector3.ZERO
var rec_pos_vel := Vector3.ZERO
var rec_rot := Vector3.ZERO
var rec_rot_vel := Vector3.ZERO
var sway := Vector2.ZERO
var sway_target := Vector2.ZERO
var bob_t: float = 0.0
var bob_amount: float = 0.0
var dash_tilt: float = 0.0

var switch_t: float = 1.0             # 0..1, 1 = selesai
const SWITCH_TIME: float = 0.24
var pending_weapon: int = 1

var pump_t: float = 1.0
var cyl_angle: float = 0.0
var cyl_target: float = 0.0
var coil_glow: float = 0.0

enum ArmAction { NONE, SLASH, PARRY, ULT_IN, ULT_OUT }
var arm_action: ArmAction = ArmAction.NONE
var arm_t: float = 0.0
var parry_flash: float = 0.0
var ult_dip: float = 0.0               # 0..1 senjata diturunkan saat ultimate
var ult_target: float = 0.0
var ult_charge: float = 0.0
var ult_color: Color = Color(0.6, 1.0, 1.0)

const SLASH_KEYS = [
	[0.00, ARM_HIDDEN_POS, ARM_HIDDEN_ROT],
	[0.06, Vector3(-0.30, 0.02, -0.62), Vector3(15, -25, 65)],
	[0.13, Vector3(0.30, -0.38, -0.66), Vector3(-25, 35, -70)],
	[0.30, ARM_HIDDEN_POS, ARM_HIDDEN_ROT],
]
const ULT_POSE_POS := Vector3(-0.06, -0.26, -0.84)
const ULT_POSE_ROT := Vector3(8, 2, -8)
const ULT_IN_KEYS = [
	[0.00, ARM_HIDDEN_POS, ARM_HIDDEN_ROT],
	[0.22, ULT_POSE_POS, ULT_POSE_ROT],
]
const ULT_OUT_KEYS = [
	[0.00, ULT_POSE_POS, ULT_POSE_ROT],
	[0.30, ARM_HIDDEN_POS, ARM_HIDDEN_ROT],
]
const PARRY_KEYS = [
	[0.00, ARM_HIDDEN_POS, ARM_HIDDEN_ROT],
	[0.05, Vector3(-0.22, -0.40, -0.40), Vector3(-15, 10, 0)],
	[0.11, Vector3(-0.10, -0.22, -0.86), Vector3(5, 4, -10)],
	[0.22, Vector3(-0.10, -0.23, -0.82), Vector3(5, 4, -10)],
	[0.38, ARM_HIDDEN_POS, ARM_HIDDEN_ROT],
]

var muzzle_tex: Texture2D = preload("res://assets/fx/muzzle_flash.png")


func setup(p_player: CharacterBody3D) -> void:
	player = p_player


func _ready() -> void:
	scale = Vector3.ONE * VM_SCALE
	gun_root = Node3D.new()
	add_child(gun_root)
	_build_shotgun()
	_build_revolver()
	_build_cryo()
	_build_arm()
	_build_muzzle_fx()
	_build_slash_arc()
	_show_weapon(current_weapon)


# =====================================================================
# API untuk player.gd
# =====================================================================

func set_weapon(id: int) -> void:
	if id == pending_weapon:
		return
	pending_weapon = id
	switch_t = 0.0


func is_switching() -> bool:
	return switch_t < 0.55


func add_look(rel: Vector2) -> void:
	sway_target += rel * 0.0009
	sway_target = sway_target.limit_length(0.09)


func get_muzzle_position() -> Vector3:
	var m: Node3D = muzzles.get(current_weapon)
	return m.global_position if m else global_position


func fire(weapon: int) -> void:
	var kick_pos := Vector3.ZERO
	var kick_rot := Vector3.ZERO
	var flash_scale := 1.0
	var light_col := Color(1.0, 0.6, 0.2)
	match weapon:
		1:
			kick_pos = Vector3(0.0, 0.05, 0.42)
			kick_rot = Vector3(520.0, randf_range(-60, 60), randf_range(-90, 90))
			flash_scale = 1.5
			pump_t = 0.0
		2:
			kick_pos = Vector3(0.0, 0.07, 0.26)
			kick_rot = Vector3(780.0, randf_range(-40, 40), randf_range(-140, 140))
			flash_scale = 1.15
			light_col = Color(1.0, 0.85, 0.45)
			cyl_target += 60.0
		3:
			kick_pos = Vector3(0.0, 0.015, 0.12)
			kick_rot = Vector3(150.0, randf_range(-25, 25), randf_range(-30, 30))
			flash_scale = 0.75
			light_col = Color(0.4, 0.9, 1.0)
			coil_glow = 1.0
	rec_pos_vel += kick_pos * 9.0
	rec_rot_vel += kick_rot
	_flash_muzzle(flash_scale, light_col, weapon == 3)


func dash_kick(local_dir: Vector3) -> void:
	# senjata tertinggal sedikit ke arah berlawanan dash
	rec_pos_vel += Vector3(-local_dir.x * 0.9, 0.25, -local_dir.z * 0.9)
	dash_tilt = clampf(-local_dir.x, -1.0, 1.0) * 14.0


func hurt_kick(strength: float) -> void:
	rec_pos_vel += Vector3(randf_range(-0.6, 0.6), -1.4, 0.8) * strength
	rec_rot_vel += Vector3(-260.0, randf_range(-120, 120), randf_range(-200, 200)) * strength


func knife_slash() -> void:
	arm_action = ArmAction.SLASH
	arm_t = 0.0
	knife_blade.visible = true
	# senjata menunduk memberi ruang tangan kiri
	rec_pos_vel += Vector3(0.4, -0.9, 0.3)
	rec_rot_vel += Vector3(-120, 0, -160)


func parry_punch() -> void:
	arm_action = ArmAction.PARRY
	arm_t = 0.0
	knife_blade.visible = false
	rec_pos_vel += Vector3(0.5, -0.6, 0.2)


func ult_hold(active: bool, glow_color: Color = Color(0.6, 1.0, 1.0)) -> void:
	## Tangan kiri menahan bola energi di depan, senjata diturunkan.
	ult_target = 1.0 if active else 0.0
	knife_blade.visible = false
	if active:
		arm_action = ArmAction.ULT_IN
		ult_charge = 0.0
		ult_color = glow_color
	else:
		arm_action = ArmAction.ULT_OUT
		rec_pos_vel += Vector3(0.0, 0.4, 0.9)     # hentakan saat energi lepas habis
	arm_t = 0.0


func ult_charge_level(k: float) -> void:
	ult_charge = k


func parry_success() -> void:
	parry_flash = 1.0
	rec_rot_vel += Vector3(200, 0, 0)


# =====================================================================
# UPDATE
# =====================================================================

func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	var dt := minf(delta, 0.05)

	# --- spring recoil ---
	var acc := -SPRING_K * rec_pos - SPRING_D * rec_pos_vel
	rec_pos_vel += acc * dt
	rec_pos += rec_pos_vel * dt
	var racc := -SPRING_K * rec_rot - SPRING_D * rec_rot_vel
	rec_rot_vel += racc * dt
	rec_rot += rec_rot_vel * dt

	# --- sway mouse ---
	sway = sway.lerp(sway_target, 1.0 - exp(-18.0 * dt))
	sway_target = sway_target.lerp(Vector2.ZERO, 1.0 - exp(-10.0 * dt))

	# --- bob langkah ---
	var hspeed := 0.0
	var grounded := true
	if player:
		hspeed = Vector2(player.velocity.x, player.velocity.z).length()
		grounded = player.is_on_floor()
	var target_bob := clampf(hspeed / 13.0, 0.0, 1.0) if grounded else 0.0
	bob_amount = lerpf(bob_amount, target_bob, 1.0 - exp(-8.0 * dt))
	bob_t += dt * (6.0 + hspeed * 0.55)
	var bob := Vector3(sin(bob_t) * 0.022, -absf(cos(bob_t)) * 0.02, 0.0) * bob_amount
	if player and not grounded:
		bob.y += clampf(-player.velocity.y * 0.004, -0.04, 0.05)

	dash_tilt = lerpf(dash_tilt, 0.0, 1.0 - exp(-7.0 * dt))

	# --- ganti senjata ---
	var sw_pos := Vector3.ZERO
	var sw_rot := Vector3.ZERO
	if switch_t < 1.0:
		var prev := switch_t
		switch_t = minf(1.0, switch_t + dt / SWITCH_TIME)
		if prev < 0.5 and switch_t >= 0.5:
			current_weapon = pending_weapon
			_show_weapon(current_weapon)
		var down := sin(switch_t * PI)          # 0 -> 1 -> 0
		sw_pos = Vector3(0.05, -0.34, 0.08) * down
		sw_rot = Vector3(-38.0, 8.0, 12.0) * down

	ult_dip = lerpf(ult_dip, ult_target, 1.0 - exp(-10.0 * dt))
	sw_pos += Vector3(0.08, -0.3, 0.1) * ult_dip
	sw_rot += Vector3(-30.0, 10.0, 20.0) * ult_dip
	gun_root.position = BASE_GUN + bob + rec_pos + sw_pos
	gun_root.rotation_degrees = rec_rot + sw_rot + Vector3(-sway.y * 260.0, -sway.x * 260.0, sway.x * 120.0 + dash_tilt)

	_update_weapon_parts(dt)
	_update_arm(dt)
	_update_muzzle(dt)


func _update_weapon_parts(dt: float) -> void:
	# pompa shotgun: mundur lalu maju setelah tembakan
	if shotgun_pump:
		pump_t = minf(1.0, pump_t + dt / 0.42)
		var p := 0.0
		if pump_t > 0.25 and pump_t < 1.0:
			p = sin((pump_t - 0.25) / 0.75 * PI)
		shotgun_pump.position.z = -0.30 + p * 0.11
	if revolver_cylinder:
		cyl_angle = lerpf(cyl_angle, cyl_target, 1.0 - exp(-22.0 * dt))
		revolver_cylinder.rotation_degrees.z = cyl_angle
	if cryo_glow_mat:
		coil_glow = maxf(0.0, coil_glow - dt * 4.0)
		cryo_glow_mat.emission_energy_multiplier = 1.2 + coil_glow * 5.0
		for i in range(cryo_coils.size()):
			cryo_coils[i].rotation_degrees.z += dt * (60.0 + coil_glow * 900.0) * (1 if i % 2 == 0 else -1)


func _update_arm(dt: float) -> void:
	if arm_action == ArmAction.NONE:
		arm_root.visible = false
		return
	arm_root.visible = true
	arm_t += dt
	var keys: Array = PARRY_KEYS
	match arm_action:
		ArmAction.SLASH:
			keys = SLASH_KEYS
		ArmAction.ULT_IN:
			keys = ULT_IN_KEYS
		ArmAction.ULT_OUT:
			keys = ULT_OUT_KEYS
	var pose := _sample(keys, arm_t)
	if arm_action == ArmAction.ULT_IN:
		# tangan bergetar menahan energi
		pose[0] = (pose[0] as Vector3) + Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * 0.006 * (0.3 + ult_charge)
	arm_root.position = pose[0]
	arm_root.rotation_degrees = pose[1]

	if arm_action == ArmAction.SLASH:
		# jejak tebasan muncul di fase sabetan
		var a := 0.0
		if arm_t > 0.05 and arm_t < 0.2:
			a = 1.0 - (arm_t - 0.05) / 0.15
		slash_arc.visible = a > 0.0
		slash_mat.albedo_color.a = a * 0.85
	parry_flash = maxf(0.0, parry_flash - dt * 3.0)
	var glow := 0.6 + (2.5 if arm_action == ArmAction.PARRY and arm_t < 0.22 else 0.0) + parry_flash * 10.0
	var cyan := parry_flash
	if arm_action == ArmAction.ULT_IN:
		glow = 2.0 + maxf(ult_charge, 0.5) * 8.0
		cyan = 1.0
	palm_mat.emission_energy_multiplier = glow
	var glow_target := ult_color if arm_action == ArmAction.ULT_IN else Color(0.6, 1.0, 1.0)
	palm_mat.emission = Color(1.0, 0.55, 0.2).lerp(glow_target, cyan)

	# ULT_IN ditahan di pose terakhir sampai ult_hold(false)
	if arm_action != ArmAction.ULT_IN and arm_t >= keys[keys.size() - 1][0]:
		arm_action = ArmAction.NONE
		slash_arc.visible = false


func _update_muzzle(dt: float) -> void:
	if muzzle_timer > 0.0:
		muzzle_timer -= dt
		if muzzle_timer <= 0.0:
			muzzle_sprite.visible = false
	muzzle_light.light_energy = maxf(0.0, muzzle_light.light_energy - dt * 60.0)
	muzzle_light.visible = muzzle_light.light_energy > 0.01


func _flash_muzzle(s: float, col: Color, cryo: bool) -> void:
	var m: Node3D = muzzles.get(current_weapon)
	if m == null:
		return
	muzzle_sprite.position = to_local(m.global_position) + Vector3(0, 0, -0.04)
	muzzle_sprite.frame = randi() % 2
	muzzle_sprite.rotation.z = randf() * TAU
	muzzle_sprite.scale = Vector3.ONE * s * randf_range(0.85, 1.2)
	muzzle_sprite.modulate = Color(0.6, 1.3, 1.6) if cryo else Color(1.4, 1.2, 1.0)
	muzzle_sprite.visible = true
	muzzle_timer = 0.045
	muzzle_light.position = muzzle_sprite.position
	muzzle_light.light_color = col
	muzzle_light.light_energy = 3.5 * s


func _sample(keys: Array, t: float) -> Array:
	if t <= keys[0][0]:
		return [keys[0][1], keys[0][2]]
	for i in range(keys.size() - 1):
		var a: Array = keys[i]
		var b: Array = keys[i + 1]
		if t <= b[0]:
			var t0: float = a[0]
			var t1: float = b[0]
			var k: float = (t - t0) / maxf(t1 - t0, 0.0001)
			k = k * k * (3.0 - 2.0 * k)        # smoothstep
			return [(a[1] as Vector3).lerp(b[1], k), (a[2] as Vector3).lerp(b[2], k)]
	var last: Array = keys[keys.size() - 1]
	return [last[1], last[2]]


func _show_weapon(id: int) -> void:
	for k in weapons.keys():
		weapons[k].visible = k == id


# =====================================================================
# PEMBANGUNAN MODEL
# =====================================================================

func _mat(col: Color, emission: Color = Color.BLACK, energy: float = 0.0, rough: float = 0.6, metal: float = 0.2) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = energy
	return m


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _cyl(parent: Node3D, radius: float, length: float, pos: Vector3, mat: Material, rot := Vector3(90, 0, 0), sides: int = 10) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = length
	cm.radial_segments = sides
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _muzzle_marker(parent: Node3D, id: int, pos: Vector3) -> void:
	var mk := Marker3D.new()
	mk.position = pos
	parent.add_child(mk)
	muzzles[id] = mk


func _build_shotgun() -> void:
	var root := Node3D.new()
	gun_root.add_child(root)
	weapons[1] = root
	var metal := _mat(Color(0.22, 0.2, 0.2), Color.BLACK, 0.0, 0.45, 0.6)
	var dark := _mat(Color(0.1, 0.08, 0.08))
	var wood := _mat(Color(0.35, 0.16, 0.07), Color.BLACK, 0.0, 0.8, 0.0)
	var glow := _mat(Color(1.0, 0.45, 0.1), Color(1.0, 0.4, 0.05), 2.5)
	_box(root, Vector3(0.11, 0.12, 0.30), Vector3(0, 0, 0), dark)
	_cyl(root, 0.032, 0.52, Vector3(-0.033, 0.035, -0.4), metal)
	_cyl(root, 0.032, 0.52, Vector3(0.033, 0.035, -0.4), metal)
	_box(root, Vector3(0.13, 0.02, 0.2), Vector3(0, 0.072, -0.05), glow)
	_box(root, Vector3(0.08, 0.15, 0.09), Vector3(0, -0.11, 0.1), wood, Vector3(-22, 0, 0))
	shotgun_pump = Node3D.new()
	shotgun_pump.position = Vector3(0, -0.035, -0.30)
	root.add_child(shotgun_pump)
	_box(shotgun_pump, Vector3(0.1, 0.07, 0.17), Vector3.ZERO, wood)
	_box(shotgun_pump, Vector3(0.104, 0.012, 0.12), Vector3(0, 0.025, 0), glow)
	_muzzle_marker(root, 1, Vector3(0, 0.035, -0.68))


func _build_revolver() -> void:
	var root := Node3D.new()
	gun_root.add_child(root)
	weapons[2] = root
	var metal := _mat(Color(0.3, 0.28, 0.26), Color.BLACK, 0.0, 0.35, 0.7)
	var dark := _mat(Color(0.09, 0.07, 0.07))
	var glow := _mat(Color(1.0, 0.85, 0.3), Color(1.0, 0.75, 0.2), 2.2)
	root.position = Vector3(-0.02, 0.02, 0.05)
	_box(root, Vector3(0.075, 0.17, 0.085), Vector3(0, -0.11, 0.07), dark, Vector3(-16, 0, 0))
	_box(root, Vector3(0.07, 0.1, 0.2), Vector3(0, 0, -0.04), metal)
	_cyl(root, 0.022, 0.32, Vector3(0, 0.032, -0.3), metal)
	_box(root, Vector3(0.03, 0.016, 0.28), Vector3(0, 0.058, -0.27), glow)
	_box(root, Vector3(0.025, 0.04, 0.03), Vector3(0, 0.07, 0.06), dark, Vector3(-30, 0, 0))
	revolver_cylinder = Node3D.new()
	revolver_cylinder.position = Vector3(0, 0.008, -0.05)
	root.add_child(revolver_cylinder)
	_cyl(revolver_cylinder, 0.056, 0.12, Vector3.ZERO, metal, Vector3(90, 0, 0), 6)
	for i in range(6):
		var a := TAU * i / 6.0
		_cyl(revolver_cylinder, 0.012, 0.125, Vector3(cos(a) * 0.035, sin(a) * 0.035, 0), glow, Vector3(90, 0, 0), 6)
	_muzzle_marker(root, 2, Vector3(0, 0.032, -0.48))


func _build_cryo() -> void:
	var root := Node3D.new()
	gun_root.add_child(root)
	weapons[3] = root
	var metal := _mat(Color(0.2, 0.24, 0.27), Color.BLACK, 0.0, 0.4, 0.6)
	var dark := _mat(Color(0.08, 0.09, 0.11))
	cryo_glow_mat = _mat(Color(0.3, 0.9, 1.0), Color(0.3, 0.9, 1.0), 1.2)
	_box(root, Vector3(0.1, 0.12, 0.42), Vector3(0, 0, -0.1), dark)
	_box(root, Vector3(0.075, 0.15, 0.08), Vector3(0, -0.12, 0.05), metal, Vector3(-15, 0, 0))
	_cyl(root, 0.028, 0.4, Vector3(0, 0.02, -0.5), metal)
	_cyl(root, 0.035, 0.22, Vector3(0, -0.085, -0.16), cryo_glow_mat)
	_box(root, Vector3(0.105, 0.015, 0.3), Vector3(0, 0.067, -0.12), cryo_glow_mat)
	for i in range(3):
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.035
		tm.outer_radius = 0.052
		tm.rings = 10
		tm.ring_segments = 4
		ring.mesh = tm
		ring.material_override = cryo_glow_mat
		ring.position = Vector3(0, 0.02, -0.4 - i * 0.09)
		ring.rotation_degrees = Vector3(90, 0, 0)
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(ring)
		cryo_coils.append(ring)
	_muzzle_marker(root, 3, Vector3(0, 0.02, -0.72))


func _build_arm() -> void:
	arm_root = Node3D.new()
	arm_root.position = ARM_HIDDEN_POS
	arm_root.rotation_degrees = ARM_HIDDEN_ROT
	arm_root.visible = false
	add_child(arm_root)
	var sleeve := _mat(Color(0.32, 0.07, 0.04), Color.BLACK, 0.0, 0.9, 0.0)
	var glove := _mat(Color(0.13, 0.1, 0.09), Color.BLACK, 0.0, 0.8, 0.0)
	palm_mat = _mat(Color(0.25, 0.12, 0.08), Color(1.0, 0.55, 0.2), 0.6)
	var steel := _mat(Color(0.75, 0.75, 0.78), Color(1.0, 0.6, 0.3), 0.25, 0.25, 0.9)
	var handle := _mat(Color(0.18, 0.1, 0.06))
	# lengan bawah memanjang ke belakang (+Z), tangan di depan (-Z)
	_box(arm_root, Vector3(0.11, 0.11, 0.36), Vector3(0, -0.02, 0.2), sleeve)
	_box(arm_root, Vector3(0.12, 0.05, 0.13), Vector3(0, 0, -0.03), glove)
	_box(arm_root, Vector3(0.1, 0.012, 0.1), Vector3(0, -0.03, -0.03), palm_mat)
	for i in range(4):
		_box(arm_root, Vector3(0.022, 0.03, 0.07), Vector3(-0.039 + i * 0.026, 0.005, -0.12), glove)
	_box(arm_root, Vector3(0.03, 0.03, 0.06), Vector3(0.065, 0.0, -0.05), glove, Vector3(0, -30, 0))
	# pisau dipegang terbalik ke atas-depan
	knife_blade = Node3D.new()
	knife_blade.position = Vector3(0, 0.02, -0.06)
	knife_blade.rotation_degrees = Vector3(-55, 0, 0)
	arm_root.add_child(knife_blade)
	_box(knife_blade, Vector3(0.035, 0.1, 0.04), Vector3(0, 0.03, 0), handle)
	_box(knife_blade, Vector3(0.07, 0.015, 0.05), Vector3(0, 0.085, 0), steel)
	_box(knife_blade, Vector3(0.012, 0.26, 0.045), Vector3(0, 0.22, 0), steel)
	_box(knife_blade, Vector3(0.012, 0.06, 0.025), Vector3(0, 0.37, 0.008), steel, Vector3(25, 0, 0))


func _build_muzzle_fx() -> void:
	muzzle_sprite = Sprite3D.new()
	muzzle_sprite.texture = muzzle_tex
	muzzle_sprite.hframes = 2
	muzzle_sprite.pixel_size = 0.0075
	muzzle_sprite.shaded = false
	muzzle_sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	muzzle_sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	muzzle_sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	muzzle_sprite.visible = false
	add_child(muzzle_sprite)
	muzzle_light = OmniLight3D.new()
	muzzle_light.omni_range = 7.0
	muzzle_light.light_energy = 0.0
	muzzle_light.shadow_enabled = false
	muzzle_light.visible = false
	add_child(muzzle_light)


func _build_slash_arc() -> void:
	# bulan sabit tipis di depan kamera, dibuat sekali sebagai ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 16
	var r := 0.55
	var a0 := deg_to_rad(155.0)
	var a1 := deg_to_rad(-35.0)
	var prev_in := Vector3.ZERO
	var prev_out := Vector3.ZERO
	for i in range(seg + 1):
		var t := float(i) / seg
		var a := lerpf(a0, a1, t)
		var w := sin(t * PI) * 0.09 + 0.004
		var dir := Vector3(cos(a), sin(a) * 0.55, 0)
		var p_in := dir * (r - w)
		var p_out := dir * (r + w)
		if i > 0:
			var c := Color(1.0, 0.95, 0.8, t)
			st.set_color(c); st.add_vertex(prev_in)
			st.set_color(c); st.add_vertex(prev_out)
			st.set_color(c); st.add_vertex(p_out)
			st.set_color(c); st.add_vertex(prev_in)
			st.set_color(c); st.add_vertex(p_out)
			st.set_color(c); st.add_vertex(p_in)
		prev_in = p_in
		prev_out = p_out
	slash_mat = StandardMaterial3D.new()
	slash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	slash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	slash_mat.vertex_color_use_as_albedo = true
	slash_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	slash_mat.albedo_color = Color(1, 1, 1, 0)
	slash_arc = MeshInstance3D.new()
	slash_arc.mesh = st.commit()
	slash_arc.material_override = slash_mat
	slash_arc.position = Vector3(0.02, -0.12, -0.75)
	slash_arc.rotation_degrees = Vector3(0, 0, -18)
	slash_arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	slash_arc.visible = false
	add_child(slash_arc)
