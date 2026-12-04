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
		var node3 := n as Node3D
		if not node3.rotation.is_zero_approx():
			print("%s  旋转 %s" % [pad, _v(node3.rotation)])
		if n is MeshInstance3D:
			_dump_mesh(pad, n as MeshInstance3D)
	else:
		print("%s%s [%s]" % [pad, n.name, n.get_class()])
	for c in n.get_children():
		_dump(c, depth + 1)


## 打印一个网格零件的**真实尺寸**（AABB）、缩放和材质 —— 改零件姿态前必须先看这个：
## 子弹是横躺还是竖立、直径比槽位间距大还是小、材质有没有贴图，全在这三行里。
func _dump_mesh(pad: String, mi: MeshInstance3D) -> void:
	if mi.mesh == null:
		print("%s  网格：空" % pad)
		return
	var box := mi.mesh.get_aabb()
	var sc := mi.transform.basis.get_scale()
	print("%s  AABB 尺寸 %s  中心 %s  ×缩放 %s = %s" % [
		pad, _v(box.size), _v(box.get_center()), _v(sc), _v(box.size * sc)])
	var mat := mi.get_active_material(0)
	if mat is StandardMaterial3D:
		var sm := mat as StandardMaterial3D
		print("%s  材质 %s  albedo %s  贴图=%s" % [
			pad, sm.resource_name if sm.resource_name != "" else "（无名）",
			str(sm.albedo_color), "有" if sm.albedo_texture != null else "无"])
	elif mat != null:
		print("%s  材质 [%s]" % [pad, mat.get_class()])
	else:
		print("%s  材质：无（用网格自带的）" % pad)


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
