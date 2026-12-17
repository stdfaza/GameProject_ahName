class_name SkillBar
extends Control

## Skill bar ultimate di tengah bawah layar. Nama, warna, dan ikon animasi
## berganti otomatis mengikuti role yang dipilih (set_role).
## Status yang ditampilkan:
##   CHARGING  : energi terisi (persen real-time), bar cyan bersegmen
##   READY     : bar berdenyut terang + bingkai bercahaya + teks "[Q] READY"
##   ACTIVE    : bar mengosong mengikuti sisa durasi laser
##   OVERHEAT  : cooldown singkat setelah dipakai, bar oranye mengisi
##   DENY      : bar bergetar & berkedip merah saat Q ditekan sebelum penuh

const W: float = 300.0
const H: float = 14.0
const SEGMENTS: int = 20
const ICON: float = 46.0
const BAR_X: float = ICON + 14.0

var ult_name: String = "ULTIMATE"
var role_color: Color = Color(0.4, 0.95, 1.0)
var icon: RoleIcon

var player: Node
var energy: float = 0.0            # 0..100
var active_progress: float = 0.0   # 0..1 saat skill aktif
var is_active: bool = false
var cooldown_k: float = 0.0        # 0..1 sisa cooldown
var deny_t: float = 0.0
var ready_t: float = 0.0
var pulse_t: float = 0.0
var was_ready: bool = false

var title: Label


func setup(p_player: Node) -> void:
	player = p_player


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	offset_left = -(W + BAR_X) * 0.5 - 8.0
	offset_right = (W + BAR_X) * 0.5 + 8.0
	offset_top = -78.0
	offset_bottom = -22.0
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BEGIN

	title = Label.new()
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.position = Vector2(BAR_X + 8.0, 0)
	title.size = Vector2(W, 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 1))
	title.add_theme_constant_override("shadow_offset_x", 1)
	title.add_theme_constant_override("shadow_offset_y", 1)
	add_child(title)

	icon = RoleIcon.new()
	icon.position = Vector2(8, 6)
	icon.size = Vector2(ICON, ICON)
	add_child(icon)


func set_role(role_id: String) -> void:
	var r := RoleDB.get_role(role_id)
	ult_name = r["ult_name"]
	role_color = r["color"]
	if icon:
		icon.set_role(role_id)


func set_state(p_energy: float, p_active: bool, p_progress: float, p_cooldown_k: float) -> void:
	energy = p_energy
	is_active = p_active
	active_progress = p_progress
	cooldown_k = p_cooldown_k
	var is_ready_now := energy >= 100.0 and not is_active and cooldown_k <= 0.0
	if is_ready_now and not was_ready:
		ready_t = 0.6                  # kilatan "siap" sekali saat baru penuh
	was_ready = is_ready_now


func deny() -> void:
	deny_t = 0.35


func _process(delta: float) -> void:
	pulse_t += delta
	deny_t = maxf(0.0, deny_t - delta)
	ready_t = maxf(0.0, ready_t - delta)
	var game := get_tree().current_scene
	visible = game != null and game.has_method("is_game_active") and game.is_game_active()
	if not visible:
		return

	var is_ready_now := energy >= 100.0 and not is_active and cooldown_k <= 0.0
	if is_active:
		title.text = ult_name + "  ACTIVE"
		title.add_theme_color_override("font_color", role_color.lightened(0.4))
	elif cooldown_k > 0.0:
		title.text = ult_name + "  RECHARGE"
		title.add_theme_color_override("font_color", Color(1.0, 0.55, 0.2))
	elif is_ready_now:
		var blink := int(pulse_t * 4.0) % 2 == 0
		title.text = "[Q] " + ult_name + "  READY"
		title.add_theme_color_override("font_color", Color(1, 1, 1) if blink else role_color)
	elif deny_t > 0.0:
		title.text = "NOT ENOUGH ENERGY  %d%%" % int(energy)
		title.add_theme_color_override("font_color", Color(1.0, 0.3, 0.25))
	else:
		title.text = "[Q] %s  %d%%" % [ult_name, int(energy)]
		title.add_theme_color_override("font_color", role_color.darkened(0.2))
	if icon:
		icon.modulate = Color(1, 1, 1) if (is_ready_now or is_active) else Color(0.45, 0.45, 0.45)
		icon.playing = is_ready_now or is_active
	queue_redraw()


func _draw() -> void:
	var shake_x := 0.0
	if deny_t > 0.0:
		shake_x = sin(deny_t * 90.0) * 5.0 * (deny_t / 0.35)
	var origin := Vector2(BAR_X + 8.0 + shake_x, 26.0)
	var is_ready_now := energy >= 100.0 and not is_active and cooldown_k <= 0.0

	# isi bar 0..1 dan warnanya menurut status
	var fill := energy / 100.0
	var col := role_color.darkened(0.15)
	if is_active:
		fill = active_progress
		col = role_color.lightened(0.45)
	elif cooldown_k > 0.0:
		fill = 1.0 - cooldown_k
		col = Color(1.0, 0.5, 0.15)
	elif is_ready_now:
		var p := 0.5 + 0.5 * sin(pulse_t * 8.0)
		col = role_color.lerp(Color(1, 1, 1), p * 0.6)
	if deny_t > 0.0:
		col = col.lerp(Color(1.0, 0.15, 0.1), 0.7)

	# glow luar saat siap
	if is_ready_now or ready_t > 0.0:
		var g := 0.35 + 0.25 * sin(pulse_t * 8.0) + ready_t
		for i in range(3):
			var pad := 3.0 + i * 3.0
			draw_rect(Rect2(origin - Vector2(pad, pad), Vector2(W, H) + Vector2(pad, pad) * 2.0),
				Color(role_color.r, role_color.g, role_color.b, clampf(g, 0.0, 1.0) * (0.35 - i * 0.1)), false, 2.0)
		# ikon juga diberi bingkai menyala
		draw_rect(Rect2(Vector2(5, 3), Vector2(ICON + 6, ICON + 6)), Color(role_color.r, role_color.g, role_color.b, clampf(g, 0.0, 1.0)), false, 3.0)

	# latar
	draw_rect(Rect2(origin - Vector2(2, 2), Vector2(W + 4, H + 4)), Color(0.02, 0.05, 0.07, 0.85))

	# segmen (kesan pixel art)
	var seg_w := W / SEGMENTS
	var filled := fill * SEGMENTS
	for i in range(SEGMENTS):
		var amount := clampf(filled - i, 0.0, 1.0)
		var r := Rect2(origin + Vector2(i * seg_w + 1.0, 1.0), Vector2(seg_w - 2.0, H - 2.0))
		draw_rect(r, Color(0.07, 0.16, 0.2))
		if amount > 0.0:
			var c := col if amount >= 1.0 else col.darkened(0.45)
			draw_rect(Rect2(r.position, Vector2(r.size.x * amount, r.size.y)), c)
			# kilau atas tiap segmen
			draw_rect(Rect2(r.position, Vector2(r.size.x * amount, 2.0)), c.lightened(0.4))

	var border := role_color if is_ready_now else role_color.darkened(0.6)
	if deny_t > 0.0:
		border = Color(1.0, 0.25, 0.2)
	draw_rect(Rect2(origin - Vector2(2, 2), Vector2(W + 4, H + 4)), border, false, 2.0)
