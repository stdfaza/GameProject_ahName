extends Area3D

var speed: float = 24.0
var damage: float = 22.0
var direction: Vector3 = Vector3.FORWARD
var life_time: float = 5.0
var is_parried: bool = false
var source: Node3D = null          # musuh penembak (dipakai Aegis untuk memantulkan balik)
var parry_bonus: bool = true       # false = tidak memakai bonus x3 parry ke boss

# --- Multiplayer ---
# Bola api disimulasikan di semua komputer (gerak lurus, deterministik).
# Damage ke pemain hanya dihitung di komputer pemain itu sendiri; damage bola api
# pantulan ke musuh hanya dihitung di host. Parry & hancur disiarkan ke semua.
var net_id: int = 0
var net_silent: bool = false
var net_remote_parry: bool = false
var parrier_peer: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	monitoring = true
	monitorable = true
	body_entered.connect(_on_body_entered)
	area_entered.connect(_on_area_entered)
	add_to_group("fireballs")


func setup(dir: Vector3, spd: float = 24.0, dmg: float = 22.0, size: float = 1.0) -> void:
	direction = dir.normalized()
	speed = spd
	damage = dmg
	# Ukuran visual saja (collider tetap) supaya fisika stabil.
	var mesh: MeshInstance3D = get_node_or_null("Mesh")
	if mesh:
		mesh.scale = Vector3.ONE * size


func _process(delta: float) -> void:
	global_position += direction * speed * delta
	life_time -= delta
	if life_time <= 0.0:
		queue_free()


func parry(new_dir: Vector3) -> void:
	if is_parried:
		return
	is_parried = true
	direction = new_dir.normalized()
	speed = 50.0
	damage = 100.0
	life_time = 4.0
	if not net_remote_parry:
		parrier_peer = Net.my_id() if Net.active else 0
		if NetGame.on():
			call_deferred("_net_send_parry")      # setelah Aegis mengatur speed/damage
	# Warna berubah jadi cyan listrik
	var mesh: MeshInstance3D = get_node_or_null("Mesh")
	if mesh:
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.albedo_color = Color(0.2, 0.9, 1.0)
		mat.emission_enabled = true
		mat.emission = Color(0.3, 1.0, 1.0)
		mat.emission_energy_multiplier = 3.0
		mesh.material_override = mat


func _net_send_parry() -> void:
	if NetGame.on() and is_inside_tree():
		NetGame.instance.fireball_parried(self)


func net_destroy() -> void:
	## Hancurkan bola api ini di semua komputer.
	if NetGame.on() and not net_silent:
		net_silent = true
		NetGame.instance.fireball_destroyed(self)
	queue_free()


func _on_body_entered(body: Node3D) -> void:
	if is_parried:
		if body.is_in_group("enemies"):
			if NetGame.client():
				queue_free()                          # salinan klien: damage dihitung host
				return
			Net.damage_source_override = parrier_peer
			# Boss menerima damage parry berlipat (take_parry_hit).
			if parry_bonus and body.has_method("take_parry_hit"):
				body.take_parry_hit(damage)
			elif body.has_method("take_damage"):
				body.take_damage(damage, global_position, direction * 15.0, false)
			Net.damage_source_override = 0
			net_destroy()
		elif not body.is_in_group("player"):
			queue_free()
	else:
		if body.is_in_group("player"):
			if "is_puppet" in body and body.is_puppet:
				return                                # pemain lain: dihitung di komputernya
			if body.has_method("take_damage"):
				body.take_damage(damage, global_position)
			net_destroy()
		elif not body.is_in_group("enemies"):
			queue_free()


func _on_area_entered(_area: Area3D) -> void:
	pass
