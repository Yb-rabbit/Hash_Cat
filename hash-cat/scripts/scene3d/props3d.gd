class_name Props3D
extends Node3D
## 桌上的公开账本实体：所有数字都要能在桌面上数出来，靠形状而不是字。
##
##   辣筒 / 水筒   ← 牌堆里还剩几辣几水（签子的根数）
##   加菜罐 ×2     ← 两只罐，罐口开着 = 还没用；盖子躺倒 = 用掉了
##   上火碟 ×2     ← 每边一只碟，碟里几颗辣珠 = 上了几分火
##
## 不含规则：只读 Battle3D 的公开字段，按数字增删实体。

const HEAT_MAX := 4
const BEADS := 6            ## 辣 / 水各最多 6 根签
const STICK_TOP := 0.145    ## 签子露出罐口的高度

const HEX_CUP := "#2F2A22"
const HEX_STICK_SPICY := "#FF3A24"
const HEX_STICK_WATER := "#7BE3FF"
const HEX_BEAD := "#FF2E1C"
const HEX_JAR := "#4A3A2A"
const HEX_JAR_LID := "#C9A24A"
const HEX_DISH := "#C8B79B"

var spicy_sticks: Array[MeshInstance3D] = []
var water_sticks: Array[MeshInstance3D] = []
var heat_beads: Array = [[], []]
var jars: Array[Node3D] = []
var jar_lids: Array[Node3D] = []

## 两只罐在锅后；辣 / 水筒在锅前左右；上火碟贴在各自那一侧。
const JAR_SPOTS := [Vector3(-0.20, 0.0, -0.31), Vector3(0.20, 0.0, -0.31)]
const CUP_SPICY := Vector3(-0.33, 0.0, 0.05)
const CUP_WATER := Vector3(0.33, 0.0, 0.05)
## 上火碟贴着各自那一侧的盘堆：左边是你的，右边是对面的。
const HEAT_SPOTS := [Vector3(-0.68, 0.0, 0.10), Vector3(0.68, 0.0, -0.10)]

var _built := false

func build(table_y: float) -> void:
	if _built:
		return
	_built = true
	_build_jars(table_y)
	spicy_sticks = _build_cup(table_y, CUP_SPICY, HEX_STICK_SPICY)
	water_sticks = _build_cup(table_y, CUP_WATER, HEX_STICK_WATER)
	for side in 2:
		heat_beads[side] = _build_heat_dish(table_y, HEAT_SPOTS[side])

## 把公开数字搬上桌：多退少补，不做动画（动画归 presenter）。
func sync(battle: Battle3D) -> void:
	if not _built:
		return
	_show_count(spicy_sticks, battle.spicy_left)
	_show_count(water_sticks, battle.water_left)
	for side in 2:
		_show_count(heat_beads[side], int(battle.heat[side]))
	_sync_jars(battle.extra_stack.size())

# ---------------------------------------------------------------- 罐

func _build_jars(table_y: float) -> void:
	var body := CylinderMesh.new()
	body.top_radius = 0.062
	body.bottom_radius = 0.054
	body.height = 0.130
	body.radial_segments = 18
	body.rings = 1
	var body_mat := _mat(HEX_JAR, 0.85)
	var lid_mesh := CylinderMesh.new()
	lid_mesh.top_radius = 0.066
	lid_mesh.bottom_radius = 0.066
	lid_mesh.height = 0.014
	lid_mesh.radial_segments = 18
	var lid_mat := _mat(HEX_JAR_LID, 0.35)
	lid_mat.metallic = 0.6
	lid_mat.emission_enabled = true
	lid_mat.emission = Color(HEX_JAR_LID)
	lid_mat.emission_energy_multiplier = 0.25

	for i in JAR_SPOTS.size():
		var jar := Node3D.new()
		jar.name = "Jar%d" % i
		jar.position = JAR_SPOTS[i] + Vector3(0.0, table_y, 0.0)
		add_child(jar)
		_mesh(jar, body, Vector3(0.0, 0.065, 0.0), body_mat, "Body")
		var lid := Node3D.new()
		lid.name = "Lid"
		lid.position = Vector3(0.0, 0.137, 0.0)
		jar.add_child(lid)
		_mesh(lid, lid_mesh, Vector3.ZERO, lid_mat, "Cap")
		jar_lids.append(lid)
		jars.append(jar)

## 罐子用了就开盖：盖子横躺在罐边，一眼看得出「这只开过了」。
func _sync_jars(left: int) -> void:
	for i in jar_lids.size():
		var open := i >= left
		var lid: Node3D = jar_lids[i]
		var target_pos := Vector3(-0.092, 0.007, 0.058) if open else Vector3(0.0, 0.137, 0.0)
		var target_rot := Vector3(0.0, 0.0, 90.0) if open else Vector3.ZERO
		if not lid.position.is_equal_approx(target_pos):
			lid.position = target_pos
		if not lid.rotation_degrees.is_equal_approx(target_rot):
			lid.rotation_degrees = target_rot

# ---------------------------------------------------------------- 辣 / 水筒

func _build_cup(table_y: float, pos: Vector3, stick_hex: String) -> Array[MeshInstance3D]:
	var root := Node3D.new()
	root.name = "Cup"
	root.position = pos + Vector3(0.0, table_y, 0.0)
	add_child(root)
	var body := CylinderMesh.new()
	body.top_radius = 0.062
	body.bottom_radius = 0.050
	body.height = 0.085
	body.radial_segments = 20
	body.rings = 1
	_mesh(root, body, Vector3(0.0, 0.042, 0.0), _mat(HEX_CUP, 0.9), "Body")
	var mouth := TorusMesh.new()
	mouth.inner_radius = 0.056
	mouth.outer_radius = 0.064
	mouth.rings = 20
	mouth.ring_segments = 6
	_mesh(root, mouth, Vector3(0.0, 0.085, 0.0), _mat("#15120E", 0.8), "Mouth")

	var stick := CylinderMesh.new()
	stick.top_radius = 0.007
	stick.bottom_radius = 0.007
	stick.height = STICK_TOP * 1.6
	stick.radial_segments = 6
	stick.rings = 1
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(stick_hex)
	mat.emission_enabled = true
	mat.emission = Color(stick_hex)
	mat.emission_energy_multiplier = 0.55
	mat.roughness = 0.6

	var out: Array[MeshInstance3D] = []
	for i in BEADS:
		var a := TAU * float(i) / float(BEADS) + 0.4
		var r := 0.028
		var node := MeshInstance3D.new()
		node.name = "Stick%d" % i
		node.mesh = stick
		node.material_override = mat
		node.position = Vector3(cos(a) * r, STICK_TOP * 0.5 + 0.06, sin(a) * r)
		node.rotation_degrees = Vector3(6.0 * cos(a), 0.0, 6.0 * sin(a))
		root.add_child(node)
		out.append(node)
	return out

# ---------------------------------------------------------------- 上火碟

func _build_heat_dish(table_y: float, pos: Vector3) -> Array[MeshInstance3D]:
	var root := Node3D.new()
	root.name = "HeatDish"
	root.position = pos + Vector3(0.0, table_y, 0.0)
	add_child(root)
	var dish := CylinderMesh.new()
	dish.top_radius = 0.088
	dish.bottom_radius = 0.074
	dish.height = 0.018
	dish.radial_segments = 20
	dish.rings = 1
	_mesh(root, dish, Vector3(0.0, 0.009, 0.0), _mat(HEX_DISH, 0.62), "Dish")

	## 4 个空槽：没上火的时候也看得出「这里一共 4 格」。
	var hole := TorusMesh.new()
	hole.inner_radius = 0.012
	hole.outer_radius = 0.019
	hole.rings = 12
	hole.ring_segments = 5
	var hole_mat := _mat("#0E0C0A", 0.95)
	for i in HEAT_MAX:
		_mesh(root, hole, Vector3(-0.054 + 0.036 * float(i), 0.017, 0.0), hole_mat, "Hole%d" % i)

	var bead := SphereMesh.new()
	bead.radius = 0.013
	bead.height = 0.020
	bead.radial_segments = 10
	bead.rings = 6
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(HEX_BEAD)
	mat.emission_enabled = true
	mat.emission = Color(HEX_BEAD)
	mat.emission_energy_multiplier = 1.1
	mat.roughness = 0.45

	var out: Array[MeshInstance3D] = []
	for i in HEAT_MAX:
		var node := MeshInstance3D.new()
		node.name = "Bead%d" % i
		node.mesh = bead
		node.material_override = mat
		node.position = Vector3(-0.054 + 0.036 * float(i), 0.024, 0.0)
		root.add_child(node)
		out.append(node)
	return out

# ---------------------------------------------------------------- 共用

func _show_count(nodes: Array, n: int) -> void:
	for i in nodes.size():
		var node: Node3D = nodes[i]
		if node != null:
			node.visible = i < n

func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, node_name: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_name
	node.mesh = mesh
	node.material_override = mat
	node.position = pos
	parent.add_child(node)
	return node

func _mat(hex: String, roughness: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(hex)
	mat.roughness = roughness
	return mat
