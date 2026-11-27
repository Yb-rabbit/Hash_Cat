class_name CameraRig
extends Node
## 镜头导演：唯一有权改第一人称相机的东西。
##
##   主视角   base()          —— 构图定死在这里（托盘占下三分之一，锅在中下，猫在上三分之一）
##   转向     look_at_world() —— 阻尼转视，不切相机（"注意力被带过去"）
##   特写     insert(kind)    —— 硬切道具镜头（当前盘 / 罐口 / 火碟 / 猫脸 / 空盘叠 / 手牌）
##   震屏     shake()         —— 辣菜揭晓、出局
##   呼吸     _process        —— 极小的手持噪点，只为了别像静态截图
##
## 相机是场景里那个共用的 Camera3D（diorama.player_cam），这里只驱动它，不新建相机。
## enabled = false 时一切调用都是空操作，截图对比不会被呼吸位移干扰。

## 偏轴构图：机位略微偏左 + 反向补一点 yaw，让锅仍落在画面中线，
## 托盘与猫的连线因此带一点斜度，而不是一张死正的正视图。
const BASE_POS := Vector3(-0.05, 1.44, 1.24)
const BASE_YAW := -2.3
const BASE_PITCH := -27.0
const BASE_FOV := 62.0

## 道具镜头：pos = 机位，target = 看的点，fov = 焦段。
const INSERTS := {
	"slot": {"pos": Vector3(0.08, 0.99, 0.84), "target": Vector3(0.0, 0.80, 0.52), "fov": 38.0},
	"jar": {"pos": Vector3(-0.02, 1.10, 0.20), "target": Vector3(-0.20, 0.90, -0.31), "fov": 40.0},
	"cue_me": {"pos": Vector3(-0.34, 1.05, 0.60), "target": Vector3(-0.64, 0.78, 0.26), "fov": 38.0},
	"cue_cat": {"pos": Vector3(0.34, 1.05, 0.02), "target": Vector3(0.64, 0.78, -0.26), "fov": 38.0},
	"heat_me": {"pos": Vector3(-0.28, 1.04, 0.62), "target": Vector3(-0.68, 0.79, 0.10), "fov": 36.0},
	"heat_cat": {"pos": Vector3(0.32, 1.04, 0.00), "target": Vector3(0.68, 0.79, -0.10), "fov": 36.0},
	"cat_face": {"pos": Vector3(0.14, 1.14, -0.20), "target": Vector3(0.0, 1.08, -0.73), "fov": 34.0},
	"cards": {"pos": Vector3(0.0, 1.22, 1.02), "target": Vector3(0.0, 0.80, 0.60), "fov": 42.0},
}

const TURN_TIME := 0.34
const BREATH_AMP := 0.0018
const SHAKE_TIME := 0.22

var cam: Camera3D
var enabled := true

var _base := Transform3D()
## 镜头"应该停在"的姿态：base() / look_at_world() / insert() 都改它，呼吸只在这个姿态上加噪点。
var _rest := Transform3D()
var _base_fov := BASE_FOV
var _inserted := ""
var _tween: Tween
var _tweening := false
var _time := 0.0
var _shake_amp := 0.0
var _noise := FastNoiseLite.new()

func setup(p_cam: Camera3D) -> void:
	cam = p_cam
	_noise.seed = 20261127
	_base = Transform3D(Basis.from_euler(Vector3(deg_to_rad(BASE_PITCH), deg_to_rad(BASE_YAW), 0.0)), BASE_POS)
	_base_fov = BASE_FOV
	_rest = _base
	if cam != null:
		cam.global_transform = _base
		cam.fov = _base_fov

# ---------------------------------------------------------------- 对外

## 回到主视角（dur = 0 就是硬切）。
func base(dur := 0.0) -> void:
	_inserted = ""
	if cam == null:
		return
	if dur <= 0.0:
		_stop_tween()
		_rest = _base
		cam.global_transform = _base
		cam.fov = _base_fov
		return
	_fly_to(_base, _base_fov, dur)

## 阻尼看向某个世界坐标：只转视角，机位不动（"抬眼瞥一下"）。
## weight < 1 只转一部分：演出用的"偏一下头"，不是把猫切出画面。
func look_at_world(pos: Vector3, dur := TURN_TIME, weight := 1.0) -> void:
	if not enabled or cam == null:
		return
	_inserted = ""
	var from := cam.global_transform
	var aim := Transform3D(Basis(), from.origin).looking_at(pos, Vector3.UP)
	var q0 := from.basis.get_rotation_quaternion()
	var q1 := aim.basis.get_rotation_quaternion()
	var q := q0.slerp(q1, clampf(weight, 0.0, 1.0))
	_fly_to(Transform3D(Basis(q), from.origin), cam.fov, dur)

## 道具镜头：硬切到特写，停在那一格，等 restore() 回来。
## focus 非空时，机位和看点一起平移，让"当前这一盘"这类会挪位置的东西落在画面正中
## （预设常量的目标点是固定的，特写不跟着走就会拍空）。
func insert(kind: String, fov_override := 0.0, focus := Vector3.INF) -> void:
	if not enabled or cam == null:
		return
	if not INSERTS.has(kind):
		push_warning("未知镜头：%s" % kind)
		return
	var spec: Dictionary = INSERTS[kind]
	var pos: Vector3 = spec["pos"]
	var target: Vector3 = spec["target"]
	if focus != Vector3.INF:
		var shift := Vector3(focus.x - target.x, 0.0, focus.z - target.z)
		pos += shift
		target += shift
	_stop_tween()
	_inserted = kind
	cam.global_transform = Transform3D(Basis(), pos).looking_at(target, Vector3.UP)
	_rest = cam.global_transform
	cam.fov = float(spec["fov"]) if fov_override <= 0.0 else fov_override

## 从特写回到主视角。
func restore(dur := TURN_TIME) -> void:
	base(dur)

## 辣菜 / 出局：短促震屏，结束后回到震前的位置。
func shake(amount := 0.010) -> void:
	if not enabled or cam == null or _tweening:
		return
	_shake_amp = amount
	var origin := cam.global_position
	var tw := create_tween()
	for i in 4:
		var off := Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), 0.0) * amount
		tw.tween_property(cam, "global_position", origin + off, SHAKE_TIME / 5.0)
	tw.tween_property(cam, "global_position", origin, SHAKE_TIME / 5.0)
	tw.tween_callback(func() -> void: _shake_amp = 0.0)

func is_inserted() -> bool:
	return _inserted != ""

func is_turning() -> bool:
	return _tweening

# ---------------------------------------------------------------- 内部

func _fly_to(target: Transform3D, fov: float, dur: float) -> void:
	_stop_tween()
	var from := cam.global_transform
	var q0 := from.basis.get_rotation_quaternion()
	var q1 := target.basis.get_rotation_quaternion()
	var f0 := cam.fov
	_rest = target
	_tweening = true
	_tween = create_tween()
	var step := func(k: float) -> void:
		var q := q0.slerp(q1, k)
		cam.global_transform = Transform3D(Basis(q), from.origin.lerp(target.origin, k))
		cam.fov = lerpf(f0, fov, k)
	_tween.tween_method(step, 0.0, 1.0, dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_callback(func() -> void: _tweening = false)

func _stop_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
	_tweening = false

## 手持呼吸：只在意"镜头是活人的"。特写和转向期间不动，避免和补间打架。
func _process(delta: float) -> void:
	if not enabled or cam == null or _inserted != "" or _tweening:
		return
	if not cam.current:
		return
	_time += delta
	var nx := sin(_time * 0.83) * BREATH_AMP + sin(_time * 2.11) * BREATH_AMP * 0.35
	var ny := sin(_time * 1.19 + 1.7) * BREATH_AMP * 0.75
	var roll := Basis(Vector3(0.0, 0.0, 1.0), deg_to_rad(sin(_time * 0.61) * 0.10))
	cam.global_transform = Transform3D(_rest.basis * roll, _rest.origin + Vector3(nx, ny, 0.0))
