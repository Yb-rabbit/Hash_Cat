class_name CamRig
extends Camera3D
## 单席位「眼线」相机：全场唯一在输出的那台。
##
## 规矩（P1 的核心，别退化）：
##   - Cameras/ 下你手摆的机位只是**姿势**，不是切点。本文件只读它们，一个字节都不写回去。
##     （旧的 HousePresenter._ease_in 会改 CamCount/CamFire 的 fov/position，
##       下一拍被打断就会永久偏移 —— 这个坑在这儿填掉。）
##   - 姿势之间一律**连续移动**：位置 lerp、朝向 slerp、fov lerp，TRANS_SINE / EASE_IN_OUT。
##     位移都压在「人坐在椅子上能做的动作」范围内：探身 0.8m / 转头 30° / 后仰 0.1m。
##   - 站着不动的那些秒由**呼吸**承担（参数和 house_entry 同一套），别让画面死掉。
##   - 绝不「飞天」：overview 那台 2.85 米高的俯视不属于人，留给 P3 的倒地。
##
## 用法（都是可以 await 的）：
##     await rig.goto_camera(cam_count, 0.7)        # 探身过去看计分机
##     await rig.look(-6.0, 0.16, 0.0, -6.0, 0.6)   # 从座位低头凑近空桌
##     await rig.goto_seat()                        # 回座位
##
## 坐标系约定（look 的四个参数）：
##   fov_delta < 0 = 推近（视野变窄）；dolly > 0 = 沿新朝向前移（探身）
##   yaw_deg   > 0 = 向左转头；        pitch_deg > 0 = 抬头

@export_group("开关")
## 关掉 = 所有移动瞬完（headless / 自检 / 截图）。
@export var anim := true

@export_group("呼吸（座位常开）")
## 关掉 = 画面完全静止（截图用）。
@export var breathe := true
## 上下浮动幅度（米）。
@export_range(0.0, 0.05, 0.001) var breathe_meters := 0.004
## 左右 / 俯仰摆动的幅度（度）。
@export_range(0.0, 3.0, 0.01) var breathe_degrees := 0.12
## 一个完整来回多少秒。
@export_range(1.0, 12.0, 0.1) var breathe_period := 6.0

@export_group("时长")
## 默认一次挪动用多久（秒）。单次调用可以传自己的 t。
@export var move_time := 0.7

var _seat := Transform3D.IDENTITY      ## 座位基准位姿（bind_seat 记下来，只读）
var _seat_fov := 70.0
var _base := Transform3D.IDENTITY      ## 当前该站的位姿（呼吸只叠在它上面）
var _base_fov := 70.0
var _tw: Tween = null
var _moving := false
var _move_id := 0                      ## 每次移动自增：被打断的旧协程看到它变了就退出
var _t := 0.0
var _breathing := false


func _ready() -> void:
	# 自己的位姿就是座位基准（tscn 里和 Cameras/CamPlayer 摆成一样）。
	# 真正落座那一刻 HousePresenter 会再 bind_seat 一次，以手摆的 CamPlayer 为准。
	_seat = global_transform
	_seat_fov = fov
	_base = _seat
	_base_fov = _seat_fov


# ---------------------------------------------------------------- 座位

## 记下「座位」是哪台机位（之后 goto_seat / look 都以它为基准）。
func bind_seat(cam: Camera3D) -> void:
	if cam == null:
		return
	_seat = cam.global_transform
	_seat_fov = cam.fov
	_base = _seat
	_base_fov = _seat_fov


## 接管画面：瞬移到 cam 的位姿并抢 current（进场交棒用；那一刻两者位姿本来就重合）。
func adopt(cam: Camera3D) -> void:
	if cam == null:
		return
	_kill()
	global_transform = cam.global_transform
	fov = cam.fov
	_base = global_transform
	_base_fov = fov
	make_current()
	_breathing = breathe


# ---------------------------------------------------------------- 移动

## 回座位。
func goto_seat(t := -1.0) -> void:
	await move_to(_seat, _seat_fov, _dur(t))


## 移到某台机位的姿势（只读它，不改它）。
func goto_camera(cam: Camera3D, t := -1.0) -> void:
	if cam == null:
		await get_tree().process_frame
		return
	await move_to(cam.global_transform, cam.fov, _dur(t))


## 从座位偏移出一个姿势：转头 / 抬头 / 探身 / 推近。
## 结束后停在那个姿势上，要回去调 goto_seat()。
func look(fov_delta := 0.0, dolly := 0.0, yaw_deg := 0.0, pitch_deg := 0.0, t := -1.0) -> void:
	var basis := _seat.basis \
		* Basis(Vector3.UP, deg_to_rad(yaw_deg)) \
		* Basis(Vector3.RIGHT, deg_to_rad(pitch_deg))
	var origin := _seat.origin + (-basis.z) * dolly
	await move_to(Transform3D(basis, origin), _seat_fov + fov_delta, _dur(t))


## 直接给姿势（给以后要动画驱动的时候用）。
func move_to(to: Transform3D, to_fov: float, t := -1.0) -> void:
	_kill()
	_move_id += 1
	var my := _move_id
	_base = to
	_base_fov = to_fov
	var from := global_transform
	var from_fov := fov
	var dur := _dur(t)
	if not anim or dur <= 0.0:
		_apply(from, to, from_fov, to_fov, 1.0)
		await get_tree().process_frame
		return
	_moving = true
	_tw = create_tween()
	_tw.tween_method(
		func(w: float) -> void: _apply(from, to, from_fov, to_fov, w),
		0.0, 1.0, dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	# 必须由 tween 自己收尾把 _moving 放掉，否则下面的轮询永远等不到它变 false（死锁）。
	_tw.tween_callback(func() -> void: _moving = false)
	# 轮询而不是 await tween.finished：被打断时 finished 永远不会发，await 会挂死。
	while _moving and my == _move_id and is_inside_tree():
		await get_tree().process_frame
	if my != _move_id:
		return
	_moving = false
	_apply(from, to, from_fov, to_fov, 1.0)     # 精确落位，抹掉插值误差


## 立刻到终点（跳过用）。
func finish_now() -> void:
	_kill()
	global_transform = _base
	fov = _base_fov


func moving() -> bool:
	return _moving


func _kill() -> void:
	if _tw != null and _tw.is_valid():
		_tw.kill()
	_tw = null
	_moving = false


func _dur(t: float) -> float:
	return move_time if t < 0.0 else t


func _apply(from: Transform3D, to: Transform3D, f0: float, f1: float, w: float) -> void:
	var q := Quaternion(from.basis).slerp(Quaternion(to.basis), w)
	global_transform = Transform3D(Basis(q).orthonormalized(), from.origin.lerp(to.origin, w))
	fov = lerpf(f0, f1, w)


# ---------------------------------------------------------------- 呼吸

## 站着不动的时候，让画面活着（只叠在 _base 上，不改 _base 本身）。
func _process(delta: float) -> void:
	if _moving or not _breathing:
		return
	_t += delta
	var w := sin(TAU * _t / maxf(breathe_period, 0.01))
	var rad := deg_to_rad(breathe_degrees) * w
	var basis := _base.basis * Basis(Vector3.UP, rad) * Basis(Vector3.RIGHT, -rad * 0.6)
	global_transform = Transform3D(basis, _base.origin + _base.basis.y * (breathe_meters * w))
