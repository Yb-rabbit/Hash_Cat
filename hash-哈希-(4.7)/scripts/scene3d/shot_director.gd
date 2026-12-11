extends Node
class_name ShotDirector
## 演出状态机：把「一个状态 → 一台相机 + 一段动画 + 停留时间」写成数据（ShotState）。
##
## 游戏那边的接法只有两行：
##     director.play(&"ai_turn")
##     director.shot_finished.connect(_on_shot_finished)
##
## 加镜头 / 改时长都不用碰代码：HOUSE3D → Director → shots 数组里加一条 ShotState，
## 把相机拖进 camera，填 id / anim / hold 即可。

## 某个镜头开始了（相机已切过去）。
signal shot_started(id: StringName)
## 某个镜头演完了（动画播完 + hold 也走完）。被 play() 打断时不会发。
signal shot_finished(id: StringName)

## 镜头表：顺序随便，按 id 查。
@export var shots: Array[ShotState] = []

## 播动画用的 AnimationPlayer（留空则自动找子节点 "Shots"）。
@export var anim_player: AnimationPlayer = null

## 眼线相机（CamRig）：所有切换都让它**连续移动**过去，不再 make_current 硬切。
## 留空 = 退回老办法（直接切，会跳）。
@export var rig: NodePath = ^"../Cameras/CamRig"

## 默认过渡时长（秒）。每条镜头可以在 ShotState.blend 里单独覆盖；0 = 硬切。
@export var blend_time := 0.7

## 进场景自动播哪一条。留空 = 什么都不做（编辑器里摆场景时就是空）。
@export var autoplay: StringName = &""

var _token := 0                  ## 每次 play 自增；被打断的旧协程看到 token 变了就闭嘴
var _current_id: StringName = &""
var _rig: CamRig = null
var moves := 0                   ## 连续移动次数（冒烟里看「一局切了几次」用）
var cuts := 0                    ## 硬切次数（目标是 0）

func _ready() -> void:
	if anim_player == null:
		anim_player = get_node_or_null("Shots") as AnimationPlayer
	_rig = get_node_or_null(rig) as CamRig
	if autoplay != &"":
		play(autoplay)

## 批量填充镜头表（给生成器 / 测试用；日常在 Inspector 里直接编辑 shots 数组即可）。
func set_shots(list: Array) -> void:
	shots.assign(list)

# ---------------------------------------------------------------- 查询

## 会有哪些状态名（给调试 / 编辑器打印用）。
func shot_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for s in shots:
		if s != null:
			out.append(s.id)
	return out

func has_shot(id: StringName) -> bool:
	return find_shot(id) != null

func find_shot(id: StringName) -> ShotState:
	for s in shots:
		if s != null and s.id == id:
			return s
	return null

func current_id() -> StringName:
	return _current_id


## 冒烟 / 自检用：这一局到底切了几次（目标 cuts == 0）。
func stats() -> String:
	return "移动 %d 次 / 硬切 %d 次" % [moves, cuts]

# ---------------------------------------------------------------- 播放

## 切到某个状态：**连续移动**到那台机位 → 播动画 → 停留 → 发 shot_finished。
## 可以不 await；也可以 await 它等演出结束。
##
## blend < 0 = 用这一条镜头自己的 ShotState.blend（再 -1 = 用 Director.blend_time）。
## 只有真的需要冲击时才传 0（硬切）。
func play(id: StringName, blend := -1.0) -> void:
	var shot := find_shot(id)
	if shot == null:
		push_warning("[director] 没有这个镜头：%s（有：%s）" % [id, str(shot_ids())])
		return
	_token += 1
	var token := _token
	_current_id = id
	shot_started.emit(id)
	var cam := camera_for(shot)
	var t := _blend_of(shot, blend)
	if cam != null:
		if t <= 0.0 or _rig == null:
			cam.make_current()
			cuts += 1
		elif not _rig.is_current():
			# 第一次接管（进场交棒）：那一刻两者位姿本来就重合，直接坐上去。
			_rig.adopt(cam)
		elif _rig.near_pose(cam.global_transform, cam.fov):
			# **已经站在这台机位上了**（count → count / 座位 → 座位）：
			# 不挪、不计次 —— 以前这里要白等一整个 blend_time，画面一动不动。
			pass
		else:
			await _rig.goto_camera(cam, t)
			moves += 1
			if token != _token:
				return
	await _run(shot, token)
	if token == _token:
		_current_id = &""
		shot_finished.emit(id)


## 硬切到某个状态（不给过渡）。留给「最后一击」这种要打断呼吸的地方。
func play_cut(id: StringName) -> void:
	await play(id, 0.0)


func _blend_of(shot: ShotState, override_value: float) -> float:
	if override_value >= 0.0:
		return override_value
	if shot.blend >= 0.0:
		return shot.blend
	return blend_time


## 解析这条镜头要用的相机（路径相对 Director）。
func camera_for(shot: ShotState) -> Camera3D:
	if shot == null or shot.camera_path.is_empty():
		return null
	return get_node_or_null(shot.camera_path) as Camera3D

## 打断当前镜头（不发动 finished）。
func stop() -> void:
	_token += 1
	_current_id = &""
	if anim_player != null:
		anim_player.stop()

# ---------------------------------------------------------------- 内部

func _run(shot: ShotState, token: int) -> void:
	if anim_player != null and shot.anim != &"" and anim_player.has_animation(shot.anim):
		anim_player.play(shot.anim)
		await anim_player.animation_finished
		if token != _token:
			return
	if shot.hold > 0.0:
		await get_tree().create_timer(shot.hold).timeout
		if token != _token:
			return
