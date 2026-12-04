class_name HouseHud
extends CanvasLayer
## HOUSE3D 的 2D 叠层，只有两件事：
##   1. 底部一条台词（3D 场景里仍然是零文字 —— 文字全在这个屏幕层上）
##   2. 两个「目标环」：点坦克 → 环出现 → 点环 = 开炮（两步确认，防手滑）
##
## 规矩：这里不认识规则（谁的血、该打谁、几条新鲜），只负责「显示」和
## 「把鼠标变成一次点击」；真正的 request_shoot / use_item 由 house_game.gd 调。
##
## 点击优先级（GUI 输入在 _unhandled_input 之前，所以天然抢在散牌前面）：
##   台词在显示 → 跳过/收起（吃掉）
##   环亮着     → 点环 = 发射；点环外 / 右键 = 取消（吃掉）
##   点在坦克上 → 激活（吃掉）
##   其它       → 不 accept，继续流给 house_cards 的散牌逻辑

# ╔══════════════════════════════════════════════════════════════════════╗
# ║  台词表 —— 想改词只改这个框，别的地方一个字都不用动。                 ║
# ║  空字符串 "" = 这一拍不出字幕（屏幕上就是零文字）。                   ║
# ║  %d / %s 由代码填（数字 / 名字），别删。                               ║
# ╚══════════════════════════════════════════════════════════════════════╝
const LINES := {
	&"entry":       "……",              # 推门进来、定格那一下
	&"contract":    "签了，就坐下。",    # 生死状（猫把纸推过来）
	&"round":       "第 %d 轮。",        # 计分机数字滚稳之后（%d = 轮次）
	&"reload":      "装填。%d 发。",     # 装填开始（%d = 本阶段发数）
	&"pick_target": "选一个。",          # 点坦克激活后（留空也行，纯靠环）
	&"your_turn":   "你。",              # 你那一侧的铃亮
	&"ai_turn":     "我。",              # 它那一侧的铃亮
&"ai_aim":      "别动。",            # 它把炮口转过来（接在 ai_turn 之后）
	&"hit":         "……",               # 打中（过期）
	&"blank":       "空的。",            # 空包弹（新鲜）
	&"win":         "……",               # 这一局你赢
	&"lose":        "坐下。",            # 这一局你输
}

## 台词播完（自动淡出 / 被点掉都算）。
signal line_finished
## 鼠标点了坦克（说明玩家要开炮了 → house_game 打开目标环）。
signal tank_pressed
## 玩家点了某一个目标环：target = Rules.Target.ENEMY / SELF。
signal target_pressed(target: int)
## 环被取消（点环外 / 右键）。
signal targeting_canceled

const TARGET_NONE := -1

@export_group("台词条")
## 一秒钟打几个字（0 = 立刻整句出现）。
@export_range(0.0, 120.0, 1.0) var chars_per_sec := 34.0
## 打完停多久再自己收走（秒）。点一下可以提前收。
@export_range(0.0, 20.0, 0.1) var hold_sec := 2.6
## 一句台词最少让玩家看多久（秒）—— say_wait() 据此等，别让信息一闪而过。
@export_range(0.0, 8.0, 0.1) var min_show := 1.2
## 淡入 / 淡出用多久。
@export var fade_in := 0.12
@export var fade_out := 0.20
## 条子的宽 / 高（像素）和离屏幕底部多远。
@export var bar_size := Vector2(760, 64)
@export var bar_bottom := 48.0

@export_group("目标环")
## 环的半径（像素）和四根刻度的长度 / 离环多远。
@export var ring_radius := 46.0
@export var ring_tick := 16.0
@export var ring_gap := 12.0
## 悬停判定：鼠标离环心多近算「指到它」（环半径的倍数）。
@export_range(1.0, 3.0, 0.05) var ring_reach := 1.6
## 悬停色 / 非悬停色。
@export var ring_color := Color(0.92, 0.88, 0.80, 1.0)
@export var ring_color_dim := Color(0.92, 0.88, 0.80, 0.35)
## 两个目标的锚点（世界坐标）：猫那侧 / 你这侧。默认悬在两侧牌的上一拳处。
@export var enemy_point := Vector3(0.02, 1.15, -0.20)
@export var self_point := Vector3(0.0, 0.67, 0.40)
## 想用节点当锚点就填这里（填了优先于上面的点）。
@export var enemy_node: NodePath = ^""
@export var self_node: NodePath = ^""

@export_group("坦克")
## 坦克车体节点（点它的屏幕范围 = 激活）。
@export var tank_node: NodePath = ^"../Room/TANK_Root"
## 可点半径（米，按屏幕投影换算成像素；够大点不着、够小点不着）。
@export_range(0.03, 0.5, 0.01) var tank_radius := 0.13

var _root: Control = null
var _bar: Panel = null
var _label: Label = null
var _line_full := ""
var _reveal := 0.0
var _show_left := 0.0
var _showing := false
var _fading := false
var _armed := false
var _hover := TARGET_NONE
var _tween: Tween = null


## 画环 + 收鼠标的那个满屏 Control（CanvasLayer 自己不能 _draw，借它一手）。
class HudRoot extends Control:
	var hud: HouseHud = null

	func _draw() -> void:
		if hud != null:
			hud.paint_rings(self)

	func _gui_input(event: InputEvent) -> void:
		if hud != null:
			hud.handle_click(event, self)


func _ready() -> void:
	layer = 5
	_build()
	set_process(true)


func _build() -> void:
	_root = HudRoot.new()
	_root.hud = self
	_root.name = "HudRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_PASS   # 收到点击，但只吃自己那份
	add_child(_root)

	_bar = Panel.new()
	_bar.name = "LineBar"
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.add_theme_stylebox_override("panel", _flat(
		Color(0.05, 0.06, 0.08, 0.82), Color(0.92, 0.72, 0.30, 0.55), 1, 6))
	_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_bar.offset_left = -bar_size.x * 0.5
	_bar.offset_right = bar_size.x * 0.5
	_bar.offset_top = -bar_bottom - bar_size.y
	_bar.offset_bottom = -bar_bottom
	_root.add_child(_bar)

	_label = Label.new()
	_label.name = "Line"
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_label.offset_left = 18.0
	_label.offset_right = -18.0
	_label.offset_top = 8.0
	_label.offset_bottom = -8.0
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# 字体不覆盖：走 project 的 cat_theme（SystemFont = 微软雅黑），中文直接能出。
	_label.add_theme_font_size_override("font_size", 22)
	_label.add_theme_color_override("font_color", Color(0.96, 0.93, 0.86))
	_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	_label.add_theme_constant_override("outline_size", 6)
	_bar.add_child(_label)

	_bar.modulate = Color(1, 1, 1, 0)
	_bar.visible = false


## 一个扁平的 StyleBox（和 battle_ui.gd 的 _flat 一个路子）。
func _flat(bg: Color, border: Color, width: int, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(radius)
	return sb


# ---------------------------------------------------------------- 台词

## 按台词表的键说一句（args 会填进 %d / %s）。
func say(key: StringName, args := []) -> void:
	var text := str(LINES.get(key, ""))
	if not args.is_empty():
		text = text % args
	say_text(text)


## 直接说一句（调试 / 临时一句都走这个）。空串 = 这一拍不出字幕。
func say_text(text: String) -> void:
	var body := text.strip_edges()
	if body.is_empty():
		_hide_line(true)
		return
	_line_full = text
	_reveal = 0.0
	_showing = true
	_fading = false
	_bar.visible = true
	_label.text = "" if chars_per_sec > 0.0 else text
	_show_left = hold_sec
	if chars_per_sec <= 0.0:
		_reveal = float(text.length())
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_bar.modulate = Color(1, 1, 1, 0)
	_tween = create_tween()
	_tween.tween_property(_bar, "modulate", Color(1, 1, 1, 1), maxf(fade_in, 0.01))


## 台词正在屏幕上吗（house_game 用它决定「这一下点击算跳过」）。
func is_showing() -> bool:
	return _showing


## 说一句并**等它读完**（自然淡出 / 被点掉 / 被下一句顶掉都算读完）。
##
## 为什么用轮询而不是 await line_finished：
##   line_finished 可能在我们挂上监听之前就发出了（空台词立刻收、chars_per_sec 极快），
##   那样就永远等不到 —— 这个坑在 house_game 的 placement_done 上已经踩过一次。
## 上限 = max(min_show, 这一句的打字时间) + hold_sec，所以永远不会卡死。
func say_wait(key: StringName, args := []) -> void:
	say(key, args)
	if not _showing:
		return
	var left := maxf(min_show, typing_time()) + hold_sec + 0.05
	while _showing and left > 0.0:
		await get_tree().process_frame
		left -= get_process_delta_time()


## 当前这句打完字要多久（秒；chars_per_sec = 0 → 0）。
func typing_time() -> float:
	if chars_per_sec <= 0.0:
		return 0.0
	return float(_line_full.length()) / chars_per_sec


## 点一下：打字中就整句亮完；已经打完了就收走。
func skip_or_dismiss() -> void:
	if not _showing:
		return
	if _reveal < float(_line_full.length()) and chars_per_sec > 0.0:
		_reveal = float(_line_full.length())
		_label.text = _line_full
		_show_left = hold_sec
		return
	_hide_line(false)


## 立刻收走（换幕 / 换局时用）。
func clear() -> void:
	_hide_line(true)


func _hide_line(instant: bool) -> void:
	if not _showing:
		if instant:
			_bar.visible = false
		return
	_showing = false
	_fading = true
	if _tween != null and _tween.is_valid():
		_tween.kill()
	if instant or fade_out <= 0.0:
		_bar.visible = false
		_fading = false
		line_finished.emit()
		return
	_tween = create_tween()
	_tween.tween_property(_bar, "modulate", Color(1, 1, 1, 0), maxf(fade_out, 0.01))
	_tween.tween_callback(func() -> void:
		_bar.visible = false
		_fading = false
		line_finished.emit())


func _process(delta: float) -> void:
	_tick_line(delta)
	_tick_rings(delta)


func _tick_line(delta: float) -> void:
	if not _showing or _fading:
		return
	if _reveal < float(_line_full.length()) and chars_per_sec > 0.0:
		_reveal = minf(_reveal + chars_per_sec * delta, float(_line_full.length()))
		_label.text = _line_full.substr(0, int(_reveal))
		if _reveal >= float(_line_full.length()):
			_show_left = hold_sec
		return
	_show_left -= delta
	if _show_left <= 0.0:
		_hide_line(false)


# ---------------------------------------------------------------- 目标环

## 打开 / 关掉目标环（关掉 = 顺手取消悬停）。
func arm(on: bool) -> void:
	if _armed == on:
		return
	_armed = on
	if not on:
		_hover = TARGET_NONE
	if _root != null:
		_root.queue_redraw()


func is_armed() -> bool:
	return _armed


## 现在鼠标指着的那个目标（TARGET_NONE = 没指着）。
func hovered() -> int:
	return _hover


func _tick_rings(_delta: float) -> void:
	if not _armed:
		return
	var mouse := get_viewport().get_mouse_position()
	var h := ring_target_at(mouse)
	if h != _hover:
		_hover = h
	_root.queue_redraw()


## 环画在哪（把 3D 锚点投到屏幕上）。
func paint_rings(c: Control) -> void:
	if not _armed:
		return
	for side in 2:
		var p := ring_screen(side)
		if p == Vector2.INF:
			continue
		var on := _hover == side
		var col := ring_color if on else ring_color_dim
		var width := 2.0 if on else 1.2
		var r := ring_radius * (1.06 if on else 1.0)
		c.draw_arc(p, r, 0.0, TAU, 64, col, width, true)
		for k in 4:
			var a := TAU * float(k) / 4.0 + PI * 0.25
			var d := Vector2(cos(a), sin(a))
			c.draw_line(p + d * (r + ring_gap), p + d * (r + ring_gap + ring_tick), col, width, true)
		if on:
			c.draw_line(p - Vector2(5, 0), p + Vector2(5, 0), col, 1.0, true)
			c.draw_line(p - Vector2(0, 5), p + Vector2(0, 5), col, 1.0, true)


## 屏幕上这一点指着哪个环（够近才算；两个都够近取更近的）。
func ring_target_at(screen: Vector2) -> int:
	if not _armed:
		return TARGET_NONE
	var best := TARGET_NONE
	var best_d := ring_radius * ring_reach
	for side in 2:
		var p := ring_screen(side)
		if p == Vector2.INF:
			continue
		var d := p.distance_to(screen)
		if d <= best_d:
			best_d = d
			best = side
	return best


## 某侧环心的屏幕坐标（在相机背后 → Vector2.INF）。公开给 driver / 自检用。
func ring_screen(side: int) -> Vector2:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return Vector2.INF
	var p := _anchor(side)
	if cam.is_position_behind(p):
		return Vector2.INF
	return cam.unproject_position(p)


## 某侧锚点的世界坐标（填了节点就用节点，否则用导出的点）。
func _anchor(side: int) -> Vector3:
	var path := enemy_node if side == 0 else self_node
	if path != ^"":
		var n := get_node_or_null(path) as Node3D
		if n != null:
			return n.global_position
	return enemy_point if side == 0 else self_point


# ---------------------------------------------------------------- 鼠标

## 只在 _gui_input 里被 HudRoot 调：认领这一下点击（认领了就 accept）。
func handle_click(event: InputEvent, c: Control) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed:
		return
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		if _armed:
			_cancel_target()
			c.accept_event()
		return
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	# ① 台词在显示：这一下只用来跳过 / 收起
	if _showing:
		skip_or_dismiss()
		c.accept_event()
		return
	# ② 环亮着：点环 = 发射，点别处 = 取消
	if _armed:
		var t := ring_target_at(mb.position)
		if t != TARGET_NONE:
			# 收环，但不发 targeting_canceled —— 这不是「取消」，是「打出」。
			arm(false)
			target_pressed.emit(t)
		else:
			_cancel_target()
		c.accept_event()
		return
	# ③ 点在坦克上：激活（接下来等玩家点环）
	if in_tank(mb.position):
		tank_pressed.emit()
		c.accept_event()
		return
	# ④ 其它：不 accept，继续流给 house_cards


func _cancel_target() -> void:
	if not _armed:
		return
	arm(false)
	targeting_canceled.emit()


## 屏幕上这一点在坦克的可点范围内吗。
func in_tank(screen: Vector2) -> bool:
	var tank := get_node_or_null(tank_node) as Node3D
	if tank == null or not tank.is_inside_tree():
		return false
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return false
	var c := tank.global_position
	if cam.is_position_behind(c):
		return false
	var center := cam.unproject_position(c)
	var edge := cam.unproject_position(c + Vector3(tank_radius, 0.0, 0.0))
	var r := maxf(center.distance_to(edge), 18.0)
	return center.distance_to(screen) <= r


## 坦克在屏幕上的位置和半径（调试 / 自检用；不在画面里 → [{}, 0]）。
func tank_screen() -> Dictionary:
	var tank := get_node_or_null(tank_node) as Node3D
	var cam := get_viewport().get_camera_3d()
	if tank == null or cam == null or cam.is_position_behind(tank.global_position):
		return {"pos": Vector2.ZERO, "radius": 0.0}
	var center := cam.unproject_position(tank.global_position)
	var edge := cam.unproject_position(tank.global_position + Vector3(tank_radius, 0.0, 0.0))
	return {"pos": center, "radius": maxf(center.distance_to(edge), 18.0)}


