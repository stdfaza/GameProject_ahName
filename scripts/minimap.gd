class_name Minimap
extends Control

## Minimap pojok kiri atas.
## - Berputar mengikuti arah hadap pemain (depan = atas), pemain di tengah.
## - Menampilkan lantai arena, 25 pilar, musuh (elite emas, boss besar),
##   bola api, dan musuh di luar jangkauan sebagai titik di tepi peta.
## - Digambar dengan _draw pada koordinat bulat (tampilan piksel tajam),
##   diperbarui 30 kali per detik supaya ringan.

const MAP_SIZE: float = 168.0
const VIEW_RANGE: float = 40.0          # radius dunia yang terlihat
const ARENA_HALF: float = 80.0
const REDRAW_INTERVAL: float = 1.0 / 30.0

const COL_BG := Color(0.05, 0.02, 0.015, 0.72)
const COL_FLOOR := Color(0.2, 0.07, 0.035, 0.85)
const COL_BORDER := Color(1.0, 0.45, 0.1, 0.9)
const COL_SPIRE := Color(0.55, 0.22, 0.1)
const COL_ENEMY := Color(1.0, 0.2, 0.12)
const COL_ELITE := Color(1.0, 0.8, 0.25)
const COL_BOSS := Color(1.0, 0.35, 0.05)
const COL_FIREBALL := Color(1.0, 0.6, 0.2)
const COL_PLAYER := Color(0.3, 1.0, 1.0)

var player: Node3D
var spires: Array = []                  # [Vector2 pos, float radius]
var redraw_t: float = 0.0
var blink_t: float = 0.0


func setup(p_player: Node3D) -> void:
	player = p_player


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	position = Vector2(14, 14)
	size = Vector2(MAP_SIZE, MAP_SIZE)
	custom_minimum_size = size
	call_deferred("_cache_spires")


func _cache_spires() -> void:
	spires.clear()
	var game := get_tree().current_scene
	if game == null:
		return
	var arena: Node = game.get_node_or_null("Arena")
	if arena == null:
		return
	for body in arena.get_children():
		if body is StaticBody3D and String(body.name).begins_with("Spire"):
			var r := 1.0
			for ch in body.get_children():
				if ch is CollisionShape3D and ch.shape is CylinderShape3D:
					r = ch.shape.radius
			spires.append([Vector2(body.global_position.x, body.global_position.z), r])


func _process(delta: float) -> void:
	var game := get_tree().current_scene
	visible = player != null and game != null and game.has_method("is_game_active") and game.is_game_active()
	if not visible:
		return
	blink_t += delta
	redraw_t -= delta
	if redraw_t <= 0.0:
		redraw_t = REDRAW_INTERVAL
		queue_redraw()


func _to_map(world: Vector2, origin: Vector2, yaw: float) -> Vector2:
	# dunia (x, z) -> piksel peta, diputar supaya arah hadap pemain = atas
	var d := (world - origin).rotated(-yaw)
	# forward pemain = -Z dunia; setelah rotasi, -Z menjadi atas (y negatif)
	return Vector2(MAP_SIZE * 0.5, MAP_SIZE * 0.5) + d * (MAP_SIZE * 0.5 / VIEW_RANGE)


func _draw() -> void:
	if player == null:
		return
	var center := Vector2(MAP_SIZE, MAP_SIZE) * 0.5
	var origin := Vector2(player.global_position.x, player.global_position.z)
	# yaw: rotasi pemain di sumbu Y. Vector2(x, z).rotated(-yaw) mengembalikan arah lokal.
	var yaw: float = -player.global_rotation.y
	var px := MAP_SIZE * 0.5 / VIEW_RANGE

	draw_rect(Rect2(Vector2.ZERO, size), COL_BG, true)

	# lantai arena (persegi diputar)
	var corners := PackedVector2Array([
		_to_map(Vector2(-ARENA_HALF, -ARENA_HALF), origin, yaw),
		_to_map(Vector2(ARENA_HALF, -ARENA_HALF), origin, yaw),
		_to_map(Vector2(ARENA_HALF, ARENA_HALF), origin, yaw),
		_to_map(Vector2(-ARENA_HALF, ARENA_HALF), origin, yaw),
	])
	draw_colored_polygon(corners, COL_FLOOR)
	for i in range(4):
		draw_line(corners[i], corners[(i + 1) % 4], COL_BORDER, 2.0)

	# pilar
	for s in spires:
		var p := _to_map(s[0], origin, yaw)
		if p.x < -10 or p.y < -10 or p.x > MAP_SIZE + 10 or p.y > MAP_SIZE + 10:
			continue
		draw_circle(p.floor(), maxf(2.0, float(s[1]) * px), COL_SPIRE)

	# bola api
	for fb in get_tree().get_nodes_in_group("fireballs"):
		var p := _to_map(Vector2(fb.global_position.x, fb.global_position.z), origin, yaw)
		if Rect2(Vector2.ZERO, size).has_point(p):
			draw_rect(Rect2(p.floor() - Vector2(1, 1), Vector2(2, 2)), COL_FIREBALL)

	# musuh
	var margin := 4.0
	for en in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(en) or ("hp" in en and en.hp <= 0.0):
			continue
		var p := _to_map(Vector2(en.global_position.x, en.global_position.z), origin, yaw)
		var is_boss: bool = "is_boss" in en and en.is_boss
		var is_elite: bool = "is_elite" in en and en.is_elite
		var col := COL_BOSS if is_boss else (COL_ELITE if is_elite else COL_ENEMY)
		var sz := 8.0 if is_boss else (5.0 if is_elite else 4.0)
		var inside := Rect2(Vector2(margin, margin), size - Vector2(margin, margin) * 2.0).has_point(p)
		if not inside:
			# musuh di luar jangkauan: tempel di tepi peta, lebih redup
			var dir := (p - center)
			var t := minf((MAP_SIZE * 0.5 - margin) / maxf(absf(dir.x), 0.001), (MAP_SIZE * 0.5 - margin) / maxf(absf(dir.y), 0.001))
			p = center + dir * minf(t, 1.0)
			col.a = 0.5
			sz = maxf(3.0, sz - 2.0)
		if is_boss and int(blink_t * 4.0) % 2 == 0:
			sz += 2.0
		draw_rect(Rect2(p.floor() - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), col)

	# pemain: segitiga di tengah menghadap atas + kerucut pandang samar
	draw_colored_polygon(PackedVector2Array([center, center + Vector2(-26, -40), center + Vector2(26, -40)]), Color(0.3, 1.0, 1.0, 0.08))
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(0, -6), center + Vector2(-4, 4), center + Vector2(4, 4)]), COL_PLAYER)

	# penanda utara
	var north := _to_map(origin + Vector2(0, -1000), origin, yaw)
	var ndir := (north - center).normalized()
	var npos := center + ndir * (MAP_SIZE * 0.5 - 9.0)
	draw_string(ThemeDB.fallback_font, npos.floor() + Vector2(-4, 4), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, COL_BORDER)

	draw_rect(Rect2(Vector2.ZERO, size), COL_BORDER, false, 2.0)
