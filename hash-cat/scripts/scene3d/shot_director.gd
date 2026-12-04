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

## 进场景自动播哪一条。留空 = 什么都不做（编辑器里摆场景时就是空）。
@export var autoplay: StringName = &""

var _token := 0                  ## 每次 play 自增；被打断的旧协程看到 token 变了就闭嘴
var _current_id: StringName = &""

func _ready() -> void:
	if anim_player == null:
		anim_player = get_node_or_null("Shots") as AnimationPlayer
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

# ---------------------------------------------------------------- 播放

## 切到某个状态：切相机 → 播动画 → 停留 → 发 shot_finished。
## 可以不 await；也可以 await 它等演出结束。
func play(id: StringName) -> void:
	var shot := find_shot(id)
	if shot == null:
		push_warning("[director] 没有这个镜头：%s（有：%s）" % [id, str(shot_ids())])
		return
	_token += 1
	var token := _token
	_current_id = id
	var cam := camera_for(shot)
	if cam != null:
		cam.make_current()
	shot_started.emit(id)
	await _run(shot, token)
	if token == _token:
		_current_id = &""
		shot_finished.emit(id)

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
