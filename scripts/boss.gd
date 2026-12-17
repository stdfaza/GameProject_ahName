class_name Boss
extends Enemy

## INFERNO WARDEN, boss wave terakhir.
## Mewarisi Enemy (OOP: inheritance), tapi punya FSM sendiri:
##   - FSM fase (1 -> 2 -> 3) berdasarkan sisa HP
##   - FSM serangan (INTRO, IDLE, WINDUP, RECOVER, ROAR)
## HP bar di HUD diperbarui lewat signal (Observer pattern), bukan polling.

signal hp_changed(current: float, maximum: float)
signal phase_changed(new_phase: int)

enum BossState { INTRO, IDLE, WINDUP, RECOVER, ROAR }

const BOSS_HP: float = 3200.0
const BOSS_SCALE: float = 7.5
const INTRO_TIME: float = 2.5
const ROAR_TIME: float = 1.8
const RECOVER_TIME: float = 0.5

const PATTERNS = {
	1: ["fan", "volley"],
	2: ["fan", "slam", "volley", "summon"],
	3: ["ring", "slam", "fan", "volley", "ring"],
}
const COOLDOWN = {1: 2.2, 2: 1.8, 3: 1.15}
const WINDUP_TIME = {"fan": 0.7, "volley": 0.5, "slam": 1.0, "summon": 0.8, "ring": 0.9}

var phase: int = 1
var boss_state: BossState = BossState.INTRO
var boss_state_time: float = 0.0
var current_attack: String = ""
var last_attack: String = ""
var ring_offset: float = 0.0
var scheduled: Array = []            # aksi tertunda: {"t": detik, "act": nama}
var glow: OmniLight3D


func _ready() -> void:
	super()
	# Boss memakai FSM sendiri (BossState). State Enemy diset CHASE supaya
	# kilatan saat terkena tetap bekerja.
	state = State.CHASE
	is_boss = true
	monster_type = "dragon"
	is_ranged = true
	special = ""
	max_hp = BOSS_HP
	hp = max_hp
	move_speed = 3.5
	scale_factor = BOSS_SCALE
	base_modulate = Color(1.5, 0.7, 0.55)
	if sprite:
		var frames_path := "res://assets/frames/dragon_frames.tres"
		if ResourceLoader.exists(frames_path):
			sprite.sprite_frames = load(frames_path)
		play_anim("spawn", 0.35)          # bara berkumpul jadi naga selama intro
		sprite.modulate = base_modulate
	_apply_visual_scale()

	glow = OmniLight3D.new()
	glow.light_color = Color(1.0, 0.45, 0.1)
	glow.light_energy = 3.0
	glow.omni_range = 14.0
	glow.position = Vector3(0, 3.0, 0)
	add_child(glow)

	set_boss_state(BossState.INTRO)


func set_boss_state(s: BossState) -> void:
	boss_state = s
	boss_state_time = 0.0
	if sprite and (s == BossState.IDLE or s == BossState.RECOVER):
		sprite.modulate = base_modulate
		sprite.scale = Vector3.ONE * scale_factor


func _physics_process(delta: float) -> void:
	if net_puppet:
		_puppet_process(delta)
		return
	state_time += delta
	boss_state_time += delta
	_update_flash(delta)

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

	var to_player := player.global_position - global_position
	to_player.y = 0.0
	var dist := to_player.length()

	_boss_movement(delta, to_player, dist)
	_process_scheduled(delta)

	match boss_state:
		BossState.INTRO:
			if boss_state_time >= INTRO_TIME:
				set_boss_state(BossState.IDLE)
				attack_timer = 1.0
		BossState.IDLE:
			attack_timer -= delta
			if attack_timer <= 0.0:
				current_attack = pick_attack()
				set_boss_state(BossState.WINDUP)
				var wt0: float = WINDUP_TIME[current_attack] * (0.75 if phase == 3 else 1.0)
				play_anim("attack", clampf((5.0 / 18.0) / wt0, 0.4, 2.0))
		BossState.WINDUP:
			var wt: float = WINDUP_TIME[current_attack] * (0.75 if phase == 3 else 1.0)
			_windup_visual(boss_state_time / wt)
			if boss_state_time >= wt:
				perform_boss_attack(current_attack)
				last_attack = current_attack
				set_boss_state(BossState.RECOVER)
		BossState.RECOVER:
			if boss_state_time >= RECOVER_TIME:
				set_boss_state(BossState.IDLE)
				attack_timer = COOLDOWN[phase]
		BossState.ROAR:
			_windup_visual(fmod(boss_state_time * 2.0, 1.0))
			if boss_state_time >= ROAR_TIME:
				set_boss_state(BossState.IDLE)
				attack_timer = 0.6

	move_and_slide()


func _boss_movement(delta: float, to_player: Vector3, dist: float) -> void:
	# Diam saat intro, ancang-ancang, dan mengaum.
	if boss_state in [BossState.INTRO, BossState.WINDUP, BossState.ROAR]:
		velocity.x = move_toward(velocity.x, 0.0, 20.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 20.0 * delta)
		return
	var speed := move_speed * (1.5 if phase == 3 else 1.0)
	var dir := to_player.normalized()
	if dist > 20.0:
		velocity.x = dir.x * speed
		velocity.z = dir.z * speed
	elif dist < 10.0:
		velocity.x = -dir.x * speed * 0.7
		velocity.z = -dir.z * speed * 0.7
	else:
		var side := Vector3(-dir.z, 0, dir.x)
		var s := sin(state_time * 0.8) * speed * 0.8
		velocity.x = side.x * s
		velocity.z = side.z * s


func _windup_visual(t: float) -> void:
	if not sprite:
		return
	var pulse := 0.5 + 0.5 * sin(boss_state_time * 25.0)
	sprite.modulate = base_modulate.lerp(Color(3.0, 2.6, 2.2), pulse * 0.7)
	sprite.scale = Vector3.ONE * scale_factor * (1.0 + 0.08 * clampf(t, 0.0, 1.0))


func pick_attack() -> String:
	var options: Array = PATTERNS[phase].duplicate()
	if options.size() > 1:
		options.erase(last_attack)
	var game = get_game()
	if "summon" in options and game and game.has_method("minion_count") and game.minion_count() >= 6:
		options.erase("summon")
	return options.pick_random()


# =====================================================================
# POLA SERANGAN
# =====================================================================

func perform_boss_attack(a: String) -> void:
	match a:
		"fan":
			var n: int = [5, 7, 9][phase - 1]
			for i in range(n):
				var angle := lerpf(-30.0, 30.0, float(i) / float(n - 1))
				shoot_fireball(angle, 24.0 + phase * 3.0, 20.0, 1.3)
		"volley":
			for i in range(3 + phase):
				scheduled.append({"t": i * 0.16, "act": "volley_shot"})
		"slam":
			_slam()
			if phase == 3:
				scheduled.append({"t": 0.7, "act": "slam"})
		"summon":
			_summon(2 + phase)
		"ring":
			_ring()
			if phase == 3:
				scheduled.append({"t": 0.45, "act": "ring"})


func _process_scheduled(delta: float) -> void:
	# Antrian aksi tertunda (pengganti timer + lambda, aman saat boss mati/pause).
	for i in range(scheduled.size() - 1, -1, -1):
		scheduled[i]["t"] -= delta
		if scheduled[i]["t"] <= 0.0:
			var act: String = scheduled[i]["act"]
			scheduled.remove_at(i)
			match act:
				"volley_shot":
					shoot_fireball(randf_range(-4.0, 4.0), 34.0, 18.0, 1.0)
				"slam":
					_slam()
				"ring":
					_ring()


func _slam() -> void:
	Shockwave.create(get_parent(), global_position, 45.0, 15.0 + phase * 2.0, 25.0)
	if player and player.has_method("add_shake"):
		player.add_shake(0.5)


func _ring() -> void:
	# 16 bola api melingkar setinggi pinggang: cari celah atau lompati.
	var count := 16
	var origin := global_position + Vector3(0, 1.0, 0)
	for i in range(count):
		var dir := Vector3.FORWARD.rotated(Vector3.UP, ring_offset + TAU * float(i) / float(count))
		spawn_fireball(origin, dir, 18.0, 18.0, 1.2)
	ring_offset += 0.2


func _summon(n: int) -> void:
	var game = get_game()
	if game and game.has_method("spawn_minions_around"):
		game.spawn_minions_around(global_position, n)


# =====================================================================
# DAMAGE & FASE
# =====================================================================

func take_damage(dmg: float, hit_pos: Vector3 = Vector3.ZERO, _impulse: Vector3 = Vector3.ZERO, is_cryo: bool = false) -> void:
	if state == State.DEAD:
		return
	if net_puppet:
		super.take_damage(dmg, hit_pos, Vector3.ZERO, is_cryo)   # diteruskan ke host
		return
	if boss_state == BossState.INTRO or boss_state == BossState.ROAR:
		return                                    # kebal saat intro & ganti fase
	super.take_damage(dmg, hit_pos, Vector3.ZERO, is_cryo)   # boss tidak bisa didorong
	if state == State.DEAD:
		return
	hp_changed.emit(hp, max_hp)
	if phase == 1 and hp <= max_hp * 0.66:
		enter_phase(2)
	elif phase == 2 and hp <= max_hp * 0.33:
		enter_phase(3)


func take_parry_hit(dmg: float) -> void:
	# Hadiah untuk pemain yang berani parry: damage x3.
	take_damage(dmg * 3.0)
	if player and player.has_method("add_style"):
		player.add_style("WARDEN PARRIED", 30.0)


func enter_phase(p: int) -> void:
	phase = p
	scheduled.clear()
	if p == 2:
		base_modulate = Color(1.8, 0.6, 0.4)
		move_speed = 4.0
	elif p == 3:
		base_modulate = Color(2.2, 0.45, 0.3)
		move_speed = 4.5
		if glow:
			glow.light_energy = 6.0
	set_boss_state(BossState.ROAR)
	play_anim("special", (17.0 / 16.0) / ROAR_TIME)
	_summon(3)
	Shockwave.create(get_parent(), global_position, 18.0, 20.0, 0.0, Color(1.0, 0.25, 0.1))
	if player and player.has_method("add_shake"):
		player.add_shake(0.8)
	phase_changed.emit(p)


func apply_knockback(_force: Vector3) -> void:
	pass                                          # boss terlalu berat untuk didorong


func die() -> void:
	if state == State.DEAD:
		return
	scheduled.clear()
	Shockwave.create(get_parent(), global_position, 35.0, 28.0, 0.0, Color(1.0, 0.85, 0.4))
	super()
