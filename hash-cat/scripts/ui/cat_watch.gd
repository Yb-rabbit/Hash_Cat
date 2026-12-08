class_name CatWatch
extends Control
## 主页那只猫：**一只暖橙色的圆猫**，坐在窗体右下角的地上（跟 3D 场景里的 CatView 同一套配色）。
##
## 造型：圆身 + 双三角耳 + 白眼球 + 黑瞳 + 粉鼻子 + 尾巴 + 地面影子 —— 是**彩色的猫**，
## 不是深灰剪影（深色窗体上画剪影只剩描边，看着像鬼影）。
##
## 交互（照 BadCat4.html 的思路裁成**一只**猫）：
##   · 眼睛、头跟着鼠标看：鼠标在上 → 抬头，在下 → 低头，在左右 → 转头
##   · 鼠标凑近 → 屁股拖着挪过去（chase），到跟前就坐下看它（**扑只对球，不扑鼠标**）
##   · 鼠标压在某一行菜单上 → 歪头看那一行（三行三个角度）
##   · 毛线球（`balls_enabled`）**默认关着**：主页别搞太杂，点一下菜单不该掉出个球来。
##     想玩就打开开关：点窗体空白处扔一颗，它去追 / 蹲 / 扑 / 拨着玩，玩累了舔毛
##
## 四条硬约束：
##   1. **一个输入都不吃**：mouse_filter = IGNORE；点击只从 `_unhandled_input()` 里捡 ——
##      被按钮消费掉的点击根本不会流到这儿，绝不会跟「开始游戏」抢。
##   2. 不用 Tween / AnimationPlayer：整帧一个 `_draw()` + `_phase`，状态机自己推
##      （连淡入淡出都是 `_tick_fade()` 自己推的，不借 Tween）。
##   3. 绝不出自己的活动区 `cat_rect()`：走动、扑跳、球撞墙，全在里面夹住。
##   4. 一切时间量都吃 `dt`（摩擦写 `pow(k, dt * 60.0)`）：60Hz / 144Hz 手感一致。
##
## ⚠️ PanelContainer（`Center/Window`）会把这个 Control 拉满整窗，这是**故意**的：
## 猫自己按 cat_rect() 在右下角那块里画，窗体结构保持原样。


# ---------------------------------------------------------------- 状态名

const IDLE := "idle"        ## 坐着：呼吸、尾巴慢摆、眼睛跟鼠标
const CHASE := "chase"      ## 屁股拖着往目标挪
const POUNCE := "pounce"    ## 蹲一下（0.16s）→ 扑出去
const PLAY := "play"        ## 拨球玩
const GROOM := "groom"      ## 低头舔毛


# ---------------------------------------------------------------- 外观

@export_group("外观")
## 毛色（暖橙，跟 CatView 同族）
@export var body_color := Color("eda35c")
## 肚皮 / 下巴 / 前爪：浅一号
@export var belly_color := Color("f7c98b")
## 耳朵内侧 / 尾巴 / 描边：深一号
@export var accent_color := Color("b06a2c")
## 眼白 / 瞳孔 / 鼻子 / 腮红
@export var eye_white := Color("fffdf6")
@export var pupil_color := Color("2b2019")
@export var nose_color := Color("d9756f")
@export var blush_color := Color("e8794f")
## 整只猫的透明度
@export_range(0.0, 1.0, 0.01) var cat_alpha := 1.0

@export_group("位置")
## 贴哪一角：0 左上 / 1 右上 / 2 左中 / 3 右下 / 4 正中
@export_enum("左上", "右上", "左中", "右下", "正中") var anchor_mode := 3
## 离那两条边的距离（px）
@export var margin := Vector2(16, 10)
## 猫的**活动区**（px）：走动、扑跳、球撞墙全在这块里，绝不越界
@export var draw_size := Vector2(300, 190)

@export_group("动作")
## 抬头 / 低头最多多少度
@export var head_follow_deg := 24.0
## 左右转头最多多少度
@export var head_yaw_deg := 22.0
## 头追目标的快慢（越大越跟手）
@export var head_speed := 8.0
## 跟不跟鼠标（关掉 = 头恒为正面，自检 / 抓图想稳住画面时用）
@export var follow_mouse := true
## 鼠标停在菜单第 1 / 2 / 3 行时的歪头角度（度）
@export var tilt_by_row := PackedFloat32Array([9.0, -7.0, 14.0])
## 呼吸周期（秒）
@export var breathe_period := 3.6
## 眨眼间隔（秒，0 = 不眨）与闭眼时长（秒）
@export var blink_every := 4.5
@export var blink_time := 0.13
## 鼠标进这个圈（px）它就挪过来
@export var spot_radius := 230.0
## 挪动速度（px/s）
@export var chase_speed := 132.0
## 进入这个距离就扑
@export var pounce_dist := 54.0
## 同时最多几颗毛线球
@export var ball_max := 3
## 毛线球半径（px）
@export var ball_radius := 9.0
## 玩完舔毛的概率（0 = 永远不舔，自检想稳画面时用）
@export_range(0.0, 1.0, 0.01) var groom_chance := 0.35
## 姿态（压扁 / 拉长 / 前倾 / 上下颠）追目标有多快：越大越脆，越小越肉
@export var pose_speed := 14.0
## 露面 / 收起来的淡入淡出时长（秒，0 = 硬出硬进）
@export var fade_in_time := 0.35
@export var fade_out_time := 0.18
## 菜单上点空白处要不要扔毛线球。**默认关**：主页别搞太杂（想玩就打开）
@export var balls_enabled := false


# ---------------------------------------------------------------- 状态

## 猫此刻的**脚点**（画布坐标 = cat_rect() 那一块里地面上的位置）
var _pos := Vector2.ZERO
var _pos_ready := false
## 水平速度（它不会上下走：上下是猫身子的活）
var _vel_x := 0.0
## 状态 / 状态计时 / 这一扑窜出去了没有
var _state := IDLE
var _state_t := 0.0
var _pounced := false
## 头：俯仰（负=抬头）/ 左右（负=朝左）/ 歪头，各有一个当前值和目标值
var _pitch_deg := 0.0
var _pitch_want := 0.0
var _yaw_deg := 0.0
var _yaw_want := 0.0
var _tilt_deg := 0.0
var _tilt_want := 0.0
## 鼠标压在哪一行菜单（-1 = 没压）
var _hover_row := -1
## 呼吸 / 眨眼计时
var _phase := 0.0
var _blink_left := 0.0
var _blink_next := 0.0
## 眼睛闭了多少（0 = 全睁，1 = 全闭）：**连续值**，闭眼才有「眯一下」的过程
var _blink_k := 0.0
## 姿态四件套（压扁 / 拉长 / 前倾 / 上下颠的比例），每帧平滑着追「状态想要的那组」
var _pose := Vector4(1.0, 1.0, 0.0, 0.0)
## 毛线球：每颗 {p: Vector2, v: Vector2, r: float, wig: float}
var _balls: Array[Dictionary] = []
## 这一趟追的是哪颗球（空 = 追鼠标）
var _chase_ball := {}
## 扑跳时身子窜起来的高度（脚还在地上，只抬身子）
var _hop := 0.0
## 鼠标最近动过吗（只追「刚动过」的光点）—— 数值越大 = 越久没动
var _mouse_age := 999.0
var _mouse_prev := Vector2.ZERO
## 露面后第一帧只记下鼠标在哪、**不算「刚动过」**（不然一露面就冲向鼠标）
var _mouse_armed := false
## 猫露不露面（开场打字时收着，菜单淡入时才出来）
var _shown := false
## 整只猫的不透明度：淡入 / 淡出都只推这一个数（乘到 self_modulate 上，球和描边一起淡）
var _alpha_k := 0.0
var _fade_from := 0.0
var _fade_to := 0.0
var _fade_t := 0.0
var _fade_dur := 0.0


func _ready() -> void:
	custom_minimum_size = Vector2.ZERO
	mouse_filter = Control.MOUSE_FILTER_IGNORE      # 绝不挡菜单
	_blink_next = blink_every
	_alpha_k = 0.0
	self_modulate.a = 0.0          # 一开始是透明的：露面要自己淡进来
	set_process(false)                 # 收着的猫不用算任何东西
	set_process_unhandled_input(false)
	queue_redraw()


func _process(delta: float) -> void:
	# 卡一帧（切窗口 / 断点）不许让球瞬移、身子跳：dt 封顶 1/20 秒
	tick(minf(delta, 0.05))


## 一帧的全部推进。测试也直接调这个 —— 不用等真实时间，摆个状态推几步就能断言。
func tick(dt: float) -> void:
	if dt <= 0.0:
		return
	_tick_fade(dt)
	if _alpha_k <= 0.0 and not _shown:
		return                       # 收干净了：相位都不用推（省电）
	_phase += dt
	_tick_mouse_age(dt)
	_tick_balls(dt)
	_tick_think(dt)
	_tick_pose(dt)
	_tick_head(dt)
	_tick_blink(dt)
	queue_redraw()


## 鼠标动没动：动了就把计时清零（猫只追「刚动过」的光点，鼠标一停它就坐回去）。
func _tick_mouse_age(dt: float) -> void:
	var mp := get_local_mouse_position()
	if not _mouse_armed:
		# 刚露面：只记住鼠标在哪，**不算「刚动过」** —— 不然它一出来就冲向鼠标
		_mouse_armed = true
		_mouse_prev = mp
		_mouse_age = 999.0
		return
	if mp.distance_to(_mouse_prev) > 1.5:
		_mouse_age = 0.0
		_mouse_prev = mp
	else:
		_mouse_age += dt


## 眨眼只改一个数：眼睛**闭了多少**（0 → 1 → 0 走一条 sin 曲线，中间有「眯下去再睁开」的过程）。
## 原来是布尔「闭 / 睁」，一帧开一帧合，看着像抽了一下。
func _tick_blink(dt: float) -> void:
	if blink_every <= 0.0:
		_blink_k = 0.0
		return
	if _blink_left > 0.0:
		_blink_left = maxf(0.0, _blink_left - dt)
		var span := maxf(blink_time, 0.02)
		_blink_k = sin(clampf(1.0 - _blink_left / span, 0.0, 1.0) * PI)
		return
	_blink_k = 0.0
	_blink_next -= dt
	if _blink_next <= 0.0:
		_blink_left = maxf(blink_time, 0.02)
		_blink_next = blink_every


## 头 / 眼往目标追（指数平滑，帧率无关）。
func _tick_head(dt: float) -> void:
	_tick_look()
	var k := 1.0 - exp(-maxf(head_speed, 0.01) * dt)
	_pitch_deg = lerpf(_pitch_deg, _pitch_want, k)
	_yaw_deg = lerpf(_yaw_deg, _yaw_want, k)
	_tilt_deg = lerpf(_tilt_deg, _tilt_want, k)


## 头该看哪：舔毛时低头；否则看鼠标（鼠标跑出窗口 = 回正）。
func _tick_look() -> void:
	if not _shown or not follow_mouse:
		_pitch_want = 0.0
		_yaw_want = 0.0
		return
	if _state == GROOM:
		_pitch_want = head_follow_deg
		_yaw_want = -head_yaw_deg * 0.5
		return
	var mp := get_local_mouse_position()
	if not Rect2(Vector2.ZERO, size).has_point(mp):
		_pitch_want = 0.0
		_yaw_want = 0.0
		return
	_pitch_want = head_deg_for_point(mp)
	_yaw_want = head_yaw_for_point(mp)

# ---------------------------------------------------------------- 比例

## 身子半径：其它所有尺寸都从它推，窗口压小也不会走形
func _body_r() -> float:
	return maxf(draw_size.y, 1.0) * 0.235


func _ball_r() -> float:
	return maxf(ball_radius, 2.0)


# ---------------------------------------------------------------- 姿态（压扁 / 拉长 / 前倾）

## 姿态不跟着状态硬跳，而是一帧一帧追「想要的那组」：
## 站着 → 蹲 → 窜 → 站着，中间是**过渡**过去的，不会「咔」一下换个形状。
func _tick_pose(dt: float) -> void:
	var k := 1.0 - exp(-maxf(pose_speed, 0.01) * dt)
	_pose = _pose.lerp(_pose_want(), k)
	if _state != POUNCE and _hop > 0.0:
		_hop = maxf(0.0, _hop - dt * 140.0)     # 半路被打断也别「啪」落地：线性收掉


## 这一刻「想要」的姿态：(压扁, 拉长, 前倾, 上下颠的比例)
func _pose_want() -> Vector4:
	match _state:
		CHASE:
			return Vector4(1.0, 1.0,
				clampf(_vel_x / maxf(chase_speed, 1.0), -1.0, 1.0) * 0.10,
				-absf(sin(_phase * 9.0)) * 0.06)
		POUNCE:
			if _state_t < 0.16:
				# 蹲：0.16 秒里越蹲越扁（原来是一帧就跳到最扁）
				var t := smoothstep(0.0, 1.0, clampf(_state_t / 0.16, 0.0, 1.0))
				return Vector4(lerpf(1.0, 0.90, t), lerpf(1.0, 0.88, t), 0.0, 0.035 * t)
			# 窜：弹回去再拉长，落地回到 1
			var t2 := clampf((_state_t - 0.16) / 0.34, 0.0, 1.0)
			var pop := sin(t2 * PI)
			return Vector4(lerpf(1.0, 0.94, pop), 1.0 + 0.10 * pop, 0.0, 0.0)
		PLAY:
			return Vector4(1.0, 1.0, sin(_phase * 13.0) * 0.08, 0.0)
		GROOM:
			return Vector4(1.0, 0.98, -0.05, 0.0)
	return Vector4(1.0, 1.0, 0.0, sin(_phase * TAU / maxf(breathe_period, 0.1)) * 0.025)



# ---------------------------------------------------------------- 状态机
# 照 BadCat4.html 的 think() 裁成一只猫：没有对手，所以没有打架 / 被撞飞 / 王不见王。

## 每帧想想现在该干嘛。
func _tick_think(dt: float) -> void:
	_state_t += dt
	if not _shown:
		# 收起来 / 正在淡出：只把速度收掉，不再挑事（头角和姿态会自己平滑回去）
		_slow_down(dt, 0.86)
		return
	match _state:
		IDLE:
			_slow_down(dt, 0.90)
			if _state_t < 0.35:
				return
			var b := {}
			if balls_enabled:
				b = _nearest_ball(520.0)
			if not b.is_empty():
				_chase_ball = b
				_set_state(CHASE)
			elif _mouse_fresh(3.0) and _mouse_needs_walk():
				_chase_ball = {}
				_set_state(CHASE)
		CHASE:
			_tick_chase(dt)
		POUNCE:
			_tick_pounce(dt)
		PLAY:
			_tick_play(dt)
		GROOM:
			_slow_down(dt, 0.88)
			if _state_t > 1.7:
				_set_state(IDLE)
			elif _state_t > 0.5 and _mouse_near(150.0):
				_chase_ball = {}
				_set_state(CHASE)


## 追：往目标横向挪；进了扑的距离就蹲下。
## 「球滚到它站不到的那一侧」也算到了 —— 球的活动区比猫的走动区宽（最右边差 50 多
## 像素），不认这一条的话它会贴着边界一直推，永远不扑。
func _tick_chase(dt: float) -> void:
	var want: Variant = _chase_target()
	if want == null:
		_set_state(IDLE)
		return
	var tx: float = (want as Vector2).x
	var rr := cat_rect()
	var reach := clampf(tx, _walk_min_x(rr), _walk_max_x(rr))   # 它最远只能站到这儿
	var stuck := absf(reach - _pos.x) < 2.0 and _distance_x(tx) > pounce_dist
	if _distance_x(tx) <= pounce_dist or stuck:
		# 追球才扑；追鼠标到跟前就坐下看它（扑鼠标会 0.8 秒一次反复蹲跳，看着像抽搐）
		_set_state(POUNCE if not _chase_ball.is_empty() else IDLE)
		return
	var dir := signf(tx - _pos.x)
	_vel_x = clampf(_vel_x + dir * chase_speed * 7.0 * dt, -chase_speed, chase_speed)
	_move_x(_vel_x * dt)
	if _distance_x(tx) > 620.0:
		_set_state(IDLE)


## 先蹲 0.16 秒（压扁），再窜出去（拉长 + 抬起），落地开始拨球。
func _tick_pounce(dt: float) -> void:
	if _state_t < 0.16:
		_vel_x *= pow(0.6, dt * 60.0)       # 蹲下时刹住（帧率无关）
		return
	if not _pounced:
		_pounced = true
		var want: Variant = _chase_target()
		if want != null:
			_vel_x = signf((want as Vector2).x - _pos.x) * chase_speed * 3.0
	var tt := clampf((_state_t - 0.16) / 0.34, 0.0, 1.0)
	_hop = sin(tt * PI) * 26.0
	_move_x(_vel_x * dt)
	_vel_x *= pow(0.94, dt * 60.0)         # 落地打滑（帧率无关：60 / 144Hz 一样）
	if tt >= 1.0:
		_hop = 0.0
		_set_state(PLAY if not _nearest_ball(90.0).is_empty() else IDLE)


## 拨球：把碰到身子的球拍开（球自己有摩擦，会自己停）。
func _tick_play(dt: float) -> void:
	_slow_down(dt, 0.86)
	_bat_balls()
	if _state_t > 1.2:
		_set_state(GROOM if randf() < groom_chance else IDLE)


## 球在身子范围里 → 朝外弹开（这就是「拨」）。
func _bat_balls() -> void:
	var chest := _pos + Vector2(0, -_body_r() * 0.9)
	for b in _balls:
		var bp: Vector2 = b["p"]
		var d := bp - chest
		if d.length() > _body_r() * 1.5:
			continue
		if d.length() < 0.01:
			d = Vector2(randf_range(-1.0, 1.0), -1.0)
		b["v"] = d.normalized() * randf_range(220.0, 300.0)
		b["wig"] = 1.0


## 球：滚动 + 摩擦 + 撞活动区四壁反弹（永远滚不出那块地）。
func _tick_balls(dt: float) -> void:
	var rr := cat_rect()
	if rr.size.x <= 1.0 or rr.size.y <= 1.0:
		return
	var pad := Vector2(_ball_r(), _ball_r())
	var lo := pad
	var hi := rr.size - pad
	for b in _balls:
		var p: Vector2 = b["p"] + b["v"] * dt
		var v: Vector2 = b["v"] * pow(0.965, dt * 60.0)   # 滚动摩擦（帧率无关）
		if p.x < lo.x:
			p.x = lo.x
			v.x = absf(v.x) * 0.72
		elif p.x > hi.x:
			p.x = hi.x
			v.x = -absf(v.x) * 0.72
		if p.y < lo.y:
			p.y = lo.y
			v.y = absf(v.y) * 0.72
		elif p.y > hi.y:
			p.y = hi.y
			v.y = -absf(v.y) * 0.72
		b["p"] = p
		b["v"] = v
		b["wig"] = maxf(0.0, float(b["wig"]) - dt * 1.6)


func _set_state(key: String) -> void:
	_state = key
	_state_t = 0.0
	_pounced = false
	# `_hop` 不在这里归零：交给 `_tick_pose()` 线性收掉 —— 半路被打断才不会「啪」地落地


## 这一刻该追哪儿：有球追球，没球追鼠标（都没有 = null）。
func _chase_target() -> Variant:
	if not _chase_ball.is_empty():
		return _chase_ball["p"]
	if _mouse_near(spot_radius * 2.2):
		return get_local_mouse_position()
	return null


## 最近的球（在 max_dist 内），没有就空字典。
func _nearest_ball(max_dist: float) -> Dictionary:
	var best := {}
	var bd := max_dist
	for b in _balls:
		var d := _pos.distance_to(b["p"])
		if d < bd:
			bd = d
			best = b
	return best


func _mouse_near(max_dist: float) -> bool:
	var mp := get_local_mouse_position()
	if not Rect2(Vector2.ZERO, size).has_point(mp):
		return false
	return _pos.distance_to(mp) <= max_dist


func _mouse_fresh(win: float) -> bool:
	return _mouse_age <= win


## 鼠标在附近、而且**还没贴到脸前**：才值得挪过去。
## 少了这一条，它会在「走过去 → 到跟前坐好 → 0.35 秒后又走过去」之间循环，一顿一顿的。
func _mouse_needs_walk() -> bool:
	if not _mouse_near(spot_radius):
		return false
	var mp := _to_canvas(get_local_mouse_position())
	return absf(mp.x - _pos.x) > pounce_dist * 1.1


func _distance_x(x: float) -> float:
	return absf(x - _pos.x)


## 横向挪一步，夹在活动区里（这就是「绝不出 cat_rect()」）。
func _move_x(dx: float) -> void:
	var rr := cat_rect()
	if rr.size.x <= 1.0:
		return
	_pos.x = clampf(_pos.x + dx, _walk_min_x(rr), _walk_max_x(rr))


func _slow_down(dt: float, keep: float) -> void:
	_vel_x *= pow(keep, dt * 60.0)
	if absf(_vel_x) < 1.0:
		_vel_x = 0.0
		return
	_move_x(_vel_x * dt)

# ---------------------------------------------------------------- 对外接口

## 猫露面 / 收起来：开场打字时收着，菜单淡入时再出来（别抢戏）。
## **不是瞬切**：露面淡进来、收起淡出去（球跟着猫一起淡，淡完才真收走）。
## instant = true 时忽略时长立刻到位（跳过演出 / 自检想稳住画面时用）。
func set_cat_visible(show_it: bool, instant: bool = false) -> void:
	if _shown == show_it and not instant:
		return
	_shown = show_it
	_fade_from = _alpha_k
	_fade_to = 1.0 if show_it else 0.0
	_fade_t = 0.0
	_fade_dur = 0.0 if instant else maxf(fade_in_time if show_it else fade_out_time, 0.0)
	if instant:
		_alpha_k = _fade_to
		self_modulate.a = clampf(_alpha_k * cat_alpha, 0.0, 1.0)
	set_process(true)                       # 淡出那半秒还得继续推（不然停在半透明上）
	if show_it:
		set_process_unhandled_input(balls_enabled)
		_mouse_armed = false                # 露面第一帧别把鼠标当成「刚动过」
		_blink_next = blink_every
		_blink_left = 0.0
		_blink_k = 0.0
		_set_state(IDLE)
		_vel_x = 0.0
		_hop = 0.0
		_pose = Vector4(1.0, 1.0, 0.0, 0.0) # 淡进来从「站着」起手，接着上次的姿势会怪
	else:
		set_process_unhandled_input(false)  # 收着 / 淡出中都不接点击
		_set_state(IDLE)
		_vel_x = 0.0
		if instant:
			_finish_hide()
	queue_redraw()


## 淡入 / 淡出的唯一出口：0→1 的系数自己按时间推（不借 Tween）。
## 乘到 self_modulate 上 → 猫、球、描边、影子一起淡，不用逐个改颜色。
func _tick_fade(dt: float) -> void:
	if _fade_dur > 0.0:
		_fade_t = minf(_fade_t + dt, _fade_dur)
		_alpha_k = lerpf(_fade_from, _fade_to, smoothstep(0.0, 1.0, _fade_t / _fade_dur))
	else:
		_alpha_k = _fade_to
	self_modulate.a = clampf(_alpha_k * cat_alpha, 0.0, 1.0)
	if not _shown and _fade_t >= _fade_dur and is_processing():
		_finish_hide()


## 淡出播完：这时候才真的收摊（球收走、头摆正、脚落地）——
## 画面上已经看不见了，所以这些重置一个都不会「跳」给人看。
func _finish_hide() -> void:
	set_process(false)
	set_process_unhandled_input(false)
	_clear_balls()
	_pitch_deg = 0.0
	_pitch_want = 0.0
	_yaw_deg = 0.0
	_yaw_want = 0.0
	_tilt_deg = 0.0
	_tilt_want = 0.0
	_blink_k = 0.0
	_hop = 0.0
	_pose = Vector4(1.0, 1.0, 0.0, 0.0)
	queue_redraw()


## 整只猫此刻的不透明度（0 = 看不见，1 = 全亮）：自检拿它验「淡出是连续的」。
func alpha_now() -> float:
	return _alpha_k


## 眼睛闭了多少（0 = 全睁，1 = 全闭）：自检拿它验「眨眼有中间态」。
func blink_now() -> float:
	return _blink_k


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


## 给一个鼠标位置（猫的本地坐标），算头该**抬头 / 低头**多少度。
## 负 = 抬头，正 = 低头；夹在 ±head_follow_deg。
func head_deg_for_point(p: Vector2) -> float:
	var d := _to_canvas(p) - _head_center()
	if d.length() < 1.0:
		return 0.0
	return clampf(rad_to_deg(atan2(d.y, maxf(absf(d.x), 1.0))), -head_follow_deg, head_follow_deg)


## 给一个鼠标位置，算头该**往左 / 往右**转多少度。负 = 往左，正 = 往右。
func head_yaw_for_point(p: Vector2) -> float:
	var d := _to_canvas(p) - _head_center()
	if d.length() < 1.0:
		return 0.0
	return clampf(rad_to_deg(atan2(d.x, maxf(absf(d.y), 1.0))), -head_yaw_deg, head_yaw_deg)


## 头此刻的俯仰角（度，负 = 抬头）
func head_deg() -> float:
	return _pitch_deg


## 头此刻的左右转角（度，正 = 往右）
func yaw_deg_now() -> float:
	return _yaw_deg


## 歪头此刻的角度（度）
func tilt_deg_now() -> float:
	return _tilt_deg


## 扔一颗毛线球（本地坐标）：夹进活动区；最多 ball_max 颗，旧的先走。
func throw_ball(at: Vector2) -> void:
	var rr := cat_rect()
	if rr.size.x <= 1.0 or rr.size.y <= 1.0:
		return
	_ensure_pos()
	var pad := Vector2(_ball_r(), _ball_r())
	var lo := pad
	var hi := rr.size - pad
	var at_c := _to_canvas(at)
	var p := Vector2(clampf(at_c.x, lo.x, hi.x), clampf(at_c.y, lo.y, hi.y))
	_balls.append({
		"p": p,
		"v": Vector2(randf_range(-60.0, 60.0), randf_range(-40.0, 20.0)),
		"r": _ball_r(),
		"wig": 1.0,
	})
	while _balls.size() > maxi(ball_max, 1):
		_balls.remove_at(0)
	# 它一看见球就过去（不用等它自己发现）
	if _state == IDLE or _state == GROOM:
		_chase_ball = _balls[_balls.size() - 1]
		_set_state(CHASE)


func ball_count() -> int:
	return _balls.size()


func ball_pos(i: int) -> Vector2:
	if i < 0 or i >= _balls.size():
		return Vector2.ZERO
	return _to_local(_balls[i]["p"])


func _clear_balls() -> void:
	_balls.clear()
	_chase_ball = {}


## 猫此刻的脚点（画布坐标）
func cat_pos() -> Vector2:
	_ensure_pos()
	return _to_local(_pos)


func cat_state() -> String:
	return _state


## 测试用：直接摆状态（不用等它自己挪过去）。
func set_state_now(key: String) -> void:
	_set_state(key)


## 测试用：把猫摆到某处（会夹进活动区）。
func put_cat_at(p: Vector2) -> void:
	_ensure_pos()
	var rr := cat_rect()
	if rr.size.x <= 1.0:
		return
	var c := _to_canvas(p)
	_pos.x = clampf(c.x, _walk_min_x(rr), _walk_max_x(rr))
	_pos.y = clampf(c.y, 0.0, rr.size.y)


## 点窗体**空白处**才扔球：被按钮消费掉的点击根本不会流到这儿（绝不跟菜单抢）。
func _unhandled_input(event: InputEvent) -> void:
	if not _shown or not balls_enabled:
		return                             # 菜单上点空白不掉球（默认就不掉）
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	throw_ball(get_local_mouse_position())
	accept_event()



# ---------------------------------------------------------------- 位置

## 猫的**活动区**（本地坐标）。窗口太小时自动夹回可见区 —— 绝不画到窗体外。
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


## 本地坐标 → 画布坐标（draw_size 空间）
func _to_canvas(p: Vector2) -> Vector2:
	var rr := cat_rect()
	if rr.size.x <= 1.0 or rr.size.y <= 1.0:
		return p
	var k := Vector2(maxf(draw_size.x, 1.0) / rr.size.x, maxf(draw_size.y, 1.0) / rr.size.y)
	return (p - rr.position) * k


## 画布坐标 → 本地坐标（对外全用本地坐标，测试才好跟 cat_rect 对）
func _to_local(p: Vector2) -> Vector2:
	var rr := cat_rect()
	if rr.size.x <= 1.0 or rr.size.y <= 1.0:
		return p
	var k := Vector2(rr.size.x / maxf(draw_size.x, 1.0), rr.size.y / maxf(draw_size.y, 1.0))
	return rr.position + p * k


## 头中心（画布坐标）：看鼠标、画头都以它为中心
func _head_center() -> Vector2:
	_ensure_pos()
	var br := _body_r()
	return _pos + Vector2(0, -br * 2.17 - _hop)


## 能走的最左 / 最右（把身子和尾巴都算进去，绝不出活动区）
func _walk_min_x(rr: Rect2) -> float:
	return _body_r() * 1.15


func _walk_max_x(rr: Rect2) -> float:
	return rr.size.x - _body_r() * 1.45


func _ground_y(rr: Rect2) -> float:
	return rr.size.y - maxf(rr.size.y * 0.05, 6.0)


## 第一次画 / 窗口变了：把猫摆在活动区里那个固定的位置上。
func _ensure_pos() -> void:
	var rr := cat_rect()
	if rr.size.x <= 1.0 or rr.size.y <= 1.0:
		return
	if not _pos_ready:
		_pos = Vector2(rr.size.x * 0.55, _ground_y(rr))
		_pos_ready = true
		return
	_pos.x = clampf(_pos.x, _walk_min_x(rr), _walk_max_x(rr))
	_pos.y = _ground_y(rr)

# ---------------------------------------------------------------- 画

func _draw() -> void:
	if _alpha_k <= 0.001:
		return                             # 淡出淡干净了：一帧都不用画
	var rr := cat_rect()
	if rr.size.x <= 1.0 or rr.size.y <= 1.0:
		return
	_ensure_pos()
	var k := Vector2(rr.size.x / maxf(draw_size.x, 1.0), rr.size.y / maxf(draw_size.y, 1.0))
	draw_set_transform_matrix(Transform2D(0.0, k, 0.0, rr.position))
	var xf := _body_xf()               # 身子和头共用同一个姿态：一帧只算一次
	_draw_shadow()
	_draw_balls()
	_draw_cat_body(xf)
	_draw_cat_head(xf)
	draw_set_transform_matrix(Transform2D.IDENTITY)


## 地面影子：一只扁椭圆。没它猫看着像浮在半空。
func _draw_shadow() -> void:
	var br := _body_r()
	var squeeze := 1.0
	if _state == POUNCE:
		squeeze = 1.0 - clampf(_hop / 32.0, 0.0, 1.0) * 0.35
	draw_colored_polygon(_ellipse_pts(Vector2(_pos.x, _pos.y), br * 1.12 * squeeze, br * 0.24 * squeeze),
		_c(Color(0, 0, 0), 0.22))


## 毛线球：红橙一团 + 两道线，滚起来会歪。
func _draw_balls() -> void:
	for b in _balls:
		var p: Vector2 = b["p"]
		var r := float(b["r"])
		var w := sin(float(b["wig"]) * 18.0) * 0.4
		draw_colored_polygon(_ellipse_pts(p, r, r), Color("d9705a"))
		draw_arc(p, r * 0.70, 0.4 + w, 2.8 + w, 12, Color("b8563f"), 1.6, true)
		draw_arc(p + Vector2(-r * 0.25, r * 0.15), r * 0.52, -0.6 + w, 1.6 + w, 10, Color("b8563f"), 1.3, true)


## 身子：一只坐着的圆猫。压扁 / 拉长 / 前倾都在这一个 transform 里。
func _draw_cat_body(xf: Transform2D) -> void:
	var br := _body_r()
	_draw_tail(xf, br)
	# 身子
	var body := _ellipse_pts(Vector2(0, -br * 0.95), br * 1.02, br * 0.95)
	draw_colored_polygon(_pts(body, xf), _c(body_color))
	_stroke(body, xf, accent_color, 2.0)
	# 肚皮 / 前胸：浅一号
	draw_colored_polygon(_pts(_ellipse_pts(Vector2(0, -br * 0.80), br * 0.56, br * 0.54), xf),
		_c(belly_color))
	# 前爪：两只小圆压在脚前
	for sx in [-1.0, 1.0]:
		draw_colored_polygon(_pts(_ellipse_pts(Vector2(sx * br * 0.42, -br * 0.13), br * 0.23, br * 0.16), xf),
			_c(belly_color))


## 身子这一刻的姿态：transform = 前倾 + 压扁/拉长 + 位置（含扑跳抬升）
## 四个数全来自 `_pose`（已经平滑过）：这里只做一次映射，不再每帧现算现跳。
func _body_xf() -> Transform2D:
	var bob := _pose.w * _body_r()
	return Transform2D(_pose.z, Vector2(_pose.x, _pose.y), 0.0, Vector2(_pos.x, _pos.y - _hop + bob))


## 尾巴：一条**越往上越细**的弯尾巴（不是根香肠）。坐下慢摆，追起来快甩。
func _draw_tail(xf: Transform2D, br: float) -> void:
	var quick := _state == CHASE or _state == POUNCE or _state == PLAY
	var wag := sin(_phase * (5.5 if quick else 2.2)) * (0.26 if quick else 0.13)
	var base: Array = [
		Vector2(br * 0.52, -br * 0.42),
		Vector2(br * 1.12, -br * 0.60),
		Vector2(br * 1.42, -br * 1.00),
		Vector2(br * 1.36, -br * 1.46),
		Vector2(br * 1.10, -br * 1.76),
	]
	var root: Vector2 = base[0]
	var pts := PackedVector2Array()
	for i in base.size():
		var t := float(i) / float(base.size() - 1)
		var d: Vector2 = (base[i] - root).rotated(wag * t * t)
		pts.append(xf * (root + d))
	var w_root := maxf(10.0 * _sc(xf), 2.5)
	draw_colored_polygon(_taper_poly(pts, w_root, w_root * 0.34), _c(accent_color))
	# 圆梢：别让尾巴尖变成刀片
	draw_colored_polygon(_ellipse_pts(pts[pts.size() - 1], w_root * 0.17, w_root * 0.17, 12),
		_c(accent_color))

## 头：**绕颈点单独转**（头身分离）。耳朵 → 头 → 额纹 → 脸。
func _draw_cat_head(xf: Transform2D) -> void:
	var br := _body_r()
	var hr := br * 0.74
	var neck := Vector2(0, -br * 1.62)
	if _state == GROOM:
		neck += Vector2(0, br * 0.06)
	var yaw_rad := deg_to_rad(_yaw_deg)
	# 转头 = 把头压窄；俯仰 + 歪头 = 旋转
	var hxf := xf * Transform2D(deg_to_rad(_tilt_deg + _pitch_deg * 0.5),
		Vector2(maxf(cos(yaw_rad), 0.25), 1.0), 0.0, neck)
	var hc := Vector2(0, -hr * 0.85)
	# 耳朵（在头后面）
	_draw_ear(hxf, hc + Vector2(-hr * 0.80, -hr * 0.18),
		hc + Vector2(-hr * 0.62, -hr * 1.30), hc + Vector2(-hr * 0.10, -hr * 0.66))
	_draw_ear(hxf, hc + Vector2(hr * 0.10, -hr * 0.66),
		hc + Vector2(hr * 0.62, -hr * 1.30), hc + Vector2(hr * 0.80, -hr * 0.18))
	# 头
	var head := _ellipse_pts(hc, hr, hr * 0.94)
	draw_colored_polygon(_pts(head, hxf), _c(body_color))
	_stroke(head, hxf, accent_color, 2.0)
	# 额头三道短纹（猫的花纹）
	for i in 3:
		var ax := (float(i) - 1.0) * hr * 0.22
		_stroke([Vector2(ax, hc.y - hr * 0.66), Vector2(ax * 1.18, hc.y - hr * 0.44)], hxf, accent_color, 2.2, false)
	_draw_face(hxf, hc, hr)


## 脸：两只眼睛（会跟鼠标、会眨）、粉鼻子、ω 嘴、两团腮红。
func _draw_face(hxf: Transform2D, hc: Vector2, hr: float) -> void:
	var eye_y := hc.y - hr * 0.06
	var eye_dx := clampf(_yaw_deg / maxf(head_yaw_deg, 1.0), -1.0, 1.0) * hr * 0.12
	var eye_dy := clampf(_pitch_deg / maxf(head_follow_deg, 1.0), -1.0, 1.0) * hr * 0.10
	# 闭眼程度是**连续值**：0 = 全睁，1 = 闭成一道弯；舔毛时半闭着
	var lid := _blink_k
	if _state == GROOM:
		lid = maxf(lid, 0.85)
	for sx in [-1.0, 1.0]:
		var ec := Vector2(sx * hr * 0.38, eye_y)
		if lid > 0.62:
			_stroke(_arc_pts(ec, hr * 0.20, 0.15 * PI, 0.85 * PI, 6), hxf, pupil_color, 2.4, false)
		else:
			# 眼皮压下来：眼白和瞳孔一起变扁，所以看得见「从眯到闭」的过程
			var open := 1.0 - lid * 0.72
			draw_colored_polygon(_pts(_ellipse_pts(ec, hr * 0.245, hr * 0.275 * open), hxf), _c(eye_white))
			var pc := ec + Vector2(eye_dx, eye_dy * open)
			draw_colored_polygon(_pts(_ellipse_pts(pc, hr * 0.115, hr * 0.145 * open), hxf), _c(pupil_color))
			# 高光：一颗小白点，眼睛立刻活过来
			draw_colored_polygon(_pts(_ellipse_pts(pc + Vector2(-hr * 0.05, -hr * 0.07), hr * 0.048, hr * 0.056 * open, 10), hxf),
				_c(Color(1, 1, 1), 0.95))
	# 鼻子：粉三角，比嘴高一点才看得出是鼻子
	var nose := Vector2(0, hc.y + hr * 0.30)
	draw_colored_polygon(PackedVector2Array([
		hxf * (nose + Vector2(-hr * 0.13, 0)),
		hxf * (nose + Vector2(hr * 0.13, 0)),
		hxf * (nose + Vector2(0, hr * 0.12)),
	]), _c(nose_color))
	# 嘴：ω
	_stroke(_arc_pts(nose + Vector2(-hr * 0.02, hr * 0.12), hr * 0.16, 0.05 * PI, 0.55 * PI, 6),
		hxf, pupil_color, 1.8, false)
	_stroke(_arc_pts(nose + Vector2(hr * 0.02, hr * 0.12), hr * 0.16, 0.45 * PI, 0.95 * PI, 6),
		hxf, pupil_color, 1.8, false)
	# 腮红
	for sx in [-1.0, 1.0]:
		draw_colored_polygon(_pts(_ellipse_pts(Vector2(sx * hr * 0.62, hc.y + hr * 0.26), hr * 0.18, hr * 0.12), hxf),
			_c(blush_color, 0.35))


func _draw_ear(hxf: Transform2D, a: Vector2, b: Vector2, c: Vector2) -> void:
	var tri := PackedVector2Array([hxf * a, hxf * b, hxf * c])
	draw_colored_polygon(tri, _c(accent_color))
	# 内耳：往中心收一圈的浅色小三角（有它耳朵才不像疙瘩）
	var cen := (a + b + c) / 3.0
	draw_colored_polygon(PackedVector2Array([
		hxf * cen.lerp(a, 0.60),
		hxf * cen.lerp(b, 0.56),
		hxf * cen.lerp(c, 0.60),
	]), _c(belly_color, 0.55))
	var line := tri.duplicate()
	line.append(tri[0])
	draw_polyline(line, _c(accent_color.darkened(0.15)), maxf(1.8 * _sc(hxf), 1.0), true)



# ---------------------------------------------------------------- 小工具

## 一条**渐细的粗线**：折线两侧按宽度铺成多边形（尾巴才不像根香肠）
func _taper_poly(pts: PackedVector2Array, w_root: float, w_tip: float) -> PackedVector2Array:
	var n := pts.size()
	if n < 2:
		return pts
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in n:
		var t := float(i) / float(n - 1)
		var w := lerpf(w_root, w_tip, t) * 0.5
		var dir: Vector2
		if i == 0:
			dir = (pts[1] - pts[0]).normalized()
		elif i == n - 1:
			dir = (pts[n - 1] - pts[n - 2]).normalized()
		else:
			dir = (pts[i + 1] - pts[i - 1]).normalized()
		var nrm := Vector2(-dir.y, dir.x) * w
		left.append(pts[i] + nrm)
		right.append(pts[i] - nrm)
	var out := left
	for i in range(right.size() - 1, -1, -1):
		out.append(right[i])
	return out## 一圈椭圆点（画布坐标，还没变换）
func _ellipse_pts(c: Vector2, rx: float, ry: float, seg: int = 28) -> Array:
	var out: Array = []
	for i in seg:
		var a := TAU * float(i) / float(seg)
		out.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return out


## 一段弧的点
func _arc_pts(c: Vector2, r: float, from_rad: float, to_rad: float, seg: int = 10) -> Array:
	var out: Array = []
	for i in seg + 1:
		out.append(c + Vector2(cos(lerpf(from_rad, to_rad, float(i) / float(seg))),
			sin(lerpf(from_rad, to_rad, float(i) / float(seg)))) * r)
	return out


## 一串本地点 → 画布点
func _pts(raw: Array, xf: Transform2D) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in raw:
		out.append(xf * p)
	return out


## 给一串点描边（默认闭合）
func _stroke(raw: Array, xf: Transform2D, col: Color, width: float, close: bool = true) -> void:
	var pts := _pts(raw, xf)
	if pts.size() < 2:
		return
	if close:
		pts.append(pts[0])
	draw_polyline(pts, _c(col), maxf(width * _sc(xf), 1.0), true)


## 这个 transform 大概把东西放大了多少（线宽要跟着）
func _sc(xf: Transform2D) -> float:
	return maxf((xf.x.length() + xf.y.length()) * 0.5, 0.01)


## 带透明度的颜色。整只猫的不透明度**不**在这里乘 —— 那是 self_modulate 的活，
## 这样球、描边、影子才会跟着猫一起淡。
func _c(col: Color, a: float = 1.0) -> Color:
	var out := col
	out.a = clampf(out.a * a, 0.0, 1.0)
	return out