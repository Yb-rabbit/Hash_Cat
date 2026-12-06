extends Node3D
## 对面椅子上的哈希猫：默认循环播 Idle，被打扰时播一遍 Hiss 再回 Idle。
##
## 场景 .tscn 不用改 —— 运行时挂上就行（两个场景都用它）：
##   HotpotPreview（F6 预览）：G = 手动哈气，T = idle/hiss 循环切换
##   HOUSE3D（正式局）：点了猫那排的牌 → house_game.gd 调 hiss()
##
## 用法：
##   var cat := CAT.new()          # CAT = preload("res://scripts/scene3d/cat_actor.gd")
##   add_child(cat)                # _ready 自己找坐垫 → 落座 → 播 Idle
##   cat.hiss()                    # 播一遍哈气，播完自动回 Idle
##   cat.play_idle()               # 强行回 Idle
##
## 模型：assets/cat/HashCat_VoxelCat_v1.glb
##   5 个网格 + CAT_ROOT 的「分件刚体」动画（没有骨骼），带两个片段：
##     Idle  3.04 s 循环：呼吸（身体/全身微胀）+ 头微点 + 尾巴左右摆 + 耳朵抖
##     Hiss  2.63 s 一遍：全身膨胀 + 双耳后压（既有的「哈气」）
##   两个片段都把 6 个节点的 T/R/S 全写了（自包含），所以播哪个都不会散架。

const MODEL: PackedScene = preload("res://assets/cat/HashCat_VoxelCat_v1.glb")
const IDLE := "Idle"
const HISS := "Hiss"

@export_group("落座")
## 坐垫节点名（房间 glb 里那张「对面」的椅子）。
@export var seat_node := "CHAIR_A_DEALER_SEAT"
## 模型脸朝 -Z，椅子朝 +Z（玩家那侧），默认转 180° 对着玩家。
@export_range(-180.0, 180.0, 1.0) var yaw_offset := 180.0
## 坐高（米）。0 = 用模型自带尺寸（1.163 m）。椅子坐垫面 0.455 m，0.62 是只坐着的猫。
@export_range(0.0, 2.0, 0.01) var target_height := 0.62
## 坐垫顶面再往上抬多少（米），免得屁股陷进椅子。
@export_range(-0.05, 0.2, 0.005) var seat_lift := 0.0

@export_group("调试")
## 开着就能用键盘手动试：G = 哈气，T = idle/hiss 循环切换。
@export var debug_keys := false
## 一进来就播 Idle。
@export var autoplay := true

var anim: AnimationPlayer = null
var _model: Node3D = null
var _hissing := false
var _loop_hiss := false


func _ready() -> void:
	_spawn()


# ---------------------------------------------------------------- 生成 / 落座

func _spawn() -> void:
	_model = MODEL.instantiate() as Node3D
	if _model == null:
		push_error("[cat] 模型载不进来：%s" % MODEL.resource_path)
		return
	_model.name = "VoxelCat"
	add_child(_model)

	anim = _model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim == null:
		push_error("[cat] glb 里没有 AnimationPlayer")
		return
	# glTF 导进来的片段默认不循环（Godot 只给名字带 -loop 的自动循环），这里自己定。
	var idle_anim := anim.get_animation(IDLE)
	if idle_anim != null:
		idle_anim.loop_mode = Animation.LOOP_LINEAR
	var hiss_anim := anim.get_animation(HISS)
	if hiss_anim != null:
		hiss_anim.loop_mode = Animation.LOOP_NONE
	for n in [IDLE, HISS]:
		if not anim.has_animation(n):
			push_warning("[cat] 片段缺失 %s（实际有：%s）" % [n, ", ".join(anim.get_animation_list())])

	# glb 里各部件的位移/旋转/缩放全写在动画通道里（导出器丢了静态 TRS），
	# 所以必须先套上 Idle 的第 0 帧，量到的才是真猫；否则量到的是散架状态。
	if anim.has_animation(IDLE):
		anim.play(IDLE)
		anim.seek(0.0, true)

	_fit_size()
	_place_on_seat()
	if autoplay:
		play_idle()
	print("[cat] 落座 %s  目标高 %.2f m  片段 %s" % [
		_model.global_position, target_height, ", ".join(anim.get_animation_list())])


## 按 target_height 等比缩放模型（0 = 不缩放）。模型的脚在自身原点，所以缩放不影响落座。
func _fit_size() -> void:
	if target_height <= 0.0:
		return
	var box := _aabb_of(_model)
	if box.size.y <= 0.0001:
		return
	var k := target_height / box.size.y
	_model.scale = _model.scale * k
	print("[cat] 模型原始包围盒 %s → 高 %.3f m，缩放 x%.3f" % [box.size, box.size.y, k])


## 把模型的脚放到坐垫顶面中点，并转向玩家那侧。
func _place_on_seat() -> void:
	var seat := _find_seat()
	if seat == null:
		push_warning("[cat] 找不到坐垫 %s，先放在原点" % seat_node)
		return
	var box: AABB = seat.global_transform * seat.get_aabb()
	var top := box.position.y + box.size.y
	var mid := box.get_center()
	_model.global_position = Vector3(mid.x, top + seat_lift, mid.z)
	_model.rotation.y = deg_to_rad(yaw_offset)
	print("[cat] 坐垫 %s 顶面 y=%.3f 中心=%s" % [seat.name, top, mid])


## 先看当前场景（HOUSE3D / HotpotPreview），再退回父节点 —— 猫挂在哪一层都能找到房间。
func _find_seat() -> MeshInstance3D:
	var roots: Array[Node] = []
	if get_tree() != null and get_tree().current_scene != null:
		roots.append(get_tree().current_scene)
	if get_parent() != null:
		roots.append(get_parent())
	for r in roots:
		var n := r.find_child(seat_node, true, false)
		if n is MeshInstance3D:
			return n as MeshInstance3D
	return null


## root 子树里所有网格的合并包围盒（用 root 自己的局部空间，含各子节点变换）。
func _aabb_of(root: Node3D) -> AABB:
	var inv := root.global_transform.affine_inverse()
	var out := AABB()
	var first := true
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var b: AABB = (inv * mi.global_transform) * mi.get_aabb()
		if first:
			out = b
			first = false
		else:
			out = out.merge(b)
	return out


# ---------------------------------------------------------------- 播

func play_idle() -> void:
	if anim == null or not anim.has_animation(IDLE):
		return
	_loop_hiss = false
	_hissing = false
	anim.play(IDLE)


func hiss() -> void:
	if anim == null or not anim.has_animation(HISS):
		return
	_hissing = true
	var a := anim.get_animation(HISS)
	if a != null:
		a.loop_mode = Animation.LOOP_LINEAR if _loop_hiss else Animation.LOOP_NONE
	anim.play(HISS)
	if not _loop_hiss:
		anim.queue(IDLE)          # 哈完自己回 Idle


## 调试用：idle ↔ hiss 无限循环切换，方便对着看两段动画。
func toggle_loop_hiss() -> void:
	if anim == null:
		return
	_loop_hiss = not _loop_hiss
	if _loop_hiss:
		hiss()
		print("[cat] 循环哈气")
	else:
		play_idle()
		print("[cat] 回 Idle")


func _unhandled_input(event: InputEvent) -> void:
	if not debug_keys:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_G:
				hiss()
			KEY_T:
				toggle_loop_hiss()
			_:
				return
		get_viewport().set_input_as_handled()
