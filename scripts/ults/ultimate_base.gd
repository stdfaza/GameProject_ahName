class_name UltimateBase
extends Node3D

## Kelas dasar semua ultimate. Player hanya berbicara lewat API ini, sehingga
## tiap ultimate berada di script sendiri dan tidak saling bergantung.
##
## Siklus hidup:  start() -> ... -> finish(refund)
##   - player mengosongkan energi saat start()
##   - finish(true) = dibatalkan sebelum efek keluar, energi dikembalikan
##
## Hook opsional yang bisa di-override:
##   blocks_actions()        : kunci tembak/pisau/parry/ganti senjata
##   move_mult()             : pengali kecepatan gerak pemain
##   get_progress()          : 0..1 untuk skill bar saat aktif
##   modify_incoming_damage(): ubah damage yang diterima pemain (perisai)
##   on_melee_attack()       : tangani serangan jarak dekat (counter)
##   handle_input()          : input khusus saat aktif (target Apocalypse)

signal finished(refund: bool)

var player: CharacterBody3D
var camera: Camera3D
var active: bool = false


func setup(p_player: CharacterBody3D, p_camera: Camera3D) -> void:
	player = p_player
	camera = p_camera


func _ready() -> void:
	top_level = true
	process_mode = Node.PROCESS_MODE_PAUSABLE


func is_active() -> bool:
	return active


func start() -> void:
	active = true


## Dipanggil saat pemain mati / game berhenti / ganti role.
func cancel() -> void:
	if active:
		finish(false)


func finish(refund: bool = false) -> void:
	if not active:
		return
	active = false
	finished.emit(refund)


func blocks_actions() -> bool:
	return false


func move_mult() -> float:
	return 1.0


func get_progress() -> float:
	return 0.0


func modify_incoming_damage(amount: float, _source_pos: Vector3) -> float:
	return amount


func on_melee_attack(_attacker: Node3D) -> bool:
	return false


func handle_input() -> void:
	pass


## Kode visual untuk pemain lain di multiplayer (lihat RemotePlayer.ULT_*).
func net_visual() -> int:
	return 0


# ---------------------------------------------------------------- utilitas bersama

func game_active() -> bool:
	var game := get_tree().current_scene
	if player == null or player.is_dead:
		return false
	return not (game and game.has_method("is_game_active") and not game.is_game_active())


func cam_forward() -> Vector3:
	return -camera.global_transform.basis.z


func world_parent() -> Node:
	return player.get_parent()


## Titik tengah & radius kapsul collider musuh: [titik atas sumbu, titik bawah, radius].
static func enemy_capsule(en: Node3D) -> Array:
	var r := 0.55
	var h := 1.8
	var c := en.global_position + Vector3(0, 0.9, 0)
	var cs := en.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if cs and cs.shape is CapsuleShape3D:
		var shape := cs.shape as CapsuleShape3D
		r = shape.radius
		h = shape.height
		c = cs.global_position
	var half := maxf(0.0, h * 0.5 - r)
	return [c + Vector3(0, half, 0), c - Vector3(0, half, 0), r]


static func enemy_center(en: Node3D) -> Vector3:
	var cap := enemy_capsule(en)
	return ((cap[0] as Vector3) + (cap[1] as Vector3)) * 0.5


## Musuh hidup (hp > 0) dalam radius horizontal dari titik pusat.
func enemies_in_radius(center: Vector3, radius: float) -> Array:
	var out: Array = []
	for en in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(en) or ("hp" in en and en.hp <= 0.0):
			continue
		var d := Vector2(en.global_position.x - center.x, en.global_position.z - center.z).length()
		var r: float = enemy_capsule(en)[2]
		if d <= radius + r:
			out.append(en)
	return out


static func unshaded(col: Color, additive: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	if additive or col.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return m


func mesh_instance(mesh: Mesh, mat: Material, parent: Node = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(parent if parent else self).add_child(mi)
	return mi


## Cincin datar di tanah (torus pipih), dipakai banyak ultimate.
func ground_ring(radius: float, thickness: float, mat: Material) -> MeshInstance3D:
	var t := TorusMesh.new()
	t.inner_radius = maxf(0.01, radius - thickness)
	t.outer_radius = radius
	t.rings = 48
	t.ring_segments = 4
	var mi := mesh_instance(t, mat)
	mi.top_level = true
	return mi
