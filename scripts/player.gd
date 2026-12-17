extends CharacterBody3D

## Player controller FPS.
## Sistem: gerak + lompat, dash + stamina, 3 senjata, pisau (blood heal),
## push + parry dengan timing window, style meter, dan seluruh umpan balik
## pertarungan (viewmodel, hitmarker, vignette, screen shake, view punch, FOV kick).

# --- Role (diisi apply_role dari RoleDB) ---
var role_id: String = ""
var gun_mult: float = 1.0
var knife_mult: float = 1.0
var damage_taken_mult: float = 1.0
var knife_heal_mult: float = 1.0
var push_mult: float = 1.0
var cryo_slow: float = 0.0
const BASE_MOVE_SPEED: float = 13.0
const OVERHEAL_DECAY: float = 3.0         # HP/dtk saat HP di atas maksimum
var hp_bar: ProgressBar
var hp_fill_style: StyleBoxFlat
var role_label: Label
var heal_sfx_cd: float = 0.0

# --- Stats ---
var max_hp: float = 100.0
var hp: float = 100.0
var move_speed: float = 13.0
var jump_force: float = 11.0
var gravity: float = 28.0
var mouse_sens: float = 0.0022
const BASE_FOV: float = 75.0

# --- Stamina (3 bar, nilai pecahan supaya pengisian terlihat di HUD) ---
var max_stamina: float = 3.0
var stamina: float = 3.0
const STAMINA_REGEN_DELAY: float = 0.4     # jeda setelah dipakai sebelum mulai isi ulang
const STAMINA_REGEN_RATE: float = 1.0 / 0.65   # 1 bar per 0,65 detik (sama seperti sebelumnya)
var stamina_idle_t: float = 0.0
var stamina_fail_t: float = 0.0            # kedip merah saat stamina tidak cukup

## Kompatibilitas dengan kode lama: jumlah bar penuh.
var stamina_bars: int:
	get:
		return int(floor(stamina + 0.0001))
var max_stamina_bars: int:
	get:
		return int(max_stamina)

# --- Dash ---
var dash_speed: float = 34.0
var dash_duration: float = 0.14
const DASH_COOLDOWN: float = 0.2
var dash_timer: float = 0.0
var dash_cd_timer: float = 0.0
var is_dashing: bool = false
var dash_dir: Vector3 = Vector3.ZERO
var dash_trail_t: float = 0.0

# --- Knife Melee ---
var knife_range: float = 4.2
var knife_damage: float = 65.0
var knife_heal: float = 20.0
var knife_cooldown: float = 0.35
var knife_cd_timer: float = 0.0
const KNIFE_CONE_DOT: float = 0.35         # +-70 derajat di depan pemain
const KNIFE_HIT_DELAY: float = 0.06        # damage pas di momen sabetan animasi
var knife_hit_pending: float = -1.0

# --- Push / Parry ---
var push_range: float = 6.5
var push_force: float = 24.0
var push_cooldown: float = 0.45
var push_cd_timer: float = 0.0
var parry_window: float = 0.2              # jendela aktif parry setelah E ditekan (Tank: 0,32)
const PARRY_RANGE: float = 5.5
const PARRY_CONE_DOT: float = 0.25
var parry_window_t: float = 0.0
var parry_hits_this_window: int = 0

# --- Ultimate: NOVA CANNON (tombol Q) ---
# Energi 0..100. Hanya bisa dipakai saat penuh. Sumber energi:
#   pasif 0,6/dtk, damage ke musuh (2% dari damage), kill +5, kill elite +12,
#   tebasan pisau +3 per musuh, parry berhasil +10.
# Perkiraan: penuh dalam ~30-45 detik pertarungan aktif, ~165 detik kalau diam.
const ULT_MAX: float = 100.0
const ULT_PASSIVE_RATE: float = 0.6
const ULT_DAMAGE_RATIO: float = 0.02
const ULT_COOLDOWN: float = 2.5          # "overheat" setelah dipakai: energi tidak bertambah
var ult_energy: float = 0.0
var ult_cooldown_t: float = 0.0

# --- Weapons ---
# 1 = shotgun, 2 = revolver, 3 = cryo
var current_weapon: int = 1
var shoot_cooldown: float = 0.15
var shoot_cd_timer: float = 0.0

var is_dead: bool = false
var invulnerable: bool = false

# --- Game feel ---
var shake_strength: float = 0.0
var look_pitch: float = 0.0
var view_punch: Vector3 = Vector3.ZERO     # radian, pulih sendiri
var fov_kick: float = 0.0
var hit_sfx_cd: float = 0.0
var style_popup: Label
var popup_tween: Tween
var hp_flash_t: float = 0.0

# --- Style Meter ---
var style_points: float = 0.0
var style_decay: float = 3.5
var style_rank: String = "BRUTAL"

# --- Nodes ---
@onready var camera: Camera3D = $Camera3D
@onready var hud: CanvasLayer = $HUD
@onready var hp_label: Label = $HUD/MarginLeft/VBox/HPLabel
@onready var stamina_box: HBoxContainer = $HUD/MarginLeft/VBox/StaminaBox
@onready var weapon_label: Label = $HUD/MarginLeft/VBox/WeaponLabel
@onready var style_label: Label = $HUD/MarginRight/VBox/StyleLabel
@onready var style_bar: ProgressBar = $HUD/MarginRight/VBox/StyleBar
@onready var wave_label: Label = $HUD/TopCenter/WaveLabel
@onready var damage_flash: ColorRect = $HUD/DamageFlash

@onready var audio_shoot: AudioStreamPlayer = $AudioShoot
@onready var audio_knife: AudioStreamPlayer = $AudioKnife
@onready var audio_push: AudioStreamPlayer = $AudioPush
@onready var audio_heal: AudioStreamPlayer = $AudioHeal
var audio_fx: AudioStreamPlayer          # hit / kill / hurt / parry

var bullet_scene: PackedScene = preload("res://scenes/bullet.tscn")

var viewmodel: ViewModel
var combat_hud: CombatHUD
var minimap: Minimap
var ult: UltimateBase
var skill_bar: SkillBar
var stamina_fills: Array[ColorRect] = []


func _ready() -> void:
	# Ikut berhenti saat game di-pause (get_tree().paused = true).
	process_mode = Node.PROCESS_MODE_PAUSABLE
	add_to_group("player")

	# Audio (di-cache oleh SynthAudio)
	audio_shoot.stream = SynthAudio.get_sfx("shoot")
	audio_knife.stream = SynthAudio.get_sfx("slash")
	audio_push.stream = SynthAudio.get_sfx("push")
	audio_heal.stream = SynthAudio.get_sfx("heal")
	audio_fx = AudioStreamPlayer.new()
	audio_fx.max_polyphony = 4
	add_child(audio_fx)

	# Vignette kini ditangani CombatHUD; DamageFlash lama tidak dipakai.
	damage_flash.color = Color(1, 0, 0, 0)
	damage_flash.visible = false

	viewmodel = ViewModel.new()
	viewmodel.setup(self)
	camera.add_child(viewmodel)

	combat_hud = CombatHUD.new()
	combat_hud.setup(self)
	hud.add_child(combat_hud)
	hud.move_child(combat_hud, 1)     # di bawah teks HUD, di atas layar

	minimap = Minimap.new()
	minimap.setup(self)
	hud.add_child(minimap)

	skill_bar = SkillBar.new()
	skill_bar.setup(self)
	hud.add_child(skill_bar)

	_build_hp_bar()
	apply_role(RoleDB.DEFAULT_ROLE)

	_build_stamina_fills()
	build_style_popup()
	update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * mouse_sens)
		look_pitch = clampf(look_pitch - event.relative.y * mouse_sens, -PI / 2.2, PI / 2.2)
		viewmodel.add_look(event.relative)


func _process(delta: float) -> void:
	update_shake(delta)
	if is_dead:
		update_hud()                 # co-op: pemain tumbang menonton sampai wave berikutnya
		return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return

	var locked := ult.blocks_actions()
	if ult.is_active():
		ult.handle_input()                   # mis. memilih titik target Apocalypse
	heal_sfx_cd = maxf(0.0, heal_sfx_cd - delta)
	if hp > max_hp:
		hp = maxf(max_hp, hp - OVERHEAL_DECAY * delta)

	# Weapon keys
	if not locked:
		if Input.is_action_just_pressed("weapon_1"):
			switch_weapon(1)
		elif Input.is_action_just_pressed("weapon_2"):
			switch_weapon(2)
		elif Input.is_action_just_pressed("weapon_3"):
			switch_weapon(3)

	# Ultimate
	if ult_cooldown_t > 0.0:
		ult_cooldown_t = maxf(0.0, ult_cooldown_t - delta)
	add_ult_energy(ULT_PASSIVE_RATE * delta)
	if Input.is_action_just_pressed("ultimate"):
		try_ultimate()

	# Style decay
	style_points = max(0.0, style_points - style_decay * delta)
	update_style_rank()

	update_stamina(delta)

	# Cooldowns
	if shoot_cd_timer > 0.0:
		shoot_cd_timer -= delta
	if knife_cd_timer > 0.0:
		knife_cd_timer -= delta
	if push_cd_timer > 0.0:
		push_cd_timer -= delta
	if dash_cd_timer > 0.0:
		dash_cd_timer -= delta
	hit_sfx_cd = maxf(0.0, hit_sfx_cd - delta)

	# Pisau: damage diberikan tepat saat animasi sabetan
	if knife_hit_pending >= 0.0:
		knife_hit_pending -= delta
		if knife_hit_pending < 0.0:
			knife_resolve_hit()

	# Parry: jendela aktif dicek setiap frame (bukan cuma saat tombol ditekan)
	if parry_window_t > 0.0:
		parry_window_t -= delta
		check_projectile_parry()

	# Actions (dikunci selama NOVA CANNON charging/firing)
	if not locked:
		if Input.is_action_pressed("shoot"):
			shoot()
		if Input.is_action_just_pressed("knife"):
			knife_attack()
		if Input.is_action_just_pressed("push"):
			push_attack()

	update_hud()


func _physics_process(delta: float) -> void:
	if is_dead:
		velocity.x = 0.0
		velocity.z = 0.0
		if not is_on_floor():
			velocity.y -= gravity * delta
		move_and_slide()
		return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if not is_on_floor():
			velocity.y -= gravity * delta
			move_and_slide()
		return

	if not is_on_floor():
		velocity.y -= gravity * delta

	# Dash execution
	if is_dashing:
		dash_timer -= delta
		velocity = dash_dir * dash_speed
		velocity.y = 0.0
		dash_trail_t -= delta
		if dash_trail_t <= 0.0:
			dash_trail_t = 0.03
			Fx.burst(get_parent(), global_position + Vector3(0, 0.3, 0), Color(1.0, 0.7, 0.3), 4, 2.5,
				0.1, 0.35, 2.0, -dash_dir, 40.0, Color(0.4, 0.1, 0.05))
		if dash_timer <= 0.0:
			end_dash()
		move_and_slide()
		return

	# Movement
	var input_dir: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var direction: Vector3 = (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()

	var spd := move_speed * ult.move_mult()
	if direction.length_squared() > 0.01:
		velocity.x = direction.x * spd
		velocity.z = direction.z * spd
	else:
		velocity.x = move_toward(velocity.x, 0.0, move_speed * 0.7)
		velocity.z = move_toward(velocity.z, 0.0, move_speed * 0.7)

	# Jump
	if Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = jump_force

	# Dash start (SHIFT). Tanpa input gerak -> arah hadap kamera.
	if Input.is_action_just_pressed("dash"):
		try_dash(direction if direction.length() > 0.1 else -transform.basis.z)

	move_and_slide()


# =====================================================================
# STAMINA & DASH
# =====================================================================

func update_stamina(delta: float) -> void:
	stamina_fail_t = maxf(0.0, stamina_fail_t - delta)
	if stamina >= max_stamina:
		stamina = max_stamina
		stamina_idle_t = 0.0
		return
	stamina_idle_t += delta
	if stamina_idle_t >= STAMINA_REGEN_DELAY:
		var before := stamina_bars
		stamina = minf(max_stamina, stamina + STAMINA_REGEN_RATE * delta)
		if stamina_bars > before:
			_pulse_stamina_bar(stamina_bars - 1)


func use_stamina(amount: float) -> bool:
	if stamina + 0.0001 < amount:
		stamina_fail_t = 0.3
		return false
	stamina -= amount
	stamina_idle_t = 0.0
	return true


func add_stamina(amount: float) -> void:
	stamina = minf(max_stamina, stamina + amount)


func try_dash(dir: Vector3) -> void:
	if is_dashing or dash_cd_timer > 0.0:
		return
	if not use_stamina(1.0):
		return
	start_dash(dir)


func start_dash(dir: Vector3) -> void:
	is_dashing = true
	dash_timer = dash_duration
	dash_cd_timer = dash_duration + DASH_COOLDOWN
	dash_dir = dir.normalized()
	dash_dir.y = 0.0
	dash_trail_t = 0.0
	play_fx("dash")
	add_style("DASH", 5.0)
	fov_kick = 12.0
	combat_hud.dash_lines(dash_duration + 0.08)
	viewmodel.dash_kick(transform.basis.inverse() * dash_dir)


func end_dash() -> void:
	is_dashing = false
	# sisa momentum kecil supaya tidak berhenti mendadak
	velocity.x = dash_dir.x * move_speed
	velocity.z = dash_dir.z * move_speed


# =====================================================================
# SENJATA
# =====================================================================

func switch_weapon(id: int) -> void:
	if id == current_weapon:
		return
	current_weapon = id
	viewmodel.set_weapon(id)
	# tidak bisa menembak selama senjata lama turun (setengah animasi ganti)
	shoot_cd_timer = maxf(shoot_cd_timer, 0.12)


func shoot() -> void:
	if shoot_cd_timer > 0.0 or viewmodel.is_switching():
		return

	var cam_forward = -camera.global_transform.basis.z

	if current_weapon == 1:
		# Shotgun: 7 spread pellets
		shoot_cd_timer = 0.45
		for i in range(7):
			var spread = Vector3(
				randf_range(-0.12, 0.12),
				randf_range(-0.12, 0.12),
				randf_range(-0.12, 0.12)
			)
			fire_bullet((cam_forward + spread).normalized(), 24.0 * get_gun_mult(), false, 0)
		audio_shoot.stream = SynthAudio.get_sfx("shotgun")
		audio_shoot.play()
		add_style("SHOTGUN BLAST", 4.0)
		add_view_punch(Vector3(0.035, randf_range(-0.01, 0.01), randf_range(-0.02, 0.02)))
		add_shake(0.12)
	elif current_weapon == 2:
		# Revolver: proyektil sangat cepat dan presisi
		shoot_cd_timer = 0.4
		fire_bullet(cam_forward, 90.0 * get_gun_mult(), false, 1)
		audio_shoot.stream = SynthAudio.get_sfx("shoot")
		audio_shoot.play()
		add_style("REVOLVER SHOT", 10.0)
		add_view_punch(Vector3(0.025, 0.0, randf_range(-0.015, 0.015)))
		add_shake(0.06)
	elif current_weapon == 3:
		# Cryo-Rifle: Rapid cryo shots
		shoot_cd_timer = 0.18
		fire_bullet(cam_forward, 25.0 * get_gun_mult(), true, 2)
		audio_shoot.stream = SynthAudio.get_sfx("shoot")
		audio_shoot.play()
		add_style("CRYO SHOT", 6.0)
		add_view_punch(Vector3(0.008, randf_range(-0.004, 0.004), 0.0))
	viewmodel.fire(current_weapon)


func fire_bullet(dir: Vector3, dmg: float, cryo: bool = false, kind: int = 0) -> void:
	if bullet_scene == null:
		return
	if NetGame.on():
		NetGame.instance.queue_shot(kind, dir)     # pemain lain melihat tracer tembakan ini
	var b = bullet_scene.instantiate()
	get_parent().add_child(b)
	b.global_position = camera.global_position + dir * 0.25   # penembak dikecualikan dari raycast
	if b.has_method("setup"):
		b.setup(dir, dmg, cryo, self, kind, viewmodel.get_muzzle_position())


func on_hit_confirm(killed: bool, _pellet: bool, dmg: float = 0.0) -> void:
	## Dipanggil peluru saat mengenai musuh.
	combat_hud.hitmarker(killed)
	add_ult_energy(dmg * ULT_DAMAGE_RATIO)
	if not killed and hit_sfx_cd <= 0.0:
		hit_sfx_cd = 0.05            # 7 pelet shotgun tidak berbunyi 7 kali
		play_fx("hit", -4.0)


# =====================================================================
# PISAU
# =====================================================================

func knife_attack() -> void:
	if knife_cd_timer > 0.0:
		return
	knife_cd_timer = knife_cooldown
	audio_knife.play()
	viewmodel.knife_slash()
	add_view_punch(Vector3(0.0, -0.02, 0.03))
	knife_hit_pending = KNIFE_HIT_DELAY


func knife_resolve_hit() -> void:
	var hit_enemy := false
	var cam_pos := camera.global_position
	var forward := -camera.global_transform.basis.z
	var flat_fwd := Vector3(forward.x, 0, forward.z).normalized()
	for en in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(en) or ("hp" in en and en.hp <= 0.0):
			continue
		var to_en: Vector3 = en.global_position - global_position
		if to_en.length() >= knife_range:
			continue
		# Perbaikan: dulu pisau mengenai musuh di belakang & di balik pilar.
		var flat := Vector3(to_en.x, 0, to_en.z)
		if flat.length() > 0.8 and flat.normalized().dot(flat_fwd) < KNIFE_CONE_DOT:
			continue
		if not has_clear_line(cam_pos, en.global_position + Vector3(0, 1.0, 0), en):
			continue
		hit_enemy = true
		var hit_pos: Vector3 = en.global_position + Vector3(0, 1.0, 0)
		if en.has_method("take_damage"):
			en.take_damage(knife_damage * knife_mult * get_damage_mult(), hit_pos, forward * 10.0, false)
		Fx.burst(get_parent(), hit_pos, Color(1.0, 0.5, 0.1), 14, 9.0, 0.14, 0.55, -18.0, -flat_fwd + Vector3.UP * 0.4, 70.0)
		combat_hud.hitmarker("hp" in en and en.hp <= 0.0)
		heal(knife_heal * knife_heal_mult)
		add_stamina(1.0)
		add_ult_energy(3.0)
		add_style("BLOOD ABSORPTION", 25.0)

	if hit_enemy:
		add_shake(0.18)
		play_fx("hit")
		var game = get_tree().current_scene
		if game and game.has_method("hitstop"):
			game.hitstop(0.05, 0.08)
	else:
		add_style("SWING", 1.0)


func has_clear_line(from: Vector3, to: Vector3, target: Node) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	var ex: Array[RID] = [get_rid()]
	if target is CollisionObject3D:
		ex.append((target as CollisionObject3D).get_rid())
	q.exclude = ex
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


# =====================================================================
# PUSH & PARRY
# =====================================================================

func push_attack() -> void:
	if push_cd_timer > 0.0:
		return
	if not use_stamina(1.0):
		return
	push_cd_timer = push_cooldown
	audio_push.play()
	add_style("SHOCKWAVE", 8.0)
	viewmodel.parry_punch()
	add_view_punch(Vector3(-0.015, 0.0, 0.0))

	# Buka jendela parry. Proyektil dicek tiap frame selama jendela aktif.
	parry_window_t = parry_window
	parry_hits_this_window = 0
	check_projectile_parry()

	# Push Enemies (perilaku lama dipertahankan)
	for en in get_tree().get_nodes_in_group("enemies"):
		if en.global_position.distance_to(global_position) < push_range:
			var push_dir = (en.global_position - global_position).normalized()
			push_dir.y = 0.2
			if en.has_method("apply_knockback"):
				en.apply_knockback(push_dir * push_force * push_mult)


func is_parrying() -> bool:
	return parry_window_t > 0.0


func _in_front(pos: Vector3, min_dot: float) -> bool:
	var to := pos - camera.global_position
	if to.length() < 1.2:
		return true                      # terlalu dekat: selalu dianggap di depan
	return to.normalized().dot(-camera.global_transform.basis.z) >= min_dot


func check_projectile_parry() -> void:
	var cam_forward := -camera.global_transform.basis.z
	for fb in get_tree().get_nodes_in_group("fireballs"):
		if "is_parried" in fb and fb.is_parried:
			continue
		if fb.global_position.distance_to(camera.global_position) > PARRY_RANGE:
			continue
		if not _in_front(fb.global_position, PARRY_CONE_DOT):
			continue
		if fb.has_method("parry"):
			fb.parry(cam_forward)
			add_style("PARRY REFLECT!", 45.0)
			on_parry_success(fb.global_position)


func receive_melee(dmg: float, attacker: Node3D) -> bool:
	## Serangan jarak dekat musuh (cakar, terkam). Bisa di-parry seperti ULTRAKILL.
	## Return true jika serangan berhasil ditangkis.
	if ult and ult.on_melee_attack(attacker):
		return true                          # mis. perisai Aegis
	if is_parrying() and attacker and _in_front(attacker.global_position + Vector3(0, 1.0, 0), 0.0):
		var away := (attacker.global_position - global_position)
		away.y = 0.0
		if attacker.has_method("apply_knockback"):
			attacker.apply_knockback(away.normalized() * 30.0 + Vector3.UP * 4.0)
		if attacker.has_method("take_damage"):
			attacker.take_damage(60.0 * get_damage_mult(), attacker.global_position + Vector3(0, 1, 0))
		add_style("COUNTER PARRY!", 50.0)
		on_parry_success(attacker.global_position + Vector3(0, 1.2, 0))
		return true
	take_damage(dmg, attacker.global_position if attacker else Vector3.ZERO)
	return false


func on_parry_success(pos: Vector3) -> void:
	parry_hits_this_window += 1
	Fx.burst(get_parent(), pos, Color(0.9, 1.0, 1.0), 18, 14.0, 0.1, 0.35, -6.0, Vector3.UP, 180.0, Color(0.2, 0.8, 1.0))
	Fx.light_flash(get_parent(), pos, Color(0.6, 0.95, 1.0), 5.0, 8.0, 0.2)
	if parry_hits_this_window > 1:
		return                          # efek besar cukup sekali per jendela
	heal(10.0)
	add_stamina(1.0)                    # hadiah: stamina parry dikembalikan
	add_ult_energy(10.0)
	add_shake(0.35)
	fov_kick = -6.0
	combat_hud.parry_flash()
	viewmodel.parry_success()
	play_fx("parry")
	var game = get_tree().current_scene
	if game and game.has_method("hitstop"):
		game.hitstop(0.12, 0.04)


# =====================================================================
# ULTIMATE: NOVA CANNON
# =====================================================================

func add_ult_energy(amount: float) -> void:
	# Energi tidak bertambah saat laser aktif atau sedang overheat.
	if amount <= 0.0 or (ult and ult.is_active()) or ult_cooldown_t > 0.0:
		return
	var was_full := ult_energy >= ULT_MAX
	ult_energy = minf(ULT_MAX, ult_energy + amount)
	if not was_full and ult_energy >= ULT_MAX:
		play_fx("ready", -2.0)
		add_style("NOVA CANNON READY", 10.0)


func try_ultimate() -> void:
	if ult.is_active():
		return
	if ult_energy < ULT_MAX or ult_cooldown_t > 0.0:
		skill_bar.deny()
		play_fx("deny", -4.0)
		return
	ult_energy = 0.0
	# batalkan aksi lain yang sedang berjalan
	knife_hit_pending = -1.0
	parry_window_t = 0.0
	ult.start()


func _on_ultimate_finished(refund: bool) -> void:
	if refund:
		ult_energy = ULT_MAX                 # dibatalkan sebelum efek keluar (target Apocalypse)
	else:
		ult_cooldown_t = ULT_COOLDOWN


func apply_role(id: String) -> void:
	## Menerapkan stat, pasif, dan ultimate role. Dipanggil main.gd sebelum game dimulai.
	var r := RoleDB.get_role(id)
	var new_id: String = id if RoleDB.is_valid(id) else RoleDB.DEFAULT_ROLE
	max_hp = r["max_hp"]
	gun_mult = r["gun_mult"]
	knife_mult = r["knife_mult"]
	damage_taken_mult = r["damage_taken"]
	move_speed = BASE_MOVE_SPEED * float(r["speed_mult"])
	knife_heal_mult = r["knife_heal_mult"]
	knife_range = r["knife_range"]
	parry_window = r["parry_window"]
	push_mult = r["push_mult"]
	cryo_slow = r["cryo_slow"]
	hp = max_hp

	# ganti ultimate hanya jika role berubah (modular: 1 script per ultimate)
	if new_id != role_id or ult == null:
		if ult:
			ult.cancel()
			ult.queue_free()
		ult = (load(String(r["ult_script"])) as GDScript).new()
		ult.setup(self, camera)
		add_child(ult)
		ult.finished.connect(_on_ultimate_finished)
	role_id = new_id
	if skill_bar:
		skill_bar.set_role(role_id)
	if role_label:
		role_label.text = String(r["name"])
		role_label.add_theme_color_override("font_color", r["color"])
	update_hud()


# =====================================================================
# DAMAGE & KEMATIAN
# =====================================================================

func heal(amount: float) -> void:
	if hp >= max_hp:
		return                               # tidak mengurangi overheal yang sedang ada
	hp = min(max_hp, hp + amount)
	audio_heal.play()


func heal_over(amount: float, cap: float) -> void:
	## Heal yang boleh melebihi HP maks sampai 'cap' (overheal Blood Reaper).
	hp = minf(cap, hp + amount)
	if heal_sfx_cd <= 0.0:
		heal_sfx_cd = 0.25
		audio_heal.play()


func get_gun_mult() -> float:
	return get_damage_mult() * gun_mult


func on_cryo_hit(body: Node) -> void:
	## Pasif MAGE: peluru cryo memperlambat musuh.
	if cryo_slow > 0.0 and body.has_method("apply_slow"):
		body.apply_slow(1.0 - cryo_slow, 1.5)


func take_damage(amount: float, hit_pos: Vector3 = Vector3.ZERO, _impulse: Vector3 = Vector3.ZERO, _is_cryo: bool = false) -> void:
	# Pemain yang sudah mati atau sedang dash (i-frame) tidak terkena damage.
	if is_dead or hp <= 0.0 or invulnerable or is_dashing:
		return
	if ult:
		amount = ult.modify_incoming_damage(amount, hit_pos)
		if amount <= 0.0:
			return                           # diserap ultimate (perisai)
	amount *= damage_taken_mult              # defense role
	hp -= amount
	hp_flash_t = 0.25
	combat_hud.on_damage(amount, hit_pos)
	viewmodel.hurt_kick(clampf(amount / 25.0, 0.4, 1.4))
	add_shake(clampf(amount / 60.0, 0.12, 0.45))
	# kamera tersentak ke arah berlawanan dari sumber serangan
	var roll := 0.0
	if hit_pos != Vector3.ZERO:
		var local := global_transform.basis.inverse() * (hit_pos - global_position)
		roll = clampf(local.x, -1.0, 1.0) * 0.06
	add_view_punch(Vector3(-0.03, 0.0, roll))
	play_fx("hurt")
	if hp <= 0.0:
		die()


func die() -> void:
	if is_dead:
		return
	is_dead = true
	hp = 0.0
	if ult:
		ult.cancel()
	var main = get_tree().current_scene
	if main and main.has_method("player_died"):
		main.player_died()


func revive(spawn_pos: Vector3) -> void:
	## Co-op: bangkit kembali di awal wave berikutnya. Style & energi ultimate tetap.
	is_dead = false
	invulnerable = false
	hp = max_hp
	stamina = max_stamina
	velocity = Vector3.ZERO
	global_position = spawn_pos
	damage_flash.color.a = 0.0
	if combat_hud:
		combat_hud.screen_flash(Color(0.6, 1.0, 0.7), 0.4)
		combat_hud.center_text("BACK IN THE FIGHT", Color(0.6, 1.0, 0.7), 1.5)
	play_fx("ready")
	update_hud()


func get_net_ult_code() -> int:
	## Kode visual ultimate untuk ditampilkan di layar pemain lain (RemotePlayer).
	if ult and ult.is_active():
		return ult.net_visual()
	return 0


func reset_player(spawn_pos: Vector3) -> void:
	is_dead = false
	invulnerable = false
	shake_strength = 0.0
	hp = max_hp
	stamina = max_stamina
	stamina_idle_t = 0.0
	style_points = 0.0
	is_dashing = false
	dash_cd_timer = 0.0
	parry_window_t = 0.0
	knife_hit_pending = -1.0
	velocity = Vector3.ZERO
	global_position = spawn_pos
	rotation = Vector3.ZERO
	look_pitch = 0.0
	view_punch = Vector3.ZERO
	fov_kick = 0.0
	camera.rotation = Vector3.ZERO
	camera.fov = BASE_FOV
	if combat_hud:
		combat_hud.reset_fx()
	if ult:
		ult.cancel()
	ult_energy = 0.0
	ult_cooldown_t = 0.0
	update_hud()


# =====================================================================
# STYLE
# =====================================================================

func add_style(action_name: String, points: float) -> void:
	style_points += points
	# Popup hanya untuk aksi bernilai (tembakan shotgun biasa tidak perlu dipamerkan)
	if points >= 8.0 and style_popup:
		style_popup.text = "+%d %s" % [int(points), action_name]
		style_popup.modulate.a = 1.0
		if popup_tween:
			popup_tween.kill()
		popup_tween = create_tween()
		popup_tween.tween_interval(0.9)
		popup_tween.tween_property(style_popup, "modulate:a", 0.0, 0.5)


func get_damage_mult() -> float:
	## Style bukan cuma skor: rank tinggi = damage lebih besar.
	if style_points >= 260.0:
		return 1.5
	elif style_points >= 190.0:
		return 1.3
	elif style_points >= 130.0:
		return 1.15
	return 1.0


func on_enemy_killed(en: Node) -> void:
	var game = get_tree().current_scene
	combat_hud.hitmarker(true)
	play_fx("kill", -2.0)
	# hitstop per kill dimatikan saat laser aktif (laser bisa membunuh banyak sekaligus)
	if ult and ult.is_active():
		game = null
	if "is_boss" in en and en.is_boss:
		add_style("INFERNO WARDEN SLAIN", 200.0)
		add_shake(1.2)
		return
	if "is_elite" in en and en.is_elite:
		add_style("ELITE " + en.monster_type.to_upper() + " SHATTERED", 60.0)
		add_ult_energy(12.0)
		stamina = max_stamina                  # hadiah elite: stamina penuh
		add_shake(0.35)
		if game and game.has_method("hitstop"):
			game.hitstop(0.09, 0.05)
	else:
		add_style(en.monster_type.to_upper() + " OBLITERATED", 25.0)
		add_ult_energy(5.0)
		add_shake(0.14)
		if game and game.has_method("hitstop"):
			game.hitstop(0.04, 0.1)


# =====================================================================
# KAMERA: SHAKE, VIEW PUNCH, FOV
# =====================================================================

func add_shake(amount: float) -> void:
	shake_strength = maxf(shake_strength, amount)


func add_view_punch(p: Vector3) -> void:
	view_punch += p
	view_punch = view_punch.clamp(Vector3(-0.12, -0.12, -0.12), Vector3(0.12, 0.12, 0.12))


func update_shake(delta: float) -> void:
	if shake_strength > 0.0:
		shake_strength = maxf(0.0, shake_strength - delta * 2.5)
		camera.h_offset = randf_range(-1.0, 1.0) * shake_strength * 0.35
		camera.v_offset = randf_range(-1.0, 1.0) * shake_strength * 0.35
	else:
		camera.h_offset = 0.0
		camera.v_offset = 0.0
	# view punch: sentakan sesaat yang pulih sendiri (tidak mengubah arah bidikan permanen)
	view_punch = view_punch.lerp(Vector3.ZERO, 1.0 - exp(-14.0 * delta))
	camera.rotation.x = look_pitch + view_punch.x
	camera.rotation.y = view_punch.y
	camera.rotation.z = view_punch.z
	fov_kick = lerpf(fov_kick, 0.0, 1.0 - exp(-9.0 * delta))
	camera.fov = BASE_FOV + fov_kick


# =====================================================================
# AUDIO & HUD
# =====================================================================

func play_fx(kind: String, volume_db: float = 0.0) -> void:
	audio_fx.stream = SynthAudio.get_sfx(kind)
	audio_fx.volume_db = volume_db
	audio_fx.play()


func build_style_popup() -> void:
	var vbox = get_node_or_null("HUD/MarginRight/VBox")
	if vbox == null:
		return
	style_popup = Label.new()
	style_popup.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	style_popup.add_theme_font_size_override("font_size", 15)
	style_popup.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	style_popup.modulate.a = 0.0
	vbox.add_child(style_popup)
	vbox.move_child(style_popup, 0)


func _build_hp_bar() -> void:
	var vbox: VBoxContainer = $HUD/MarginLeft/VBox
	var margin: Control = $HUD/MarginLeft
	margin.offset_top = -182.0               # ruang untuk label role + HP bar
	role_label = Label.new()
	role_label.add_theme_font_size_override("font_size", 14)
	role_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 1))
	role_label.add_theme_constant_override("shadow_offset_x", 1)
	role_label.add_theme_constant_override("shadow_offset_y", 1)
	vbox.add_child(role_label)
	vbox.move_child(role_label, 0)
	hp_bar = ProgressBar.new()
	hp_bar.custom_minimum_size = Vector2(200, 10)
	hp_bar.show_percentage = false
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.15, 0.03, 0.03)
	bg.border_color = Color(0.5, 0.1, 0.1)
	bg.set_border_width_all(1)
	hp_fill_style = StyleBoxFlat.new()
	hp_fill_style.bg_color = Color(1.0, 0.15, 0.15)
	hp_bar.add_theme_stylebox_override("background", bg)
	hp_bar.add_theme_stylebox_override("fill", hp_fill_style)
	vbox.add_child(hp_bar)
	vbox.move_child(hp_bar, hp_label.get_index() + 1)


func _build_stamina_fills() -> void:
	# Bar lama (ColorRect) dijadikan latar, isinya ColorRect anak yang lebarnya
	# mengikuti stamina pecahan, sehingga pengisian ulang terlihat halus.
	for bar in stamina_box.get_children():
		if bar is ColorRect:
			bar.color = Color(0.06, 0.16, 0.18, 1.0)
			var fill := ColorRect.new()
			fill.color = Color(0.0, 1.0, 1.0)
			fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
			fill.position = Vector2.ZERO
			fill.size = bar.custom_minimum_size
			bar.add_child(fill)
			stamina_fills.append(fill)


func _pulse_stamina_bar(i: int) -> void:
	if i < 0 or i >= stamina_fills.size():
		return
	var bar := stamina_fills[i].get_parent() as Control
	bar.pivot_offset = bar.size * 0.5
	bar.scale = Vector2(1.25, 1.6)
	var tw := create_tween()
	tw.tween_property(bar, "scale", Vector2.ONE, 0.15)


func update_style_rank() -> void:
	if style_points >= 260.0:
		style_rank = "ULTRAKILL"
	elif style_points >= 190.0:
		style_rank = "SSSLAYER"
	elif style_points >= 130.0:
		style_rank = "CHAOS"
	elif style_points >= 75.0:
		style_rank = "BRUTAL"
	elif style_points >= 30.0:
		style_rank = "ANARCHY"
	else:
		style_rank = "DESTRUCTIVE"


func set_wave(wave_num: int) -> void:
	set_wave_text("WAVE %d / 3" % wave_num)


func set_wave_text(text: String) -> void:
	if wave_label:
		wave_label.text = text


func update_hud() -> void:
	if hp_bar:
		hp_bar.max_value = max_hp
		hp_bar.value = minf(hp, max_hp)
		# overheal = bar emas
		hp_fill_style.bg_color = Color(1.0, 0.8, 0.25) if hp > max_hp + 0.5 else Color(1.0, 0.15, 0.15)
	if hp_label:
		hp_label.text = str(int(max(0, hp)))
		hp_flash_t = maxf(0.0, hp_flash_t - get_process_delta_time())
		if hp_flash_t > 0.0:
			hp_label.modulate = Color(3, 3, 3)
		elif hp > max_hp + 0.5:
			hp_label.modulate = Color(1.8, 1.5, 0.6)     # overheal: angka keemasan
		elif hp <= 30.0:
			var p := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012)
			hp_label.modulate = Color(1, 1, 1).lerp(Color(1.8, 0.6, 0.6), p)
		else:
			hp_label.modulate = Color.WHITE
	if combat_hud:
		combat_hud.set_low_hp(hp > 0.0 and hp <= 30.0)
	if weapon_label:
		var w_names = ["[1] SHOTGUN", "[2] REVOLVER", "[3] CRYO-RIFLE"]
		var mult := get_damage_mult()
		weapon_label.text = w_names[current_weapon - 1] + ("   DMG x%.2f" % mult if mult > 1.0 else "")
	if style_label:
		style_label.text = style_rank
	if style_bar:
		style_bar.value = clamp((style_points / 260.0) * 100.0, 0.0, 100.0)

	if skill_bar and ult:
		skill_bar.set_state(ult_energy, ult.is_active(), ult.get_progress(), ult_cooldown_t / ULT_COOLDOWN)

	for i in range(stamina_fills.size()):
		var fill := stamina_fills[i]
		var amount := clampf(stamina - float(i), 0.0, 1.0)
		var bg := fill.get_parent() as ColorRect
		fill.size.x = bg.custom_minimum_size.x * amount
		bg.color = Color(0.6, 0.05, 0.05) if stamina_fail_t > 0.0 else Color(0.06, 0.16, 0.18)
		fill.color = Color(0.0, 1.0, 1.0) if amount >= 1.0 else Color(0.0, 0.55, 0.6)
