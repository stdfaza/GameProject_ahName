class_name Shockwave
extends Node3D

## Gelombang kejut berbentuk cincin yang mengembang di lantai.
## Pemain yang sedang menapak lantai saat cincin lewat akan terkena damage.
## Cara menghindar: LOMPAT tepat saat cincin mendekat.

var radius: float = 0.5
var max_radius: float = 20.0
var speed: float = 14.0
var damage: float = 20.0
var band: float = 0.9            # tebal area kena
var color: Color = Color(1, 0.45, 0.1)
var already_hit: Array = []

var mesh_instance: MeshInstance3D
var torus: TorusMesh
var material: StandardMaterial3D


static func create(parent: Node, pos: Vector3, p_max_radius: float, p_speed: float, p_damage: float, p_color: Color = Color(1, 0.45, 0.1)) -> Shockwave:
	var s := Shockwave.new()
	s.max_radius = p_max_radius
	s.speed = p_speed
	s.damage = p_damage
	s.color = p_color
	parent.add_child(s)
	s.global_position = Vector3(pos.x, 0.08, pos.z)
	if NetGame.host():
		NetGame.instance.host_shockwave(pos, p_max_radius, p_speed, p_damage, p_color)
	return s


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	add_to_group("shockwaves")
	torus = TorusMesh.new()
	torus.rings = 48
	torus.ring_segments = 6
	material = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 3.0
	torus.material = material
	mesh_instance = MeshInstance3D.new()
	mesh_instance.mesh = torus
	mesh_instance.scale = Vector3(1, 0.25, 1)   # pipih seperti riak di lantai
	add_child(mesh_instance)
	_update_mesh()


func _physics_process(delta: float) -> void:
	radius += speed * delta
	_update_mesh()

	if damage > 0.0:
		for p in get_tree().get_nodes_in_group("player"):
			if p in already_hit or ("is_puppet" in p and p.is_puppet):
				continue                          # pemain lain dihitung di komputernya
			var d := Vector2(p.global_position.x - global_position.x, p.global_position.z - global_position.z).length()
			if absf(d - radius) <= band and p.is_on_floor():
				already_hit.append(p)
				if p.has_method("take_damage"):
					p.take_damage(damage, global_position)

	if radius >= max_radius:
		queue_free()


func _update_mesh() -> void:
	torus.inner_radius = maxf(0.01, radius - 0.35)
	torus.outer_radius = radius + 0.35
	# memudar menjelang radius maksimum
	var fade := clampf(1.0 - radius / max_radius, 0.0, 1.0)
	material.albedo_color.a = 0.35 + 0.65 * fade
