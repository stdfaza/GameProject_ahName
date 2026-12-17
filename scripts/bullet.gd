extends Area3D

## Proyektil pemain.
## - Visual tracer memanjang searah gerak (bukan bola), warna per senjata.
## - Deteksi tabrakan memakai SWEPT RAYCAST: tiap physics frame dicek garis dari
##   posisi lama ke posisi baru, jadi peluru cepat tidak bisa "menembus" musuh
##   (masalah tunneling / CCD pada materi Physics Engine).
## - Tracer mulai dari moncong senjata lalu menyatu ke jalur kamera, sehingga
##   bidikan tetap akurat ke crosshair tapi terlihat keluar dari senjata.

enum Kind { PELLET, REVOLVER, CRYO }

var speed: float = 85.0
var damage: float = 30.0
var direction: Vector3 = Vector3.FORWARD
var life_time: float = 2.0
var is_cryo: bool = false
var kind: Kind = Kind.PELLET
var shooter: Node3D = null
var has_hit: bool = false
var visual_only: bool = false              # tembakan pemain lain (multiplayer): tanpa damage

var visual: MeshInstance3D
var muzzle_offset: Vector3 = Vector3.ZERO   # selisih moncong senjata ke titik spawn
var age: float = 0.0
const CONVERGE_TIME: float = 0.07

const RAY_MASK: int = 3   # layer 1 (dunia & player) + layer 2 (musuh)

static var _meshes: Dictionary = {}


static func _tracer_mesh(k: Kind) -> BoxMesh:
	if _meshes.has(k):
		return _meshes[k]
	var m := BoxMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	match k:
		Kind.PELLET:
			m.size = Vector3(0.035, 0.035, 0.9)
			mat.albedo_color = Color(1.0, 0.85, 0.4)
		Kind.REVOLVER:
			m.size = Vector3(0.06, 0.06, 2.6)
			mat.albedo_color = Color(1.0, 0.97, 0.75)
		Kind.CRYO:
			m.size = Vector3(0.07, 0.07, 1.3)
			mat.albedo_color = Color(0.45, 0.95, 1.0)
	m.material = mat
	_meshes[k] = m
	return m


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	add_to_group("bullets")
	# Area3D tidak dipakai untuk deteksi lagi (diganti swept raycast).
	monitoring = false
	monitorable = false
	var old_mesh := get_node_or_null("MeshInstance3D")
	if old_mesh:
		old_mesh.queue_free()


func setup(dir: Vector3, dmg: float = 30.0, cryo: bool = false, p_shooter: Node3D = null,
		p_kind: int = -1, muzzle_pos: Vector3 = Vector3.INF) -> void:
	direction = dir.normalized()
	damage = dmg
	is_cryo = cryo
	shooter = p_shooter
	if p_kind >= 0:
		kind = p_kind as Kind
	elif cryo:
		kind = Kind.CRYO
	match kind:
		Kind.REVOLVER:
			speed = 150.0
		Kind.CRYO:
			speed = 95.0
		_:
			speed = 85.0

	visual = MeshInstance3D.new()
	visual.mesh = _tracer_mesh(kind)
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(visual)
	if muzzle_pos != Vector3.INF:
		muzzle_offset = muzzle_pos - global_position
	_orient()
	_update_visual()


func _orient() -> void:
	var up := Vector3.UP if absf(direction.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	look_at(global_position + direction, up)


func _update_visual() -> void:
	if visual == null:
		return
	var tlen: float = (visual.mesh as BoxMesh).size.z
	var k: float = clampf(1.0 - age / CONVERGE_TIME, 0.0, 1.0)
	# ekor tracer berada di belakang kepala peluru
	visual.global_position = global_position - direction * tlen * 0.5 + muzzle_offset * k


func _physics_process(delta: float) -> void:
	if has_hit:
		return
	age += delta
	var from := global_position
	var to := from + direction * speed * delta

	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to, RAY_MASK)
	if shooter and is_instance_valid(shooter) and shooter is CollisionObject3D:
		q.exclude = [shooter.get_rid()]
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		_on_hit(hit.collider, hit.position, hit.normal)
		return

	global_position = to
	_update_visual()
	life_time -= delta
	if life_time <= 0.0:
		queue_free()


func _on_hit(body: Object, pos: Vector3, normal: Vector3) -> void:
	has_hit = true
	var parent := get_parent()
	if visual_only:
		Fx.impact(parent, pos, normal if normal != Vector3.ZERO else -direction, is_cryo,
			body is Node and body.is_in_group("enemies"))
		queue_free()
		return
	if body is Node and body.is_in_group("player"):
		queue_free()
		return
	var hit_enemy: bool = body is Node and body.has_method("take_damage")
	if hit_enemy:
		body.take_damage(damage, pos, direction * 8.0, is_cryo)
		var killed: bool = ("hp" in body and body.hp <= 0.0)
		if is_cryo and not killed and shooter and is_instance_valid(shooter) and shooter.has_method("on_cryo_hit"):
			shooter.on_cryo_hit(body)
		if shooter and is_instance_valid(shooter) and shooter.has_method("on_hit_confirm"):
			shooter.on_hit_confirm(killed, kind == Kind.PELLET, damage)
	Fx.impact(parent, pos, normal if normal != Vector3.ZERO else -direction, is_cryo, hit_enemy)
	queue_free()
