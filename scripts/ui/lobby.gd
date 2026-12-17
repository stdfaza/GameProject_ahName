class_name Lobby
extends Control

## Ruang tunggu sebelum co-op dimulai.
## - Daftar pemain (maks 4): nama, role (warna role), HOST / YOU, status READY.
## - Host melihat IP-nya untuk dibagikan, tombol START aktif saat semua siap.
## - Klien: tombol READY. Semua: CHANGE ROLE dan LEAVE.

signal change_role_pressed
signal leave_pressed

var title: Label
var info: Label
var rows: VBoxContainer
var start_btn: Button
var ready_btn: Button
var status: Label
var my_ready: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	var v := MPPanels.centered_panel(self, 640, 540)
	title = MPPanels.label("LOBBY", 30, Color(1, 0.4, 0.05))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	info = MPPanels.label("", 13, Color(1, 0.8, 0.6))
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(info)

	rows = VBoxContainer.new()
	rows.add_theme_constant_override("separation", 8)
	rows.custom_minimum_size = Vector2(580, 230)
	v.add_child(rows)

	status = MPPanels.label("", 14, Color(1, 0.85, 0.4))
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(status)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	v.add_child(buttons)
	var leave := MPPanels.button("LEAVE", 130)
	leave.pressed.connect(func(): leave_pressed.emit())
	buttons.add_child(leave)
	var role_btn := MPPanels.button("CHANGE ROLE", 170)
	role_btn.pressed.connect(func(): change_role_pressed.emit())
	buttons.add_child(role_btn)
	ready_btn = MPPanels.button("READY", 160)
	ready_btn.pressed.connect(_toggle_ready)
	buttons.add_child(ready_btn)
	start_btn = MPPanels.button("START GAME", 180)
	start_btn.pressed.connect(func(): Net.host_start_game())
	buttons.add_child(start_btn)

	Net.lobby_changed.connect(refresh)


func open() -> void:
	visible = true
	my_ready = Net.players.get(Net.my_id(), {}).get("ready", false)
	refresh()


func _toggle_ready() -> void:
	my_ready = not my_ready
	Net.set_ready(my_ready)
	refresh()


func refresh() -> void:
	if rows == null or not Net.active:
		return
	var host := Net.is_host()
	title.text = "LOBBY  |  " + Net.room_name
	if host:
		var ips := Net.local_ips()
		var ip_txt := ", ".join(PackedStringArray(ips)) if not ips.is_empty() else "(tidak ada jaringan lokal terdeteksi)"
		info.text = "IP kamu: %s   (port %d)\nTeman di WiFi / hotspot yang sama akan melihat ruangan ini otomatis di menu JOIN." % [ip_txt, Net.PORT]
	else:
		info.text = "Terhubung. Tekan READY kalau sudah siap, host yang memulai permainan."

	for c in rows.get_children():
		c.queue_free()
	for id in Net.sorted_ids():
		var p: Dictionary = Net.players[id]
		var r := RoleDB.get_role(String(p["role"]))
		var row := PanelContainer.new()
		var st := StyleBoxFlat.new()
		st.bg_color = Color(0.13, 0.05, 0.04)
		st.border_color = r["color"]
		st.border_width_left = 5
		st.content_margin_left = 12
		st.content_margin_right = 12
		st.content_margin_top = 6
		st.content_margin_bottom = 6
		row.add_theme_stylebox_override("panel", st)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 14)
		row.add_child(h)
		var icon := RoleIcon.new()
		icon.custom_minimum_size = Vector2(40, 40)
		icon.set_role(String(p["role"]))
		h.add_child(icon)
		var tags := ""
		if id == 1:
			tags += "  [HOST]"
		if id == Net.my_id():
			tags += "  [YOU]"
		var name_l := MPPanels.label(String(p["name"]) + tags, 18, Color(1, 0.95, 0.9))
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(name_l)
		h.add_child(MPPanels.label(String(r["name"]), 16, r["color"]))
		var ready_flag: bool = p["ready"] or id == 1
		h.add_child(MPPanels.label("READY" if ready_flag else "NOT READY", 15,
			Color(0.5, 1.0, 0.55) if ready_flag else Color(1.0, 0.45, 0.4)))
		rows.add_child(row)
	for i in range(Net.MAX_PLAYERS - Net.players.size()):
		var empty := MPPanels.label("   menunggu pemain...", 14, Color(0.5, 0.4, 0.35))
		rows.add_child(empty)

	start_btn.visible = host
	ready_btn.visible = not host
	ready_btn.text = "CANCEL READY" if my_ready else "READY"
	start_btn.disabled = not Net.all_ready()
	if host:
		status.text = "Menunggu semua pemain READY..." if not Net.all_ready() else "Semua siap. Tekan START GAME! (bisa juga main sendirian)"
	else:
		status.text = "Menunggu host memulai..." if my_ready else "Tekan READY kalau sudah siap."
