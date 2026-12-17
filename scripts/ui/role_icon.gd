class_name RoleIcon
extends Control

## Ikon animasi ultimate tiap role, digambar prosedural pada grid piksel
## (semua koordinat dibulatkan ke "piksel besar" supaya terlihat pixel art).
## Dipakai sebagai preview di menu Role Selection dan ikon ultimate di HUD.

var role_id: String = "marksman"
var t: float = 0.0
var playing: bool = true
var grid: int = 32          # resolusi pixel art (32x32 "piksel besar")


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_role(id: String) -> void:
	role_id = id
	queue_redraw()


func _process(delta: float) -> void:
	if playing and is_visible_in_tree():
		t += delta
		queue_redraw()


# ---------------------------------------------------------------- helper piksel

func _u() -> float:
	return floorf(minf(size.x, size.y) / grid)


func _origin() -> Vector2:
	var u := _u()
	return ((size - Vector2(grid, grid) * u) * 0.5).floor()


func _px(x: float, y: float, col: Color, w: float = 1.0, h: float = 1.0) -> void:
	var u := _u()
	draw_rect(Rect2(_origin() + Vector2(floorf(x), floorf(y)) * u, Vector2(w, h) * u), col)


func _disc(cx: float, cy: float, r: float, col: Color) -> void:
	for y in range(int(cy - r), int(cy + r) + 1):
		for x in range(int(cx - r), int(cx + r) + 1):
			if Vector2(x + 0.5 - cx, y + 0.5 - cy).length() <= r:
				_px(x, y, col)


func _ring(cx: float, cy: float, r: float, col: Color, thick: float = 1.0) -> void:
	for y in range(int(cy - r - 1), int(cy + r) + 2):
		for x in range(int(cx - r - 1), int(cx + r) + 2):
			var d := Vector2(x + 0.5 - cx, y + 0.5 - cy).length()
			if d <= r and d >= r - thick:
				_px(x, y, col)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.02, 0.02, 0.9))
	match role_id:
		"berserker":
			_draw_berserker()
		"marksman":
			_draw_marksman()
		"tank":
			_draw_tank()
		"mage":
			_draw_mage()


func _draw_berserker() -> void:
	var pulse := 0.5 + 0.5 * sin(t * 5.0)
	_ring(16, 16, 14.0 + pulse, Color(0.8, 0.05, 0.05, 0.8), 1.0)
	_ring(16, 16, 9.0, Color(0.5, 0.0, 0.0, 0.7), 1.0)
	# tetes darah di tengah
	_disc(16, 18, 5.0, Color(0.85, 0.05, 0.05))
	for i in range(4):
		_px(15, 9 + i, Color(0.85, 0.05, 0.05), 2 - (1 if i < 2 else 0), 1)
	_px(14, 16, Color(1, 0.5, 0.45), 2, 2)
	# bola darah tersedot ke tengah dari 6 arah
	for i in range(6):
		var a := TAU * i / 6.0 + t * 0.6
		var k := fmod(t * 0.9 + i * 0.17, 1.0)
		var r := lerpf(14.0, 4.0, k * k)
		_px(16 + cos(a) * r, 16 + sin(a) * r, Color(1.0, 0.25, 0.2), 1, 1)


func _draw_marksman() -> void:
	var k := fmod(t, 2.0)
	var firing := k > 0.8
	var charge := clampf(k / 0.8, 0.0, 1.0)
	var r := 2.0 + charge * 3.0 if not firing else 5.0 + sin(t * 40.0) * 0.6
	if firing:
		var w := 6.0 + floorf(sin(t * 30.0) * 1.5)
		_px(8, 16 - w * 0.5, Color(0.25, 0.7, 1.0, 0.7), 24, w)
		_px(8, 16 - w * 0.25, Color(0.6, 0.95, 1.0), 24, w * 0.5)
		_px(8, 15, Color(1, 1, 1), 24, 2)
		for i in range(5):
			_px(10 + fmod(t * 40.0 + i * 5.0, 22.0), 16 + (w * 0.5 + 1) * (1 if i % 2 == 0 else -1), Color(0.7, 1, 1))
	else:
		for i in range(6):
			var a := TAU * i / 6.0 + t * 3.0
			var d := lerpf(9.0, 3.0, fmod(t * 1.5 + i * 0.16, 1.0))
			_px(7 + cos(a) * d, 16 + sin(a) * d, Color(0.5, 0.9, 1.0))
	_disc(7, 16, r, Color(0.4, 0.85, 1.0))
	_disc(7, 16, r * 0.55, Color(1, 1, 1))


func _draw_tank() -> void:
	var flash := maxf(0.0, 1.0 - fmod(t, 1.2) * 4.0)
	var col := Color(0.35, 0.95, 1.0).lerp(Color(1, 1, 1), flash)
	# perisai heksagon
	var pts := PackedVector2Array()
	for i in range(7):
		var a := TAU * i / 6.0 + PI / 6.0
		pts.append(Vector2(16 + cos(a) * 12.0, 16 + sin(a) * 12.0))
	for i in range(6):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		for s in range(12):
			var p := a.lerp(b, s / 12.0)
			_px(p.x, p.y, col, 2, 2)
	_disc(16, 16, 5.0, Color(0.15, 0.45, 0.55))
	_px(15, 11, col, 2, 10)
	_px(11, 15, col, 10, 2)
	# proyektil datang lalu terpantul
	var k := fmod(t, 1.2) / 1.2
	if k < 0.25:
		_px(lerpf(31.0, 28.0, k / 0.25), 15, Color(1.0, 0.55, 0.15), 2, 2)
	else:
		var b := (k - 0.25) / 0.75
		_px(lerpf(28.0, 31.0, b), lerpf(15.0, 4.0, b), Color(0.5, 1.0, 1.0), 2, 2)
		_px(27, 14, Color(1, 1, 1), 1, 1)


func _draw_mage() -> void:
	var cycle := fmod(t, 2.2)
	var cx := 16.0
	var cy := 25.0
	# lingkaran target
	var blink := int(t * (4.0 + cycle * 4.0)) % 2 == 0
	_ring(cx, cy, 9.0, Color(1.0, 0.15, 0.1, 1.0 if blink else 0.5), 1.0)
	_px(cx - 1, cy - 1, Color(1.0, 0.15, 0.1), 2, 2)
	if cycle < 1.4:
		# nuklir jatuh dengan percepatan
		var k := cycle / 1.4
		var y := lerpf(0.0, cy - 2.0, k * k * k)
		var x := lerpf(cx - 6.0, cx, k * k * k)
		_px(x - 1, y - 3, Color(0.25, 0.22, 0.22), 3, 4)
		_px(x - 1, y + 1, Color(1.0, 0.9, 0.6), 3, 1)
		for i in range(3):
			_px(x - 2 - i, y - 4 - i * 2, Color(1.0, 0.55, 0.1, 0.8 - i * 0.2), 2, 2)
	else:
		var k := (cycle - 1.4) / 0.8
		var r := 2.0 + k * 11.0
		_disc(cx, cy - 2.0, r * (1.0 - k * 0.3), Color(1.0, 0.55, 0.1, 1.0 - k))
		_disc(cx, cy - 2.0, r * 0.5 * (1.0 - k), Color(1.0, 0.95, 0.65))
		_ring(cx, cy, r * 1.3, Color(1.0, 0.8, 0.4, 1.0 - k), 1.0)
