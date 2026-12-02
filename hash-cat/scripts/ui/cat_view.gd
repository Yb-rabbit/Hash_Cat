class_name CatView
extends Control
## 纯几何猫：Polygon2D 圆身 + 双三角耳 + Label 眼睛 + Label 名字。
## 表情只用即时属性切换（顶点/旋转/文字/颜色），不使用 Tween / AnimationPlayer。

const BODY_RADIUS := 66.0

var display_name := "猫"
var body_color := Color(0.95, 0.62, 0.32)
var accent_color := Color(0.55, 0.30, 0.12)
var emotion := "cold"

var _body: Polygon2D
var _ear_l: Polygon2D
var _ear_r: Polygon2D
var _eyes: Label
var _name_label: Label
var _built := false

func setup(p_name: String, p_color: Color, p_accent: Color) -> void:
	display_name = p_name
	body_color = p_color
	accent_color = p_accent
	if _built:
		_apply_colors()
		set_emotion(emotion)

func _ready() -> void:
	custom_minimum_size = Vector2(230, 210)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	_built = true
	set_emotion(emotion)

func _build() -> void:
	var center := Vector2(size.x * 0.5, 104.0)

	_ear_l = Polygon2D.new()
	_ear_l.polygon = PackedVector2Array([Vector2(-30, 22), Vector2(0, -50), Vector2(30, 22)])
	_ear_l.position = center + Vector2(-44, -56)
	_ear_l.color = accent_color
	add_child(_ear_l)

	_ear_r = Polygon2D.new()
	_ear_r.polygon = PackedVector2Array([Vector2(-30, 22), Vector2(0, -50), Vector2(30, 22)])
	_ear_r.position = center + Vector2(44, -56)
	_ear_r.color = accent_color
	add_child(_ear_r)

	_body = Polygon2D.new()
	_body.polygon = _circle_points(center, BODY_RADIUS)
	_body.color = body_color
	add_child(_body)

	_eyes = Label.new()
	_eyes.position = Vector2(0, center.y - 34)
	_eyes.size = Vector2(size.x, 64)
	_eyes.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_eyes.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_eyes.add_theme_font_size_override("font_size", 34)
	_eyes.add_theme_color_override("font_color", Color(0.12, 0.10, 0.10))
	add_child(_eyes)

	_name_label = Label.new()
	_name_label.position = Vector2(0, size.y - 30)
	_name_label.size = Vector2(size.x, 30)
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.add_theme_color_override("font_color", accent_color.lightened(0.5))
	add_child(_name_label)

	_apply_colors()

func _apply_colors() -> void:
	if _body:
		_body.color = body_color
	if _ear_l:
		_ear_l.color = accent_color
		_ear_r.color = accent_color
	if _name_label:
		_name_label.text = display_name
		_name_label.add_theme_color_override("font_color", accent_color.lightened(0.5))

func _circle_points(center: Vector2, radius: float, segments: int = 28) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in segments:
		var a := TAU * float(i) / float(segments)
		pts.append(center + Vector2(cos(a), sin(a)) * radius)
	return pts

## 五种表情：cold / pretend / alert / tsundere / edge
func set_emotion(key: String) -> void:
	emotion = key
	if not _built:
		return
	var left_deg := -24.0
	var right_deg := 24.0
	var eyes := "— —"
	match key:
		"alert":
			left_deg = -10.0
			right_deg = 10.0
			eyes = "● ●"
		"cold":
			left_deg = -28.0
			right_deg = 28.0
			eyes = "— —"
		"pretend":
			left_deg = -18.0
			right_deg = 18.0
			eyes = "◡ ◡"
		"tsundere":
			left_deg = -38.0
			right_deg = 38.0
			eyes = "> <"
		"edge":
			left_deg = 34.0
			right_deg = -34.0
			eyes = "▼ ▼"
		_:
			left_deg = -24.0
			right_deg = 24.0
			eyes = "— —"
	_ear_l.rotation_degrees = left_deg
	_ear_r.rotation_degrees = right_deg
	_eyes.text = eyes
