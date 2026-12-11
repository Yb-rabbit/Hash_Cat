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

@export_group("转头（face：坐在椅子上只能转这么多）")
## 一次转头最多转多少度（正负都夹在这里）—— 人不会在椅子上转 180°。
@export_range(5.0, 90.0, 1.0) var face_max_yaw := 32.0
## 抬头 / 低头的上限（度）。
@export_range(0.0, 45.0, 1.0) var face_pitch_up := 18.0
@export_range(0.0, 60.0, 1.0) var face_pitch_down := 30.0
## 目标离自己太近（米）时方向没有意义 → 不转头，保持这个俯角（打自己那一枪）。
@export_range(0.0, 1.0, 0.01) var face_near_ignore := 0.35
@export var face_pitch_fallback := -3.0

@export_group("震屏（叠在 _base 上的偏移层，不改 _base）")
## 命中：位移幅度（米）/ 频率（Hz）/ 时长（秒）。
@export_range(0.0, 0.1, 0.001) var shake_hit_amp := 0.010
@export_range(1.0, 40.0, 0.5) var shake_hit_hz := 16.0
@export_range(0.02, 2.0, 0.01) var shake_hit_t := 0.18
## 「噩梦醒来」：幅度更大、频率更低、抖得更久，再加一点滚转。
@export_range(0.0, 0.2, 0.001) var shake_wake_amp := 0.018
@export_range(1.0, 30.0, 0.5) var shake_wake_hz := 9.5
@export_range(0.05, 3.0, 0.01) var shake_wake_t := 0.55
## 「醒来」的滚转幅度（度）。命中不用它。
@export_range(0.0, 5.0, 0.05) var shake_wake_roll := 0.8

@export_group("受击（玩家挨打：硬推）")
## 被撞歪多少度（左右 / 俯仰），往后仰多少米，FOV 散开多少度，推这一下用多久。
@export var impact_yaw := 6.0
@export var impact_pitch := 4.0
@export var impact_back := 0.06
@export var impact_fov := 14.0
@export_range(0.02, 0.5, 0.01) var impact_t := 0.09

@export_group("对面挨打（慢半拍的余震）")
## 延迟多久才开始抖（秒）—— 让「炮响」先落地，镜头才反应过来。
@export_range(0.0, 0.6, 0.01) var foe_shake_delay := 0.16
@export_range(0.0, 0.1, 0.001) var foe_shake_amp := 0.014
@export_range(1.0, 20.0, 0.5) var foe_shake_hz := 4.0
@export_range(0.2, 3.0, 0.01) var foe_shake_t := 1.20
@export_range(0.0, 5.0, 0.05) var foe_shake_roll := 0.45

@export_group("点头（嚼东西 / 打瞌睡：只有上下，绝不歪头）")
## 关掉 = 一点点头都没有（截图对照用）。
@export var nod_enabled := true

var _seat := Transform3D.IDENTITY      ## 座位基准位姿（bind_seat 记下来，只读）
var _seat_fov := 70.0
var _base := Transform3D.IDENTITY      ## 当前该站的位姿（呼吸只叠在它上面）
var _base_fov := 70.0
var _tw: Tween = null
var _moving := false
var _move_id := 0                      ## 每次移动自增：被打断的旧协程看到它变了就退出
var _t := 0.0
var _breathing := false
## 呼吸幅度倍数（1 = 场景里配的那个数）。结算抬升把机位拉到全景之后，人和桌子在
## 画面里都变小了，同样的 breathe_degrees 就看不出来 —— 见 breathe_to()。
var _breathe_scale := 1.0
var _sh_amp := 0.0                     ## 震屏：幅度（米）
var _sh_hz := 12.0
var _sh_roll := 0.0                    ## 震屏：滚转（度）
var _sh_left := 0.0                    ## 震屏：还剩多久
var _sh_len := 0.0
var _sh_t := 0.0
## 点头层（和震屏同一层：只叠在 _base 上，不改座位）。
## 单开一层是因为「上下点头」和「乱抖」是两件事：震屏两根轴各用各的频率、还有滚转，
## 读起来是"被撞了"；点头只有**俯仰一根轴的正弦**，读起来是"在嚼东西"。
var _nod_deg := 0.0
var _nod_hz := 1.0
var _nod_left := 0.0
var _nod_len := 0.0
var _nod_t := 0.0
var _nod_active := false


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


## 已经站在这个姿势上了吗（位置 / 朝向 / fov 都在误差内）。
##
## 给 ShotDirector 用：`count → count`（受击掉血之后紧接着装填）、
## `座位 → 座位`（回座位再回座位）这类「原地重播」以前会白等一整个 blend_time ——
## 0.7 秒画面一动不动，读起来像卡了一下，还会把「一局切了几次镜头」灌水。
## 比较的是 `_base`（该站的姿势），不是当前帧的 transform：呼吸 / 震屏 / 点头
## 都是叠在它上面的偏移层，不该影响「我是不是已经在这儿」的判断。
func near_pose(xf: Transform3D, to_fov: float, eps_m := 0.02, eps_deg := 1.0) -> bool:
	if _base.origin.distance_to(xf.origin) > eps_m:
		return false
	if absf(_base_fov - to_fov) > 0.5:
		return false
	var a := _base.basis.z.normalized().angle_to(xf.basis.z.normalized())
	return rad_to_deg(a) <= eps_deg


## 从座位偏移出一个姿势：转头 / 抬头 / 探身 / 推近。
## 结束后停在那个姿势上，要回去调 goto_seat()。
func look(fov_delta := 0.0, dolly := 0.0, yaw_deg := 0.0, pitch_deg := 0.0, t := -1.0) -> void:
	var basis := _seat.basis \
		* Basis(Vector3.UP, deg_to_rad(yaw_deg)) \
		* Basis(Vector3.RIGHT, deg_to_rad(pitch_deg))
	var origin := _seat.origin + (-basis.z) * dolly
	await move_to(Transform3D(basis, origin), _seat_fov + fov_delta, _dur(t))


## 坐在座位上**原地转头**对准某个世界点（不换机位、不位移，只有转头 + 推近）。
##
## 为什么要有它：开炮那一拍要把镜头对准受害者，而受害者的位置来自场景里的机位
## （aim_shot_player / aim_shot_ai）—— 把角度写死成数字，迟早跟手摆的机位对不上。
## 转头幅度一律夹在 face_max_yaw / face_pitch_* 里：人坐在椅子上就转这么多，
## 超出部分不硬拧（拧了就变成"云台"，也会把画面转到看不出来是什么）。
func face(point: Vector3, fov_delta := 0.0, dolly := 0.0, t := -1.0) -> void:
	var v: Vector3 = _seat.basis.inverse() * (point - _seat.origin)
	var horiz := Vector2(v.x, v.z).length()
	if horiz < face_near_ignore:
		# 目标几乎就在自己身上（打自己那一枪）：方向没有意义，保持原来的俯角。
		await look(fov_delta, dolly, 0.0, face_pitch_fallback, t)
		return
	var yaw := clampf(rad_to_deg(atan2(-v.x, -v.z)), -face_max_yaw, face_max_yaw)
	var pitch := clampf(rad_to_deg(atan2(v.y, horiz)), -face_pitch_down, face_pitch_up)
	await look(fov_delta, dolly, yaw, pitch, t)


## 直接给姿势（给以后要动画驱动的时候用）。
func move_to(to: Transform3D, to_fov: float, t := -1.0, trans := Tween.TRANS_SINE, ease := Tween.EASE_IN_OUT) -> void:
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
		0.0, 1.0, dur).set_trans(trans).set_ease(ease)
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


# ---------------------------------------------------------------- 震屏

## 命中：短促、高频、左右为主的一下（"被打到了"）。
func shake_impact() -> void:
	shake(shake_hit_amp, shake_hit_hz, shake_hit_t, 0.0)


## 噩梦醒来：低频、两轴乱、带轻微滚转、拖得更久（黑屏睁开之后用）。
func shake_wake() -> void:
	shake(shake_wake_amp, shake_wake_hz, shake_wake_t, shake_wake_roll)


## 起一次抖动。后一次直接顶掉前一次（不然两段叠一起会抖成一片糊）。
func shake(amp: float, hz: float, t: float, roll_deg := 0.0) -> void:
	if amp <= 0.0 or t <= 0.0:
		return
	_sh_amp = amp
	_sh_hz = maxf(hz, 1.0)
	_sh_roll = roll_deg
	_sh_len = t
	_sh_left = t
	_sh_t = 0.0


## 现在抖得多狠（1 = 刚起，0 = 停）。
func shake_strength() -> float:
	if _sh_left <= 0.0 or _sh_len <= 0.0:
		return 0.0
	return clampf(_sh_left / _sh_len, 0.0, 1.0)


func shaking() -> bool:
	return _sh_left > 0.0


## 上下点头：**只有俯仰一根轴**，正弦、幅度按剩余时间线性收掉（自己会停）。
## deg = 幅度（度），hz = 每秒几下，t = 点多久（秒）。
##
## 为什么不做成「歪头 + 滚转」：镜头绕视轴一转，观众读到的是"镜子歪了 / 天旋地转"，
## 不是"头在上下点"。3D 里"嚼东西"只能由**俯仰**说（猫那边 chew() 也是俯仰）。
func nod(deg: float, hz: float, t: float) -> void:
	if not nod_enabled or deg <= 0.0 or t <= 0.0:
		return
	_nod_deg = deg
	_nod_hz = maxf(hz, 0.1)
	_nod_len = t
	_nod_left = t
	_nod_t = 0.0
	_nod_active = true


## 现在点得多狠（1 = 刚起，0 = 停）。
func nod_strength() -> float:
	if _nod_left <= 0.0 or _nod_len <= 0.0:
		return 0.0
	return clampf(_nod_left / _nod_len, 0.0, 1.0)


func nodding() -> bool:
	return _nod_left > 0.0 or _nod_active


# ---------------------------------------------------------------- 呼吸

## 呼吸幅度倍数（1 = 场景里配的幅度）。
##
## 为什么要有：结算抬升把机位从座位拉到全景（`HousePresenter.start_result_crane`），
## 桌子在画面里只剩一小块 —— 0.12° / 0.004m 的呼吸在那个距离上完全看不出来，
## 画面像一张贴图。起抬那一刻把它放大，回座位（`present_round_start`）再归 1。
##
## **不做导出项**：节奏由 `HousePresenter.crane_breathe` 一个地方说了算，
## 两个地方各配一个数，调起来只会互相打脸。
func breathe_to(s: float) -> void:
	_breathe_scale = clampf(s, 0.0, 4.0)


## 站着不动的时候，让画面活着（只叠在 _base 上，不改 _base 本身）。
## 震屏也是叠在 _base 上的偏移层 —— **绝不能**用 tween 直接写 transform：
## 这个函数每帧都从 _base 重算姿势，tween 写进去的值会被当帧抹掉。
func _process(delta: float) -> void:
	if _sh_left > 0.0:
		_sh_left = maxf(_sh_left - delta, 0.0)
		_sh_t += delta
	if _nod_left > 0.0:
		_nod_left = maxf(_nod_left - delta, 0.0)
		_nod_t += delta
	var k := shake_strength()
	var nk := nod_strength()
	if _moving:
		return
	if not _breathing and k <= 0.0 and nk <= 0.0 and not _nod_active:
		return
	_t += delta
	var wb := sin(TAU * _t / maxf(breathe_period, 0.01)) if _breathing else 0.0
	var wb_scaled := wb * _breathe_scale
	var rad := deg_to_rad(breathe_degrees) * wb_scaled
	var basis := _base.basis * Basis(Vector3.UP, rad) * Basis(Vector3.RIGHT, -rad * 0.6)
	var off := _base.basis.y * (breathe_meters * wb_scaled)
	if k > 0.0:
		var a := _sh_amp * k
		var ph := TAU * _sh_hz * _sh_t
		# 两根轴各用各的频率（1.37 倍 + 相位差）→ 抖出来是"乱"的，不是规则摆动。
		off += _base.basis.x * (sin(ph) * a) + _base.basis.y * (sin(ph * 1.37 + 0.9) * a * 0.7)
		if _sh_roll != 0.0:
			basis = basis * Basis(Vector3.BACK, deg_to_rad(_sh_roll) * k * sin(ph * 0.83))
	if _nod_active:
		# 点头：俯仰正弦 × 收尾包络。t = n 个整周期 → 结束那一刻正好回到 0。
		basis = basis * Basis(Vector3.RIGHT, deg_to_rad(_nod_deg) * sin(TAU * _nod_hz * _nod_t) * nk)
		if _nod_left <= 0.0:
			_nod_active = false        ## 这一帧已经把俯仰摆回 0，下一帧可以彻底不动
	global_transform = Transform3D(basis, _base.origin + off)



# ---------------------------------------------------------------- 受击（两种挨打）

## 玩家被过期弹撞了一下：**硬推**到偏掉 + 变焦的姿势，然后**停在那儿**。
## 黑幕会在这一下之后压上来，醒来时 goto_seat() 才回去 —— 所以这里绝不能自己复位。
func impact() -> void:
	var basis := _seat.basis * Basis(Vector3.UP, deg_to_rad(impact_yaw)) * Basis(Vector3.RIGHT, deg_to_rad(impact_pitch)) * Basis(Vector3.BACK, deg_to_rad(impact_yaw * 0.35))
	var origin := _seat.origin + basis.z * impact_back
	await move_to(Transform3D(basis, origin), _seat_fov + impact_fov, impact_t, Tween.TRANS_EXPO, Tween.EASE_OUT)


## 对面挨打：**慢一拍**才开始抖，而且低频长时长 —— 震屏不是「啪」，是「嗡」。
func shake_foe() -> void:
	if foe_shake_delay > 0.0:
		await get_tree().create_timer(foe_shake_delay).timeout
	shake(foe_shake_amp, foe_shake_hz, foe_shake_t, foe_shake_roll)
