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

## 偏航节点：Room/TANK_Root/Turret_Pivot/Tank_Turret（原点 = 炮塔中心，零位是 -80°）
@export var yaw_node: NodePath = ^"../Room/TANK_Root/Turret_Pivot/Tank_Turret"
## 俯仰枢轴：Room/TANK_Root/Turret_Pivot/Tank_Turret/Barrel_Pivot
@export var barrel_pivot: NodePath = ^"../Room/TANK_Root/Turret_Pivot/Tank_Turret/Barrel_Pivot"

@export_group("限位")
## 偏航范围（相对模型零位，度）。绕炮塔自己中心转，扫一圈也进不了车体，给到 ±170。
@export_range(10.0, 180.0, 1.0) var limit_yaw := 170.0
## 炮管抬起的上限（度）。
@export_range(0.0, 60.0, 1.0) var limit_pitch_up := 35.0
## 炮管压下的下限（度）。
@export_range(-60.0, 0.0, 1.0) var limit_pitch_down := -25.0

@export_group("跟鼠标")
## 每帧把鼠标换算成桌面上一点，炮口追过去。由 house_game 在「轮到你开炮」时打开；
## 关着的时候炮口完全听 aim_at / aim_to / rest 的（不会自己乱动）。
@export var aim_camera: NodePath = ^"../Cameras/CamPlayer"
## 桌面高度（米）：鼠标射线打在这个水平面上。默认 = 桌面（HouseSlots.PILE_CENTER.y）。
@export var aim_plane_y := 0.755
## 跟手速度（弧度/秒）：越大越硬，越小越像云台在慢慢摇。
@export_range(0.5, 40.0, 0.5) var track_speed := 12.0
## 平滑转一次用多久（秒）。aim_to / rotate_to / rest(t) 不传时长时用这个。
@export_range(0.05, 3.0, 0.01) var turn_time := 0.45

@export_group("后坐")
## 开炮时炮管往回缩多少（米）。
@export_range(0.0, 0.1, 0.001) var recoil := 0.018
## 缩回去用多久。
@export_range(0.01, 1.0, 0.01) var recoil_in := 0.05
## 弹回来用多久。
@export_range(0.01, 1.0, 0.01) var recoil_out := 0.22

var _turret: Node3D = null
var _barrel: Node3D = null
var _yaw_rest := 0.0
var _psi0 := 0.0                 ## 偏航为零时炮管的方位角（弧度，atan2(x, z)）
var _barrel_rest_pos := Vector3.ZERO
var _turning := false            ## 正在被 rotate_to 平滑转：这期间别让跟手抢

## 跟鼠标开关（house_game 管的）。关着 = 炮口只认 aim_at / rest。
var tracking := false
## 上一次鼠标打到桌面的那个点（cursor_point() 命中时写进来，给点击判定复用）。
var last_cursor_point := Vector3.ZERO


func _ready() -> void:
	_turret = get_node_or_null(yaw_node) as Node3D
	_barrel = get_node_or_null(barrel_pivot) as Node3D
	if _turret != null:
		_yaw_rest = _turret.rotation.y
	if _barrel != null:
		_barrel_rest_pos = _barrel.position
	_psi0 = _measure_barrel_yaw()


## 量出"零位"时炮管的方位角：炮管沿枢轴局部 -Z 生长，取它的世界朝向即可。
func _measure_barrel_yaw() -> float:
	if _barrel == null:
		return 0.0
	var dir: Vector3 = -_barrel.global_transform.basis.z
	return atan2(dir.x, dir.z)

func ready_to_aim() -> bool:
	return _turret != null and _barrel != null

# ---------------------------------------------------------------- 瞄准

## 把炮口对准世界坐标 target。偏航 / 俯仰分别夹到限位内。
func aim_at(target: Vector3) -> void:
	if not ready_to_aim():
		return
	var d: Vector3 = target - _turret.global_position
	var psi_target := atan2(d.x, d.z)
	var yaw := wrapf(psi_target - _psi0, -PI, PI)
	_set_yaw(yaw)
	var muzzle: Vector3 = _barrel.global_position
	var dd: Vector3 = target - muzzle
	var horiz := Vector2(dd.x, dd.z).length()
	_set_pitch(atan2(dd.y, horiz))

## 直接给角度（测试 / 调试用）。
func set_angles(yaw_rad: float, pitch_rad: float) -> void:
	_set_yaw(yaw_rad)
	_set_pitch(pitch_rad)


## 慢速转到 target（猫的回合必须用它）。
##
## 为什么必须有这个：`aim_at` 是**瞬时写角度**的（`_set_yaw/_set_pitch` 直接赋值），
## 而 HousePresenter 以前只调 aim_at 再 `_tick(aim_t)` 干等 —— 炮塔早就瞬移到位了，
## 玩家看到的就是「画面一跳，炮塔已经在新角度」。这就是「坦克诡异地动了起来」的真身。
func aim_to(target: Vector3, t := -1.0) -> void:
	if not ready_to_aim():
		await get_tree().process_frame
		return
	var want := _desired_angles(target)
	await rotate_to(want.x, want.y, _dur(t))


## 把炮口缓慢旋到（相对零位的偏航, 俯仰）。t <= 0 = 瞬完（自检 / 截图）。
func rotate_to(yaw_rad: float, pitch_rad: float, t := -1.0) -> void:
	if not ready_to_aim():
		await get_tree().process_frame
		return
	var dur := _dur(t)
	var y0 := _turret.rotation.y - _yaw_rest
	var p0 := _barrel.rotation.x
	# 走最短路径：不然「从 +170° 转到 -170°」会绕一整圈。
	var y1 := y0 + wrapf(yaw_rad - y0, -PI, PI)
	var p1 := pitch_rad
	if dur <= 0.0:
		_set_yaw(y1)
		_set_pitch(p1)
		await get_tree().process_frame
		return
	_turning = true
	var tw := create_tween()
	tw.tween_method(
		func(w: float) -> void:
			_set_yaw(lerpf(y0, y1, w))
			_set_pitch(lerpf(p0, p1, w)),
		0.0, 1.0, dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tw.finished
	_turning = false


## 一次旋转 / 后坐要多久（t < 0 用 turn_time）。
func _dur(t: float) -> float:
	return turn_time if t < 0.0 else t


# ---------------------------------------------------------------- 跟鼠标

## 跟鼠标：每帧把光标换算成桌面上一点，炮口用 track_speed 慢慢追过去
## （不是瞬间吸附 —— 玩具坦克的云台在追你，看着才对）。
func _process(delta: float) -> void:
	if not tracking or _turning or not ready_to_aim():
		return
	if not cursor_point(get_viewport().get_mouse_position()):
		return
	var want := _desired_angles(last_cursor_point)
	var cur_yaw := _turret.rotation.y - _yaw_rest
	var cur_pitch := _barrel.rotation.x
	var step := track_speed * delta
	_set_yaw(move_toward(cur_yaw, want.x, step))
	_set_pitch(move_toward(cur_pitch, want.y, step))


## 屏幕坐标 → 桌面（y = aim_plane_y）上的一点，命中就写进 last_cursor_point 并返回 true。
## 不挂碰撞体：headless 里也能直接喂屏幕坐标验。
##
## 先认**当前**相机（CamRig 会推近 / 转头），找不到才退回手摆的 aim_camera ——
## 反过来会让鼠标射线和画面错位（探身时炮口跟不到手）。
func cursor_point(screen: Vector2) -> bool:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		cam = get_node_or_null(aim_camera) as Camera3D
	if cam == null:
		return false
	var from := cam.project_ray_origin(screen)
	var dir := cam.project_ray_normal(screen)
	if absf(dir.y) < 0.000001:
		return false
	var t := (aim_plane_y - from.y) / dir.y
	if t <= 0.0:
		return false
	last_cursor_point = from + dir * t
	return true


## 把炮口指向 target 所需的（偏航, 俯仰），都已经夹到限位内。aim_at 与跟鼠标共用这一份。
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

## 回到模型自带的零位（= 场景打开时看到的样子）。
## t > 0 = 平滑转回去（别瞬移回零位，那也是一次「诡异跳动」）。
func rest(t := 0.0) -> void:
	if _barrel != null:
		_barrel.position = _barrel_rest_pos
	if t > 0.0:
		await rotate_to(0.0, 0.0, t)
		return
	if _turret != null:
		_turret.rotation.y = _yaw_rest
	if _barrel != null:
		_barrel.rotation.x = 0.0

func _set_yaw(rad: float) -> void:
	var lim := deg_to_rad(limit_yaw)
	_turret.rotation.y = _yaw_rest + clampf(rad, -lim, lim)

func _set_pitch(rad: float) -> void:
	_barrel.rotation.x = clampf(rad, deg_to_rad(limit_pitch_down), deg_to_rad(limit_pitch_up))

# ---------------------------------------------------------------- 开炮

## 炮口的世界坐标（给火光 / 命中点用）。
func muzzle_position() -> Vector3:
	if _barrel == null:
		return global_position
	return _barrel.global_position - _barrel.global_transform.basis.z * 0.19

## 后坐：炮管往回缩再弹回来。anim = false 时瞬完（headless / 自检）。
func fire(anim := true) -> void:
	if _barrel == null:
		if anim:
			await get_tree().process_frame
		return
	if not anim:
		_barrel.position = _barrel_rest_pos
		await get_tree().process_frame
		return
	var tw := create_tween()
	tw.tween_property(_barrel, "position", _barrel_rest_pos + Vector3(0, 0, recoil), recoil_in)
	tw.tween_property(_barrel, "position", _barrel_rest_pos, recoil_out)
	await tw.finished
