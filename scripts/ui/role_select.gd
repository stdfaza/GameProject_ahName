class_name RoleSelect
extends Control

## Halaman pemilihan role sebelum gameplay.
## - 4 kartu: preview animasi ultimate, deskripsi, bar stat (HP/DMG/DEF/SPD),
##   pasif, ultimate, kelebihan & kelemahan.
## - Hover: kartu membesar & bingkai menyala. Pilih: klik kartu atau tombol 1-4
##   (panah kiri/kanan juga bisa). Kartu terpilih berdenyut dengan warna role.
## - CONFIRM / ENTER: animasi kartu terpilih melonjak, kartu lain memudar,
##   layar memudar gelap, lalu sinyal confirmed(role_id) dikirim ke main.gd.
## - ESC / BACK: kembali ke menu nama.

signal confirmed(role_id: String)
signal back_pressed

const CARD_W: float = 282.0
const CARD_H: float = 520.0

var selected: String = RoleDB.DEFAULT_ROLE
var confirm_prefix: String = "CONFIRM & START:  "     # "CONFIRM ROLE:  " saat dari lobby
var hovered: String = ""
var cards: Dictionary = {}          # id -> PanelContainer
var card_styles: Dictionary = {}    # id -> StyleBoxFlat
var confirm_btn: Button
var fade: ColorRect
var locked: bool = false
var pulse_t: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.04, 0.015, 0.01, 0.94)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 20
	root.offset_right = -20
	root.offset_top = 16
	root.offset_bottom = -16
	root.add_theme_constant_override("separation", 10)
	root.alignment = BoxContainer.ALIGNMENT_CENTER
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var title := _label("CHOOSE YOUR ROLE", 34, Color(1, 0.4, 0.05))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(title)
	var sub := _label("Klik kartu atau tekan 1-4.  ENTER = mulai,  ESC = kembali.  Ultimate: tombol Q", 13, Color(1, 0.75, 0.55))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(sub)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(row)
	for i in range(RoleDB.ORDER.size()):
		var id: String = RoleDB.ORDER[i]
		row.add_child(_build_card(id, i + 1))

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 18)
	root.add_child(buttons)
	var back := Button.new()
	back.text = "BACK"
	back.custom_minimum_size = Vector2(130, 44)
	back.add_theme_font_size_override("font_size", 17)
	back.pressed.connect(_on_back)
	buttons.add_child(back)
	confirm_btn = Button.new()
	confirm_btn.custom_minimum_size = Vector2(360, 44)
	confirm_btn.add_theme_font_size_override("font_size", 19)
	confirm_btn.pressed.connect(_confirm)
	buttons.add_child(confirm_btn)

	fade = ColorRect.new()
	fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade.color = Color(0, 0, 0, 0)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fade)
	_refresh()


func _on_back() -> void:
	if not locked:
		back_pressed.emit()


func open(current_role: String) -> void:
	if RoleDB.is_valid(current_role):
		selected = current_role
	locked = false
	visible = true
	fade.color.a = 0.0
	modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 1.0, 0.25)
	# kartu masuk satu per satu dari bawah
	var i := 0
	for id in RoleDB.ORDER:
		var c: Control = cards[id]
		c.modulate.a = 0.0
		c.scale = Vector2.ONE
		var ct := create_tween()
		ct.tween_interval(0.05 + i * 0.07)
		ct.tween_property(c, "modulate:a", 1.0, 0.2)
		i += 1
	_refresh()


func _label(text: String, fsize: int, col: Color, wrap_text: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", fsize)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if wrap_text:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = CARD_W - 28.0
	return l


func _build_card(id: String, number: int) -> PanelContainer:
	var r := RoleDB.get_role(id)
	var col: Color = r["color"]
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(CARD_W, CARD_H)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.pivot_offset = Vector2(CARD_W, CARD_H) * 0.5
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.09, 0.04, 0.03, 0.96)
	st.set_border_width_all(2)
	st.border_color = col.darkened(0.55)
	st.set_corner_radius_all(4)
	st.content_margin_left = 12
	st.content_margin_right = 12
	st.content_margin_top = 10
	st.content_margin_bottom = 10
	st.shadow_color = Color(col.r, col.g, col.b, 0.0)
	st.shadow_size = 14
	card.add_theme_stylebox_override("panel", st)
	card_styles[id] = st

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(v)

	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(head)
	var name_l := _label(r["name"], 22, col)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_l)
	head.add_child(_label("[%d]" % number, 15, Color(0.7, 0.6, 0.55)))

	v.add_child(_label(r["tag"], 12, Color(1, 0.8, 0.6)))

	var icon := RoleIcon.new()
	icon.custom_minimum_size = Vector2(CARD_W - 24.0, 118)
	icon.set_role(id)
	v.add_child(icon)

	v.add_child(_label(r["desc"], 12, Color(0.9, 0.85, 0.8), true))

	var bars := StatBars.new()
	bars.custom_minimum_size = Vector2(CARD_W - 24.0, 66)
	bars.setup(r["bars"], col)
	v.add_child(bars)

	v.add_child(_label("PASIF: " + String(r["passive"]), 11, Color(1, 0.9, 0.6), true))
	v.add_child(_label("ULT [Q]: " + String(r["ult_name"]), 15, col))
	v.add_child(_label(r["ult_desc"], 11, Color(0.85, 0.85, 0.85), true))
	v.add_child(_label("+ " + String(r["strength"]), 11, Color(0.5, 1.0, 0.55), true))
	v.add_child(_label("- " + String(r["weakness"]), 11, Color(1.0, 0.45, 0.4), true))

	card.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_select(id)
			if ev.double_click:
				_confirm()
	)
	card.mouse_entered.connect(func(): _hover(id, true))
	card.mouse_exited.connect(func(): _hover(id, false))
	cards[id] = card
	return card


func _hover(id: String, on: bool) -> void:
	if locked:
		return
	hovered = id if on else ("" if hovered == id else hovered)
	var c: Control = cards[id]
	var tw := create_tween()
	var target := 1.05 if on else (1.03 if id == selected else 1.0)
	tw.tween_property(c, "scale", Vector2.ONE * target, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_refresh()


func _select(id: String) -> void:
	if locked or not RoleDB.is_valid(id):
		return
	var changed := id != selected
	selected = id
	if changed:
		var c: Control = cards[id]
		c.scale = Vector2.ONE * 1.1
		var tw := create_tween()
		tw.tween_property(c, "scale", Vector2.ONE * 1.03, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		for other in RoleDB.ORDER:
			if other != id and other != hovered:
				var oc: Control = cards[other]
				create_tween().tween_property(oc, "scale", Vector2.ONE, 0.12)
	_refresh()


func _refresh() -> void:
	if confirm_btn == null:
		return
	var r := RoleDB.get_role(selected)
	confirm_btn.text = confirm_prefix + String(r["name"])
	for id in RoleDB.ORDER:
		var st: StyleBoxFlat = card_styles[id]
		var col: Color = RoleDB.get_role(id)["color"]
		if id == selected:
			st.set_border_width_all(4)
			st.border_color = col
			st.bg_color = Color(0.13, 0.05, 0.04, 0.98)
		elif id == hovered:
			st.set_border_width_all(3)
			st.border_color = col.darkened(0.15)
			st.bg_color = Color(0.11, 0.05, 0.04, 0.97)
		else:
			st.set_border_width_all(2)
			st.border_color = col.darkened(0.55)
			st.bg_color = Color(0.09, 0.04, 0.03, 0.96)
			st.shadow_color.a = 0.0


func _process(delta: float) -> void:
	if not visible:
		return
	pulse_t += delta
	# glow berdenyut pada kartu terpilih
	var st: StyleBoxFlat = card_styles.get(selected)
	if st:
		var col: Color = RoleDB.get_role(selected)["color"]
		st.shadow_color = Color(col.r, col.g, col.b, 0.25 + 0.2 * sin(pulse_t * 4.0))


func _unhandled_input(event: InputEvent) -> void:
	if not visible or locked:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var idx := RoleDB.ORDER.find(selected)
		match event.keycode:
			KEY_1, KEY_2, KEY_3, KEY_4:
				_select(RoleDB.ORDER[event.keycode - KEY_1])
			KEY_LEFT, KEY_A:
				_select(RoleDB.ORDER[(idx + 3) % 4])
			KEY_RIGHT, KEY_D:
				_select(RoleDB.ORDER[(idx + 1) % 4])
			KEY_ENTER, KEY_KP_ENTER:
				_confirm()
			KEY_ESCAPE:
				_on_back()
			_:
				return
		get_viewport().set_input_as_handled()


func _confirm() -> void:
	if locked:
		return
	locked = true
	var chosen := selected
	var c: Control = cards[chosen]
	var tw := create_tween().set_parallel(true)
	tw.tween_property(c, "scale", Vector2.ONE * 1.12, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	for id in RoleDB.ORDER:
		if id != chosen:
			tw.tween_property(cards[id], "modulate:a", 0.15, 0.2)
	var seq := create_tween()
	seq.tween_interval(0.35)
	seq.tween_property(fade, "color:a", 1.0, 0.3)
	seq.tween_callback(func():
		visible = false
		for id in RoleDB.ORDER:
			cards[id].modulate.a = 1.0
			cards[id].scale = Vector2.ONE
		confirmed.emit(chosen)
	)


# =====================================================================

class StatBars:
	extends Control
	## Empat baris stat bergaya pixel: label + 5 kotak.
	var values: Dictionary = {}
	var color: Color = Color.WHITE

	func setup(p_values: Dictionary, p_color: Color) -> void:
		values = p_values
		color = p_color
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var font := ThemeDB.fallback_font
		var y := 0.0
		for key in ["HP", "DMG", "DEF", "SPD"]:
			var v: int = int(values.get(key, 0))
			draw_string(font, Vector2(0, y + 12), key, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.85, 0.8, 0.75))
			for i in range(5):
				var r := Rect2(Vector2(44 + i * 34, y + 2), Vector2(30, 11))
				draw_rect(r, color if i < v else Color(0.2, 0.12, 0.1))
				if i < v:
					draw_rect(Rect2(r.position, Vector2(r.size.x, 2)), color.lightened(0.45))
			y += 16.0
