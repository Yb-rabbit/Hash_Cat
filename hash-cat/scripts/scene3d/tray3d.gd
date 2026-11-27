class_name Tray3D
extends Node3D
## 静态托盘（Buckshot 式）：8 个凹位排成一条线。
## 队列读法 = 从左到右：金环套住的那一格就是下一盘要吃的，加菜多出来的落在最右。
## 只搭几何 + 提供槽位坐标：不含规则，也不自己转。

const SLOTS := 8
const COLS := 8
const COL_SPACING := 0.172
const ROW_NEAR_Z := 0.52
const BOARD_THICK := 0.026
const BOARD_W := 1.36
const BOARD_D := 0.30
const BOARD_CENTER_Z := 0.52
const PLATE_RADIUS := 0.085
## 「现在这一盘」头顶那束光的高度（相对托盘）。
const ATTENTION_Y := 0.34

const HEX_BOARD := "#3A2414"
const HEX_LIP := "#5E3C22"
const HEX_DIVOT := "#22150A"
const HEX_NOW := "#FFD98A"
const HEX_ACT_ME := "#FFB26B"
const HEX_ACT_CAT := "#9CC4FF"

## 8 个槽位（盘子挂在这里，槽位自己不动）。
var slots: Array[Node3D] = []
## 「现在这一盘」的金环。
var now_ring: MeshInstance3D
## 「现在这一盘」头顶的一束窄光：金环 + 光柱 = 唯一的「看这里」。
var attention: SpotLight3D
## 行动方的小灯：这盘该谁动筷，灯就亮在托盘这一侧。
var act_lamp: OmniLight3D
var act_glow: MeshInstance3D

var _ring_mat: StandardMaterial3D
var _glow_mat: StandardMaterial3D
var _tween: Tween
var _pulse := 0.0

func _ready() -> void:
	_build()

func slot_local(i: int) -> Vector3:
	var idx := clampi(i, 0, SLOTS - 1)
	var col := idx % COLS
	var x := (float(col) - float(COLS - 1) * 0.5) * COL_SPACING
	return Vector3(x, 0.0, ROW_NEAR_Z)

func slot_root(i: int) -> Node3D:
	if slots.is_empty():
		return null
	return slots[clampi(i, 0, slots.size() - 1)]

func slot_world(i: int) -> Vector3:
	var root := slot_root(i)
	return root.global_position if root != null else global_position

## 把金环挪到当前盘上（换盘时调用）：金环 + 头顶那束光一起走。
func set_current(i: int) -> void:
	if now_ring == null:
		return
	var target := slot_local(i) + Vector3(0.0, 0.003, 0.0)
	now_ring.visible = true
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween().set_parallel(true)
	_tween.tween_property(now_ring, "position", target, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if attention != null:
		var spot_target := slot_local(i) + Vector3(0.0, ATTENTION_Y, 0.0)
		_tween.tween_property(attention, "position", spot_target, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

## 行动权：灯亮在行动方那一侧（0 = 你这边，1 = 猫那边）。
func set_acting(who: int) -> void:
	if act_lamp == null:
		return
	var mine := who == 0
	act_lamp.position = Vector3(0.0, 0.06, (ROW_NEAR_Z + 0.13) if mine else -0.62)
	act_lamp.light_color = Color(HEX_ACT_ME if mine else HEX_ACT_CAT)
	## 指示灯只照自己脚下一点点：太亮会把整排盘子洗成白饼。
	act_lamp.light_energy = 0.20 if mine else 0.14
	act_lamp.omni_range = 0.42
	if act_glow != null:
		act_glow.position = act_lamp.position + Vector3(0.0, -0.075, 0.0)
	if _glow_mat != null:
		_glow_mat.albedo_color = Color(HEX_ACT_ME if mine else HEX_ACT_CAT)
		_glow_mat.emission = Color(HEX_ACT_ME if mine else HEX_ACT_CAT)

# ---------------------------------------------------------------- 呼吸

## 金环 + 那束光以 2.6 秒的周期轻微起伏：这是画面里唯一"在指"的东西，不能是死光。
func _process(delta: float) -> void:
	if _ring_mat == null or now_ring == null or not now_ring.visible:
		return
	_pulse += delta
	var k := sin(_pulse * 2.4)
	_ring_mat.emission_energy_multiplier = 0.85 + 0.25 * k
	if attention != null:
		attention.light_energy = 0.11 + 0.03 * k

# ---------------------------------------------------------------- 搭建

func _build() -> void:
	if not slots.is_empty():
		return
	var board := BoxMesh.new()
	board.size = Vector3(BOARD_W, BOARD_THICK, BOARD_D)
	_mesh(board, Vector3(0.0, -BOARD_THICK * 0.5, BOARD_CENTER_Z), _mat(HEX_BOARD, 0.85), "Board")

	# 前沿一条浅色木边：让人一眼看出这是一块端过来的托板。
	var lip := BoxMesh.new()
	lip.size = Vector3(BOARD_W, 0.012, 0.028)
	_mesh(lip, Vector3(0.0, 0.004, BOARD_CENTER_Z + BOARD_D * 0.5 - 0.014), _mat(HEX_LIP, 0.78), "Lip")

	var divot := TorusMesh.new()
	divot.inner_radius = PLATE_RADIUS - 0.006
	divot.outer_radius = PLATE_RADIUS + 0.002
	divot.rings = 20
	divot.ring_segments = 5
	var divot_mat := _mat(HEX_DIVOT, 0.95)
	for i in SLOTS:
		var root := Node3D.new()
		root.name = "Slot%d" % i
		root.position = slot_local(i)
		add_child(root)
		_mesh(divot, Vector3(0.0, 0.006, 0.0), divot_mat, "Divot", root)
		slots.append(root)

	# 「现在这一盘」金环：比盘子大一圈，平贴在托板上，落在盘子外沿之外，
	# 不然环会被盘沿挡住，只剩几段黄色的弧线。
	var ring := TorusMesh.new()
	ring.inner_radius = PLATE_RADIUS + 0.013
	ring.outer_radius = PLATE_RADIUS + 0.031
	ring.rings = 24
	ring.ring_segments = 6
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.albedo_color = Color(HEX_NOW)
	_ring_mat.emission_enabled = true
	_ring_mat.emission = Color(HEX_NOW)
	_ring_mat.emission_energy_multiplier = 0.85
	now_ring = _mesh(ring, slot_local(0), _ring_mat, "NowRing")

	# 「现在这一盘」头顶那一束：光柱落在当前盘上，跟着金环一起挪。
	attention = SpotLight3D.new()
	attention.name = "NowSpot"
	attention.light_color = Color(HEX_NOW)
	attention.light_energy = 0.12
	attention.spot_range = 1.15
	attention.spot_angle = 21.0
	attention.spot_attenuation = 1.4
	attention.shadow_enabled = false
	attention.position = slot_local(0) + Vector3(0.0, ATTENTION_Y, 0.0)
	attention.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	add_child(attention)

	# 行动灯：托盘前沿一只小铜灯（亮 = 该你；挪到后沿 = 猫在动筷）。
	act_lamp = OmniLight3D.new()
	act_lamp.name = "ActLamp"
	act_lamp.position = Vector3(0.0, 0.10, ROW_NEAR_Z + 0.13)
	act_lamp.light_color = Color(HEX_ACT_ME)
	act_lamp.light_energy = 0.20
	act_lamp.omni_range = 0.42
	act_lamp.shadow_enabled = false
	add_child(act_lamp)

	var glow := SphereMesh.new()
	glow.radius = 0.016
	glow.height = 0.032
	_glow_mat = StandardMaterial3D.new()
	_glow_mat.albedo_color = Color(HEX_ACT_ME)
	_glow_mat.emission_enabled = true
	_glow_mat.emission = Color(HEX_ACT_ME)
	_glow_mat.emission_energy_multiplier = 2.2
	act_glow = _mesh(glow, act_lamp.position + Vector3(0.0, -0.075, 0.0), _glow_mat, "ActGlow")

	# 铜灯座：一小截圆柱，把光点固定在托盘前沿，不至于像浮在空中的光球。
	var stand := CylinderMesh.new()
	stand.top_radius = 0.020
	stand.bottom_radius = 0.026
	stand.height = 0.030
	stand.radial_segments = 14
	stand.rings = 1
	act_glow.add_child(_mesh_node_at(stand, Vector3(0.0, -0.020, 0.0), _mat("#8A6A3A", 0.45)))

# ---------------------------------------------------------------- 工厂

func _mesh(mesh: Mesh, pos: Vector3, mat: Material, node_name: String, parent: Node = null) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_name
	node.mesh = mesh
	node.material_override = mat
	node.position = pos
	if parent == null:
		add_child(node)
	else:
		parent.add_child(node)
	return node

func _mat(hex: String, roughness: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(hex)
	mat.roughness = roughness
	return mat

func _mesh_node_at(mesh: Mesh, pos: Vector3, mat: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	node.position = pos
	return node
