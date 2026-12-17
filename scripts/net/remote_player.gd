class_name RemotePlayer
extends CharacterBody3D

## Tampilan pemain lain di jaringan (puppet).
## - Posisi/arah diinterpolasi dari paket state pemiliknya (20x per detik).
## - Ada di group "player" (is_puppet = true) supaya musuh di HOST bisa
##   mengincarnya. Damage & serangan jarak dekat ke puppet diteruskan ke
##   komputer pemiliknya (yang menghitung HP sebenarnya, parry, perisai, dsb).
## - Bola api & shockwave TIDAK memberi damage ke puppet (dihitung di komputer
##   pemiliknya sendiri supaya tidak dobel).
## - Badan low-poly berwarna role + tag nama & HP yang terlihat menembus dinding.

const ULT_NONE: int = 0
const ULT_BEAM: int = 1
const ULT_SHIELD: int = 2
const ULT_REAPER: int = 3
const ULT_CHARGE: int = 4

var peer_id: int = 0
var is_puppet: bool = true
var is_dead: bool = false
var hp: float = 100.0
var max_hp: float = 100.0
var role_id: String = "marksman"
var player_name: String = "?"
var weapon: int = 1

var target_pos: Vector3 = Vector3.ZERO
var target_yaw: float = 0.0
var pitch: float = 0.0
var has_state: bool = false
var ult_code: int = 0

var visual: Node3D
var body_mat: StandardMaterial3D
var visor_mat: StandardMaterial3D
var gun_pivot: Node3D
var muzzle: Marker3D
var tag: Label3D
var shield: MeshInstance3D
var reaper_ring: MeshInstance3D
var beam: MeshInstance3D
var orb: MeshInstance3D


func setup(p_id: int, p_name: String, p_role: String) -> void:
	peer_id = p_id
	player_name = p_name
	role_id = p_role


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	add_to_group("player")
	add_to_group("remote_players")
	collision_layer = 1
	collision_mask = 0
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.45
	cap.height = 1.8
	cs.shape = cap
	cs.position = Vector3(0, 0.9, 0)
	add_child(cs)
	_build_visual()
	set_role(role_id)


# ---------------------------------------------------------------- API dari NetGame

func apply_state(pos: Vector3, yaw: float, p_pitch: float, p_hp: float, p_max: float,
		p_weapon: int, dead: bool, p_ult: int, p_role: String) -> void:
	target_pos = pos
	target_yaw = yaw
	pitch = p_pitch
	hp = p_hp
	max_hp = p_max
	weapon = p_weapon
	ult_code = p_ult
	if p_role != role_id:
		set_role(p_role)
	if dead != is_dead:
		is_dead = dead
		visual.rotation_degrees.x = -85.0 if dead else 0.0
		visual.position.y = 0.35 if dead else 0.0
	if not has_state:
		has_state = true
		global_position = pos
		rotation.y = yaw


func set_role(id: String) -> void:
	role_id = id
	var col: Color = RoleDB.get_role(id)["color"]
	if body_mat:
		body_mat.albedo_color = col.darkened(0.45)
		visor_mat.emission = col
		visor_mat.albedo_color = col


func muzzle_position() -> Vector3:
	return muzzle.global_position


func aim_direction() -> Vector3:
	return (-global_transform.basis.z).rotated(global_transform.basis.x, pitch).normalized()


## Damage dari musuh di HOST diteruskan ke pemilik.
func take_damage(amount: float, hit_pos: Vector3 = Vector3.ZERO, _impulse: Vector3 = Vector3.ZERO, _cryo: bool = false) -> void:
	if is_dead:
		return
	var ng := NetGame.instance
	if ng and Net.is_host():          # hanya host yang meneruskan (otoritas musuh)
		ng.forward_hurt(peer_id, amount, hit_pos)


func receive_melee(dmg: float, attacker: Node3D) -> bool:
	if is_dead:
		return false
	var ng := NetGame.instance
	if ng and Net.is_host():          # hanya host yang meneruskan (otoritas musuh)
		ng.forward_melee(peer_id, dmg, attacker)
	return false


# ---------------------------------------------------------------- update

func _process(delta: float) -> void:
	if not has_state:
		return
	var k := 1.0 - exp(-14.0 * delta)
	global_position = global_position.lerp(target_pos, k)
	rotation.y = lerp_angle(rotation.y, target_yaw, k)
	gun_pivot.rotation.x = lerpf(gun_pivot.rotation.x, pitch, k)

	var col: Color = RoleDB.get_role(role_id)["color"]
	var hp_txt := "DOWN" if is_dead else "%d / %d" % [int(maxf(hp, 0.0)), int(max_hp)]
	tag.text = "%s\n%s" % [player_name, hp_txt]
	tag.modulate = Color(0.6, 0.6, 0.6) if is_dead else col.lerp(Color(1, 0.2, 0.2), clampf(1.0 - hp / maxf(max_hp, 1.0), 0.0, 1.0) * 0.6)
	body_mat.albedo_color = Color(0.2, 0.2, 0.2) if is_dead else col.darkened(0.45)

	# visual ultimate pemain lain (perkiraan, tanpa damage)
	shield.visible = ult_code == ULT_SHIELD and not is_dead
	reaper_ring.visible = ult_code == ULT_REAPER and not is_dead
	beam.visible = ult_code == ULT_BEAM and not is_dead
	orb.visible = (ult_code == ULT_CHARGE or ult_code == ULT_BEAM) and not is_dead
	if shield.visible:
		shield.scale = Vector3.ONE * (2.4 + 0.05 * sin(Time.get_ticks_msec() * 0.01))
	if reaper_ring.visible:
		reaper_ring.rotation.y += delta * 1.2
	if orb.visible:
		var s := 0.25 + 0.04 * sin(Time.get_ticks_msec() * 0.03)
		orb.scale = Vector3.ONE * s
	if beam.visible:
		beam.scale = Vector3(1.0 + 0.08 * sin(Time.get_ticks_msec() * 0.05), 1.0, 1.0 + 0.08 * sin(Time.get_ticks_msec() * 0.05))


# ---------------------------------------------------------------- visual

func _mat(col: Color, emissive: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.7
	if emissive:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = 2.5
	return m


func _add_mesh(mesh: Mesh, mat: Material, pos: Vector3, parent: Node3D, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot
	parent.add_child(mi)
	return mi


func _build_visual() -> void:
	visual = Node3D.new()
	add_child(visual)
	body_mat = _mat(Color(0.3, 0.3, 0.3))
	visor_mat = _mat(Color(0.4, 0.9, 1.0), true)
	var dark := _mat(Color(0.08, 0.07, 0.07))

	var torso := CapsuleMesh.new()
	torso.radius = 0.38
	torso.height = 1.25
	torso.radial_segments = 8
	torso.rings = 2
	_add_mesh(torso, body_mat, Vector3(0, 0.85, 0), visual)
	var head := SphereMesh.new()
	head.radius = 0.24
	head.height = 0.48
	head.radial_segments = 8
	head.rings = 4
	_add_mesh(head, dark, Vector3(0, 1.66, 0), visual)
	var visor := BoxMesh.new()
	visor.size = Vector3(0.36, 0.1, 0.1)
	_add_mesh(visor, visor_mat, Vector3(0, 1.69, -0.2), visual)
	var pack := BoxMesh.new()
	pack.size = Vector3(0.5, 0.55, 0.22)
	_add_mesh(pack, dark, Vector3(0, 1.0, 0.33), visual)

	gun_pivot = Node3D.new()
	gun_pivot.position = Vector3(0.32, 1.25, -0.1)
	visual.add_child(gun_pivot)
	var gun := BoxMesh.new()
	gun.size = Vector3(0.12, 0.14, 0.7)
	_add_mesh(gun, dark, Vector3(0, 0, -0.3), gun_pivot)
	var accent := BoxMesh.new()
	accent.size = Vector3(0.13, 0.03, 0.5)
	_add_mesh(accent, visor_mat, Vector3(0, 0.08, -0.3), gun_pivot)
	muzzle = Marker3D.new()
	muzzle.position = Vector3(0, 0, -0.7)
	gun_pivot.add_child(muzzle)

	tag = Label3D.new()
	tag.position = Vector3(0, 2.35, 0)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true            # terlihat menembus pilar: mudah mencari teman
	tag.fixed_size = true
	tag.pixel_size = 0.0022
	tag.font_size = 28
	tag.outline_size = 8
	tag.render_priority = 10
	add_child(tag)

	# --- visual ultimate ---
	var add_mat := func(col: Color) -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.albedo_color = col
		return m
	var sph := SphereMesh.new()
	sph.radius = 1.0
	sph.height = 2.0
	sph.radial_segments = 14
	sph.rings = 8
	shield = _add_mesh(sph, add_mat.call(Color(0.35, 0.95, 1.0, 0.25)), Vector3(0, 1.0, 0), self)
	var ring := TorusMesh.new()
	ring.inner_radius = 8.6
	ring.outer_radius = 9.0
	ring.rings = 40
	ring.ring_segments = 4
	reaper_ring = _add_mesh(ring, add_mat.call(Color(1.0, 0.12, 0.08, 0.9)), Vector3(0, 0.06, 0), self)
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.6
	cyl.bottom_radius = 0.6
	cyl.height = 40.0
	cyl.radial_segments = 8
	beam = _add_mesh(cyl, add_mat.call(Color(0.5, 0.95, 1.0, 0.8)), Vector3(0, 0, -20.4), gun_pivot, Vector3(90, 0, 0))
	orb = _add_mesh(sph, add_mat.call(Color(0.8, 1.0, 1.0, 0.95)), Vector3(0, 0, -0.95), gun_pivot)
	for mi in [shield, reaper_ring, beam, orb]:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
