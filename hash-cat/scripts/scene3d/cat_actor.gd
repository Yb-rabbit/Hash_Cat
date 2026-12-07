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
##
## 「看向桌上那张道具」是**脚本**做的，不是烘焙片段 —— 因为目标位置只有运行时才知道。
## 分两层，谁也不抢谁的属性：
##   身体层 = 动 _model 自己的 T/R（片段里没有它的轨道），转身 + 前倾 + 前后微移
##   头部层 = 在 CAT_HEAD 上面插一个 HeadPivot：片段写头的**孩子**（耳/身/尾），脚本写枢轴
## 插枢轴的两个必要动作：
##   · 头的位移通道归零（(0, 3.08, 0) 这段位移改由枢轴承担，否则会算两遍）
##   · CAT_HEAD 那 9 条轨道路径里插入 HeadPivot 一层
## 两者都写成**幂等**（Animation 是共享资源，第二只猫进来会再执行一遍）。

const MODEL: PackedScene = preload("res://assets/cat/HashCat_VoxelCat_v1.glb")
const IDLE := "Idle"
const HISS := "Hiss"
const HEAD := "CAT_HEAD"
const HEAD_PIVOT := "HeadPivot"

@export_group("落座")
## 坐垫节点名（房间 glb 里那张「对面」的椅子）。
@export var seat_node := "CHAIR_A_DEALER_SEAT"
## 模型脸朝 -Z，椅子朝 +Z（玩家那侧），默认转 180° 对着玩家。
@export_range(-180.0, 180.0, 1.0) var yaw_offset := 180.0
## 坐高（米）。0 = 用模型自带尺寸（1.163 m）。
## 椅子坐垫面 0.455 m，0.806 = 原尺寸（0.62）再放大 1.3 倍。
## 模型原点在脚底，所以缩放不会改变落脚点（脚永远精确落在坐垫顶面）。
@export_range(0.0, 2.0, 0.01) var target_height := 0.806
## 坐垫顶面再往上抬多少（米），免得屁股陷进椅子。
@export_range(-0.05, 0.2, 0.005) var seat_lift := 0.0
## 坐垫中心再挪多少（米，世界坐标）。放大后要是和桌沿 / 椅背打架，只调这一个值。
@export var seat_offset := Vector3.ZERO

@export_group("看向 / 探身")
## 身体（整只猫）最多转多少度，剩下的交给头。
@export_range(0.0, 60.0, 1.0) var body_yaw := 20.0
## 身体前倾最多多少度（绕着脚底转，所以尾巴会略抬）。
@export_range(0.0, 30.0, 0.5) var body_pitch := 8.0
## 头最多再转多少度（在身体之外叠加）。
@export_range(0.0, 60.0, 1.0) var head_yaw := 22.0
## 头最多低 / 抬多少度。
@export_range(0.0, 45.0, 0.5) var head_pitch := 18.0
## 探身时往前 / 往下挪多少（都是身高的比例，放大后幅度跟着变大）。
@export_range(0.0, 0.3, 0.005) var lean_forward := 0.045
@export_range(0.0, 0.3, 0.005) var lean_down := 0.010
## 扫视时每一跳用多久、对准用多久、回位用多久（秒）。
@export_range(0.05, 2.0, 0.01) var scan_step := 0.34
@export_range(0.05, 2.0, 0.01) var focus_time := 0.42
@export_range(0.0, 2.0, 0.01) var hold_time := 0.26
@export_range(0.05, 2.0, 0.01) var recoil_time := 0.50

@export_group("调试")
## 开着就能用键盘手动试：G = 哈气，T = idle/hiss 循环切换。
@export var debug_keys := false
## 一进来就播 Idle。
@export var autoplay := true

var anim: AnimationPlayer = null
var _model: Node3D = null
var _hissing := false
var _loop_hiss := false

## 静止姿态（落座 + 缩放之后记下来）。身体层的所有偏移都相对它。
var _rest_xf := Transform3D.IDENTITY
## 落座时的基准偏航（弧度）。瞄准算出来的是「总偏航」，减掉它才是身体该转的增量。
var _base_yaw_r := 0.0
## 头部枢轴（插在 CAT_HEAD 上面）。装失败 = 只剩整体动作。
var _head_pivot: Node3D = null
var _head_ok := false
## 身体层 / 头部层当前偏转。x = 俯仰、y = 偏航（度）。
var _look_rot := Vector3.ZERO
var _look_ofs := Vector3.ZERO
var _head_rot := Vector3.ZERO
## 正在跑的注视 tween（被打断时 kill）。
var _look_tw: Tween = null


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

	# 头部枢轴要在「量尺寸」之前装好：它只改层级不改姿势，
	# 所以下面那行包围盒必须和装之前一模一样 —— 对不上就是装错了。
	_install_head_pivot()

	_fit_size()
	_place_on_seat()
	# 记下静止姿态：身体层的转身 / 前倾 / 探身都是相对它算的。
	_rest_xf = _model.transform
	_base_yaw_r = _model.rotation.y
	if autoplay:
		play_idle()
	print("[cat] 落座 %s  目标高 %.3f m  基准偏航 %.0f°  片段 %s" % [
		_model.global_position, target_height, yaw_offset, ", ".join(anim.get_animation_list())])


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
	# 模型原点在脚底 → 缩放(1.3×)不影响落点，脚永远精确落在坐垫顶面。
	# 真要挪位置只动 seat_offset，别去改这里的算法。
	_model.global_position = Vector3(mid.x, top + seat_lift, mid.z) + seat_offset
	_model.rotation.y = deg_to_rad(yaw_offset)
	print("[cat] 坐垫 %s 顶面 y=%.3f 尺寸 %s 中心=%s" % [seat.name, top, box.size, mid])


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


# ---------------------------------------------------------------- 头部枢轴（能单独转头的前提）

## 在 CAT_HEAD 上面插一层 HeadPivot，把片段里头的位移归零、轨道路径改写。
##
## 为什么非得这么绕（前三种都试过才走到这一步）：
##   · 直接 Tween CAT_HEAD → AnimationPlayer 每帧覆盖，白改
##   · 只把头挂到新父级下 → 片段写的 position 是「相对父级」的 (0, 3.08, 0)，
##                          枢轴一上移到 3.08，这段位移就被算两遍，头直接飞出去
##   · 干脆烘一条新片段   → 目标位置只有运行时才知道（AI 抽到哪张牌），烘不出来
## 所以：枢轴接管位移，头自己的 position 归零 —— 世界位置一个像素都不变。
##
## 全程幂等：Animation 是 PackedScene 里的共享资源，第二只猫会再执行一遍。
func _install_head_pivot() -> void:
	var head := _model.find_child(HEAD, true, false) as Node3D
	if head == null:
		push_warning("[cat] 找不到 %s：只能整体动，头不会单独转" % HEAD)
		return
	var parent := head.get_parent() as Node3D
	if parent == null:
		return

	# 1) 枢轴落在头的锚点上（= 脖子的高度），父级 = 头原来的父级
	var pivot := parent.get_node_or_null(HEAD_PIVOT) as Node3D
	if pivot == null:
		pivot = Node3D.new()
		pivot.name = HEAD_PIVOT
		pivot.position = head.position
		parent.add_child(pivot)
	_head_pivot = pivot

	# 2) 头挂到枢轴下：rotation / scale 原样保留（片段还要写它们），位移交给枢轴
	if head.get_parent() != pivot:
		head.reparent(pivot, false)
	head.position = Vector3.ZERO

	# 3) 改写片段：头的位移归零 + 头部那 9 条轨道路径插一层 HeadPivot
	var parent_path := String(_model.get_path_to(parent))            # 形如 "CAT_ROOT"
	var clip_head := parent_path + "/" + HEAD                        # "CAT_ROOT/CAT_HEAD"
	var clip_under := parent_path + "/" + HEAD_PIVOT + "/" + HEAD
	_head_ok = _rewrite_head_tracks(clip_head, clip_under)
	print("[cat] 头部枢轴 %s → %s  轨道%s" % [
		parent_path, clip_under, "就绪" if _head_ok else "校验失败（退回整体动）"])


func _rewrite_head_tracks(clip_head: String, clip_under: String) -> bool:
	for nm in [IDLE, HISS]:
		var a := anim.get_animation(nm)
		if a == null:
			continue
		for i in a.get_track_count():
			var ty := a.track_get_type(i)
			if ty == Animation.TYPE_ANIMATION:
				continue                    # 片段里套片段（这模型没有），别当节点路径处理
			var p := String(a.track_get_path(i))
			if p != clip_head and not p.begins_with(clip_head + "/"):
				continue
			# 头自己的位移：全部归零（这段位移现在由枢轴承担）
			if p == clip_head and ty == Animation.TYPE_POSITION_3D:
				for k in a.track_get_key_count(i):
					a.track_set_key_value(i, k, Vector3.ZERO)
			# 路径穿过枢轴：头的旋转/缩放 + 两只耳朵的全部通道
			if not p.begins_with(clip_under):
				a.track_set_path(i, NodePath(clip_under + p.substr(clip_head.length())))
	# 校验：每条路径都得还能解析到真实节点。解析不到 = 头部动画静默失效，宁可报错。
	var bad := 0
	for nm in [IDLE, HISS]:
		var a := anim.get_animation(nm)
		if a == null:
			continue
		for i in a.get_track_count():
			if a.track_get_type(i) == Animation.TYPE_ANIMATION:
				continue
			if _model.get_node_or_null(a.track_get_path(i)) == null:
				bad += 1
				push_error("[cat] 轨道解析不到节点：%s / %s" % [nm, a.track_get_path(i)])
	return bad == 0


# ---------------------------------------------------------------- 看向 / 探身（脚本层）

## 每帧把「身体层 + 头部层」的偏移叠到静止姿态上。
## 全零时直接返回 —— 平时（只有 Idle）一帧的开销就是几次比较。
func _process(_delta: float) -> void:
	if _model == null:
		return
	if _look_rot == Vector3.ZERO and _look_ofs == Vector3.ZERO and _head_rot == Vector3.ZERO:
		return
	# 身体层：相对静止姿态再加一层「先俯仰、后偏航」（YXZ）；位移在模型局部（-Z = 往前）
	_model.transform = _rest_xf * Transform3D(_euler_basis(_look_rot), _look_ofs)
	if _head_pivot != null and _head_ok:
		_head_pivot.rotation = _rad3(_head_rot)


## deg_to_rad 只吃 float，Vector3 得自己逐分量转。
static func _rad3(deg: Vector3) -> Vector3:
	return Vector3(deg_to_rad(deg.x), deg_to_rad(deg.y), deg_to_rad(deg.z))


static func _euler_basis(deg: Vector3) -> Basis:
	return Basis.from_euler(_rad3(deg))


## 把「看向世界里某点」拆成身体 + 头两层，返回 {body_rot, ofs, head_rot}（度 / 米）。
##
## 模型脸朝 -Z（实测：尾巴 CAT_TAIL 在局部 z=+1.15）。算出来的是**总偏航**，
## 减掉落座基准才是身体该转的增量；身体有上限，剩下的才轮到头 ——
## 远处的牌不会把整只猫拧成麻花，小幅的则两头一起动，读着自然。
func _aim(point: Vector3, lean: bool) -> Dictionary:
	var eye := _model.global_position + Vector3.UP * _eye_height()
	var to := point - eye
	var par := _model.get_parent() as Node3D
	if par != null:
		to = par.global_transform.basis.inverse() * to     # 转到父级坐标系（通常就是世界）
	var horiz := maxf(Vector2(to.x, to.z).length(), 0.001)
	var yaw_want := wrapf(atan2(-to.x, -to.z) - _base_yaw_r, -PI, PI)
	var pitch_want := atan2(to.y, horiz)                    # 抬头为正

	var by := clampf(yaw_want, -deg_to_rad(body_yaw), deg_to_rad(body_yaw))
	var bp := clampf(pitch_want, -deg_to_rad(body_pitch), deg_to_rad(body_pitch))
	var hy := clampf(yaw_want - by, -deg_to_rad(head_yaw), deg_to_rad(head_yaw))
	var hp := clampf(pitch_want - bp, -deg_to_rad(head_pitch), deg_to_rad(head_pitch))

	var ofs := Vector3.ZERO
	if lean:
		var h := _height()
		ofs = Vector3(0.0, -lean_down * h, -lean_forward * h)
	return {
		"body_rot": Vector3(rad_to_deg(bp), rad_to_deg(by), 0.0),
		"ofs": ofs,
		"head_rot": Vector3(rad_to_deg(hp), rad_to_deg(hy), 0.0),
	}


## 猫现在多高（米）。target_height = 0 时用模型自带高度。
func _height() -> float:
	if target_height > 0.0:
		return target_height
	var box := _aabb_of(_model)
	return box.size.y if box.size.y > 0.0001 else 1.163


## 眼睛大约在多高（模型局部）：头在 3.08 / 4.15 的局部高度 ≈ 身高的 78%。
func _eye_height() -> float:
	return _height() * 0.78


## 看向世界坐标 point（t 秒内，默认 focus_time）。lean = 同时探身。
func look_at_point(point: Vector3, lean := true, t := -1.0) -> Tween:
	var m := _aim(point, lean)
	print("[cat] 对准 %s → 身体 %s° / 头 %s°  探身 %s" % [point, m["body_rot"], m["head_rot"], m["ofs"]])
	var dur := t if t >= 0.0 else focus_time
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "_look_rot", m["body_rot"], dur)
	tw.parallel().tween_property(self, "_look_ofs", m["ofs"], dur)
	tw.parallel().tween_property(self, "_head_rot", m["head_rot"], dur)
	_look_tw = tw
	return tw


## 一蹦一蹦地扫过一组点（"寻找"那一拍，不探身）。
## 最后一个点要不要探身由 final_lean 决定（一般配合 look_at_point 用）。
func look_around(points: Array, final_lean := false) -> Tween:
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	var first := true
	for i in points.size():
		var p: Vector3 = points[i]
		var last := i == points.size() - 1
		var m := _aim(p, final_lean and last)
		if not first:
			tw.tween_interval(scan_step * 0.18)     # 每一跳之间停一小下，看得出"在看"
		tw.tween_property(self, "_look_rot", m["body_rot"], scan_step)
		tw.parallel().tween_property(self, "_head_rot", m["head_rot"], scan_step)
		if final_lean and last:
			tw.parallel().tween_property(self, "_look_ofs", m["ofs"], scan_step)
		first = false
	_look_tw = tw
	return tw


## 完整的一拍：扫 → 定 + 探身 → 停住。**返回的 Tween 跑完 = 「确定用这张」的那一刻**。
##
## 为什么返回 Tween 而不是写成协程：上层是 `_cat.call("use_beat", ...)` 动态调用的，
## await 一个「由 call() 返回的协程」依赖运行时调度；await 一个 Tween 的 finished 信号
## 则是普通信号，任何调用方式都成立。
func use_beat(points: Array, target: Vector3) -> Tween:
	_kill_tween()
	var hit := _aim(target, true)
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	var first := true
	for i in points.size():
		var p: Vector3 = points[i]
		var m := _aim(p, false)
		if not first:
			tw.tween_interval(scan_step * 0.18)     # 每跳之间停一小下，看得出"在看"
		tw.tween_property(self, "_look_rot", m["body_rot"], scan_step)
		tw.parallel().tween_property(self, "_head_rot", m["head_rot"], scan_step)
		first = false
	# 最后一段：对准目标 + 探身
	print("[cat] 对准 %s → 身体 %s° / 头 %s°  探身 %s" % [target, hit["body_rot"], hit["head_rot"], hit["ofs"]])
	tw.tween_property(self, "_look_rot", hit["body_rot"], focus_time)
	tw.parallel().tween_property(self, "_look_ofs", hit["ofs"], focus_time)
	tw.parallel().tween_property(self, "_head_rot", hit["head_rot"], focus_time)
	if hold_time > 0.0:
		tw.tween_interval(hold_time)
	_look_tw = tw
	return tw


## 缩回静止姿态（用完道具）。
func recoil() -> Tween:
	_kill_tween()
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "_look_rot", Vector3.ZERO, recoil_time)
	tw.parallel().tween_property(self, "_look_ofs", Vector3.ZERO, recoil_time)
	tw.parallel().tween_property(self, "_head_rot", Vector3.ZERO, recoil_time)
	tw.tween_callback(_settle_rest)
	_look_tw = tw
	return tw


## 立刻回静止（哈气 / 重开 / 任何要打断的时候）：不留半截姿势。
func reset_look() -> void:
	_kill_tween()
	_look_rot = Vector3.ZERO
	_look_ofs = Vector3.ZERO
	_head_rot = Vector3.ZERO
	_settle_rest()


func _settle_rest() -> void:
	if _model != null:
		_model.transform = _rest_xf
	if _head_pivot != null and _head_ok:
		_head_pivot.rotation = Vector3.ZERO


func _kill_tween() -> void:
	if _look_tw != null and _look_tw.is_valid():
		_look_tw.kill()
	_look_tw = null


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
	reset_look()          # 正在探身时被点牌：先回静止，不留半截姿势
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
			KEY_L:
				debug_scan()
			KEY_K:
				debug_use()
			_:
				return
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- 调试

## 在猫自己那排道具的位置上造三个点（和 HOUSE3D 的 Cards/AiSlots 是同一个位置关系：
## 正前方 0.73 m、**高 0.27 m**、左右各 0.30 m）。
## 注意是往上：桌沿（0.751）比坐垫（0.483）高，牌在猫的胸口高度，不在脚下。
func debug_points() -> Array:
	var fwd := _model.global_transform.basis * Vector3(0, 0, -1)    # 模型脸朝 -Z
	fwd = Vector3(fwd.x, 0.0, fwd.z).normalized()
	var side := Vector3(fwd.z, 0.0, -fwd.x)                          # 右手方向
	var base := _model.global_position + fwd * 0.73 + Vector3.UP * 0.27
	return [base - side * 0.30, base + side * 0.30, base]


func debug_scan() -> void:
	reset_look()
	look_around(debug_points(), false)
	print("[cat] 扫视（L）")


func debug_use() -> void:
	var pts := debug_points()
	var target: Vector3 = pts[pts.size() - 1]
	var beat := use_beat(pts, target)
	await beat.finished
	await get_tree().create_timer(0.9).timeout
	recoil()
	print("[cat] 用道具一拍（K）跑完")
