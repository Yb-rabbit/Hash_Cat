extends SceneTree
## 把场景里 16 个卡位方块 + 中间那堆散牌的位姿，导出成 scripts/scene3d/house_slots.gd。
##
## 你在编辑器里用鼠标把方块拖到台面印好的格子上 → 存场景 → 跑：
##     godot --headless --path . --script res://tools/dump_slots.gd
##
## 本脚本只读场景（绝不写 .tscn），只覆盖 house_slots.gd 这一个文件。
## 坐标一律取世界变换，所以 Cards 节点在 HOUSE3D 里被挪过也不会错。

## 先找 HOUSE3D（拿到的就是游戏里真实的世界坐标）；它读不出来再退回 Cards3D。
const SRC_MAIN := "res://scenes/HOUSE3D.tscn"
const SRC_FALLBACK := "res://scenes/Cards3D.tscn"
const OUT := "res://scripts/scene3d/house_slots.gd"
const GROUP_NEAR := "PlayerSlots"
const GROUP_FAR := "AiSlots"
## 中间那堆散牌（Pile_00…）。数量不写死：读到断为止，够摆一次发牌就行。
const GROUP_PILE := "Pile"
const COUNT := 8
## 台面可摆范围（米）。只用来提示「这个方块跑到桌子外面了」，不影响导出。
const AREA_X := Vector2(-0.38, 0.67)
const AREA_Z := Vector2(-0.523, 0.523)


func _initialize() -> void:
	var root := _load_scene(SRC_MAIN)
	if root == null:
		root = _load_scene(SRC_FALLBACK)
	if root == null:
		push_error("两个候选场景都读不出来：" + SRC_MAIN + " / " + SRC_FALLBACK)
		quit(1)
		return

	var near := _read_side(root, GROUP_NEAR)
	var far := _read_side(root, GROUP_FAR)
	var pile := _read_pile(root)
	root.free()

	if near.size() != COUNT or far.size() != COUNT:
		push_error("卡位数量不对：%s=%d，%s=%d（各应为 %d）" % [
			GROUP_NEAR, near.size(), GROUP_FAR, far.size(), COUNT])
		quit(1)
		return
	if pile.is_empty():
		push_error("中间散牌一个都没读到（%s/Pile_00…），先摆几个方块" % GROUP_PILE)
		quit(1)
		return

	var text := _build_file(near, far, pile)
	var f := FileAccess.open(OUT, FileAccess.WRITE)
	if f == null:
		push_error("写不了：" + OUT)
		quit(1)
		return
	f.store_string(text)
	f.close()

	_report(near, far, pile)
	print("\n已写入 %s" % OUT)
	quit(0)


func _load_scene(path: String) -> Node:
	if not ResourceLoader.exists(path):
		return null
	var packed := load(path) as PackedScene
	if packed == null:
		return null
	return packed.instantiate()


func _read_side(root: Node, group_name: String) -> PackedVector3Array:
	var out := PackedVector3Array()
	var group := root.find_child(group_name, true, false)
	if group == null:
		push_error("找不到节点 " + group_name)
		return out
	for i in COUNT:
		var slot := group.get_node_or_null("Slot_%02d" % i) as Node3D
		if slot == null:
			push_error("找不到 %s/Slot_%02d" % [group_name, i])
			return PackedVector3Array()
		out.append(_world_origin(slot))
	return out


## 中间那堆散牌：读 Pile_00… 直到断号为止（位置 + 每张自己的偏转角）。
func _read_pile(root: Node) -> Array:
	var out: Array = []
	var group := root.find_child(GROUP_PILE, true, false)
	if group == null:
		push_error("找不到节点 " + GROUP_PILE)
		return out
	var i := 0
	while true:
		var node := group.get_node_or_null("Pile_%02d" % i) as Node3D
		if node == null:
			break
		out.append(_world_xf(node))
		i += 1
	return out


## 手算世界坐标：实例化出来的场景没进树，global_position 会直接报错返回 0，
## 所以自己把父链的 transform 乘起来（纯数学，不需要进树）。
func _world_origin(node: Node3D) -> Vector3:
	return _world_xf(node).origin


## 同上，但保留旋转（散牌要各自的偏转角）。
func _world_xf(node: Node3D) -> Transform3D:
	var t := node.transform
	var p := node.get_parent()
	while p is Node3D:
		t = (p as Node3D).transform * t
		p = p.get_parent()
	return t


func _build_file(near: PackedVector3Array, far: PackedVector3Array, pile: Array) -> String:
	var lines := PackedStringArray()
	lines.append("extends RefCounted")
	lines.append("## 自动生成，别手改（手改会被下一次 dump 覆盖）。")
	lines.append("##")
	lines.append("## 改位置的正规做法：在编辑器里拖 scenes/Cards3D.tscn 的方块 → 存场景 → 跑")
	lines.append("##     godot --headless --path . --script res://tools/dump_slots.gd")
	lines.append("##")
	lines.append("## 这里是 3D 侧卡位的唯一真相：别的脚本不许自己算卡位坐标。")
	lines.append("## 用法： const HouseSlots := preload(\"res://scripts/scene3d/house_slots.gd\")")
	lines.append("")
	lines.append("## 牌面绕 Y 轴转角（度）。牌面贴图做出来以后，如果字是躺倒的或反的，改这个数。")
	lines.append("const CARD_YAW_DEG := 0.0")
	lines.append("")
	lines.append("## 玩家侧（近端 +Z）八格，下标 = 第几个道具位。")
	lines.append("const NEAR := [")
	for p in near:
		lines.append("\tVector3(%.4f, %.4f, %.4f)," % [p.x, p.y, p.z])
	lines.append("]")
	lines.append("")
	lines.append("## 对手侧（远端 -Z）八格。")
	lines.append("const FAR := [")
	for p in far:
		lines.append("\tVector3(%.4f, %.4f, %.4f)," % [p.x, p.y, p.z])
	lines.append("]")
	lines.append("")
	lines.append("## 中间散牌的中心（%d 个 Pile 方块的中点）：你自己的牌从这里抬起来。" % pile.size())
	lines.append("## 具体几张、怎么排，由 HouseCards 按张数收紧，不直接照抄这些方块的位置。")
	lines.append("const PILE_CENTER := " + _vec3(_pile_center(pile)))
	lines.append("")
	lines.append("## 中间散牌各自绕 Y 轴的偏转角（度），按你摆的顺序：HouseCards 取样来保留手摆的随意感。")
	lines.append("const PILE_YAW_DEG := [")
	for xf: Transform3D in pile:
		lines.append("\t%.1f," % _yaw_deg(xf))
	lines.append("]")
	lines.append("")
	lines.append("## 中间散牌的纵向散布（相对中心的 z 偏移，米）：同上是取样用的模板。")
	lines.append("const PILE_SPREAD_Z := [")
	var center := _pile_center(pile)
	for xf: Transform3D in pile:
		lines.append("\t%.4f," % (xf.origin.z - center.z))
	lines.append("]")
	lines.append("")
	return "\n".join(lines)


## 牌堆中点（x/z 取平均，y 取最高那个 —— 每张都贴着桌面）。
func _pile_center(pile: Array) -> Vector3:
	var sum := Vector3.ZERO
	var top := -INF
	for xf: Transform3D in pile:
		sum += xf.origin
		top = maxf(top, xf.origin.y)
	var c := sum / float(pile.size())
	c.y = top
	return c


## 这个变换绕 Y 轴转了多少度（从 x 轴在 XZ 平面上的分量反解，实例化不影响）。
func _yaw_deg(xf: Transform3D) -> float:
	var x := xf.basis.x
	return rad_to_deg(atan2(-x.z, x.x))


func _vec3(p: Vector3) -> String:
	return "Vector3(%.4f, %.4f, %.4f)" % [p.x, p.y, p.z]


func _report(near: PackedVector3Array, far: PackedVector3Array, pile: Array) -> void:
	print("—— 近端（玩家侧）——")
	for i in COUNT:
		_line(near[i], "NEAR[%d]" % i)
	print("—— 远端（对手侧）——")
	for i in COUNT:
		_line(far[i], "FAR[%d]" % i)
	print("—— 中间散牌（%d 张模板）——" % pile.size())
	for i in pile.size():
		var xf: Transform3D = pile[i]
		print("  PILE[%d]  x %.4f   z %.4f   y %.4f   yaw %.1f°" % [
			i, xf.origin.x, xf.origin.z, xf.origin.y, _yaw_deg(xf)])
	if COUNT >= 2:
		var d := near[1] - near[0]
		var axis := "X" if absf(d.x) >= absf(d.z) else "Z"
		print("\n近端相邻格间距 = %.4f m（沿 %s）" % [d.length(), axis])
		print("远端相邻格间距 = %.4f m" % (far[1] - far[0]).length())
		print("中间散牌中点 = %s" % _vec3(_pile_center(pile)))


func _line(p: Vector3, tag: String) -> void:
	var warn := ""
	if p.x < AREA_X.x or p.x > AREA_X.y or p.z < AREA_Z.x or p.z > AREA_Z.y:
		warn = "   ← 跑到桌面外面了！"
	print("  %s  x %.4f   z %.4f   y %.4f%s" % [tag, p.x, p.z, p.y, warn])
