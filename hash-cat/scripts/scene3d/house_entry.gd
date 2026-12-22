extends Node3D
## 进场：门外固定机位 → 玩家点一下 → 飞进屋子 → 看到桌子 → 定格在玩家主视角。
##
## 这里只管「什么时候开始播、播完就锁死」，运镜和灯光全在
## HousePresenter.present_intro()（= enter → look → sit 三段）。
##
## 规矩：
##   - 只认鼠标左键。3D 侧零键盘（键盘留给 2D 主界面）。
##   - 只触发一次：开播那一帧就 _done = true，之后任何输入都不再理。
##   - 「可以点」不许写字 → 靠这一台镜头 + 主光的极轻呼吸。
##   - 呼吸只叠在这一台的基准位姿上；交棒那一帧之后 Presenter 会把机位数据还回原值，
##     tscn 里的机位一个字不动。

## 门外机位已就位，等玩家点（3D 侧唯一的「提示」就是这个信号，没文字）。
signal awaiting_click
## 进场演完，已经定格在玩家主视角。
signal entered
## 进场这一刻（玩家点了 / auto_entry 直接开播）。猫的入场靠它起跑 —— 只发一次。
signal intro_started

@export_group("接线")
## 演出总控（HousePresenter）。
@export var presenter: NodePath = ^"../Presenter"
## 门外那台固定机位：场景打开时先用它。
@export var start_camera: NodePath = ^"../Cameras/CamEntry"
## 主灯（呼吸时让亮度跟着起伏；找不到就只呼吸镜头）。
@export var main_spot: NodePath = ^"../Lights/MainSpot"

@export_group("开关")
## 关掉 = 完全不接管（截图 / 自检 / 在编辑器里反复看场景时用）。
@export var enabled := true
## 「可以点」的呼吸提示。关掉 = 画面完全静止。
@export var breathe := true
## 立刻播进场（不等点击）。命令行 `-- --auto-entry` 也会打开它。
@export var auto_entry := false

@export_group("呼吸")
## 上下浮动幅度（米）。
@export_range(0.0, 0.05, 0.001) var breathe_meters := 0.005
## 左右 / 俯仰摆动的幅度（度）。
@export_range(0.0, 3.0, 0.01) var breathe_degrees := 0.15
## 主光亮度浮动比例（相对场景原亮度，0.03 = ±3%）。
@export_range(0.0, 0.2, 0.005) var breathe_light := 0.03
## 一个完整来回多少秒。
@export_range(1.0, 12.0, 0.1) var breathe_period := 5.0

var _cam: Camera3D = null
var _spot: SpotLight3D = null
var _pose := Transform3D.IDENTITY      ## 门外机位的基准位姿（呼吸只叠在它上面）
var _spot_energy := 0.0
var _t := 0.0
var _started := false
var _done := false


func _ready() -> void:
	if not enabled:
		set_process(false)
		return
	_cam = get_node_or_null(start_camera) as Camera3D
	if _cam == null:
		push_warning("[entry] 找不到门外机位：%s —— 进场不接管" % str(start_camera))
		set_process(false)
		return
	_spot = get_node_or_null(main_spot) as SpotLight3D
	_pose = _cam.transform
	if _spot != null:
		_spot_energy = _spot.light_energy
	_cam.make_current()
	_started = true
	if not breathe:
		set_process(false)
	awaiting_click.emit()
	if auto_entry or _has_arg("--auto-entry"):
		# **延迟**到这一帧末尾再开播：Entry 在场景里排在 Game 前面，同步开播会让
		# intro_started 在 HouseGame._ready() 挂上钩子之前就发出去 → 猫的入场没人接
		#（同上一条注释那件事）。
		play_intro.call_deferred()


## 呼吸：只在这一台的基准位姿上叠一点点，别处（CamPlayer / CAM_Player）一概不碰。
## 相机一旦不是当前（过渡已经交给运镜相机了），自己就停机 —— 不去和他抢。
func _process(delta: float) -> void:
	if not _started or _done:
		return
	if _cam != null and not _cam.is_current():
		set_process(false)
		return
	_t += delta
	var w := sin(TAU * _t / maxf(breathe_period, 0.01))
	var rad := deg_to_rad(breathe_degrees) * w
	# 右乘 = 绕相机自己的轴：先偏航一点，再抬一点，都是极小的量。
	var basis := _pose.basis * Basis(Vector3.UP, rad) * Basis(Vector3.RIGHT, -rad * 0.6)
	var origin := _pose.origin + _pose.basis.y * (breathe_meters * w)
	_cam.transform = Transform3D(basis, origin)
	if _spot != null:
		_spot.light_energy = _spot_energy * (1.0 + breathe_light * w)


func _input(event: InputEvent) -> void:
	if not _started or _done:
		return
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	_run_intro()


## 点了：呼吸停在当帧（不硬还原镜头），交给演出总控，演完发 entered。
func _run_intro() -> void:
	_done = true
	set_process(false)
	# 呼吸就停在当帧：绝不硬还原镜头 —— 交给 Presenter 的过渡滑走才不会跳。
	# 只有主光的 ±3% 呼吸要抹掉，不然那点偏差会一直留在灯上。
	if _spot != null:
		_spot.light_energy = _spot_energy
	var p := get_node_or_null(presenter)
	intro_started.emit()           # 猫的入场从这一刻开始倒数（只发一次）
	if p != null and p.has_method("present_intro"):
		await p.present_intro()
	print("[entry] 进场演完：已定格在玩家主视角")
	entered.emit()


## 命令行参数（和 main.gd 的 --autoplay / --shot= 一个路子）。
func _has_arg(name: String) -> bool:
	for a in OS.get_cmdline_args():
		if str(a) == name:
			return true
	for a in OS.get_cmdline_user_args():
		if str(a) == name:
			return true
	return false


## 给测试 / 调试：跳过点击，直接播（不进树也能调）。
func play_intro() -> void:
	if _done:
		return
	await _run_intro()


## 是否已经播过（播完 / 正在播都算 true）。
func is_done() -> bool:
	return _done
