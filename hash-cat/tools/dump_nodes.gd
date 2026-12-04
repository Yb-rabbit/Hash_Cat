extends SceneTree
## 打印场景里任意一棵子树的节点名 + 位置（调 glb 零件路径时用）。
##
##     godot --headless --path . --script res://tools/dump_nodes.gd
##
## 为什么要有它：glb 里的零件名（Lid / AMMO_ROUND_3 / AMMO_SLOT_5 …）**不要在代码里猜**，
## 猜错就是一条静默的 null，跑起来什么也不会发生、还查不出原因。
## 只用来看，不写任何文件。

const SRC := "res://scenes/HOUSE3D.tscn"
## 要打印哪一棵子树（相对场景根）。空 = 打印 Room 下面两层的名字。
const TARGET := "Room/AMMO_BOX_Root"


func _initialize() -> void:
	var packed := load(SRC) as PackedScene
	if packed == null:
		push_error("读不出来：" + SRC)
		quit(1)
		return
	var root := packed.instantiate()
	var node := _find(root, TARGET)
	if node == null:
		print("找不到节点：" + TARGET)
		var room := _find(root, "Room")
		if room != null:
			_list(room, 0, 2)
		root.free()
		quit(1)
		return
	print("== %s（%s）==" % [TARGET, node.get_class()])
	_dump(node, 0)
	root.free()
	quit(0)


## 按 "A/B/C" 逐级往下找（不进树，所以不能用 get_node）。
func _find(root: Node, path: String) -> Node:
	var cur := root
	for part in path.split("/", false):
		if cur == null:
			return null
		cur = cur.get_node_or_null(part)
	return cur


func _dump(n: Node, depth: int) -> void:
	var pad := "  ".repeat(depth)
	if n is Node3D:
		var xf := _world(n as Node3D)
		print("%s%s [%s]  局部 %s  世界 %s" % [
			pad, n.name, n.get_class(), _v((n as Node3D).position), _v(xf.origin)])
	else:
		print("%s%s [%s]" % [pad, n.name, n.get_class()])
	for c in n.get_children():
		_dump(c, depth + 1)


func _list(n: Node, depth: int, max_depth: int) -> void:
	print("%s%s" % ["  ".repeat(depth), n.name])
	if depth >= max_depth:
		return
	for c in n.get_children():
		_list(c, depth + 1, max_depth)


## 手算世界坐标：实例化出来的场景没进树，global_position 会报错，只能自己乘父链。
func _world(node: Node3D) -> Transform3D:
	var t := node.transform
	var p := node.get_parent()
	while p is Node3D:
		t = (p as Node3D).transform * t
		p = p.get_parent()
	return t


func _v(p: Vector3) -> String:
	return "(%.4f, %.4f, %.4f)" % [p.x, p.y, p.z]
