class_name LanBrowser
extends Control

## Layar "JOIN LAN GAME": daftar ruangan yang ditemukan otomatis di jaringan yang
## sama (satu WiFi / hotspot) + kolom IP manual sebagai cadangan.

signal join_requested(ip: String)
signal back_pressed

var list_box: VBoxContainer
var status: Label
var error_label: Label
var ip_input: LineEdit
var listening: bool = false
var scan_t: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	var v := MPPanels.centered_panel(self, 620, 520)
	var title := MPPanels.label("JOIN LAN GAME", 30, Color(1, 0.4, 0.05))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	status = MPPanels.label("", 13, Color(1, 0.75, 0.55))
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(status)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(560, 220)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	list_box = VBoxContainer.new()
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_box.add_theme_constant_override("separation", 8)
	scroll.add_child(list_box)

	v.add_child(MPPanels.label("Tidak muncul? Ketik IP host (lihat di layar lobby host):", 13, Color(0.9, 0.85, 0.8)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	ip_input = LineEdit.new()
	ip_input.placeholder_text = "contoh: 192.168.1.7"
	ip_input.custom_minimum_size = Vector2(300, 40)
	ip_input.add_theme_font_size_override("font_size", 17)
	ip_input.text_submitted.connect(func(_t: String): _join_manual())
	row.add_child(ip_input)
	var join_ip := MPPanels.button("JOIN IP", 140)
	join_ip.pressed.connect(_join_manual)
	row.add_child(join_ip)

	error_label = MPPanels.label("", 14, Color(1.0, 0.35, 0.3))
	error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(error_label)

	var back := MPPanels.button("BACK", 160)
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back.pressed.connect(func(): back_pressed.emit())
	v.add_child(back)

	Net.rooms_changed.connect(_rebuild)


func open() -> void:
	visible = true
	error_label.text = ""
	listening = Net.start_discovery()
	if listening:
		status.text = "Mencari ruangan di jaringan ini...  (pastikan kamu & host di WiFi / hotspot yang sama)"
	else:
		status.text = "Pencarian otomatis tidak bisa dipakai di komputer ini (port 7778 sedang dipakai). Gunakan IP manual."
	_rebuild()


func close() -> void:
	visible = false
	Net.stop_discovery()


func show_error(msg: String) -> void:
	error_label.text = msg


func set_connecting(ip: String) -> void:
	error_label.text = ""
	status.text = "Menghubungkan ke %s ..." % ip


func _join_manual() -> void:
	var ip := ip_input.text.strip_edges()
	if ip.is_valid_ip_address():
		join_requested.emit(ip)
	else:
		show_error("Format IP tidak valid. Contoh: 192.168.1.7")


func _process(delta: float) -> void:
	if not visible or not listening:
		return
	# animasi titik pada teks status selama mencari
	scan_t += delta
	if Net.rooms.is_empty() and error_label.text == "":
		var dots := ".".repeat(1 + int(scan_t * 2.0) % 3)
		status.text = "Mencari ruangan di jaringan ini" + dots + "  (pastikan satu WiFi / hotspot)"


func _rebuild() -> void:
	if list_box == null:
		return
	for c in list_box.get_children():
		c.queue_free()
	if Net.rooms.is_empty():
		var empty := MPPanels.label("Belum ada ruangan. Minta temanmu menekan HOST LAN GAME.", 14, Color(0.7, 0.6, 0.55))
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		list_box.add_child(empty)
		return
	for ip in Net.rooms:
		var r: Dictionary = Net.rooms[ip]
		var full: bool = int(r["players"]) >= int(r["max"])
		var playing: bool = r.get("in_game", false)
		var b := MPPanels.button("", 540)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var state_txt := "SEDANG BERMAIN" if playing else ("PENUH" if full else "JOIN")
		b.text = "  %s   |   %d/%d pemain   |   %s      [%s]" % [r["name"], int(r["players"]), int(r["max"]), ip, state_txt]
		b.disabled = full or playing
		b.pressed.connect(func(): join_requested.emit(ip))
		list_box.add_child(b)
