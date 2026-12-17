class_name Enemy
extends CharacterBody3D

## Musuh dengan Finite State Machine dan pathfinding A* (grid dari main.gd).
## Setiap tipe monster punya serangan khas (special) dan selalu memberi
## ancang-ancang (telegraph) sebelum menyerang supaya adil bagi pemain.

signal died(enemy: Enemy)

enum State { SPAWN, CHASE, ATTACK, STAGGER, LUNGE, FUSE, DEAD }

@export var monster_type: String = "devil"
var max_hp: float = 35.0
var hp: float = 35.0
var move_speed: float = 4.0
var scale_factor: float = 2.8
var is_ranged: bool = true
var special: String = ""
var is_elite: bool = false
var is_boss: bool = false
var attack_cooldown: float = 2.6
var attack_timer: float = 0.0
var windup_timer: float = -1.0       # >= 0 berarti sedang ancang-ancang
var base_modulate: Color = Color.WHITE
var flash_timer: float = 0.0
var no_style_reward: bool = false
var hit_punch: float = 0.0              # 0..1, sprite memipih sesaat saat terkena
var slow_mult: float = 1.0              # < 1 saat diperlambat (pasif cryo MAGE)
var slow_t: float = 0.0
const SLOW_TINT := Color(0.55, 0.85, 1.4)

# Durasi animasi dari pack (frame / fps), lihat tools/build_monster_sheets.py
const SPAWN_TIME: float = 7.0 / 12.0
const DEATH_TIME: float = 10.0 / 14.0

var state: State = State.CHASE
var state_time: float = 0.0

# Hysteresis: jarak masuk dan keluar ATTACK dibuat berbeda.
var attack_enter_range: float = 22.0
var attack_exit_range: float = 26.0

const MELEE_ENTER_RANGE: float = 2.6
const MELEE_EXIT_RANGE: float = 3.4
const MELEE_HIT_RANGE: float = 2.8
const MELEE_DAMAGE: float = 14.0
const STAGGER_TIME: float = 0.35

# Hound: terkam
const LUNGE_WINDUP: float = 0.35
const LUNGE_DURATION: float = 0.35
const LUNGE_SPEED: float = 21.0
const LUNGE_DAMAGE: float = 18.0
var lunge_cd: float = 1.5
var lunge_dir: Vector3 = Vector3.ZERO
var lunge_hit: bool = false

# Lantern: kamikaze
const FUSE_TIME: float = 0.85
const EXPLODE_RADIUS: float = 4.5
const EXPLODE_DAMAGE: float = 28.0

# Pathfinding
const REPATH_INTERVAL: float = 0.35
const WAYPOINT_REACHED: float = 0.6
var path: PackedVector3Array = PackedVector3Array()
var repath_timer: float = 0.0
var has_line_of_sight: bool = false

var player: Node3D = null
var gravity: float = 24.0

# --- Multiplayer ---
var net_id: int = 0                     # id jaringan (diberikan host)
var net_puppet: bool = false            # true di KLIEN: tanpa AI, mengikuti state dari host
var net_target_pos: Vector3 = Vector3.ZERO
var last_hit_peer: int = 0              # pemain yang terakhir memberi damage (kredit kill)
var exploded: bool = false

@onready var sprite: AnimatedSprite3D = $AnimatedSprite3D
@onready var collision_shape: CollisionShape3D = $CollisionShape3D
var fireball_scene: PackedScene = null       # dimuat di _ready (hindari siklus preload dengan NetGame)

# special:
#   lunge    = menerkam dari jarak menengah
#   slam     = hantaman tanah, memancarkan cincin shockwave (bisa dilompati)
#   spread   = 3 bola api menyebar
#   fast     = bola api kecil yang sangat cepat
#   heavy    = bola api besar, lambat, sakit
#   kamikaze = mendekat lalu meledak
#   tank     = tahan dorongan dan damage
const MONSTER_SPECS = {
	"devil": {"scale": 2.8, "speed": 4.0, "hp_mult": 1.0, "shoots": true, "special": ""},
	"golem": {"scale": 3.4, "speed": 2.5, "hp_mult": 2.2, "shoots": false, "special": "slam"},
	"hound": {"scale": 2.4, "speed": 5.5, "hp_mult": 0.8, "shoots": false, "special": "lunge"},
	"dragon": {"scale": 3.6, "speed": 3.2, "hp_mult": 2.5, "shoots": true, "special": "spread"},
	"elemental": {"scale": 2.2, "speed": 5.0, "hp_mult": 0.6, "shoots": true, "special": "fast"},
	"flower": {"scale": 2.5, "speed": 2.0, "hp_mult": 1.3, "shoots": true, "special": ""},
	"ghost": {"scale": 2.4, "speed": 4.5, "hp_mult": 0.8, "shoots": true, "special": ""},
	"lantern": {"scale": 2.2, "speed": 4.2, "hp_mult": 0.9, "shoots": false, "special": "kamikaze"},
	"magma": {"scale": 2.0, "speed": 2.2, "hp_mult": 0.9, "shoots": true, "special": "heavy"},
	"crab": {"scale": 2.4, "speed": 3.2, "hp_mult": 1.1, "shoots": false, "special": "tank"}
}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	add_to_group("enemies")
	fireball_scene = load("res://scenes/fireball.tscn")
	attack_timer = randf_range(0.6, 1.8)
	repath_timer = randf_range(0.0, REPATH_INTERVAL)
	find_player()
	# Mulai dari state SPAWN: animasi bara berkumpul membentuk tubuh (frame 2-8 pack).
	state = State.SPAWN
	apply_specs()
	_on_enter_state(State.SPAWN)
	if sprite:
		sprite.animation_finished.connect(_on_anim_finished)


func setup(type_name: String, wave: int = 1) -> void:
	monster_type = type_name.to_lower()
	apply_specs(wave)


func apply_specs(wave: int = 1) -> void:
	var spec = MONSTER_SPECS.get(monster_type, MONSTER_SPECS["devil"])
	scale_factor = spec["scale"]
	move_speed = spec["speed"]
	is_ranged = spec["shoots"]
	special = spec["special"]
	var base_hp = 35.0 + float(wave) * 25.0
	max_hp = base_hp * spec["hp_mult"]
	hp = max_hp
	attack_cooldown = 2.6 if is_ranged else 1.5
	if special == "slam":
		attack_cooldown = 2.6
	if is_ranged:
		attack_enter_range = 22.0
		attack_exit_range = 26.0
	else:
		attack_enter_range = MELEE_ENTER_RANGE
		attack_exit_range = MELEE_EXIT_RANGE
		if special == "slam":
			attack_enter_range = 4.0
			attack_exit_range = 5.0

	if sprite:
		var frame_path = "res://assets/frames/" + monster_type + "_frames.tres"
		if ResourceLoader.exists(frame_path):
			sprite.sprite_frames = load(frame_path)
		play_anim("spawn" if state == State.SPAWN else "default")
	_apply_visual_scale()


func play_anim(anim_name: String, speed: float = 1.0) -> void:
	if sprite == null or sprite.sprite_frames == null:
		return
	if not sprite.sprite_frames.has_animation(anim_name):
		anim_name = "default"
	sprite.speed_scale = speed
	sprite.play(anim_name)


func _on_anim_finished() -> void:
	# Animasi sekali jalan (spawn / attack / special) kembali ke idle.
	if state == State.DEAD:
		queue_free()
		return
	if sprite.animation != &"default" and state != State.FUSE:
		play_anim("default", 1.3 if state == State.ATTACK else 1.0)


func make_elite() -> void:
	## Varian elite: lebih besar, lebih kuat, berwarna emas.
	is_elite = true
	max_hp *= 2.2
	hp = max_hp
	move_speed *= 1.15
	attack_cooldown *= 0.8
	scale_factor *= 1.3
	base_modulate = Color(1.7, 1.3, 0.45)
	_apply_visual_scale()
	if sprite:
		sprite.modulate = base_modulate


func _apply_visual_scale() -> void:
	if sprite:
		sprite.scale = Vector3.ONE * scale_factor
		# frame 64 px x pixel_size 0.01 = 0.64 unit, jadi titik tengah = 0.32 x skala
		sprite.position.y = 0.32 * scale_factor


func find_player() -> void:
	# Memilih pemain hidup terdekat (siap untuk mode co-op).
	var best: Node3D = null
	var best_dist := INF
	for p in get_tree().get_nodes_in_group("player"):
		if "is_dead" in p and p.is_dead:
			continue
		var d = global_position.distance_to(p.global_position)
		if d < best_dist:
			best_dist = d
			best = p
	player = best


func get_game() -> Node:
	return get_tree().current_scene


# =====================================================================
# FINITE STATE MACHINE
# =====================================================================

func change_state(new_state: State) -> void:
	if state == State.DEAD:
		return
	_on_exit_state(state)
	state = new_state
	state_time = 0.0
	_on_enter_state(state)


func _on_enter_state(s: State) -> void:
	if not sprite:
		return
	match s:
		State.SPAWN:
			play_anim("spawn")
		State.CHASE:
			if sprite.animation == &"default" or sprite.speed_scale == 0.0:
				play_anim("default", 1.0)
		State.ATTACK:
			sprite.speed_scale = 1.3
		State.STAGGER:
			sprite.speed_scale = 0.0                    # membeku sesaat saat terdorong
			sprite.modulate = Color(1.6, 1.6, 2.2)
		State.LUNGE:
			lunge_dir = Vector3.ZERO
			lunge_hit = false
			play_anim("attack", 0.9)
			sprite.modulate = Color(2.5, 0.6, 0.4)       # telegraph merah
		State.FUSE:
			# lentera membesar & menyala (frame special 61-77), dipas ke FUSE_TIME
			play_anim("special", (17.0 / 16.0) / FUSE_TIME)
		State.DEAD:
			play_anim("death")


func _on_exit_state(s: State) -> void:
	if s == State.ATTACK:
		windup_timer = -1.0                              # batalkan ancang-ancang
	if sprite and s != State.DEAD:
		sprite.modulate = base_modulate


func _update_flash(delta: float) -> void:
	if flash_timer > 0.0:
		flash_timer -= delta
		if flash_timer <= 0.0 and sprite and windup_timer < 0.0 and state in [State.CHASE, State.ATTACK]:
			sprite.modulate = base_modulate


func _update_hit_punch(delta: float) -> void:
	if hit_punch <= 0.0 or sprite == null:
		return
	hit_punch = maxf(0.0, hit_punch - delta * 7.0)
	sprite.scale = Vector3(scale_factor * (1.0 + 0.16 * hit_punch), scale_factor * (1.0 - 0.12 * hit_punch), scale_factor)


func _puppet_process(delta: float) -> void:
	## KLIEN: tidak ada AI. Posisi, animasi, dan warna mengikuti host (net_apply).
	state_time += delta
	_update_flash(delta)
	_update_hit_punch(delta)
	velocity = Vector3.ZERO
	global_position = global_position.lerp(net_target_pos, 1.0 - exp(-12.0 * delta))


func net_apply(pos: Vector3, anim: StringName, mod: Color, hp_val: float, anim_speed: float) -> void:
	if state == State.DEAD:
		return
	net_target_pos = pos
	hp = maxf(hp_val, 1.0)          # puppet tidak pernah mati sendiri; host yang memutuskan
	if sprite:
		if sprite.animation != anim and sprite.sprite_frames and sprite.sprite_frames.has_animation(anim):
			sprite.play(anim)
		sprite.speed_scale = anim_speed
		if flash_timer <= 0.0:
			sprite.modulate = mod


func _physics_process(delta: float) -> void:
	if net_puppet:
		_puppet_process(delta)
		return
	state_time += delta
	_update_flash(delta)
	_update_hit_punch(delta)
	_update_slow(delta)
	lunge_cd -= delta

	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = 0.0

	var game = get_game()
	if game and game.has_method("is_game_active") and not game.is_game_active():
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return

	if player == null or not is_instance_valid(player) or ("is_dead" in player and player.is_dead):
		find_player()
		if player == null:
			move_and_slide()
			return

	attack_timer -= delta
	var to_player := player.global_position - global_position
	to_player.y = 0.0
	var dist := to_player.length()

	match state:
		State.SPAWN:
			velocity.x = 0.0
			velocity.z = 0.0
			if state_time >= SPAWN_TIME:
				change_state(State.CHASE)
		State.CHASE:
			_state_chase(delta, dist)
		State.ATTACK:
			_state_attack(delta, dist, to_player)
		State.STAGGER:
			_state_stagger(delta)
		State.LUNGE:
			_state_lunge(delta, dist)
		State.FUSE:
			_state_fuse(dist)

	move_and_slide()


func _state_chase(delta: float, dist: float) -> void:
	repath_timer -= delta
	if repath_timer <= 0.0:
		repath_timer = REPATH_INTERVAL
		has_line_of_sight = check_line_of_sight()
		if has_line_of_sight:
			path.clear()
		else:
			request_path()

	# Transisi khusus per tipe
	if special == "kamikaze" and dist <= 2.8:
		change_state(State.FUSE)
		return
	if special == "lunge" and lunge_cd <= 0.0 and has_line_of_sight and dist > 4.0 and dist < 11.0:
		change_state(State.LUNGE)
		return

	# Transisi CHASE -> ATTACK
	var can_attack := dist <= attack_enter_range and special != "kamikaze"
	if is_ranged:
		can_attack = can_attack and has_line_of_sight
	if can_attack:
		change_state(State.ATTACK)
		return

	var target := player.global_position
	if not path.is_empty():
		target = path[0]
		var flat_dist := Vector2(target.x - global_position.x, target.z - global_position.z).length()
		if flat_dist < WAYPOINT_REACHED:
			path.remove_at(0)
			if not path.is_empty():
				target = path[0]
	move_towards(target, move_speed, delta)


func _state_attack(delta: float, dist: float, to_player: Vector3) -> void:
	repath_timer -= delta
	if repath_timer <= 0.0:
		repath_timer = REPATH_INTERVAL
		has_line_of_sight = check_line_of_sight()

	# Transisi ATTACK -> CHASE (hysteresis), tapi jangan batalkan saat sedang ancang-ancang
	if windup_timer < 0.0 and (dist > attack_exit_range or (is_ranged and not has_line_of_sight)):
		change_state(State.CHASE)
		return

	# Gerakan saat menyerang
	if windup_timer >= 0.0:
		velocity.x = move_toward(velocity.x, 0.0, 40.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 40.0 * delta)
	elif is_ranged:
		var side := Vector3(-to_player.z, 0, to_player.x).normalized()
		var strafe := side * sin(state_time * 1.3) * move_speed * 0.35
		velocity.x = strafe.x
		velocity.z = strafe.z
	elif dist > 2.0:
		move_towards(player.global_position, move_speed, delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, move_speed * delta * 5.0)
		velocity.z = move_toward(velocity.z, 0.0, move_speed * delta * 5.0)

	# Ancang-ancang -> serang
	if windup_timer < 0.0 and attack_timer <= 0.0:
		windup_timer = get_windup_time()
		# animasi serangan dari pack, dipas supaya puncaknya pas saat serangan keluar
		play_anim("attack", clampf((5.0 / 18.0) / windup_timer, 0.5, 2.0))
		if sprite:
			sprite.modulate = Color(2.6, 1.4, 0.6)         # telegraph: berkedip terang
	elif windup_timer >= 0.0:
		windup_timer -= delta
		if windup_timer < 0.0:
			perform_attack(dist)
			attack_timer = attack_cooldown
			if sprite:
				sprite.modulate = base_modulate


func get_windup_time() -> float:
	match special:
		"slam":
			return 0.6
		"heavy":
			return 0.5
		"fast":
			return 0.2
	return 0.35 if is_ranged else 0.25


func perform_attack(dist: float) -> void:
	match special:
		"slam":
			Shockwave.create(get_parent(), global_position, 9.0, 13.0, 18.0)
			if dist < 2.5 and player.has_method("take_damage"):
				player.take_damage(10.0, global_position)
			if player.has_method("add_shake"):
				player.add_shake(0.25)
		"spread":
			for a in [-14.0, 0.0, 14.0]:
				shoot_fireball(a, 24.0, 18.0, 1.0)
		"fast":
			shoot_fireball(0.0, 38.0, 14.0, 0.7)
		"heavy":
			shoot_fireball(0.0, 15.0, 32.0, 1.9)
		_:
			if is_ranged:
				shoot_fireball()
				if is_elite:
					shoot_fireball(-10.0)
					shoot_fireball(10.0)
			elif dist < MELEE_HIT_RANGE:
				hit_player_melee(MELEE_DAMAGE * (1.3 if is_elite else 1.0))


func _state_stagger(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 30.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 30.0 * delta)
	if state_time >= STAGGER_TIME:
		change_state(State.CHASE)


func _state_lunge(_delta: float, dist: float) -> void:
	if state_time < LUNGE_WINDUP:
		# Ancang-ancang: diam dan merah
		velocity.x = 0.0
		velocity.z = 0.0
		return
	if lunge_dir == Vector3.ZERO:
		var to := player.global_position - global_position
		to.y = 0.0
		lunge_dir = to.normalized()
	velocity.x = lunge_dir.x * LUNGE_SPEED
	velocity.z = lunge_dir.z * LUNGE_SPEED
	if not lunge_hit and dist < 1.9:
		lunge_hit = true
		if hit_player_melee(LUNGE_DAMAGE * (1.3 if is_elite else 1.0)):
			return                                     # terkaman ditangkis -> sudah STAGGER
	if state_time >= LUNGE_WINDUP + LUNGE_DURATION:
		lunge_cd = 3.5
		change_state(State.CHASE)


func _state_fuse(_dist: float) -> void:
	velocity.x = 0.0
	velocity.z = 0.0
	if sprite:
		var blink := int(state_time * (8.0 + state_time * 14.0)) % 2 == 0   # kedip makin cepat
		sprite.modulate = Color(3.0, 2.5, 1.0) if blink else base_modulate
	if state_time >= FUSE_TIME:
		explode()


func explode() -> void:
	exploded = true
	Shockwave.create(get_parent(), global_position, EXPLODE_RADIUS + 1.0, 22.0, 0.0, Color(1.0, 0.8, 0.3))
	for p in get_tree().get_nodes_in_group("player"):
		if p.global_position.distance_to(global_position) <= EXPLODE_RADIUS and p.has_method("take_damage"):
			p.take_damage(EXPLODE_DAMAGE, global_position)
		if p.has_method("add_shake"):
			p.add_shake(0.4)
	no_style_reward = true
	Fx.burst(get_parent(), global_position + Vector3(0, 1.0, 0), Color(1.0, 0.9, 0.5), 26, 16.0, 0.18, 0.6, -14.0)
	var p0 = get_tree().get_first_node_in_group("player")
	if p0 and p0.has_method("play_fx"):
		p0.play_fx("explode", -3.0)
	die()


func apply_slow(mult: float, duration: float) -> void:
	## Diperlambat (pasif cryo MAGE). Efek terkuat & terlama yang dipakai.
	if state == State.DEAD or is_boss:
		return
	if net_puppet:
		NetGame.instance.request_slow(self, mult, duration)
		return
	slow_mult = minf(slow_mult, clampf(mult, 0.2, 1.0))
	slow_t = maxf(slow_t, duration)


func _update_slow(delta: float) -> void:
	if slow_t <= 0.0:
		return
	slow_t -= delta
	var can_tint: bool = sprite != null and flash_timer <= 0.0 and windup_timer < 0.0 and state in [State.CHASE, State.ATTACK]
	if slow_t <= 0.0:
		slow_mult = 1.0
		if can_tint:
			sprite.modulate = base_modulate
	elif can_tint:
		sprite.modulate = base_modulate * SLOW_TINT


func hit_player_melee(dmg: float) -> bool:
	## Serangan jarak dekat lewat player.receive_melee supaya bisa di-parry.
	## Return true jika ditangkis pemain.
	if player == null:
		return false
	if player.has_method("receive_melee"):
		return player.receive_melee(dmg, self)
	if player.has_method("take_damage"):
		player.take_damage(dmg, global_position)
	return false


func move_towards(target: Vector3, speed: float, delta: float) -> void:
	var dir := target - global_position
	dir.y = 0.0
	var d := dir.length()
	if d < 0.01:
		return
	dir = dir / d
	var step := minf(speed * slow_mult, d / maxf(delta, 0.0001))
	velocity.x = dir.x * step
	velocity.z = dir.z * step


# =====================================================================
# PATHFINDING & LINE OF SIGHT
# =====================================================================

func check_line_of_sight() -> bool:
	var space := get_world_3d().direct_space_state
	var from := global_position + Vector3(0, 1.0, 0)
	var to := player.global_position + Vector3(0, 1.0, 0)
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	query.exclude = [get_rid(), player.get_rid()]
	var hit := space.intersect_ray(query)
	return hit.is_empty()


func request_path() -> void:
	var game = get_game()
	if game and game.has_method("find_path"):
		path = game.find_path(global_position, player.global_position)


# =====================================================================
# SERANGAN & DAMAGE
# =====================================================================

func shoot_fireball(angle_deg: float = 0.0, spd: float = 24.0, dmg: float = 22.0, size: float = 1.0) -> void:
	if player == null:
		return
	var spawn_pos := global_position + Vector3(0, scale_factor * 0.4, 0)
	var aim := (player.global_position + Vector3(0, 1.2, 0) - spawn_pos).normalized()
	aim = aim.rotated(Vector3.UP, deg_to_rad(angle_deg))
	spawn_fireball(spawn_pos, aim, spd, dmg, size)


func spawn_fireball(pos: Vector3, dir: Vector3, spd: float, dmg: float, size: float) -> void:
	if fireball_scene == null:
		return
	var fb = fireball_scene.instantiate()
	get_parent().add_child(fb)
	fb.global_position = pos
	fb.source = self
	if fb.has_method("setup"):
		fb.setup(dir, spd, dmg, size)
	if NetGame.host():
		NetGame.instance.host_fireball_spawned(fb, pos, dir, spd, dmg, size, self)


func apply_knockback(force: Vector3) -> void:
	if state == State.DEAD or state == State.FUSE:
		return
	if net_puppet:
		NetGame.instance.request_knockback(self, force)
		return
	if special == "tank":
		force *= 0.35
	velocity += force
	change_state(State.STAGGER)


func take_parry_hit(dmg: float) -> void:
	take_damage(dmg)


func take_damage(dmg: float, _hit_pos: Vector3 = Vector3.ZERO, impulse: Vector3 = Vector3.ZERO, is_cryo: bool = false) -> void:
	if state == State.DEAD:
		return
	if net_puppet:
		_puppet_hit(dmg, _hit_pos, impulse, is_cryo)
		return
	if Net.active:
		last_hit_peer = Net.damage_source()
	if special == "tank":
		dmg *= 0.8
	hp -= dmg
	hit_punch = 1.0
	if impulse != Vector3.ZERO and special != "tank":
		velocity += impulse * 0.5

	# Kilatan saat terkena (dikembalikan oleh _update_flash, tanpa timer/lambda)
	if sprite and windup_timer < 0.0 and state in [State.CHASE, State.ATTACK]:
		sprite.modulate = Color(3.0, 3.0, 3.0) if is_cryo else Color(2.5, 1.5, 1.0)
		flash_timer = 0.08

	if hp <= 0.0:
		die()


func _puppet_hit(dmg: float, hit_pos: Vector3, impulse: Vector3, is_cryo: bool) -> void:
	## KLIEN: umpan balik instan di layar, damage sebenarnya dihitung host.
	hit_punch = 1.0
	if sprite and state != State.DEAD:
		sprite.modulate = Color(3.0, 3.0, 3.0) if is_cryo else Color(2.5, 1.5, 1.0)
		flash_timer = 0.08
	hp = maxf(hp - dmg * (0.8 if special == "tank" else 1.0), 1.0)
	NetGame.instance.request_damage(self, dmg, hit_pos, impulse, is_cryo)


func die() -> void:
	if state == State.DEAD:
		return
	change_state(State.DEAD)                       # memutar animasi "death" dari pack
	remove_from_group("enemies")                   # tidak lagi jadi target / muncul di minimap
	set_physics_process(false)
	velocity = Vector3.ZERO
	if collision_shape:
		collision_shape.set_deferred("disabled", true)
	if sprite:
		sprite.scale = Vector3.ONE * scale_factor
		sprite.modulate = Color(4.0, 3.5, 3.0)       # kilatan putih saat mati
		var tw := sprite.create_tween()
		tw.tween_property(sprite, "modulate", base_modulate, 0.18)
	Fx.enemy_death(get_parent(), global_position + Vector3(0, 0.35 * scale_factor, 0), scale_factor, is_elite)
	died.emit(self)
	if net_puppet:
		pass                                       # kematian puppet diperintahkan host
	elif NetGame.host():
		NetGame.instance.host_enemy_died(self, exploded)   # kredit kill + kabari semua klien
	elif not no_style_reward and player and is_instance_valid(player) and player.has_method("on_enemy_killed"):
		player.on_enemy_killed(self)
	# node dibebaskan saat animasi death selesai (_on_anim_finished); ini cadangannya
	get_tree().create_timer(DEATH_TIME + 0.6, false).timeout.connect(queue_free)
