class_name CatWatch
extends Control
## 主页角落里那只猫：**纯几何剪影**，头身分离 —— 身子不动，头绕颈点自己转。
##
## 为什么不用 Tween / AnimationPlayer（跟 CatView 同一条约定）：
## 这只猫整帧都在动（呼吸 / 尾巴 / 眨眼 / 看鼠标），全部走一个 `_draw()` + `_phase`，
## 没有一堆动画轨道要维护，也不会出现"场景被释放了动画还在跑"那种问题。
##
## 它**不吃点击**（mouse_filter = IGNORE）：猫画在菜单旁边，绝不能挡住「开始游戏」。
## 位置只由 anchor_mode / margin / draw_size 三个 @export 决定 —— 想挪地方改数就行，
## 不用动 TerminalBoot 的节点结构（`Body` 的 VBox 一个字都不碰，那一整套自检才稳）。
##
## ⚠️ PanelContainer（`Center/Window`）会把这个 Control 拉满整窗，这是**故意**的：
## 猫自己按 cat_rect() 在角落那小块里画，窗体结构保持原样。

# ---------------------------------------------------------------- 外观

@export_group("外观")
## 剪影本体：必须比窗体（TermWindow ≈ #0d1117）亮一档，不然只剩描边、成了线稿
@export var body_color := Color("161d26")
## 轮廓线：剪影靠它跟深背景分开（纯黑剪影会糊成一团）
@export var rim_color := Color("2d333b")
## 眼睛 / 轮廓高光（终端绿）
@export var eye_color := Color("7ee787")
## 胡须（三根细线）：嫌乱就关
@export var whiskers := true
## 剪影整体透明度
@export_range(0.0, 1.0, 0.01) var silhouette_alpha := 1.0

@export_group("位置")
## 贴哪一角：0 左上 / 1 右上 / 2 左中 / 3 右下 / 4 正中
@export_enum("左上", "右上", "左中", "右下", "正中") var anchor_mode := 3
## 离那两条边的距离（px）
@export var margin := Vector2(26, 18)
## 猫占的方框（px）：剪影全部画在这块里，绝不越界
@export var draw_size := Vector2(232, 268)

@export_group("动作")
## 跟着鼠标看：头最多偏多少度
@export var head_follow_deg := 26.0
## 头转的快慢（越大越跟手）
@export var head_speed := 7.0
## 跟不跟鼠标（关掉 = 头恒为正面，自检 / 抓图想稳住画面时用）
@export var follow_mouse := true
## 鼠标停在菜单第 1 / 2 / 3 行时的歪头角度（度）
@export var tilt_by_row := PackedFloat32Array([8.0, -6.0, 13.0])
## 呼吸幅度（px，背脊上下）与周期（秒）
@export var breathe_amp := 2.2
@export var breathe_period := 3.6
## 尾巴尖摆幅（度）
@export var tail_wag_deg := 7.0
## 眨眼间隔（秒，0 = 不眨）与闭眼时长（秒）
@export var blink_every := 4.5
@export var blink_time := 0.13

# ---------------------------------------------------------------- 状态

## 头当前偏角 / 目标偏角（度，0 = 朝正前方）
var _head_deg := 0.0
var _head_want := 0.0
## 歪头当前 / 目标（度）—— 鼠标压在某一行菜单上时才歪
var _tilt_deg := 0.0
var _tilt_want := 0.0
## 鼠标停在菜单第几行（-1 = 没停在任何一行）
var _hover_row := -1
## 呼吸相位（秒）
var _phase := 0.0
## 眨眼计时：还剩多少秒眯着眼 / 距离下一次眨还有多久
var _blink_left := 0.0
var _blink_next := 0.0
## 猫露不露面（开场打字时收着，菜单淡入时才出来）
var _shown := false


func _ready() -> void:
	custom_minimum_size = Vector2.ZERO
	mouse_filter = Control.MOUSE_FILTER_IGNORE      # 绝不挡菜单
	_blink_next = blink_every
	queue_redraw()


func _process(delta: float) -> void:
	_phase += delta
	_tick_mouse()
	# 头 / 歪头各自往目标追（指数平滑，帧率无关）
	var k := 1.0 - exp(-maxf(head_speed, 0.01) * delta)
	_head_deg = lerpf(_head_deg, _head_want, k)
	_tilt_deg = lerpf(_tilt_deg, _tilt_want, k)
	_tick_blink(delta)
	queue_redraw()


## 眨眼只改一个数：眼睛那条缝的长度。
func _tick_blink(delta: float) -> void:
	if blink_every <= 0.0:
		return
	if _blink_left > 0.0:
		_blink_left = maxf(0.0, _blink_left - delta)
		return
	_blink_next -= delta
	if _blink_next <= 0.0:
		_blink_left = maxf(blink_time, 0.02)
		_blink_next = blink_every


## 鼠标在窗口里 → 头跟着看；鼠标跑出窗口 → 回正。
func _tick_mouse() -> void:
	if not _shown or not follow_mouse or head_follow_deg <= 0.0:
		_head_want = 0.0
		return
	var mp := get_local_mouse_position()
	if mp.x < 0.0 or mp.y < 0.0 or mp.x > size.x or mp.y > size.y:
		_head_want = 0.0
		return
	_head_want = head_deg_for_point(mp)

# ---------------------------------------------------------------- 对外接口

## 猫露面 / 收起来：开场打字时收着，菜单淡入时再出来（别抢戏）。
func set_cat_visible(show_it: bool) -> void:
	if _shown == show_it:
		return
	_shown = show_it
	set_process(show_it)                  # 收起来就别算了
	if not show_it:
		_head_deg = 0.0
		_head_want = 0.0
		_tilt_deg = 0.0
		_tilt_want = 0.0
	queue_redraw()


func is_cat_shown() -> bool:
	return _shown


## 鼠标停在哪一行菜单（-1 = 没停在任何一行）：三行给三个不同的歪头角度。
func set_hover_row(row: int) -> void:
	_hover_row = row
	_tilt_want = tilt_for_row(row)


func hover_row() -> int:
	return _hover_row


## 某一行对应的歪头角度（测试直接断言这个）。
func tilt_for_row(row: int) -> float:
	if row < 0 or row >= tilt_by_row.size():
		return 0.0
	return float(tilt_by_row[row])


## 给一个鼠标位置（猫的本地坐标），算出头该偏多少度。
## 0 = 正前方（朝左，猫坐在右下角、脸朝屏幕里）；正数 = 往屏幕右上方转。
func head_deg_for_point(p: Vector2) -> float:
	var r := cat_rect()
	if r.size.x <= 1.0 or r.size.y <= 1.0:
		return 0.0
	# 换到"画布空间"（draw_size）再看方向：缩放不改角度，但猫被压小时也不歪
	var k := Vector2(maxf(draw_size.x, 1.0) / r.size.x, maxf(draw_size.y, 1.0) / r.size.y)
	var local := (p - r.position) * k
	var neck := _pt(112.0, 180.0)
	var dir := local - neck
	if dir.length() < 1.0:
		return 0.0
	# 基准朝向 = 正左（角度 PI）；偏离量夹在 ±head_follow_deg
	var delta := wrapf(dir.angle() - PI, -PI, PI)
	return clampf(rad_to_deg(delta), -head_follow_deg, head_follow_deg)


## 头现在的偏角（度）
func head_deg() -> float:
	return _head_deg


## 歪头现在的角度（度）
func tilt_deg_now() -> float:
	return _tilt_deg


## 猫占的方框（本地坐标）。窗口太小时自动夹回可见区 —— 绝不画到窗体外。
func cat_rect() -> Rect2:
	var want := Vector2(maxf(draw_size.x, 1.0), maxf(draw_size.y, 1.0))
	var room := Vector2(maxf(size.x, 0.0), maxf(size.y, 0.0))
	var s := Vector2(minf(want.x, room.x), minf(want.y, room.y))
	var p := Vector2.ZERO
	match anchor_mode:
		0:
			p = margin
		1:
			p = Vector2(room.x - s.x - margin.x, margin.y)
		2:
			p = Vector2(margin.x, (room.y - s.y) * 0.5)
		3:
			p = Vector2(room.x - s.x - margin.x, room.y - s.y - margin.y)
		_:
			p = (room - s) * 0.5
	p.x = clampf(p.x, 0.0, maxf(0.0, room.x - s.x))
	p.y = clampf(p.y, 0.0, maxf(0.0, room.y - s.y))
	return Rect2(p, s)

# ---------------------------------------------------------------- 画

func _draw() -> void:
	if not _shown or silhouette_alpha <= 0.001:
		return
	var r := cat_rect()
	if r.size.x <= 1.0 or r.size.y <= 1.0:
		return
	# 画布固定按 draw_size 算；被窗口压小时整体等比缩（形状不变形）
	var k := Vector2(r.size.x / maxf(draw_size.x, 1.0), r.size.y / maxf(draw_size.y, 1.0))
	var root := Transform2D(0.0, k, 0.0, r.position)
	draw_set_transform_matrix(root)
	var a := silhouette_alpha
	_draw_tail(a)                    # 尾巴在最里层
	_draw_body(a)
	_draw_head(root, a)              # 头单独一套 transform：绕颈点转
	draw_set_transform_matrix(Transform2D.IDENTITY)


## 「离地多高」坐标 → 绘制点（画布高 − 抬高的高度）
func _pt(x: float, up: float) -> Vector2:
	return Vector2(x, draw_size.y - up)


## 带透明度的颜色
func _c(col: Color, a: float) -> Color:
	var out := col
	out.a = clampf(out.a * a, 0.0, 1.0)
	return out


## 尾巴：一条粗线，越靠梢摆得越多。身子不动、尾巴在动 —— 剪影才像活的。
## 六个点连成 S 形：点少了会变成折尺，一眼看出是拼的。
func _draw_tail(a: float) -> void:
	var base: Array[Vector2] = [
		Vector2(202, 30), Vector2(220, 14), Vector2(238, 26),
		Vector2(244, 58), Vector2(236, 88), Vector2(242, 112),
	]
	var sway := deg_to_rad(tail_wag_deg) * sin(_phase * 2.1)
	var pts := PackedVector2Array()
	var root: Vector2 = base[0]
	for i in base.size():
		var t := float(i) / float(base.size() - 1)
		var d: Vector2 = (base[i] - root).rotated(sway * t * t)
		pts.append(_pt(root.x + d.x, root.y + d.y))
	draw_polyline(pts, _c(rim_color, a), 15.0, true)
	draw_polyline(pts, _c(body_color, a), 11.0, true)


## 身子：蹲坐剪影。只做呼吸（脚钉在地上、背脊上下浮），别的都不动。
func _draw_body(a: float) -> void:
	var breath := sin(_phase * TAU / maxf(breathe_period, 0.1)) * breathe_amp
	var base: Array[Vector2] = [
		Vector2(26, 0), Vector2(206, 0), Vector2(206, 38), Vector2(196, 94),
		Vector2(176, 142), Vector2(146, 174), Vector2(112, 186), Vector2(76, 176),
		Vector2(48, 148), Vector2(30, 106), Vector2(22, 50),
	]
	var pts := PackedVector2Array()
	for p in base:
		var lift := breath * clampf(p.y / 160.0, 0.0, 1.0)
		pts.append(_pt(p.x, p.y + lift))
	draw_colored_polygon(pts, _c(body_color, a))
	var outline := pts.duplicate()
	outline.append(pts[0])
	draw_polyline(outline, _c(rim_color, a), 2.5, true)
	# 前腿：一条内凹的线。不画的话身子就只是个袋子，看不出是蹲着的
	draw_line(_pt(66, 152), _pt(60, 4), _c(rim_color, a), 2.0, true)


## 头：**绕颈点单独转**（头身分离就靠这一句）。耳朵 → 头 → 眼 → 胡须。
func _draw_head(root: Transform2D, a: float) -> void:
	var neck := _pt(112.0, 180.0)
	var rad := deg_to_rad(_head_deg + _tilt_deg)
	draw_set_transform_matrix(root * Transform2D(rad, Vector2.ONE, 0.0, neck))
	# 耳朵在头后面：尖一律朝左上（脸朝屏幕里）
	_ear(Vector2(-42, -64), Vector2(-20, -126), Vector2(4, -68), a)
	_ear(Vector2(8, -70), Vector2(38, -120), Vector2(46, -58), a)
	# 头本体
	draw_circle(Vector2(0, -54), 45.0, _c(body_color, a))
	draw_arc(Vector2(0, -54), 45.0, 0.0, TAU, 40, _c(rim_color, a), 2.0, true)
	# 眼睛：两条缝。眨眼时收成一小截（剪影里画闭眼弧线太花）
	var eye_len := 3.0 if _blink_left > 0.0 else 12.0
	draw_line(Vector2(-30, -50), Vector2(-30 + eye_len, -50), _c(eye_color, a), 4.0, true)
	draw_line(Vector2(-2, -56), Vector2(-2 + eye_len * 0.85, -56), _c(eye_color, a), 4.0, true)
	if whiskers:
		var wc := _c(rim_color.lightened(0.3), a)
		draw_line(Vector2(-34, -34), Vector2(-84, -44), wc, 1.6, true)
		draw_line(Vector2(-34, -28), Vector2(-88, -28), wc, 1.6, true)
		draw_line(Vector2(-34, -22), Vector2(-82, -12), wc, 1.6, true)


## 一只耳朵：填色 + 描边
func _ear(p1: Vector2, p2: Vector2, p3: Vector2, a: float) -> void:
	var tri := PackedVector2Array([p1, p2, p3])
	draw_colored_polygon(tri, _c(body_color, a))
	var line := tri.duplicate()
	line.append(p1)
	draw_polyline(line, _c(rim_color, a), 2.5, true)

