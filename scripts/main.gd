extends Node3D

## Manajer game: Finite State Machine game, wave, pause, grid A*, dan skor.

enum GameState { MENU, PLAY, PAUSE, END, ROLE_SELECT, LOBBY, BROWSER }

@export var enemy_scene: PackedScene = preload("res://scenes/enemy.tscn")
@export var boss_scene: PackedScene = preload("res://scenes/boss.tscn")

var state: GameState = GameState.MENU
var wave: int = 1
const NORMAL_WAVES: int = 3
const BOSS_WAVE: int = 4
var max_waves: int = BOSS_WAVE
var active_enemies: Array[Node] = []
var boss: Node = null
var boss_defeated: bool = false
var wave_token: int = 0          # mencegah timer jeda lama memicu wave setelah restart
var hitstop_token: int = 0
var player_name: String = "Player1"
var selected_role: String = RoleDB.DEFAULT_ROLE   # tetap sama selama sesi sampai dipilih ulang
var role_select: RoleSelect

# --- Multiplayer LAN ---
var net_game: NetGame
var lobby: Lobby
var browser: LanBrowser
var role_purpose: String = "solo"      # solo | host | join | lobby
var pending_join_ip: String = ""
var mp_buttons: Array[Button] = []
var mp_note: Label
var end_lobby_btns: Array[Button] = []

@onready var player: Node3D = $Player
@onready var arena: Node3D = $Arena
@onready var menu_layer: CanvasLayer = $MenuLayer
@onready var game_over_panel: PanelContainer = $MenuLayer/GameOverPanel
@onready var victory_panel: PanelContainer = $MenuLayer/VictoryPanel
@onready var start_panel: PanelContainer = $MenuLayer/StartPanel
@onready var name_input: LineEdit = $MenuLayer/StartPanel/VBox/NameInput

var pause_panel: PanelContainer
var banner_box: VBoxContainer
var banner_title: Label
var banner_sub: Label
var banner_tween: Tween
var boss_bar_box: VBoxContainer
var boss_bar: ProgressBar
var boss_phase_label: Label

# Teks cerita per wave (materi Cerita & Desain Karakter: motivasi dan katalisator)
const WAVE_STORY = {
	1: ["WAVE 1", "The forest is burning. Something crawls out of the ash."],
	2: ["WAVE 2", "They smell your blood. More are coming."],
	3: ["WAVE 3", "Golden flames: the Warden's elite guard."],
	4: ["INFERNO WARDEN", "The heart of the fire has awakened."],
}
const PREMISE = "You are the last firewatcher of the Ember Forest.\nThe Inferno Warden burned it to the roots.\nCarve through its spawn. Drink their fire. End it."

const MONSTER_POOL = [
	"devil", "golem", "hound", "dragon", "elemental",
	"flower", "ghost", "lantern", "magma", "crab"
]

const SAVE_PATH = "user://player_data.cfg"
const SCORE_URL = "http://192.168.1.5:5000/api/scores"

# --- Grid A* (pathfinding musuh) ---
const GRID_CELL: float = 1.0          # 1 sel = 1 unit dunia
const GRID_HALF: int = 80             # arena 160 x 160 -> sel -80..79
const AGENT_MARGIN: float = 0.9       # jarak aman dari pilar (kira-kira radius kapsul musuh)
var astar := AStarGrid2D.new()


func _ready() -> void:
	# Main selalu diproses (supaya bisa membuka/menutup pause).
	# Entitas gameplay (player, musuh, peluru) diset PAUSABLE di script masing-masing.
	process_mode = Node.PROCESS_MODE_ALWAYS

	build_pause_panel()
	role_select = RoleSelect.new()
	menu_layer.add_child(role_select)
	role_select.confirmed.connect(_on_role_confirmed)
	role_select.back_pressed.connect(_on_role_back)
	build_banner()
	build_boss_bar()
	add_premise_to_menu()
	_build_multiplayer()
	build_nav_grid()
	load_saved_name()
	change_state(GameState.MENU)


# =====================================================================
# FINITE STATE MACHINE GAME
# =====================================================================

func change_state(new_state: GameState) -> void:
	state = new_state
	start_panel.visible = state == GameState.MENU
	if state != GameState.ROLE_SELECT and role_select:
		role_select.visible = false
	if lobby:
		if state == GameState.LOBBY:
			lobby.open()
		else:
			lobby.visible = false
	if browser and state != GameState.BROWSER and browser.visible:
		browser.close()
	pause_panel.visible = state == GameState.PAUSE
	if state != GameState.END:
		game_over_panel.visible = false
		victory_panel.visible = false

	# Co-op: pause tidak membekukan dunia (pemain lain masih bermain).
	get_tree().paused = state == GameState.PAUSE and not Net.active
	Engine.time_scale = 1.0
	_update_pause_buttons()

	if state == GameState.PLAY:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func is_game_active() -> bool:
	return state == GameState.PLAY


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		if state == GameState.PLAY:
			change_state(GameState.PAUSE)
		elif state == GameState.PAUSE:
			change_state(GameState.PLAY)
		get_viewport().set_input_as_handled()
	elif OS.is_debug_build() and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F9:
		# Pintas debug (hanya saat dijalankan dari editor): langsung lompat ke boss.
		if state == GameState.PLAY and boss == null and not Net.is_client():
			debug_skip_to_boss()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("restart") and not Net.active:
		if state == GameState.PAUSE or state == GameState.END:
			start_game()
			get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	# Di browser, tombol Esc langsung melepas kunci kursor tanpa sampai ke game.
	# Kalau kursor lepas saat sedang bermain, anggap pemain ingin pause.
	if state == GameState.PLAY and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		change_state(GameState.PAUSE)


# =====================================================================
# MENU & PENYIMPANAN NAMA
# =====================================================================

func load_saved_name() -> void:
	var config = ConfigFile.new()
	if config.load(SAVE_PATH) == OK:
		player_name = config.get_value("player", "name", "Player1")
		var saved_role: String = config.get_value("player", "role", RoleDB.DEFAULT_ROLE)
		if RoleDB.is_valid(saved_role):
			selected_role = saved_role
	if name_input:
		name_input.text = player_name


func save_player_name() -> void:
	var config = ConfigFile.new()
	config.set_value("player", "name", player_name)
	config.set_value("player", "role", selected_role)
	config.save(SAVE_PATH)


func _on_start_pressed() -> void:
	if name_input and name_input.text.strip_edges() != "":
		player_name = name_input.text.strip_edges()
	else:
		player_name = "Player1"
	save_player_name()
	# Lanjut ke pemilihan role sebelum gameplay dimulai.
	_open_role_select("solo")


func _on_role_confirmed(role_id: String) -> void:
	selected_role = role_id
	save_player_name()
	match role_purpose:
		"host":
			var err: int = Net.host_game(player_name, selected_role)
			if err != OK:
				change_state(GameState.MENU)
				show_banner("GAGAL MEMBUAT RUANGAN", "Port %d sedang dipakai program lain (kode %d)." % [Net.PORT, err])
				return
			change_state(GameState.LOBBY)
		"join":
			change_state(GameState.BROWSER)
			browser.open()
			browser.set_connecting(pending_join_ip)
			var err2: int = Net.join_game(pending_join_ip, player_name, selected_role)
			if err2 != OK:
				browser.show_error("Gagal memulai koneksi (kode %d)." % err2)
		"lobby":
			Net.set_my_role(selected_role)
			change_state(GameState.LOBBY)
		_:
			start_game()


func _on_role_back() -> void:
	match role_purpose:
		"lobby":
			change_state(GameState.LOBBY)
		"join":
			change_state(GameState.BROWSER)
			browser.open()
		_:
			change_state(GameState.MENU)


func _open_role_select(purpose: String) -> void:
	role_purpose = purpose
	role_select.confirm_prefix = "CONFIRM & START:  " if purpose == "solo" else "CONFIRM ROLE:  "
	change_state(GameState.ROLE_SELECT)
	role_select.open(selected_role)


func _on_retry_pressed() -> void:
	if Net.active:
		if Net.is_host():
			Net.host_start_game()          # main lagi bersama dengan role yang sama
		return
	start_game()


func _on_resume_pressed() -> void:
	change_state(GameState.PLAY)


func _on_quit_to_menu_pressed() -> void:
	clear_entities()
	if Net.active:
		Net.leave()
		net_game.clear_match()
	change_state(GameState.MENU)


func build_pause_panel() -> void:
	# Panel pause dibuat lewat kode, memakai style yang sama dengan panel lain.
	pause_panel = PanelContainer.new()
	pause_panel.name = "PausePanel"
	pause_panel.set_anchors_preset(Control.PRESET_CENTER)
	pause_panel.offset_left = -200
	pause_panel.offset_right = 200
	pause_panel.offset_top = -150
	pause_panel.offset_bottom = 150
	pause_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pause_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	pause_panel.add_theme_stylebox_override("panel", start_panel.get_theme_stylebox("panel"))
	menu_layer.add_child(pause_panel)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 14)
	pause_panel.add_child(vbox)

	var title := Label.new()
	title.text = "PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 38)
	title.add_theme_color_override("font_color", Color(1, 0.55, 0.1))
	vbox.add_child(title)

	var hint := Label.new()
	hint.text = "ESC / P: Resume   |   R: Restart"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(1, 0.75, 0.5))
	vbox.add_child(hint)

	var buttons = [
		["RESUME", _on_resume_pressed],
		["RESTART", _on_retry_pressed],
		["QUIT TO MENU", _on_quit_to_menu_pressed],
	]
	for b in buttons:
		var btn := Button.new()
		btn.text = b[0]
		btn.custom_minimum_size = Vector2(200, 42)
		btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		btn.add_theme_font_size_override("font_size", 18)
		btn.pressed.connect(b[1])
		vbox.add_child(btn)

	pause_panel.visible = false


# =====================================================================
# GAMEPLAY: WAVE
# =====================================================================

func start_game() -> void:
	get_tree().paused = false
	wave = 1
	boss = null
	boss_defeated = false
	wave_token += 1
	clear_entities()
	hide_boss_bar()
	var spawn := Vector3(0, 1.0, 10)
	if Net.active:
		net_game.begin_match()
		spawn = net_game.spawn_point_for(Net.my_id())
	if player:
		if player.has_method("apply_role"):
			player.apply_role(selected_role)
		if player.has_method("reset_player"):
			player.reset_player(spawn)
	change_state(GameState.PLAY)
	# Klien tidak menjalankan wave: semua musuh datang dari host.
	if not Net.is_client():
		begin_wave()


func begin_wave() -> void:
	if state != GameState.PLAY:
		return
	var story = WAVE_STORY.get(wave, ["WAVE %d" % wave, ""])
	show_banner(story[0], story[1])
	var wave_txt := "BOSS" if wave == BOSS_WAVE else "WAVE %d / %d" % [wave, NORMAL_WAVES]
	if player and player.has_method("set_wave_text"):
		player.set_wave_text(wave_txt)
	if NetGame.host():
		NetGame.instance.host_wave_text(wave_txt)
		NetGame.instance.host_revive_all()     # pemain yang tumbang bangkit di wave baru
	if wave == BOSS_WAVE:
		spawn_boss()
	else:
		spawn_wave()


func schedule_next_wave(delay: float) -> void:
	# Jeda singkat antar wave supaya pemain bisa bernapas (pacing).
	wave_token += 1
	var my_token := wave_token
	await get_tree().create_timer(delay, false).timeout   # ikut berhenti saat pause
	if my_token != wave_token or state != GameState.PLAY:
		return
	begin_wave()


func clear_entities() -> void:
	for en in active_enemies:
		if is_instance_valid(en):
			if en.died.is_connected(_on_enemy_died):
				en.died.disconnect(_on_enemy_died)
			en.queue_free()
	active_enemies.clear()

	for fb in get_tree().get_nodes_in_group("fireballs"):
		fb.queue_free()
	for b in get_tree().get_nodes_in_group("bullets"):
		b.queue_free()
	for sw in get_tree().get_nodes_in_group("shockwaves"):
		sw.queue_free()


func spawn_wave() -> void:
	if state != GameState.PLAY:
		return
	var count = wave * 6
	# Elite muncul mulai wave 2: 2 elite di wave 2, 4 elite di wave 3.
	var elite_count: int = [0, 0, 2, 4][clampi(wave, 0, 3)]
	var elite_slots := range(count)
	elite_slots.shuffle()
	elite_slots = elite_slots.slice(0, elite_count)

	for i in range(count):
		var m_type = MONSTER_POOL[i % MONSTER_POOL.size()]
		spawn_enemy(m_type, wave, random_spawn_point(), i in elite_slots)


func spawn_enemy(m_type: String, hp_wave: int, pos: Vector3, elite: bool = false) -> Node:
	if enemy_scene == null:
		return null
	var en = enemy_scene.instantiate()
	add_child(en)
	en.global_position = pos
	if en.has_method("setup"):
		en.setup(m_type, hp_wave)
	if elite and en.has_method("make_elite"):
		en.make_elite()
	en.died.connect(_on_enemy_died)
	active_enemies.append(en)
	if NetGame.host():
		NetGame.instance.host_register_enemy(en, false, m_type, hp_wave, elite)
	return en


func debug_skip_to_boss() -> void:
	print("[DEBUG] Lompat ke wave boss")
	wave_token += 1
	for en in active_enemies:
		if is_instance_valid(en):
			if en.died.is_connected(_on_enemy_died):
				en.died.disconnect(_on_enemy_died)
			en.queue_free()
	active_enemies.clear()
	for fb in get_tree().get_nodes_in_group("fireballs"):
		fb.queue_free()
	wave = BOSS_WAVE
	begin_wave()


func spawn_boss() -> void:
	if boss_scene == null:
		return
	boss = boss_scene.instantiate()
	add_child(boss)
	boss.global_position = Vector3(0, 0, -30)
	boss.died.connect(_on_enemy_died)
	# Observer pattern: HUD hanya diperbarui ketika boss mengirim signal.
	boss.hp_changed.connect(_on_boss_hp_changed)
	boss.phase_changed.connect(_on_boss_phase_changed)
	active_enemies.append(boss)
	if NetGame.host():
		NetGame.instance.host_register_enemy(boss, true, "boss", BOSS_WAVE, false)
	show_boss_bar(boss.max_hp)
	if player and player.has_method("add_shake"):
		player.add_shake(0.6)


func spawn_minions_around(center: Vector3, n: int) -> void:
	var pool = ["hound", "elemental", "lantern", "ghost", "crab"]
	for i in range(n):
		if minion_count() >= 8:
			return
		var pos := center
		for _attempt in range(8):
			var a = randf() * TAU
			var d = randf_range(5.0, 9.0)
			pos = center + Vector3(cos(a) * d, 0.0, sin(a) * d)
			if not astar.is_point_solid(world_to_cell(pos)):
				break
		spawn_enemy(pool.pick_random(), 2, Vector3(pos.x, 0.0, pos.z))


func minion_count() -> int:
	var c := 0
	for en in active_enemies:
		if is_instance_valid(en) and en != boss:
			c += 1
	return c


func random_spawn_point() -> Vector3:
	# Cari titik acak 16-34 unit dari pusat yang tidak berada di dalam pilar.
	for _attempt in range(12):
		var angle = randf() * TAU
		var dist = randf_range(16.0, 34.0)
		var pos = Vector3(cos(angle) * dist, 0.0, sin(angle) * dist)
		if not astar.is_point_solid(world_to_cell(pos)):
			return pos
	return Vector3(0, 0, -25)


func _on_enemy_died(en: Node) -> void:
	if state != GameState.PLAY or boss_defeated:
		return
	if not en in active_enemies:
		return
	active_enemies.erase(en)

	if en == boss:
		on_boss_defeated()
		return

	if wave < BOSS_WAVE and active_enemies.is_empty():
		wave += 1
		show_banner("WAVE CLEARED", "Catch your breath.")
		schedule_next_wave(3.0)


func on_boss_defeated() -> void:
	boss_defeated = true
	boss = null
	hide_boss_bar()
	if player:
		player.invulnerable = true
	# Semua minion ikut terbakar habis.
	for en in active_enemies.duplicate():
		if is_instance_valid(en) and en.has_method("die"):
			en.die()
	active_enemies.clear()
	for fb in get_tree().get_nodes_in_group("fireballs"):
		fb.queue_free()
	if NetGame.host():
		NetGame.instance.host_boss_slain()
	show_banner("WARDEN SLAIN", "The fire is finally quiet.")
	hitstop(0.35, 0.05)
	var my_token := wave_token
	await get_tree().create_timer(2.8, false).timeout
	if my_token == wave_token and state == GameState.PLAY:
		trigger_victory()


# =====================================================================
# KONDISI MENANG / KALAH
# =====================================================================

func player_died() -> void:
	# Guard: hanya diproses sekali. Sebelumnya musuh yang terus menyerang
	# memanggil fungsi ini berulang kali dan mengirim skor berkali-kali.
	if state != GameState.PLAY:
		return
	if Net.active:
		# Co-op: tumbang & menonton. Game over hanya kalau semua pemain tumbang.
		if player.combat_hud:
			player.combat_hud.center_text("YOU ARE DOWN  |  bangkit di wave berikutnya", Color(1, 0.4, 0.35), 4.0)
		net_game.report_down()
		return
	change_state(GameState.END)
	game_over_panel.visible = true
	submit_score(player_name, player.style_points, wave)


func trigger_victory() -> void:
	if state != GameState.PLAY:
		return
	if NetGame.host():
		NetGame.instance.host_victory()
		return
	change_state(GameState.END)
	victory_panel.visible = true
	submit_score(player_name, player.style_points, wave)


# =====================================================================
# GAME FEEL & UI TAMBAHAN
# =====================================================================

func hitstop(duration: float, time_scale: float = 0.05) -> void:
	## Membekukan waktu sesaat saat momen penting (kill, parry, boss mati).
	## Dimatikan di co-op: memperlambat waktu host akan memperlambat semua pemain.
	if state != GameState.PLAY or Net.active:
		return
	hitstop_token += 1
	var my_token := hitstop_token
	Engine.time_scale = time_scale
	# ignore_time_scale = true supaya timer ini tidak ikut melambat
	await get_tree().create_timer(duration, true, false, true).timeout
	if my_token == hitstop_token:
		Engine.time_scale = 1.0


func build_banner() -> void:
	banner_box = VBoxContainer.new()
	banner_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	banner_box.offset_left = -400
	banner_box.offset_right = 400
	banner_box.offset_top = 110
	banner_box.offset_bottom = 200
	banner_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	banner_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_layer.add_child(banner_box)

	banner_title = Label.new()
	banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_title.add_theme_font_size_override("font_size", 44)
	banner_title.add_theme_color_override("font_color", Color(1, 0.4, 0.05))
	banner_title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	banner_title.add_theme_constant_override("shadow_offset_x", 3)
	banner_title.add_theme_constant_override("shadow_offset_y", 3)
	banner_box.add_child(banner_title)

	banner_sub = Label.new()
	banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_sub.add_theme_font_size_override("font_size", 16)
	banner_sub.add_theme_color_override("font_color", Color(1, 0.8, 0.6))
	banner_sub.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	banner_box.add_child(banner_sub)
	banner_box.modulate.a = 0.0


func show_banner(title: String, sub: String) -> void:
	if NetGame.host():
		NetGame.instance.host_banner(title, sub)
	banner_title.text = title
	banner_sub.text = sub
	if banner_tween:
		banner_tween.kill()
	banner_tween = create_tween()
	banner_tween.tween_property(banner_box, "modulate:a", 1.0, 0.25)
	banner_tween.tween_interval(2.0)
	banner_tween.tween_property(banner_box, "modulate:a", 0.0, 0.6)


func build_boss_bar() -> void:
	boss_bar_box = VBoxContainer.new()
	boss_bar_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	boss_bar_box.offset_left = -320
	boss_bar_box.offset_right = 320
	boss_bar_box.offset_top = 58
	boss_bar_box.offset_bottom = 100
	boss_bar_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	boss_bar_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_layer.add_child(boss_bar_box)

	boss_phase_label = Label.new()
	boss_phase_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	boss_phase_label.add_theme_font_size_override("font_size", 16)
	boss_phase_label.add_theme_color_override("font_color", Color(1, 0.55, 0.2))
	boss_bar_box.add_child(boss_phase_label)

	boss_bar = ProgressBar.new()
	boss_bar.custom_minimum_size = Vector2(640, 18)
	boss_bar.show_percentage = false
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.12, 0.03, 0.02)
	bg.border_color = Color(1, 0.4, 0.1)
	bg.set_border_width_all(2)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.9, 0.15, 0.05)
	boss_bar.add_theme_stylebox_override("background", bg)
	boss_bar.add_theme_stylebox_override("fill", fill)
	boss_bar_box.add_child(boss_bar)
	boss_bar_box.visible = false


func show_boss_bar(max_value: float) -> void:
	boss_bar.max_value = max_value
	boss_bar.value = max_value
	boss_phase_label.text = "INFERNO WARDEN  |  PHASE I"
	boss_bar_box.visible = true


func hide_boss_bar() -> void:
	if boss_bar_box:
		boss_bar_box.visible = false


func _on_boss_hp_changed(current: float, maximum: float) -> void:
	boss_bar.max_value = maximum
	boss_bar.value = maxf(current, 0.0)


func _on_boss_phase_changed(new_phase: int) -> void:
	if NetGame.host():
		NetGame.instance.host_boss_phase(new_phase)
	var roman = ["I", "II", "III"][clampi(new_phase - 1, 0, 2)]
	boss_phase_label.text = "INFERNO WARDEN  |  PHASE " + roman
	if new_phase == 2:
		show_banner("PHASE II", "The Warden calls its spawn. Jump the shockwaves!")
	elif new_phase == 3:
		show_banner("PHASE III", "ENRAGED. The fire rains in circles.")
	hitstop(0.15, 0.1)


func add_premise_to_menu() -> void:
	var vbox = start_panel.get_node_or_null("VBox")
	if vbox == null:
		return
	var premise := Label.new()
	premise.text = PREMISE
	premise.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	premise.add_theme_font_size_override("font_size", 13)
	premise.add_theme_color_override("font_color", Color(1, 0.6, 0.35))
	vbox.add_child(premise)
	vbox.move_child(premise, 1)
	var instructions = vbox.get_node_or_null("Instructions")
	if instructions:
		instructions.text = "WASD: Move | SPACE: Jump | SHIFT: Dash (i-frame, pakai stamina) | ESC: Pause\nL-CLICK: Shoot | R-CLICK / F: Knife (Blood Heal) | 1 / 2 / 3: Switch Weapons\nE: Parry, tekan TEPAT sebelum bola api / cakar musuh mengenai kamu\nQ: ULTIMATE role (saat bar energi di bawah layar penuh)\nGolden enemies = ELITE | Survive 3 waves, then slay the INFERNO WARDEN"
	# Panel diperbesar supaya muat
	start_panel.offset_top = -240
	start_panel.offset_bottom = 240
	start_panel.offset_left = -300
	start_panel.offset_right = 300


# =====================================================================
# MULTIPLAYER LAN (menu, lobby, akhir permainan)
# =====================================================================

func _build_multiplayer() -> void:
	net_game = NetGame.new()
	net_game.name = "NetGame"          # path sama di semua komputer: /root/Main/NetGame
	net_game.main = self
	add_child(net_game)

	lobby = Lobby.new()
	menu_layer.add_child(lobby)
	lobby.change_role_pressed.connect(func(): _open_role_select("lobby"))
	lobby.leave_pressed.connect(_leave_multiplayer)
	browser = LanBrowser.new()
	menu_layer.add_child(browser)
	browser.join_requested.connect(_on_join_requested)
	browser.back_pressed.connect(func():
		Net.leave()
		change_state(GameState.MENU))

	Net.joined_lobby.connect(func(): change_state(GameState.LOBBY))
	Net.join_failed.connect(_on_join_failed)
	Net.disconnected.connect(_on_net_disconnected)
	Net.game_start_requested.connect(_on_net_game_start)
	Net.back_to_lobby_requested.connect(_on_net_back_to_lobby)

	# Tombol HOST / JOIN di menu awal
	var vbox = start_panel.get_node_or_null("VBox")
	if vbox == null:
		return
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	vbox.add_child(row)
	var host_btn := MPPanels.button("HOST LAN GAME", 200)
	host_btn.pressed.connect(func():
		_read_name()
		_open_role_select("host"))
	row.add_child(host_btn)
	var join_btn := MPPanels.button("JOIN LAN GAME", 200)
	join_btn.pressed.connect(func():
		_read_name()
		change_state(GameState.BROWSER)
		browser.open())
	row.add_child(join_btn)
	mp_buttons = [host_btn, join_btn]
	mp_note = MPPanels.label("", 12, Color(1, 0.7, 0.5))
	mp_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(mp_note)
	if not Net.supported():
		for b in mp_buttons:
			b.disabled = true
		mp_note.text = "Co-op LAN hanya tersedia di versi desktop (.exe), tidak di browser."
	else:
		mp_note.text = "Co-op 2-4 pemain: semua harus di WiFi / hotspot yang sama."
	start_panel.offset_top = -275
	start_panel.offset_bottom = 275

	# Tombol tambahan di panel akhir (hanya tampil saat co-op)
	for panel in [game_over_panel, victory_panel]:
		var pv = panel.get_node_or_null("VBox")
		if pv:
			var b := MPPanels.button("BACK TO LOBBY", 220)
			b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			b.visible = false
			b.pressed.connect(_on_end_lobby_pressed)
			pv.add_child(b)
			end_lobby_btns.append(b)


func _read_name() -> void:
	if name_input and name_input.text.strip_edges() != "":
		player_name = name_input.text.strip_edges()
	save_player_name()


func _on_join_requested(ip: String) -> void:
	pending_join_ip = ip
	_open_role_select("join")


func _on_join_failed(reason: String) -> void:
	change_state(GameState.BROWSER)
	browser.open()
	browser.show_error(reason)


func _on_net_disconnected(reason: String) -> void:
	clear_entities()
	net_game.clear_match()
	hide_boss_bar()
	change_state(GameState.MENU)
	show_banner("DISCONNECTED", reason)


func _leave_multiplayer() -> void:
	Net.leave()
	net_game.clear_match()
	change_state(GameState.MENU)


func _on_net_game_start() -> void:
	# Role tiap pemain diambil dari data lobby.
	var me: Dictionary = Net.players.get(Net.my_id(), {})
	if me.has("role") and RoleDB.is_valid(String(me["role"])):
		selected_role = me["role"]
	start_game()


func _on_net_back_to_lobby() -> void:
	clear_entities()
	net_game.clear_match()
	hide_boss_bar()
	change_state(GameState.LOBBY)


func _on_end_lobby_pressed() -> void:
	if Net.is_host():
		Net.host_back_to_lobby()
	else:
		_leave_multiplayer()


func mp_show_end(victory: bool) -> void:
	## Dipanggil NetGame untuk SEMUA pemain sekaligus (menang / semua tumbang).
	if state == GameState.END:
		return
	change_state(GameState.END)
	game_over_panel.visible = not victory
	victory_panel.visible = victory
	var host := Net.is_host()
	for panel in [game_over_panel, victory_panel]:
		var retry = panel.get_node_or_null("VBox/RetryBtn")
		if retry == null:
			retry = panel.get_node_or_null("VBox/PlayAgainBtn")
		if retry:
			retry.disabled = not host
			retry.text = "PLAY AGAIN (SEMUA)" if host else "MENUNGGU HOST..."
	for b in end_lobby_btns:
		b.visible = true
		b.text = "BACK TO LOBBY" if host else "LEAVE"


func _update_pause_buttons() -> void:
	## RESTART tidak tersedia saat co-op; tombol akhir kembali normal saat solo.
	if pause_panel:
		for c in pause_panel.get_children():
			for b in c.get_children():
				if b is Button and b.text == "RESTART":
					b.visible = not Net.active
				if b is Label and b.text.begins_with("ESC"):
					b.text = "ESC / P: Resume   |   game tetap berjalan (co-op)" if Net.active else "ESC / P: Resume   |   R: Restart"
	if not Net.active:
		for b in end_lobby_btns:
			b.visible = false
		var retry = game_over_panel.get_node_or_null("VBox/RetryBtn")
		if retry:
			retry.disabled = false
			retry.text = "TRY AGAIN"
		var again = victory_panel.get_node_or_null("VBox/PlayAgainBtn")
		if again:
			again.disabled = false
			again.text = "PLAY AGAIN"


func submit_score(p_name: String, final_style: float, final_wave: int) -> void:
	# Di web (HTTPS, misalnya Vercel) browser memblokir request ke alamat http:// biasa.
	# Scoreboard web akan diganti Supabase (HTTPS) di tahap berikutnya.
	if OS.has_feature("web") and SCORE_URL.begins_with("http://"):
		print("[Score] Dilewati di versi web: %s | style %.1f | wave %d" % [p_name, final_style, final_wave])
		return
	var http = HTTPRequest.new()
	add_child(http)
	http.request_completed.connect(func(_result, _response_code, _headers, _body):
		http.queue_free()
	)
	var payload = JSON.stringify({
		"player": p_name,
		"style": snapped(final_style, 0.1),
		"wave": final_wave
	})
	var headers = ["Content-Type: application/json"]
	var err = http.request(SCORE_URL, headers, HTTPClient.METHOD_POST, payload)
	if err != OK:
		push_warning("Gagal mengirim skor (kode %d)" % err)
		http.queue_free()


# =====================================================================
# PATHFINDING A* BERBASIS GRID
# =====================================================================

func build_nav_grid() -> void:
	# 1. Grid sistem: arena dibagi menjadi sel 1 x 1 unit.
	astar.region = Rect2i(-GRID_HALF, -GRID_HALF, GRID_HALF * 2, GRID_HALF * 2)
	astar.cell_size = Vector2(GRID_CELL, GRID_CELL)
	# 2. Gerak 8 arah, tapi tidak boleh memotong sudut pilar.
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	# 3. Heuristik (H-cost) Octile cocok untuk grid 8 arah.
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.update()

	# 4. Tandai sel yang tertutup pilar sebagai rintangan (solid).
	var solid_count := 0
	for body in arena.get_children():
		if not body is StaticBody3D or not body.name.begins_with("Spire"):
			continue
		var radius := 1.0
		for c in body.get_children():
			if c is CollisionShape3D and c.shape is CylinderShape3D:
				radius = c.shape.radius
		var blocked := radius + AGENT_MARGIN
		var center := world_to_cell(body.global_position)
		var r := int(ceil(blocked / GRID_CELL))
		for x in range(center.x - r, center.x + r + 1):
			for y in range(center.y - r, center.y + r + 1):
				var cell := Vector2i(x, y)
				if not astar.is_in_boundsv(cell):
					continue
				if cell_to_world(cell).distance_to(Vector3(body.global_position.x, 0, body.global_position.z)) <= blocked:
					astar.set_point_solid(cell, true)
					solid_count += 1
	print("[SCORCHED v2] Boss build aktif. Tekan F9 saat bermain untuk langsung ke boss.")
	print("[A*] Grid %dx%d siap, %d sel ditandai sebagai rintangan." % [GRID_HALF * 2, GRID_HALF * 2, solid_count])


func world_to_cell(pos: Vector3) -> Vector2i:
	var cx := clampi(int(floor(pos.x / GRID_CELL)), -GRID_HALF, GRID_HALF - 1)
	var cy := clampi(int(floor(pos.z / GRID_CELL)), -GRID_HALF, GRID_HALF - 1)
	return Vector2i(cx, cy)


func cell_to_world(cell: Vector2i) -> Vector3:
	return Vector3((cell.x + 0.5) * GRID_CELL, 0.0, (cell.y + 0.5) * GRID_CELL)


func find_path(from: Vector3, to: Vector3) -> PackedVector3Array:
	## Mengembalikan daftar waypoint (posisi dunia) dari 'from' ke 'to'.
	var result := PackedVector3Array()
	var start := world_to_cell(from)
	var goal := world_to_cell(to)
	if astar.is_point_solid(start):
		return result
	# allow_partial_path = true: kalau target tidak terjangkau,
	# A* tetap memberi rute ke sel terdekat dengan target.
	var cells: Array[Vector2i] = astar.get_id_path(start, goal, true)
	for i in range(1, cells.size()):   # indeks 0 = sel musuh sendiri
		result.append(cell_to_world(cells[i]))
	return result
