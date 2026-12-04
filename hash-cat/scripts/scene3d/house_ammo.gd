class_name HouseAmmo
extends Node3D
## 桌上那只弹药盒（glb 里的 AMMO_BOX_Root）—— 装填那一拍的**实体版**。
##
## 场景里的真实结构（tools/dump_nodes.gd 打出来的，别猜）：
##   AMMO_BOX_Root        世界 (0.90, 0.75, 0.052)
##     AMMO_BOX_Lid       局部 (0, 0.038, -0.064)      ← 你摆的时候盖子是抬起的
##     AMMO_ROUND_1..8    局部 x = ±0.045/±0.015, y = 0  ← **8 发挤成一行**（5-8 压在 1-4 上）
##     AMMO_SLOT_1..8     局部 (±0.045/±0.015, 0.021, ±0.029)  ← 空标记：两排四格
##
## 所以这里只做一件事：**把子弹一发一发按进槽位**（2D 的「圆点逐颗落位」），
## 中间停住让人数清，再打乱一次（黄灯那一拍的实体版）。
## 一颗子弹和另一颗长得一模一样，所以打乱**不泄题** —— 它只说明"顺序被打乱了"。
##
## 规矩：不搬桌子上的东西、不改材质、不加子节点；纯 tween 已有零件的 position / visible。
## 找不到零件就整体降级成"什么都不做"（打印一行原因，绝不崩）。

## 盒子根（其余零件都按名字在它下面找）。
@export var box_path: NodePath = ^"../Room/AMMO_BOX_Root"
## 子弹 / 槽位名字的前缀，按 1..N 顺序配对（缺号就断在那儿）。
@export var round_prefix := "AMMO_ROUND_"
@export var slot_prefix := "AMMO_SLOT_"

@export_group("节拍（秒）")
## 每发子弹之间隔多久（对齐 2D 的 CHIP_POP = 0.045）。
@export var fill_step := 0.06
## 一发子弹从盒底升上来用多久。
@export var rise_t := 0.20
## 升起动作从下方多少米开始（从盒子里冒出来）。
@export var rise_from := 0.030
## 全部落位之后停住，让人数清几发。
## **不要给到 3 秒**：分堆那 3 秒（pile_hold）已经在灯上吃过了，这里再吃一次就是重复罚站。
@export var ammo_hold := 0.8
## 打乱：整体用多久 / 每发之间错开多久。
@export var shuffle_t := 0.55
@export var shuffle_step := 0.03

var _rounds: Array[MeshInstance3D] = []
var _slots: Array[Node3D] = []
var _box: Node3D = null
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 0x5EED
	_resolve()
	_reset_rounds()
	if not ok():
		print("[ammo] 没接上（%s）：这一拍跳过" % str(box_path))


## 零件都找到了吗（找不到 = 调用方应该安静地跳过）。
func ok() -> bool:
	return not _rounds.is_empty() and _rounds.size() == _slots.size()


func box_point() -> Vector3:
	var n := _find_box()
	return n.global_position if n != null else Vector3.ZERO


## 找盒子：先按导出路径；找不到就在场景里按名字搜一遍。
## （这个节点是运行时挂在 Presenter 下面的，所以 `../Room/...` 这种相对路径不一定对 ——
##   名字兜底比让用户填一条正确的相对路径可靠。）
func _find_box() -> Node3D:
	if _box != null and is_instance_valid(_box):
		return _box
	_box = get_node_or_null(box_path) as Node3D
	if _box == null and is_inside_tree():
		var scene := get_tree().current_scene
		if scene != null:
			_box = scene.find_child("AMMO_BOX_Root", true, false) as Node3D
	return _box


## 把 1..N 的子弹和槽位按编号配对。数量以"两边都有的编号"为准。
func _resolve() -> void:
	_rounds.clear()
	_slots.clear()
	var box := _find_box()
	if box == null:
		return
	var i := 1
	while true:
		var r := box.get_node_or_null("%s%d" % [round_prefix, i]) as MeshInstance3D
		var s := box.get_node_or_null("%s%d" % [slot_prefix, i]) as Node3D
		if r == null or s == null:
			break
		_rounds.append(r)
		_slots.append(s)
		i += 1
	if not _rounds.is_empty():
		print("[ammo] 子弹 %d 发 / 槽位 %d 个" % [_rounds.size(), _slots.size()])


## 静息状态：子弹全部**收进槽位、藏起来**（没装弹的盒子看起来就该是空的）。
func _reset_rounds() -> void:
	for k in _rounds.size():
		_rounds[k].position = _slots[k].position
		_rounds[k].visible = false


## 装弹那一拍：一发一发按进槽位 → 停住数清 → 打乱一次。
## total 由规则层给（这里不算配比、不判真假）。
## quick = 一局中间的换弹：停短一点、不打乱（别让一局被装弹拖死）。
func present_fill(total: int, quick := false) -> void:
	if not ok():
		return
	_reset_rounds()
	var n := clampi(total, 0, _rounds.size())
	print("[3d] 装弹：%d 发进盒%s" % [n, "（换弹）" if quick else ""])
	var step := fill_step * (0.7 if quick else 1.0)
	for k in n:
		var r: MeshInstance3D = _rounds[k]
		var to: Vector3 = _slots[k].position
		r.position = to - Vector3(0.0, rise_from, 0.0)
		r.visible = true
		var tw := create_tween()
		tw.tween_property(r, "position", to, rise_t) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		await _tick(step)
	await _tick(rise_t)
	await _tick(ammo_hold * (0.5 if quick else 1.0))
	if quick:
		return
	await shuffle(n)


## 打乱：把这 n 发在**这 n 个槽位之间**重新分配一次（排列换位，不是随便乱飞）。
## 只是"顺序被打乱了"的视觉说法 —— 每颗子弹长得一样，看不出谁是谁。
func shuffle(n: int) -> void:
	if not ok() or n <= 1:
		return
	var order: Array[int] = []
	for k in n:
		order.append(k)
	# Fisher–Yates（种子固定 → 同一条推演每次跑出来一样，方便回归）。
	for k in range(n - 1, 0, -1):
		var j := _rng.randi_range(0, k)
		var tmp := order[k]
		order[k] = order[j]
		order[j] = tmp
	for k in n:
		var r: MeshInstance3D = _rounds[k]
		var to: Vector3 = _slots[order[k]].position
		var tw := create_tween()
		tw.tween_property(r, "position", to, shuffle_t) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		await _tick(shuffle_step)
	await _tick(shuffle_t)


func _tick(t: float) -> void:
	if t <= 0.0:
		await get_tree().process_frame
		return
	await get_tree().create_timer(t).timeout
