class_name KTIcons
extends Control
## Small original vector icon set (one stroke language) drawn with CanvasItem primitives.
## Used across buttons, chips, cards and prompts so the UI has no emoji/external icon pack.

@export var icon: String = "paw":
	set(v):
		icon = v
		queue_redraw()
@export var color: Color = Color("#3B2A26"):
	set(v):
		color = v
		queue_redraw()
@export var icon_size: float = 24.0:
	set(v):
		icon_size = v
		custom_minimum_size = Vector2(v, v)
		queue_redraw()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(icon_size, icon_size)
	queue_redraw()

func setup(p_icon: String, p_size: float = 24.0, p_color: Color = Color("#3B2A26")) -> KTIcons:
	icon = p_icon
	icon_size = p_size
	color = p_color
	custom_minimum_size = Vector2(p_size, p_size)
	return self

func _s() -> float:
	return minf(size.x, size.y) if size.x > 0.0 and size.y > 0.0 else icon_size

func _ep(c: Vector2, rx: float, ry: float, n: int = 22) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func _poly(pts: Array, col: Color = color) -> void:
	draw_colored_polygon(PackedVector2Array(pts), col)

func _rr(r: Rect2, rad: float, col: Color, filled: bool = true, width: float = 2.0) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col if filled else Color(0, 0, 0, 0)
	sb.border_color = col
	sb.set_border_width_all(0 if filled else int(ceil(width * 1.4)))
	sb.set_corner_radius_all(int(rad))
	draw_style_box(sb, r)

func _draw() -> void:
	var s := _s()
	var c := size * 0.5
	if s <= 0.0:
		return
	var k := s / 24.0
	draw_set_transform(c, 0.0, Vector2(k, k))
	match icon:
		"paw":
			_poly(_ep(Vector2(-4.6, 0.2), 2.1, 2.7))
			_poly(_ep(Vector2(-0.6, -3.2), 1.8, 2.3))
			_poly(_ep(Vector2(3.6, -1.9), 1.8, 2.3))
			_poly(_ep(Vector2(6.9, 1.1), 1.7, 2.2))
			_poly(_ep(Vector2(2.6, 5.9), 6.0, 4.4))
		"coin":
			_poly(_ep(Vector2.ZERO, 10.5, 10.5))
			draw_arc(Vector2.ZERO, 8.2, 0, TAU, 28, Color(1, 1, 1, 0.65), 1.5)
			_poly(_ep(Vector2(-2.6, 0.6), 1.3, 1.7), Color(1, 1, 1, 0.9))
			_poly(_ep(Vector2(0.2, -2.0), 1.2, 1.5), Color(1, 1, 1, 0.9))
			_poly(_ep(Vector2(3.0, -0.9), 1.2, 1.5), Color(1, 1, 1, 0.9))
			_poly(_ep(Vector2(1.5, 3.2), 3.4, 2.6), Color(1, 1, 1, 0.9))
		"heart":
			var pts := PackedVector2Array()
			for i in 30:
				var t := TAU * float(i) / 30.0
				var x := 16.0 * pow(sin(t), 3.0)
				var y := -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))
				pts.append(Vector2(x * 0.58, y * 0.58))
			_poly(Array(pts))
		"door":
			_rr(Rect2(-7.0, -10.0, 14.0, 20.0), 3.0, color)
			_rr(Rect2(-4.8, -7.4, 9.6, 15.2), 2.0, Color(1, 1, 1, 0.28))
			draw_circle(Vector2(3.6, 0), 1.5, Color(1, 1, 1, 0.92))
			draw_circle(Vector2(0, 1.0), 2.4, Color(1, 1, 1, 0.72))
		"music":
			_poly(_ep(Vector2(-4.2, 6.0), 4.4, 3.4))
			_poly(_ep(Vector2(5.8, 4.0), 4.4, 3.4))
			_rr(Rect2(-1.4, -10.0, 2.8, 16.2), 1.2, color)
			_rr(Rect2(3.4, -10.0, 2.8, 14.4), 1.2, color)
			_poly([Vector2(-1.2, -10), Vector2(8.0, -7.2), Vector2(8.0, -3.6), Vector2(-1.2, -6.4)])
		"camera":
			_rr(Rect2(-10.0, -7.0, 20.0, 14.5), 3.4, color)
			_poly([Vector2(-4.6, -7.0), Vector2(-2.8, -10.2), Vector2(2.8, -10.2), Vector2(4.6, -7.0)])
			draw_circle(Vector2(0, 0.4), 4.4, Color(1, 1, 1, 0.9))
			draw_circle(Vector2(0, 0.4), 2.5, color)
			draw_circle(Vector2(7.0, -4.0), 1.2, Color(1, 1, 1, 0.85))
		"controller", "gamepad":
			_rr(Rect2(-10.5, -6.2, 21.0, 10.4), 5.2, color)
			_poly(_ep(Vector2(-8.0, 4.4), 4.2, 4.6), color)
			_poly(_ep(Vector2(8.0, 4.4), 4.2, 4.6), color)
			draw_line(Vector2(-6.2, 0.2), Vector2(-2.2, 0.2), Color(1, 1, 1, 0.9), 1.8)
			draw_line(Vector2(-4.2, -1.8), Vector2(-4.2, 2.2), Color(1, 1, 1, 0.9), 1.8)
			draw_circle(Vector2(4.2, -0.8), 1.4, Color(1, 1, 1, 0.9))
			draw_circle(Vector2(6.8, 1.6), 1.4, Color(1, 1, 1, 0.9))
		"cat":
			_poly([Vector2(-9.5, -2.0), Vector2(-10.2, -10.4), Vector2(-3.4, -6.6)])
			_poly([Vector2(9.5, -2.0), Vector2(10.2, -10.4), Vector2(3.4, -6.6)])
			_poly(_ep(Vector2(0, 1.2), 9.4, 8.2))
			_poly(_ep(Vector2(-3.4, 0.4), 1.3, 1.7), Color(1, 1, 1, 0.92))
			_poly(_ep(Vector2(3.4, 0.4), 1.3, 1.7), Color(1, 1, 1, 0.92))
			_poly(_ep(Vector2(0, 3.6), 1.5, 1.1), Color(1, 1, 1, 0.9))
		"hanger":
			draw_arc(Vector2(0, -7.6), 2.6, PI * 0.1, PI * 1.3, 12, color, 2.2)
			draw_line(Vector2(-0.2, -5.2), Vector2(-0.2, -2.4), color, 2.2)
			draw_polyline(PackedVector2Array([Vector2(-0.2, -2.4), Vector2(-10.2, 4.4), Vector2(-9.2, 6.0), Vector2(9.2, 6.0), Vector2(10.2, 4.4), Vector2(-0.2, -2.4)]), color, 2.2, true)
		"settings":
			for i in 8:
				var a := TAU * float(i) / 8.0
				draw_line(Vector2(cos(a), sin(a)) * 8.0, Vector2(cos(a), sin(a)) * 11.2, color, 3.0)
			draw_circle(Vector2.ZERO, 7.6, color)
			draw_circle(Vector2.ZERO, 3.3, Color(1, 1, 1, 0.84))
		"play":
			_poly([Vector2(-6.0, -9.5), Vector2(9.2, 0.0), Vector2(-6.0, 9.5)])
		"chase":
			_poly([Vector2(0.5, -11), Vector2(6.8, -2.4), Vector2(4.4, -1.6), Vector2(8.8, 5.2), Vector2(3.4, 11), Vector2(-4.6, 10.4), Vector2(-8.6, 4.6), Vector2(-5.2, 4.0), Vector2(-7.4, -1.4), Vector2(-2.8, -3.0), Vector2(-4.0, -7.2)])
			_poly(_ep(Vector2(0.4, 5.4), 3.0, 3.8), Color(1, 1, 1, 0.6))
		"back", "arrow_left":
			draw_polyline(PackedVector2Array([Vector2(4.5, -9.0), Vector2(-4.5, 0.0), Vector2(4.5, 9.0)]), color, 2.8, true)
		"arrow_right":
			draw_polyline(PackedVector2Array([Vector2(-4.5, -9.0), Vector2(4.5, 0.0), Vector2(-4.5, 9.0)]), color, 2.8, true)
		"check":
			draw_polyline(PackedVector2Array([Vector2(-8.5, 0.5), Vector2(-2.6, 6.4), Vector2(9.0, -6.2)]), color, 3.2, true)
		"close":
			draw_line(Vector2(-7.5, -7.5), Vector2(7.5, 7.5), color, 2.8)
			draw_line(Vector2(7.5, -7.5), Vector2(-7.5, 7.5), color, 2.8)
		"lock":
			draw_arc(Vector2(0, -2.8), 5.2, PI, TAU, 18, color, 2.6)
			_rr(Rect2(-8.0, -2.2, 16.0, 12.2), 3.2, color)
			draw_circle(Vector2(0, 3.4), 1.7, Color(1, 1, 1, 0.9))
		"star":
			var pts2 := PackedVector2Array()
			for i in 10:
				var a2 := -PI * 0.5 + TAU * float(i) / 10.0
				var r := 10.4 if i % 2 == 0 else 4.8
				pts2.append(Vector2(cos(a2), sin(a2)) * r)
			_poly(Array(pts2))
		"sparkle":
			_poly([Vector2(0, -11), Vector2(2.8, -2.8), Vector2(11, 0), Vector2(2.8, 2.8), Vector2(0, 11), Vector2(-2.8, 2.8), Vector2(-11, 0), Vector2(-2.8, -2.8)])
			_poly([Vector2(8.0, -9.4), Vector2(9.4, -7.4), Vector2(7.4, -6.0), Vector2(6.0, -8.0)], color)
		"fish":
			_poly(_ep(Vector2(-1.8, 0), 8.0, 5.2))
			_poly([Vector2(5.0, 0), Vector2(11.0, -5.8), Vector2(9.6, 0), Vector2(11.0, 5.8)])
			draw_circle(Vector2(-4.4, -1.2), 1.25, Color(1, 1, 1, 0.9))
		"biscuit", "cookie":
			_poly(_ep(Vector2.ZERO, 9.6, 9.6))
			for p in [Vector2(-4.2, -3.2), Vector2(3.4, -4.4), Vector2(0.4, 2.2), Vector2(5.0, 2.8), Vector2(-4.0, 4.4)]:
				draw_circle(p, 1.5, Color(1, 1, 1, 0.55))
		"kiwi":
			_poly(_ep(Vector2.ZERO, 10.2, 10.2))
			_poly(_ep(Vector2.ZERO, 8.2, 8.2), Color(1, 1, 1, 0.78))
			_poly(_ep(Vector2.ZERO, 2.8, 2.8), Color(0.75, 0.86, 0.48, 0.95))
			for i in 10:
				var a3 := TAU * float(i) / 10.0
				draw_circle(Vector2(cos(a3), sin(a3)) * 5.6, 0.75, color)
		"honey":
			_poly([Vector2(-8.0, -1.6), Vector2(0.6, -8.2), Vector2(8.2, -1.6), Vector2(8.2, 6.6), Vector2(-8.0, 6.6)])
			draw_arc(Vector2(-7.6, -1.2), 4.2, 0, TAU, 16, color, 2.2)
			draw_arc(Vector2(7.8, -1.2), 4.2, 0, TAU, 16, color, 2.2)
			draw_circle(Vector2(-2.6, 1.4), 1.2, Color(1, 1, 1, 0.48))
		"boba":
			draw_polyline(PackedVector2Array([Vector2(-7.2, -4.0), Vector2(-5.8, 10.0), Vector2(5.8, 10.0), Vector2(7.2, -4.0)]), color, 2.4, true)
			draw_line(Vector2(-8.2, -4.2), Vector2(8.2, -4.2), color, 2.6)
			draw_line(Vector2(2.2, -4.0), Vector2(5.2, -11.0), color, 2.6)
			for p in [Vector2(-3.4, 6.6), Vector2(0.2, 7.2), Vector2(3.6, 6.2), Vector2(-1.6, 3.4)]:
				draw_circle(p, 1.8, color)
		"platter":
			_poly(_ep(Vector2(0, 2.6), 10.6, 5.2))
			draw_arc(Vector2(0, 2.2), 11.0, 0, TAU, 30, color, 1.8)
			draw_circle(Vector2(-3.4, -3.0), 2.8, color)
			draw_circle(Vector2(2.4, -4.0), 2.4, color)
			draw_circle(Vector2(5.6, 0.2), 2.2, color)
		"treat":
			_poly(_ep(Vector2(0, 1.0), 8.6, 8.6))
			draw_circle(Vector2(-3.0, -2.0), 1.5, Color(1, 1, 1, 0.6))
			draw_circle(Vector2(3.2, 1.6), 1.5, Color(1, 1, 1, 0.6))
			draw_circle(Vector2(-1.4, 4.4), 1.3, Color(1, 1, 1, 0.6))
		"sound", "speaker":
			_poly([Vector2(-9.4, -3.4), Vector2(-4.6, -3.4), Vector2(1.4, -9.2), Vector2(1.4, 9.2), Vector2(-4.6, 3.4), Vector2(-9.4, 3.4)])
			draw_arc(Vector2(2.4, 0), 5.4, -0.8, 0.8, 12, color, 2.2)
			draw_arc(Vector2(2.4, 0), 8.6, -0.8, 0.8, 12, color, 2.2)
		"globe":
			draw_arc(Vector2.ZERO, 9.6, 0, TAU, 30, color, 2.2)
			draw_arc(Vector2.ZERO, 9.6, 0, TAU, 20, color, 1.4)
			draw_line(Vector2(-9.6, 0), Vector2(9.6, 0), color, 2.0)
			draw_arc(Vector2(0, 0), 4.4, 0, TAU, 20, color, 2.0)
		"eye":
			_poly(_ep(Vector2.ZERO, 10.6, 6.4))
			draw_circle(Vector2.ZERO, 4.0, Color(1, 1, 1, 0.9))
			draw_circle(Vector2.ZERO, 2.2, color)
		"pause":
			_rr(Rect2(-7.4, -9.2, 5.2, 18.4), 2.0, color)
			_rr(Rect2(2.2, -9.2, 5.2, 18.4), 2.0, color)
		"home":
			_poly([Vector2(0, -10.4), Vector2(10.6, -0.8), Vector2(7.2, -0.8), Vector2(7.2, 9.8), Vector2(1.8, 9.8), Vector2(1.8, 3.4), Vector2(-1.8, 3.4), Vector2(-1.8, 9.8), Vector2(-7.2, 9.8), Vector2(-7.2, -0.8), Vector2(-10.6, -0.8)])
		"clock":
			draw_arc(Vector2.ZERO, 9.6, 0, TAU, 30, color, 2.4)
			draw_line(Vector2.ZERO, Vector2(0, -5.8), color, 2.4)
			draw_line(Vector2.ZERO, Vector2(4.2, 2.2), color, 2.4)
		"check_circle":
			draw_circle(Vector2.ZERO, 10.2, color)
			draw_polyline(PackedVector2Array([Vector2(-4.8, 0.2), Vector2(-1.4, 3.8), Vector2(5.2, -3.6)]), Color(1, 1, 1, 0.94), 2.6, true)
		_:
			_poly(_ep(Vector2.ZERO, 7.5, 7.5))
