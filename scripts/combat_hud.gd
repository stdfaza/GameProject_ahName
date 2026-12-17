class_name CombatHUD
extends Control

## Lapisan HUD untuk umpan balik pertarungan (non-diegetic & meta UI):
##   - hitmarker di crosshair (putih = kena, merah besar = kill)
##   - indikator arah datangnya damage (busur merah mengarah ke sumber)
##   - vignette merah berpiksel saat terkena / HP kritis (shader)
##   - garis kecepatan saat dash
##   - kilatan putih + teks PARRY saat parry berhasil
## Semua digambar dengan _draw / shader sederhana, tanpa node per efek.

const VIGNETTE_SHADER := """
shader_type canvas_item;
uniform vec4 tint : source_color = vec4(0.9, 0.05, 0.02, 1.0);
uniform float intensity = 0.0;
void fragment() {
	vec2 uv = UV - 0.5;
	float d = length(uv * vec2(1.0, 0.8));
	float v = smoothstep(0.22, 0.72, d);
	v = floor(v * 6.0) / 6.0;   // pita bertingkat, kesan pixel-art
	COLOR = vec4(tint.rgb, v * intensity);
}
"""

var player: Node3D
var vignette: ColorRect
var vignette_mat: ShaderMaterial
var white_flash: ColorRect
var tint_rect: ColorRect
var parry_label: Label
var center_label: Label
var center_hold: float = 0.0

var hit_t: float = 0.0
var kill_t: float = 0.0
var hurt_level: float = 0.0
var low_hp: bool = false
var dash_t: float = 0.0
var damage_marks: Array = []          # {pos: Vector3, t: float}
var pulse_t: float = 0.0


func setup(p_player: Node3D) -> void:
	player = p_player


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	vignette = ColorRect.new()
	vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = VIGNETTE_SHADER
	vignette_mat = ShaderMaterial.new()
	vignette_mat.shader = sh
	vignette.material = vignette_mat
	add_child(vignette)

	tint_rect = ColorRect.new()
	tint_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tint_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tint_rect.color = Color(0, 0, 0, 0)
	add_child(tint_rect)

	white_flash = ColorRect.new()
	white_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	white_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	white_flash.color = Color(1, 1, 1, 0)
	add_child(white_flash)

	parry_label = Label.new()
	parry_label.text = "PARRY"
	parry_label.set_anchors_preset(Control.PRESET_CENTER)
	parry_label.offset_left = -200
	parry_label.offset_right = 200
	parry_label.offset_top = -130
	parry_label.offset_bottom = -70
	parry_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parry_label.add_theme_font_size_override("font_size", 52)
	parry_label.add_theme_color_override("font_color", Color(0.85, 1.0, 1.0))
	parry_label.add_theme_color_override("font_shadow_color", Color(0, 0.25, 0.35, 1))
	parry_label.add_theme_constant_override("shadow_offset_x", 3)
	parry_label.add_theme_constant_override("shadow_offset_y", 3)
	parry_label.pivot_offset = Vector2(200, 30)
	parry_label.modulate.a = 0.0
	parry_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(parry_label)

	center_label = Label.new()
	center_label.set_anchors_preset(Control.PRESET_CENTER)
	center_label.offset_left = -400
	center_label.offset_right = 400
	center_label.offset_top = 46
	center_label.offset_bottom = 86
	center_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_label.add_theme_font_size_override("font_size", 24)
	center_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 1))
	center_label.add_theme_constant_override("shadow_offset_x", 2)
	center_label.add_theme_constant_override("shadow_offset_y", 2)
	center_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_label.modulate.a = 0.0
	add_child(center_label)


# ---------------------------------------------------------------- API

func hitmarker(killed: bool) -> void:
	if killed:
		kill_t = 0.28
	else:
		hit_t = 0.12


func on_damage(amount: float, source_pos: Vector3) -> void:
	hurt_level = clampf(hurt_level + 0.35 + amount / 50.0, 0.0, 1.0)
	if source_pos != Vector3.ZERO:
		damage_marks.append({"pos": source_pos, "t": 1.0})
		if damage_marks.size() > 6:
			damage_marks.pop_front()


func set_low_hp(v: bool) -> void:
	low_hp = v


func dash_lines(duration: float) -> void:
	dash_t = maxf(dash_t, duration)


func parry_flash() -> void:
	white_flash.color = Color(1, 1, 1, 0.55)
	parry_label.modulate.a = 1.0
	parry_label.scale = Vector2(1.6, 1.6)
	var tw := create_tween()
	tw.tween_property(parry_label, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.35)
	tw.tween_property(parry_label, "modulate:a", 0.0, 0.25)


func screen_flash(col: Color, alpha: float) -> void:
	white_flash.color = Color(col.r, col.g, col.b, alpha)


func center_text(text: String, col: Color, hold: float) -> void:
	## Teks status ultimate di bawah crosshair (REFLECT x5, INCOMING, ...).
	var same := center_label.text == text
	center_label.text = text
	center_label.add_theme_color_override("font_color", col)
	center_label.modulate.a = 1.0
	center_hold = maxf(center_hold, hold) if same else hold


func set_tint(col: Color, alpha: float) -> void:
	## Pewarnaan layar penuh selama ultimate (merah darah, gelap peringatan nuklir).
	tint_rect.color = Color(col.r, col.g, col.b, alpha)


func reset_fx() -> void:
	hit_t = 0.0
	kill_t = 0.0
	hurt_level = 0.0
	dash_t = 0.0
	damage_marks.clear()
	white_flash.color.a = 0.0
	parry_label.modulate.a = 0.0
	low_hp = false
	tint_rect.color.a = 0.0
	center_label.modulate.a = 0.0
	center_hold = 0.0


# ---------------------------------------------------------------- UPDATE

func _process(delta: float) -> void:
	hit_t = maxf(0.0, hit_t - delta)
	kill_t = maxf(0.0, kill_t - delta)
	dash_t = maxf(0.0, dash_t - delta)
	hurt_level = maxf(0.0, hurt_level - delta * 1.6)
	white_flash.color.a = maxf(0.0, white_flash.color.a - delta * 4.0)
	if center_hold > 0.0:
		center_hold -= delta
	elif center_label.modulate.a > 0.0:
		center_label.modulate.a = maxf(0.0, center_label.modulate.a - delta * 3.0)
	pulse_t += delta

	var base := 0.0
	if low_hp:
		base = 0.35 + 0.15 * sin(pulse_t * 6.0)
	vignette_mat.set_shader_parameter("intensity", maxf(base, hurt_level * 0.9))

	for i in range(damage_marks.size() - 1, -1, -1):
		damage_marks[i]["t"] -= delta * 1.1
		if damage_marks[i]["t"] <= 0.0:
			damage_marks.remove_at(i)

	if hit_t > 0.0 or kill_t > 0.0 or dash_t > 0.0 or not damage_marks.is_empty():
		queue_redraw()
	elif _drew_last:
		queue_redraw()


var _drew_last: bool = false


func _draw() -> void:
	_drew_last = false
	var c := size * 0.5

	# --- garis kecepatan dash ---
	if dash_t > 0.0:
		_drew_last = true
		var a := clampf(dash_t / 0.18, 0.0, 1.0)
		var r_in := minf(size.x, size.y) * 0.32
		var r_out := size.length() * 0.55
		for i in range(26):
			var ang := randf() * TAU
			var d := Vector2(cos(ang), sin(ang))
			var start := c + d * randf_range(r_in, r_in * 1.4)
			draw_line(start, c + d * r_out, Color(1.0, 0.9, 0.75, 0.25 * a), 2.0)

	# --- arah damage ---
	if player and not damage_marks.is_empty():
		_drew_last = true
		var inv := player.global_transform.basis.inverse()
		for m in damage_marks:
			var local: Vector3 = inv * ((m["pos"] as Vector3) - player.global_position)
			var rel := atan2(local.x, -local.z)            # 0 = depan, + = kanan
			var screen_ang := -PI * 0.5 + rel
			var alpha: float = clampf(m["t"], 0.0, 1.0)
			draw_arc(c, 118.0, screen_ang - 0.32, screen_ang + 0.32, 14, Color(1.0, 0.1, 0.05, 0.85 * alpha), 9.0, false)

	# --- hitmarker ---
	if kill_t > 0.0 or hit_t > 0.0:
		_drew_last = true
		var killed := kill_t > 0.0
		var t := kill_t / 0.28 if killed else hit_t / 0.12
		var col := Color(1.0, 0.15, 0.1, t) if killed else Color(1, 1, 1, t)
		var inner := 7.0 if killed else 6.0
		var outer := (20.0 if killed else 13.0) + (1.0 - t) * 4.0
		var w := 3.0 if killed else 2.0
		for s in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var dir: Vector2 = (s as Vector2).normalized()
			draw_line(c + dir * inner, c + dir * outer, col, w)
