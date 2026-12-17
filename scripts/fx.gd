class_name Fx
extends RefCounted

## Helper efek visual yang dipakai bersama oleh player, musuh, peluru, dan boss.
## - Partikel berbentuk kotak piksel (cocok dengan gaya pixel art monster).
## - Mesh & material dibuat SEKALI lalu dipakai ulang (hemat draw setup).
## - Jumlah emitter & lampu aktif dibatasi supaya FPS tidak turun saat ramai.

const MAX_EMITTERS: int = 40
const MAX_LIGHTS: int = 6

static var active_emitters: int = 0
static var active_lights: int = 0
static var _quad: QuadMesh
static var _shrink_curve: Curve


static func _get_quad() -> QuadMesh:
	if _quad == null:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.vertex_color_use_as_albedo = true
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		_quad = QuadMesh.new()
		_quad.size = Vector2(1, 1)
		_quad.material = mat
	return _quad


static func quad() -> QuadMesh:
	## Mesh partikel kotak piksel yang dipakai bersama (juga oleh UltimateLaser).
	return _get_quad()


static func _get_shrink() -> Curve:
	if _shrink_curve == null:
		_shrink_curve = Curve.new()
		_shrink_curve.add_point(Vector2(0.0, 1.0))
		_shrink_curve.add_point(Vector2(0.6, 0.8))
		_shrink_curve.add_point(Vector2(1.0, 0.0))
	return _shrink_curve


## Ledakan partikel satu kali.
## dir = arah utama semburan, spread = sudut sebar (derajat, 180 = ke segala arah).
static func burst(parent: Node, pos: Vector3, color: Color, amount: int = 10, speed: float = 7.0,
		size: float = 0.12, life: float = 0.45, gravity: float = -16.0,
		dir: Vector3 = Vector3.UP, spread: float = 180.0, color_end: Color = Color(0.25, 0.05, 0.02)) -> void:
	if parent == null or not parent.is_inside_tree() or active_emitters >= MAX_EMITTERS:
		return
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = maxi(1, amount)
	p.lifetime = life
	p.local_coords = false
	p.mesh = _get_quad()
	p.direction = dir.normalized() if dir.length() > 0.001 else Vector3.UP
	p.spread = spread
	p.initial_velocity_min = speed * 0.45
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, gravity, 0)
	p.damping_min = 2.0
	p.damping_max = 5.0
	p.scale_amount_min = size * 0.6
	p.scale_amount_max = size * 1.3
	p.scale_amount_curve = _get_shrink()
	var g := Gradient.new()
	g.set_color(0, color)
	g.set_color(1, color_end)
	p.color_ramp = g
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	active_emitters += 1
	p.tree_exiting.connect(func(): active_emitters -= 1)
	p.get_tree().create_timer(life + 0.2, false).timeout.connect(p.queue_free)


## Kilatan cahaya singkat (muzzle flash dunia, ledakan, kematian musuh).
static func light_flash(parent: Node, pos: Vector3, color: Color, energy: float = 3.0,
		light_range: float = 6.0, time: float = 0.15) -> void:
	if parent == null or not parent.is_inside_tree() or active_lights >= MAX_LIGHTS:
		return
	var l := OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = light_range
	l.shadow_enabled = false
	parent.add_child(l)
	l.global_position = pos
	active_lights += 1
	l.tree_exiting.connect(func(): active_lights -= 1)
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 0.0, time)
	tw.tween_callback(l.queue_free)


## Percikan saat peluru mengenai sesuatu.
static func impact(parent: Node, pos: Vector3, normal: Vector3, cryo: bool = false, hit_enemy: bool = true) -> void:
	var c := Color(0.55, 0.95, 1.0) if cryo else Color(1.0, 0.85, 0.35)
	var amount := 7 if hit_enemy else 4
	burst(parent, pos, c, amount, 9.0, 0.07, 0.28, -12.0, normal, 55.0,
		Color(0.1, 0.3, 0.5) if cryo else Color(0.6, 0.15, 0.02))
	if hit_enemy:
		# "darah" api monster
		burst(parent, pos, Color(1.0, 0.45, 0.08), 5, 5.0, 0.11, 0.4, -18.0, normal, 80.0)


## Ledakan kematian musuh: bara api + kilatan.
static func enemy_death(parent: Node, pos: Vector3, scale_factor: float = 1.0, elite: bool = false) -> void:
	var s := clampf(scale_factor / 2.8, 0.7, 3.0)
	burst(parent, pos, Color(1.0, 0.95, 0.6), int(10 * s), 11.0 * s, 0.16 * s, 0.5, -10.0, Vector3.UP, 180.0, Color(1.0, 0.35, 0.05))
	burst(parent, pos, Color(1.0, 0.45, 0.08), int(14 * s), 7.0 * s, 0.22 * s, 0.9, -20.0, Vector3.UP, 70.0, Color(0.2, 0.04, 0.02))
	if elite:
		burst(parent, pos, Color(1.0, 0.85, 0.3), 16, 13.0, 0.18, 0.7, -8.0, Vector3.UP, 180.0, Color(0.9, 0.5, 0.1))
	light_flash(parent, pos + Vector3(0, 1.0, 0), Color(1.0, 0.55, 0.2), 4.0 * s, 7.0 * s, 0.25)
