class_name NetGame
extends Node

## Sinkronisasi gameplay co-op (anak dari Main, path /root/Main/NetGame di semua komputer).
##
## Pembagian otoritas:
##   HOST   : AI musuh, wave, boss, kematian musuh, kredit kill, game over/victory.
##   PEMILIK: gerak & HP pemainnya sendiri (respons instan), parry, perisai,
##            damage bola api / shockwave ke dirinya sendiri.
##   KLIEN  : menampilkan musuh sebagai puppet (posisi, animasi, warna dari host);
##            damage ke musuh dikirim ke host sebagai "request" lalu host yang menerapkan.
##
## Laju kirim: state pemain 20 Hz & state musuh 15 Hz (unreliable, channel 1 & 2);
## event (spawn, mati, damage, parry, banner) reliable di channel 0.

const PLAYER_RATE: float = 1.0 / 20.0
const ENEMY_RATE: float = 1.0 / 15.0
const ANIMS: Array[StringName] = [&"default", &"spawn", &"attack", &"special", &"death"]

static var instance: NetGame = null

var main: Node
# Scene dimuat saat dipakai (load), BUKAN preload: enemy.gd / fireball.gd memakai
# kelas NetGame, sehingga preload di sini membentuk siklus dan Godot memberi
# PackedScene kosong ("node count is 0") di komputer klien.
const ENEMY_SCENE := "res://scenes/enemy.tscn"
const BOSS_SCENE := "res://scenes/boss.tscn"
const FIREBALL_SCENE := "res://scenes/fireball.tscn"
const BULLET_SCENE := "res://scenes/bullet.tscn"


static func _spawn(path: String) -> Node:
	var scene := load(path) as PackedScene
	if scene == null:
		push_error("[NetGame] Gagal memuat scene " + path)
		return null
	return scene.instantiate()

var puppets: Dictionary = {}          # peer_id -> RemotePlayer
var enemies: Dictionary = {}          # net_id -> Enemy
var fireballs: Dictionary = {}        # net_id -> fireball
var next_enemy_id: int = 1
var next_fb_id: int = 1
var downed: Dictionary = {}           # host: peer_id -> true
var player_t: float = 0.0
var enemy_t: float = 0.0
var shot_queue: Array = []            # [kind, dir] yang dikirim sekali per frame


static func on() -> bool:
	return instance != null and Net.active


static func host() -> bool:
	return instance != null and Net.is_host()


static func client() -> bool:
	return instance != null and Net.is_client()


func _ready() -> void:
	instance = self
	process_mode = Node.PROCESS_MODE_ALWAYS
	Net.player_left.connect(_on_player_left)


func _exit_tree() -> void:
	if instance == self:
		instance = null


# =====================================================================
# SIKLUS PERTANDINGAN
# =====================================================================

func begin_match() -> void:
	clear_match()
	for id in Net.sorted_ids():
		if id == Net.my_id():
			continue
		var info: Dictionary = Net.players[id]
		var rp := RemotePlayer.new()
		rp.name = "Remote_%d" % id
		rp.setup(id, info["name"], info["role"])
		main.add_child(rp)
		rp.global_position = spawn_point_for(id)
		puppets[id] = rp


func clear_match() -> void:
	for p in puppets.values():
		if is_instance_valid(p):
			p.queue_free()
	puppets.clear()
	for e in enemies.values():
		if is_instance_valid(e):
			e.queue_free()
	enemies.clear()
	for f in fireballs.values():
		if is_instance_valid(f):
			f.queue_free()
	fireballs.clear()
	downed.clear()
	shot_queue.clear()


func spawn_point_for(peer_id: int) -> Vector3:
	var ids := Net.sorted_ids()
	var i := maxi(ids.find(peer_id), 0)
	return Vector3(-4.5 + 3.0 * i, 1.0, 10.0)


func _on_player_left(peer_id: int) -> void:
	if puppets.has(peer_id):
		if is_instance_valid(puppets[peer_id]):
			puppets[peer_id].queue_free()
		puppets.erase(peer_id)
	downed.erase(peer_id)
	if Net.is_host() and Net.in_game:
		main.show_banner("PLAYER LEFT", "A teammate disconnected.")
		_check_all_down()


# =====================================================================
# LOOP KIRIM STATE
# =====================================================================

func _process(delta: float) -> void:
	if not Net.active or not Net.in_game:
		return
	var p: Node = main.player
	player_t -= delta
	if player_t <= 0.0 and p:
		player_t = PLAYER_RATE
		var ult_code := 0
		if p.has_method("get_net_ult_code"):
			ult_code = p.get_net_ult_code()
		_player_state.rpc(p.global_position, p.rotation.y, p.look_pitch, p.hp, p.max_hp,
			p.current_weapon, p.is_dead, ult_code, p.role_id)

	if Net.is_host():
		enemy_t -= delta
		if enemy_t <= 0.0:
			enemy_t = ENEMY_RATE
			_send_enemy_states()


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _player_state(pos: Vector3, yaw: float, pitch: float, hp: float, max_hp: float,
		weapon: int, dead: bool, ult_code: int, role: String) -> void:
	var id := multiplayer.get_remote_sender_id()
	var rp: RemotePlayer = puppets.get(id)
	if rp and is_instance_valid(rp):
		rp.apply_state(pos, yaw, pitch, hp, max_hp, weapon, dead, ult_code, role)


func _send_enemy_states() -> void:
	var data: Array = []
	for id in enemies:
		var e = enemies[id]
		if not is_instance_valid(e) or e.state == Enemy.State.DEAD:
			continue
		var anim := 0
		if e.sprite:
			anim = maxi(ANIMS.find(e.sprite.animation), 0)
		var mod: Color = e.sprite.modulate if e.sprite else Color.WHITE
		data.append([id, e.global_position, anim, mod, e.hp, e.sprite.speed_scale if e.sprite else 1.0])
	if not data.is_empty():
		_enemy_states.rpc(data)


@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _enemy_states(data: Array) -> void:
	for row in data:
		var e = enemies.get(row[0])
		if e == null or not is_instance_valid(e):
			continue
		e.net_apply(row[1], ANIMS[clampi(row[2], 0, ANIMS.size() - 1)], row[3], row[4], row[5])
		if e.is_boss:
			main._on_boss_hp_changed(row[4], e.max_hp)


# =====================================================================
# MUSUH
# =====================================================================

## HOST: dipanggil main setelah musuh/boss dibuat.
func host_register_enemy(e: Node, is_boss_flag: bool, m_type: String, hp_wave: int, elite: bool) -> void:
	var id := next_enemy_id
	next_enemy_id += 1
	e.net_id = id
	enemies[id] = e
	_spawn_enemy.rpc(id, is_boss_flag, m_type, hp_wave, elite, e.global_position)


@rpc("authority", "call_remote", "reliable")
func _spawn_enemy(id: int, is_boss_flag: bool, m_type: String, hp_wave: int, elite: bool, pos: Vector3) -> void:
	var e = _spawn(BOSS_SCENE if is_boss_flag else ENEMY_SCENE)
	if e == null:
		return
	e.net_puppet = true
	e.net_id = id
	main.add_child(e)
	e.global_position = pos
	e.net_target_pos = pos
	if not is_boss_flag:
		e.setup(m_type, hp_wave)
		if elite:
			e.make_elite()
	else:
		main.boss = e
		main.show_boss_bar(e.max_hp)
		if main.player:
			main.player.add_shake(0.6)
	enemies[id] = e


## HOST: musuh mati. Kredit kill ke pemberi damage terakhir, lalu beri tahu semua.
func host_enemy_died(e: Node, exploded: bool) -> void:
	var id: int = e.net_id
	if id == 0:
		return
	if not e.no_style_reward:
		var killer: int = e.last_hit_peer
		if killer == 0 or killer == Net.my_id():
			if main.player:
				main.player.on_enemy_killed(e)
		elif Net.players.has(killer):
			_kill_credit.rpc_id(killer, id)
	enemies.erase(id)
	_enemy_died.rpc(id, exploded)


@rpc("authority", "call_remote", "reliable")
func _kill_credit(id: int) -> void:
	var e = enemies.get(id)
	if e and is_instance_valid(e) and main.player:
		main.player.on_enemy_killed(e)


@rpc("authority", "call_remote", "reliable")
func _enemy_died(id: int, exploded: bool) -> void:
	var e = enemies.get(id)
	enemies.erase(id)
	if e == null or not is_instance_valid(e):
		return
	if exploded:
		# shockwave ledakan sudah dikirim host lewat Shockwave.create
		Fx.burst(main, e.global_position + Vector3(0, 1.0, 0), Color(1.0, 0.9, 0.5), 26, 16.0, 0.18, 0.6, -14.0)
	if e.is_boss:
		main.boss = null
		main.hide_boss_bar()
	e.die()


## KLIEN -> HOST: damage / knockback / slow ke musuh.
func request_damage(e: Node, dmg: float, pos: Vector3, impulse: Vector3, cryo: bool) -> void:
	_req_damage.rpc_id(1, e.net_id, dmg, pos, impulse, cryo)


func request_knockback(e: Node, force: Vector3) -> void:
	_req_knockback.rpc_id(1, e.net_id, force)


func request_slow(e: Node, mult: float, duration: float) -> void:
	_req_slow.rpc_id(1, e.net_id, mult, duration)


func _host_enemy(id: int) -> Node:
	var e = enemies.get(id)
	if e == null or not is_instance_valid(e) or e.state == Enemy.State.DEAD:
		return null
	return e


@rpc("any_peer", "call_remote", "reliable")
func _req_damage(id: int, dmg: float, pos: Vector3, impulse: Vector3, cryo: bool) -> void:
	if not Net.is_host():
		return
	var e := _host_enemy(id)
	if e == null:
		return
	Net.damage_source_override = multiplayer.get_remote_sender_id()
	e.take_damage(dmg, pos, impulse, cryo)
	Net.damage_source_override = 0


@rpc("any_peer", "call_remote", "reliable")
func _req_knockback(id: int, force: Vector3) -> void:
	var e := _host_enemy(id)
	if e and Net.is_host():
		e.apply_knockback(force)


@rpc("any_peer", "call_remote", "reliable")
func _req_slow(id: int, mult: float, duration: float) -> void:
	var e := _host_enemy(id)
	if e and Net.is_host():
		e.apply_slow(mult, duration)


# =====================================================================
# DAMAGE KE PEMAIN LAIN (HOST -> PEMILIK)
# =====================================================================

func forward_hurt(peer_id: int, amount: float, hit_pos: Vector3) -> void:
	_hurt.rpc_id(peer_id, amount, hit_pos)


func forward_melee(peer_id: int, dmg: float, attacker: Node3D) -> void:
	var aid: int = attacker.net_id if attacker and "net_id" in attacker else 0
	_melee.rpc_id(peer_id, dmg, aid)


@rpc("authority", "call_remote", "reliable")
func _hurt(amount: float, hit_pos: Vector3) -> void:
	if main.player:
		main.player.take_damage(amount, hit_pos)


@rpc("authority", "call_remote", "reliable")
func _melee(dmg: float, attacker_id: int) -> void:
	if main.player:
		var e = enemies.get(attacker_id)
		main.player.receive_melee(dmg, e if (e and is_instance_valid(e)) else null)


# =====================================================================
# BOLA API
# =====================================================================

func host_fireball_spawned(fb: Node, pos: Vector3, dir: Vector3, spd: float, dmg: float, size: float, src: Node) -> void:
	var id := next_fb_id
	next_fb_id += 1
	_track_fireball(fb, id)
	var src_id: int = src.net_id if src and "net_id" in src else 0
	_spawn_fireball.rpc(id, pos, dir, spd, dmg, size, src_id)


func _track_fireball(fb: Node, id: int) -> void:
	fb.net_id = id
	fireballs[id] = fb
	fb.tree_exiting.connect(func(): fireballs.erase(id))


@rpc("authority", "call_remote", "reliable")
func _spawn_fireball(id: int, pos: Vector3, dir: Vector3, spd: float, dmg: float, size: float, src_id: int) -> void:
	var fb = _spawn(FIREBALL_SCENE)
	if fb == null:
		return
	main.add_child(fb)
	fb.global_position = pos
	fb.source = enemies.get(src_id)
	fb.setup(dir, spd, dmg, size)
	_track_fireball(fb, id)


func fireball_destroyed(fb: Node) -> void:
	if fb.net_id != 0:
		_fireball_destroyed.rpc(fb.net_id)


@rpc("any_peer", "call_remote", "reliable")
func _fireball_destroyed(id: int) -> void:
	var fb = fireballs.get(id)
	if fb and is_instance_valid(fb):
		fb.net_silent = true
		fb.queue_free()


func fireball_parried(fb: Node) -> void:
	if fb.net_id == 0:
		return
	_fireball_parried.rpc(fb.net_id, fb.global_position, fb.direction, fb.speed, fb.damage, fb.parry_bonus, Net.my_id())


@rpc("any_peer", "call_remote", "reliable")
func _fireball_parried(id: int, pos: Vector3, dir: Vector3, spd: float, dmg: float, bonus: bool, parrier: int) -> void:
	var fb = fireballs.get(id)
	if fb == null or not is_instance_valid(fb) or fb.is_parried:
		return
	fb.net_remote_parry = true
	fb.global_position = pos
	fb.parry(dir)
	fb.speed = spd
	fb.damage = dmg
	fb.parry_bonus = bonus
	fb.parrier_peer = parrier


# =====================================================================
# SHOCKWAVE, TEMBAKAN & EFEK VISUAL
# =====================================================================

func host_shockwave(pos: Vector3, max_r: float, spd: float, dmg: float, col: Color) -> void:
	_spawn_shockwave.rpc(pos, max_r, spd, dmg, col)


@rpc("authority", "call_remote", "reliable")
func _spawn_shockwave(pos: Vector3, max_r: float, spd: float, dmg: float, col: Color) -> void:
	Shockwave.create(main, pos, max_r, spd, dmg, col)


## Tembakan pemain lokal dikirim sebagai visual (tanpa damage) ke pemain lain.
func queue_shot(kind: int, dir: Vector3) -> void:
	if shot_queue.is_empty():
		call_deferred("_flush_shots")
	shot_queue.append([kind, dir])


func _flush_shots() -> void:
	if shot_queue.is_empty() or not Net.active:
		shot_queue.clear()
		return
	_remote_shots.rpc(shot_queue.duplicate())
	shot_queue.clear()


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _remote_shots(shots: Array) -> void:
	var rp: RemotePlayer = puppets.get(multiplayer.get_remote_sender_id())
	if rp == null or not is_instance_valid(rp):
		return
	var origin := rp.muzzle_position()
	for s in shots:
		var b = _spawn(BULLET_SCENE)
		if b == null:
			return
		b.visual_only = true
		main.add_child(b)
		b.global_position = origin
		b.setup(s[1], 0.0, int(s[0]) == 2, rp, int(s[0]))


## Efek ultimate yang perlu dilihat semua orang (mis. nuklir Apocalypse).
func broadcast_fx(kind: String, pos: Vector3) -> void:
	if Net.active:
		_remote_fx.rpc(kind, pos)


@rpc("any_peer", "call_remote", "reliable")
func _remote_fx(kind: String, pos: Vector3) -> void:
	if kind == "nuke_warning":
		_remote_nuke(pos)


func _remote_nuke(pos: Vector3) -> void:
	# Lingkaran merah berkedip 2,4 dtk lalu ledakan visual (damage dihitung pemiliknya).
	var ring := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = 9.65
	t.outer_radius = 10.0
	t.rings = 48
	t.ring_segments = 4
	ring.mesh = t
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(1.0, 0.12, 0.08, 0.9)
	ring.material_override = m
	main.add_child(ring)
	ring.global_position = pos + Vector3(0, 0.07, 0)
	var tw := ring.create_tween()
	tw.set_loops(6)
	tw.tween_property(m, "albedo_color:a", 0.25, 0.2)
	tw.tween_property(m, "albedo_color:a", 0.9, 0.2)
	await get_tree().create_timer(2.4, false).timeout
	if is_instance_valid(ring):
		ring.queue_free()
	var c := pos + Vector3(0, 1.0, 0)
	Shockwave.create(main, pos, 24.0, 34.0, 0.0, Color(1.0, 0.55, 0.1))
	Fx.burst(main, c, Color(1.0, 0.92, 0.6), 40, 24.0, 0.35, 0.7, -10.0, Vector3.UP, 180.0, Color(1.0, 0.55, 0.1))
	Fx.burst(main, c, Color(0.25, 0.22, 0.22), 30, 5.0, 0.7, 2.2, 2.5, Vector3.UP, 50.0, Color(0.08, 0.07, 0.07))
	Fx.light_flash(main, c + Vector3(0, 3, 0), Color(1.0, 0.92, 0.6), 14.0, 40.0, 0.6)
	if main.player:
		var dist: float = main.player.global_position.distance_to(pos)
		main.player.add_shake(clampf(1.1 - dist / 45.0, 0.2, 0.8))
		main.player.play_fx("explode")


# =====================================================================
# MATI, BANGKIT, AKHIR PERMAINAN
# =====================================================================

func report_down() -> void:
	if Net.is_host():
		_host_on_down(1)
	else:
		_report_down.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _report_down() -> void:
	if Net.is_host():
		_host_on_down(multiplayer.get_remote_sender_id())


func _host_on_down(peer_id: int) -> void:
	downed[peer_id] = true
	var pname: String = Net.players.get(peer_id, {}).get("name", "?")
	main.show_banner("%s IS DOWN" % pname.to_upper(), "Survive until the next wave to bring them back.")
	_check_all_down()


func _check_all_down() -> void:
	if not Net.is_host() or not Net.in_game:
		return
	for id in Net.players:
		if not downed.has(id):
			return
	_game_over.rpc()


## HOST: semua pemain yang tumbang bangkit di awal wave berikutnya.
func host_revive_all() -> void:
	if downed.is_empty():
		return
	downed.clear()
	_revive_all.rpc()


@rpc("authority", "call_local", "reliable")
func _revive_all() -> void:
	if main.player and main.player.is_dead and main.player.has_method("revive"):
		main.player.revive(spawn_point_for(Net.my_id()))


@rpc("authority", "call_local", "reliable")
func _game_over() -> void:
	main.mp_show_end(false)


func host_victory() -> void:
	_victory.rpc()


@rpc("authority", "call_local", "reliable")
func _victory() -> void:
	main.mp_show_end(true)


func host_banner(title: String, sub: String) -> void:
	_banner.rpc(title, sub)


@rpc("authority", "call_remote", "reliable")
func _banner(title: String, sub: String) -> void:
	main.show_banner(title, sub)


func host_wave_text(text: String) -> void:
	_wave_text.rpc(text)


@rpc("authority", "call_remote", "reliable")
func _wave_text(text: String) -> void:
	if main.player:
		main.player.set_wave_text(text)


func host_boss_phase(p: int) -> void:
	_boss_phase.rpc(p)


@rpc("authority", "call_remote", "reliable")
func _boss_phase(p: int) -> void:
	var roman = ["I", "II", "III"][clampi(p - 1, 0, 2)]
	main.boss_phase_label.text = "INFERNO WARDEN  |  PHASE " + roman
	var b = main.boss
	if b and is_instance_valid(b):
		b.base_modulate = Color(1.8, 0.6, 0.4) if p == 2 else Color(2.2, 0.45, 0.3)


func host_boss_slain() -> void:
	_boss_slain.rpc()


@rpc("authority", "call_remote", "reliable")
func _boss_slain() -> void:
	if main.player:
		main.player.invulnerable = true
	for f in fireballs.values():
		if is_instance_valid(f):
			f.net_silent = true
			f.queue_free()
