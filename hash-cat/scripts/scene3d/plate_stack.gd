class_name PlateStack
extends Node3D
## 已吃空盘叠放：公开证据，必须能数清。
## 只负责几何与计数，不参与规则判断。

const PLATE_HEIGHT := 0.018
const PLATE_RADIUS := 0.085

var count := 0
var material: Material
var _mesh: CylinderMesh
var _initial := 0

func setup(p_material: Material, initial: int) -> void:
	material = p_material
	_initial = initial
	if is_inside_tree():
		_build_initial()

func _ready() -> void:
	_build_initial()

func _build_initial() -> void:
	if _mesh != null:
		return
	_mesh = CylinderMesh.new()
	_mesh.top_radius = PLATE_RADIUS
	_mesh.bottom_radius = PLATE_RADIUS - 0.008
	_mesh.height = PLATE_HEIGHT
	_mesh.radial_segments = 20
	_mesh.rings = 1
	for i in _initial:
		add_empty_plate()

## 清空整叠（重开 / 重装时用，避免空盘数和牌堆对不上）。
func clear() -> void:
	for child in get_children():
		child.queue_free()
	count = 0
	_initial = 0

func add_empty_plate() -> void:
	if _mesh == null:
		_build_initial()
	var plate := MeshInstance3D.new()
	plate.name = "Empty%d" % count
	plate.mesh = _mesh
	plate.material_override = material
	plate.position = Vector3(0.0, PLATE_HEIGHT * (float(count) + 0.5), 0.0)
	add_child(plate)
	count += 1

## 拿走最上面一只（回锅把盘子放回队列时用，不能清空整叠）。
func pop_empty_plate() -> void:
	if count <= 0:
		return
	count -= 1
	var top := get_node_or_null("Empty%d" % count) as Node3D
	if top != null:
		top.queue_free()
