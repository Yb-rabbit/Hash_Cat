class_name HouseTurret
extends Node3D
## 桌上那台玩具坦克的炮台（偏航）与炮管（俯仰）。
##
## 偏航必须转 Tank_Turret，**不能转 Turret_Pivot**：
##   Turret_Pivot 的原点在 (0, 0.062, 0.0074)（车体中心），而炮塔挂在它下面
##   T=(-0.0945, 0, 0.1392) —— 离转轴 0.168m。绕它转 = 让炮塔划半径 0.168m 的圆弧，
##   90° 甩出 0.247m、180° 甩出 0.337m，整个炮塔飞离车体（实测过，别回退）。
##   Tank_Turret 自己的原点就在炮塔中心（离车体中心只差 8mm），绕它转才是原地转。
## 车体、履带、Turret_Pivot 一律不动（轮子不归这里管）。
##
## 这里只负责"炮口朝哪、开炮的后坐"，不判断打谁、打没打中。
##
## ══ 关于「动」：只锁定，不追鼠标 ══
## 以前 _process() 每帧把鼠标投到桌面、用 track_speed 追过去（12 rad/s ≈ 一秒转两圈），
## 炮管满桌乱甩 —— 既多动，又没有「检测到目标」那一拍。现在只有四个**离散**动作，
## 其余时间一动不动（连待机呼吸都没有：它是一台停着的玩具）：
##   rest()       停在那儿（水平、静止）
##   hold_ready() 点了坦克 = 环出现 = 准备攻击 → 抬到 ready_pitch
##   lock_to()    鼠标靠近某个目标环 = 转过去（按角度算时长，缓入缓出）
##   nod()        锁上那一瞬间炮管点一下头（"上膛"）
##
## 另外**换手那一拍不指向任何人**：present_handoff 只调 rest()（零位 = 没在瞄谁）。
## 以前换手会把炮口扫向对面那一侧的座位，于是「车」总抢在猫前面动手（玩家叫停了）——
## 见 争议.md 二十九。
##
## ══ 关于「转多快」：它是坦克，不是雷达炮 ══
## 以前所有旋转都是「固定时长 + EASE_OUT」：0.12 秒转 150°，而且是**一开步就最快**。
## 那就不是重物，是云台 —— 压迫感全丢在这儿。
## 现在的规矩（全都是 @export，一行能调）：
##   1. **时长按角度算**：t = 角度 / max_speed_deg，夹在 [min_turn_t, max_turn_t]。
##      转得越远越久，所以「甩一圈」和「微调 5°」看起来是两种动作。
##   2. **缓入缓出**（三次）：起手慢慢咬合 → 中间匀速 → 收尾压住再停。
##   3. **两轴分开**：炮塔（偏航，质量大）慢，炮管（俯仰，轻）按 pitch_ratio 快一点，
##      所以是「车身先摆过去、炮管后跟上」，不是两根轴被一根进度条拽着走。
## 开炮时 aim_to() 的目标和 lock_to() 是同一个锚点，所以**开炮那一下没有额外旋转**，
## 直接后坐 —— 因果一眼看明白。

## 偏航节点：Room/TANK_Root/Turret_Pivot/Tank_Turret（原点 = 炮塔中心，零位是 -80°）
@export var yaw_node: NodePath = ^"../Room/TANK_Root/Turret_Pivot/Tank_Turret"
## 俯仰枢轴：Room/TANK_Root/Turret_Pivot/Tank_Turret/Barrel_Pivot
@export var barrel_pivot: NodePath = ^"../Room/TANK_Root/Turret_Pivot/Tank_Turret/Barrel_Pivot"

@export_group("车体")
## 车体根节点（整台坦克都在它下面）。缩放是**绕它的原点**做的，
## 而那个原点正好在履带底面（= 桌面 y=0.75），所以放大不会陷进桌子、也不会浮起来。
@export var body_node: NodePath = ^"../Room/TANK_Root"
## 车体放大倍数（1 = 原尺寸）。实测：车体 0.144 × 0.047 × 0.267 m、炮管 0.189 m ——
## 桌面上一台 27cm 的玩具，1.25 之后 34cm，横向仍离弹药箱（x=0.90）7cm。
@export_range(0.5, 3.0, 0.01) var body_scale := 1.25

@export_group("限位")
## 偏航范围（相对模型零位，度）。绕炮塔自己中心转，扫一圈也进不了车体，给到 ±170。
@export_range(10.0, 180.0, 1.0) var limit_yaw := 170.0
## 炮管抬起的上限（度）。
@export_range(0.0, 60.0, 1.0) var limit_pitch_up := 35.0
## 炮管压下的下限（度）。
## **-6 而不是 -25**：模型静止时炮管是水平的，可目标点（桌面 / 自己那侧的环）在炮管
## 下方 8cm 处，算出来是 -10°…-25°，看着就是"炮口老戳着桌子"，一点压迫感都没有。
@export_range(-60.0, 0.0, 1.0) var limit_pitch_down := -6.0

@export_group("锁定")
## 点了坦克（环出现）之后炮口抬到多少度 = "准备攻击"的姿势。
@export_range(0.0, 30.0, 0.5) var ready_pitch := 3.0
## 点头：炮管往回缩多少（米）。
@export_range(0.0, 0.05, 0.001) var nod_dist := 0.006
## 点头用多久（秒）。
@export_range(0.03, 1.0, 0.01) var nod_time := 0.12

@export_group("转速（坦克不是雷达炮）")
## 炮塔角速度上限（度/秒）。**时长是按角度算的**：转多远就转多久。
@export_range(5.0, 360.0, 0.5) var max_speed_deg := 42.0
## 一次旋转的最短时长（秒）：小角度也得磨这么久，不然还是"啪"一下。
@export_range(0.05, 2.0, 0.01) var min_turn_t := 0.30
## 一次旋转的最长时长（秒）：转满射界到这儿为止，别让一枪等太久。
@export_range(0.2, 6.0, 0.05) var max_turn_t := 1.60
## 炮管（俯仰）比炮塔（偏航）快多少：1 = 同步，0.55 = 车身先摆过去、炮管后跟上。
@export_range(0.1, 1.0, 0.01) var pitch_ratio := 0.55
## 炮管时长的下限 / 上限（秒）：夹在「偏航时长 × pitch_ratio」上。
@export_range(0.05, 1.0, 0.01) var min_pitch_t := 0.12
@export_range(0.05, 2.0, 0.01) var max_pitch_t := 0.60
## 起步先反着磨多少度再转过去（齿轮咬合感）。0 = 不做（默认关）。
@export_range(0.0, 5.0, 0.1) var coil_deg := 0.0

@export_group("后坐")
## 开炮时炮管往回缩多少（米）。
@export_range(0.0, 0.1, 0.001) var recoil := 0.018
## 缩回去用多久。
@export_range(0.01, 1.0, 0.01) var recoil_in := 0.05
## 弹回来用多久。
@export_range(0.01, 1.0, 0.01) var recoil_out := 0.22

## 炮管长度（米，原尺寸）：muzzle_position() 用它算炮口在哪。
const BARREL_LEN := 0.19

var _turret: Node3D = null
var _barrel: Node3D = null
var _yaw_rest := 0.0
var _psi0 := 0.0                 ## 偏航为零时炮管的方位角（弧度，atan2(x, z)）
var _barrel_rest_pos := Vector3.ZERO
var _scale := 1.0                ## 车体的世界缩放（炮管长度 / 火光位置按它折算）
var _turning := false            ## 正在被 rotate_to 平滑转
var _resting := false            ## 正在回零位（重复的 rest() 不重启，否则中途会"顿"一下）
var _tw: Tween = null
var _turn_id := 0                ## 代际号：被打断的旧旋转自己退出，不抢新的一轮
var _nod_tw: Tween = null


func _ready() -> void:
	_apply_body_scale()
	_turret = get_node_or_null(yaw_node) as Node3D
	_barrel = get_node_or_null(barrel_pivot) as Node3D
	if _turret != null:
		_yaw_rest = _turret.rotation.y
	if _barrel != null:
		_barrel_rest_pos = _barrel.position
	_psi0 = _measure_barrel_yaw()


## 放大车体。绕 TANK_Root 自己的原点缩放 —— 那个原点正好在履带底面，
## 所以放大后履带还踩在桌面（y = 0.75）上，不会陷进去、也不会浮起来。
func _apply_body_scale() -> void:
	var body := get_node_or_null(body_node) as Node3D
	if body == null:
		return
	if not is_equal_approx(body_scale, 1.0):
		body.scale = body.scale * body_scale
	_scale = maxf(body.global_transform.basis.get_scale().x, 0.001)
	print("[3d] 坦克车体 ×%.2f（炮管 %.3fm）" % [_scale, BARREL_LEN * _scale])


## 量出"零位"时炮管的方位角：炮管沿枢轴局部 -Z 生长，取它的世界朝向即可。
func _measure_barrel_yaw() -> float:
	if _barrel == null:
		return 0.0
	var dir: Vector3 = -_barrel.global_transform.basis.z
	return atan2(dir.x, dir.z)

func ready_to_aim() -> bool:
	return _turret != null and _barrel != null

# ---------------------------------------------------------------- 瞄准

## 把炮口对准世界坐标 target（瞬时）。偏航 / 俯仰分别夹到限位内。测试 / 调试用。
func aim_at(target: Vector3) -> void:
	if not ready_to_aim():
		return
	var want := _desired_angles(target)
	_set_yaw(want.x)
	_set_pitch(want.y)

## 直接给角度（测试 / 调试用）。
func set_angles(yaw_rad: float, pitch_rad: float) -> void:
	_set_yaw(yaw_rad)
	_set_pitch(pitch_rad)


## 转到 target（按角度算时长、缓入缓出）。交接 / 开炮走这个。
##
## 为什么必须有这个：`aim_at` 是**瞬时写角度**的（`_set_yaw/_set_pitch` 直接赋值），
## 而 HousePresenter 以前只调 aim_at 再 `_tick(aim_t)` 干等 —— 炮塔早就瞬移到位了，
## 玩家看到的就是「画面一跳，炮塔已经在新角度」。这就是「坦克诡异地动了起来」的真身。
func aim_to(target: Vector3, t := -1.0) -> void:
	if not ready_to_aim():
		await get_tree().process_frame
		return
	var want := _desired_angles(target)
	await rotate_to(want.x, want.y, t)


## 锁上焦点：转到 target。
## 和 aim_to 的区别只剩语义（「检测到目标」vs「要开炮了」）——
## **转速跟 aim_to 一样是坦克的转速**：以前这里是 0.12 秒 EASE_OUT（"啪"地到位），
## 那读起来是雷达炮/云台，不是一台坐在桌上的铁疙瘩。
func lock_to(target: Vector3, t := -1.0) -> void:
	if not ready_to_aim():
		await get_tree().process_frame
		return
	var want := _desired_angles(target)
	await rotate_to(want.x, want.y, t)


## 待发姿势：点了坦克、环亮着、还没指到任何一个环 —— 抬到 ready_pitch 停住。
func hold_ready(t := -1.0) -> void:
	if not ready_to_aim():
		await get_tree().process_frame
		return
	await rotate_to(0.0, deg_to_rad(ready_pitch), t)


## 点头：炮管缩一下再推回去 —— 锁上目标那一瞬间的「上膛」。
func nod() -> void:
	if _barrel == null:
		return
	if _nod_tw != null and _nod_tw.is_valid():
		_nod_tw.kill()
	_barrel.position = _barrel_rest_pos
	var in_t := maxf(nod_time * 0.45, 0.01)
	_nod_tw = create_tween()
	_nod_tw.tween_property(_barrel, "position", _barrel_rest_pos + Vector3(0, 0, nod_dist), in_t)
	_nod_tw.tween_property(_barrel, "position", _barrel_rest_pos, maxf(nod_time - in_t, 0.01))


## 把炮口旋到（相对零位的偏航, 俯仰）。
## t < 0 = 按角度自己算（默认，坦克转速）；t = 0 = 瞬完（自检 / 截图）。
##
## 打断安全：锁定时鼠标在环边缘一抖就会换来一个新目标，所以这里必须
##   1) 先 kill 上一次的 tween（不然两条 tween 同时写角度，互相拉扯）
##   2) 用代际号 + 轮询收尾（被打断的旧协程自己 return，不会把 _turning 卡成 true）
##
## 缓动不走 Tween 的 trans/ease，而是自己算：因为**两根轴要各走各的进度**
## （炮塔慢、炮管快），一个 tween 只能给一个进度值。
func rotate_to(yaw_rad: float, pitch_rad: float, t := -1.0) -> void:
	if not ready_to_aim():
		await get_tree().process_frame
		return
	var y0 := _turret.rotation.y - _yaw_rest
	var p0 := _barrel.rotation.x
	# 走最短路径：不然「从 +170° 转到 -170°」会绕一整圈。
	var y1 := y0 + wrapf(yaw_rad - y0, -PI, PI)
	var p1 := pitch_rad
	var dy := y1 - y0
	var dur := _auto_dur(dy) if t < 0.0 else maxf(t, 0.0)
	var pdur := clampf(dur * pitch_ratio, min_pitch_t, max_pitch_t)
	_kill_turn()
	if dur <= 0.0:
		_set_yaw(y1)
		_set_pitch(p1)
		await get_tree().process_frame
		return
	if absf(rad_to_deg(dy)) >= 1.0:
		print("[3d] 炮塔 %.0f° → %.2fs（上限 %.0f°/s）" % [
			rad_to_deg(dy), dur, max_speed_deg,
		])
	_turn_id += 1
	var my := _turn_id
	_turning = true
	# 起步先反磨一点 = 齿轮咬合。coil_deg = 0 时这一项恒为 0（默认关）。
	var coil := 0.0
	if coil_deg > 0.0 and absf(dy) > 0.001:
		coil = -deg_to_rad(coil_deg) / absf(dy) * (1.0 if dy >= 0.0 else -1.0)
	_tw = create_tween()
	_tw.tween_method(
		func(el: float) -> void:
			var wy := _ease_io(el / dur)
			var wp := _ease_io(el / pdur)
			if coil != 0.0:
				wy += coil * sin(PI * clampf(el / (dur * 0.22), 0.0, 1.0))
			_set_yaw(lerpf(y0, y1, wy))
			_set_pitch(lerpf(p0, p1, wp)),
		0.0, dur, dur)
	# 由 tween 自己收尾（被打断时 finished 永远不发，只能靠它 + 代际号）。
	_tw.tween_callback(func() -> void:
		if my == _turn_id:
			_turning = false)
	while _turning and my == _turn_id and is_inside_tree():
		await get_tree().process_frame
	if my != _turn_id:
		return
	_set_yaw(y1)
	_set_pitch(p1)


func _kill_turn() -> void:
	if _tw != null and _tw.is_valid():
		_tw.kill()
	_tw = null
	_turning = false


## 缓入缓出（三次）。**重物的关键**：起手慢慢咬合 → 中间匀速 → 收尾压住再停。
## 以前用 EASE_OUT（一开步就最快），看着就是雷达炮 / 云台。
func _ease_io(x: float) -> float:
	var v := clampf(x, 0.0, 1.0)
	if v < 0.5:
		return 4.0 * v * v * v
	return 1.0 - pow(-2.0 * v + 2.0, 3.0) * 0.5


## 按角度算一次旋转要多久：t = 角度 / 上限速度，夹在 [min_turn_t, max_turn_t]。
func _auto_dur(dyaw: float) -> float:
	var deg := absf(rad_to_deg(dyaw))
	return clampf(deg / maxf(max_speed_deg, 1.0), min_turn_t, max_turn_t)


## 把炮口指向 target 所需的（偏航, 俯仰），都已经夹到限位内。
## aim_at / aim_to / lock_to / hold_ready 共用这一份（限位只在这里夹一次）。
func _desired_angles(target: Vector3) -> Vector2:
	var d: Vector3 = target - _turret.global_position
	var psi_target := atan2(d.x, d.z)
	var lim := deg_to_rad(limit_yaw)
	var yaw := clampf(wrapf(psi_target - _psi0, -PI, PI), -lim, lim)
	var muzzle: Vector3 = _barrel.global_position
	var dd: Vector3 = target - muzzle
	var horiz := Vector2(dd.x, dd.z).length()
	var pitch := clampf(atan2(dd.y, horiz), deg_to_rad(limit_pitch_down), deg_to_rad(limit_pitch_up))
	return Vector2(yaw, pitch)


func yaw() -> float:
	return 0.0 if _turret == null else _turret.rotation.y

func pitch() -> float:
	return 0.0 if _barrel == null else _barrel.rotation.x

## 回到模型自带的零位（水平、静止）= "没在瞄任何人"。
## t < 0（默认）= 按角度慢慢转回去；t = 0 = 瞬间归位（只在自检 / 截图里用）；
## t > 0 = 指定时长。**别再用 0.3 / 0.35 这种小数字**：52° 走 0.35 秒就是 150°/s，
## 比瞄准还快 —— 一台坦克打完不该"啪"地弹回去。
func rest(t := -1.0) -> void:
	if _barrel != null:
		_barrel.position = _barrel_rest_pos
	if t == 0.0:
		_resting = false
		_kill_turn()
		if _turret != null:
			_turret.rotation.y = _yaw_rest
		if _barrel != null:
			_barrel.rotation.x = 0.0
		return
	# 已经在往回走了：**别再起一条**。第二轮 rest() 会把正在走的缓动掐掉、
	# 从当前角度重新开始缓入 —— 画面上就是"转到一半顿一下"。
	if _resting:
		return
	_resting = true
	await rotate_to(0.0, 0.0, t)
	_resting = false


func _set_yaw(rad: float) -> void:
	var lim := deg_to_rad(limit_yaw)
	_turret.rotation.y = _yaw_rest + clampf(rad, -lim, lim)

func _set_pitch(rad: float) -> void:
	_barrel.rotation.x = clampf(rad, deg_to_rad(limit_pitch_down), deg_to_rad(limit_pitch_up))

# ---------------------------------------------------------------- 开炮

## 炮口的世界坐标（给火光 / 命中点用）。
## BARREL_LEN 是原尺寸的炮管长（0.19 m），放大后要乘车体缩放 —— 不然火光会亮在炮管里面。
func muzzle_position() -> Vector3:
	if _barrel == null:
		return global_position
	return _barrel.global_position - _barrel.global_transform.basis.z * (BARREL_LEN * _scale)

## 后坐：炮管往回缩再弹回来。anim = false 时瞬完（headless / 自检）。
## amount = 幅度倍率：1 = 实弹；0.2 左右 = 空包（没火、只有机械松动那一下）。
func fire(anim := true, amount := 1.0) -> void:
	if _barrel == null:
		if anim:
			await get_tree().process_frame
		return
	if _nod_tw != null and _nod_tw.is_valid():
		_nod_tw.kill()
	_barrel.position = _barrel_rest_pos
	if not anim:
		await get_tree().process_frame
		return
	var kick := recoil * clampf(amount, 0.0, 2.0)
	var tw := create_tween()
	tw.tween_property(_barrel, "position", _barrel_rest_pos + Vector3(0, 0, kick), recoil_in)
	tw.tween_property(_barrel, "position", _barrel_rest_pos, recoil_out)
	await tw.finished
