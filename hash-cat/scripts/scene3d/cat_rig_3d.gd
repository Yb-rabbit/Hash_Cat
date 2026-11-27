class_name CatRig3D
extends Node3D
## 灰盒几何猫：胶囊身 + 球头 + 锥耳×2 + 珠链尾巴，无需骨骼。
## 与 2D 的 CatView 保持同一套表情 key（cold / pretend / alert / tsundere / edge），
## 后续把 BattleUI 的猫换成 3D 时，调用方不需要改。

const ORANGE := "#C87433"
const CREAM := "#E2CDA8"
const DARK := "#5A3418"

## 表情参数：耳朵压平 / 尾巴摆幅 / 尾巴频率 / 身体压低 / 炸毛缩放 / 歪头 / 瞳孔竖细 / 视线偏航
const EMOTION_PARAMS := {
	"cold":     {"ear": 0.00, "tail_amp": 14.0, "tail_speed": 1.10, "lower": 0.00, "fur": 1.00, "tilt": 0.0, "pupil": 1.00, "yaw": 0.0, "brow": 15.0},
	"pretend":  {"ear": 0.22, "tail_amp": 10.0, "tail_speed": 0.85, "lower": 0.00, "fur": 1.00, "tilt": 7.0, "pupil": 1.00, "yaw": 0.0, "brow": 6.0},
	"alert":    {"ear": -0.20, "tail_amp": 3.0, "tail_speed": 5.20, "lower": 0.05, "fur": 1.00, "tilt": 0.0, "pupil": 0.60, "yaw": 0.0, "brow": 20.0},
	"tsundere": {"ear": 0.55, "tail_amp": 17.0, "tail_speed": 1.60, "lower": 0.00, "fur": 1.00, "tilt": -6.0, "pupil": 1.00, "yaw": 16.0, "brow": 9.0},
	"edge":     {"ear": 0.85, "tail_amp": 2.0, "tail_speed": 6.50, "lower": 0.04, "fur": 1.07, "tilt": 6.0, "pupil": 0.45, "yaw": 0.0, "brow": 25.0},
}

const HEAD_LOCAL := Vector3(0.0, 1.08, 0.22)
const BODY_REST := Vector3(0.0, 0.475, 0.0)

var emotion := "cold"
var head_pivot: Node3D
var ear_l: MeshInstance3D
var ear_r: MeshInstance3D
var pupil_l: MeshInstance3D
var pupil_r: MeshInstance3D
var brow_l: MeshInstance3D
var brow_r: MeshInstance3D
var tail_pivot: Node3D
var tail_tip: MeshInstance3D
var look_enabled := true

var _built := false
var _time := 0.0
var _tail_phase := 0.0
var _tail_amp := 14.0
var _tail_speed := 1.1
var _ear_flat := 0.0
var _body_lower := 0.0
var _fur := 1.0
var _tilt := 0.0
var _pupil_ratio := 1.0
var _emotion_yaw := 0.0
var _emotion_pitch := 0.0

var _orange_mat: StandardMaterial3D
var _cream_mat: StandardMaterial3D
var _dark_mat: StandardMaterial3D
var _eye_mat: StandardMaterial3D

func _ready() -> void:
	_build()
	_built = true
	set_emotion(emotion, true)

# ---------------------------------------------------------------- 建模型

func _build() -> void:
	_orange_mat = _mat(ORANGE, 0.86)
	_cream_mat = _mat(CREAM, 0.9)
	_dark_mat = _mat(DARK, 0.75)
	_eye_mat = _mat("#F5D76E", 0.35, 0.4, 0.5)

	var body := MeshInstance3D.new()
	body.name = "Body"
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.19
	capsule.height = 0.95
	capsule.radial_segments = 24
	capsule.rings = 8
	body.mesh = capsule
	body.material_override = _orange_mat
	body.position = BODY_REST
	add_child(body)

	# 胸口的浅色毛：让上半身从桌沿后面也能读出来。
	var chest := MeshInstance3D.new()
	chest.name = "Chest"
	var chest_mesh := SphereMesh.new()
	chest_mesh.radius = 0.125
	chest_mesh.height = 0.26
	chest.mesh = chest_mesh
	chest.material_override = _cream_mat
	chest.position = Vector3(0.0, 0.78, 0.10)
	chest.scale = Vector3(0.88, 0.8, 0.6)
	add_child(chest)

	head_pivot = Node3D.new()
	head_pivot.name = "HeadPivot"
	head_pivot.position = HEAD_LOCAL
	add_child(head_pivot)

	var head := MeshInstance3D.new()
	head.name = "Head"
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.16
	head_mesh.height = 0.32
	head_mesh.radial_segments = 28
	head_mesh.rings = 14
	head.mesh = head_mesh
	head.material_override = _orange_mat
	head_pivot.add_child(head)

	ear_l = _make_ear("EarL", Vector3(-0.085, 0.20, 0.0), 11.0)
	ear_r = _make_ear("EarR", Vector3(0.085, 0.20, 0.0), -11.0)

	# 不做浅色口鼻块：一块奶白色的球会在半球头上读出"鸭嘴"。鼻子和嘴直接贴在头的球面上。
	var nose := MeshInstance3D.new()
	nose.name = "Nose"
	var nose_mesh := SphereMesh.new()
	nose_mesh.radius = 0.013
	nose_mesh.height = 0.019
	nose.mesh = nose_mesh
	nose.material_override = _mat("#A85A5E", 0.7)
	nose.position = Vector3(0.0, -0.018, 0.166)
	head_pivot.add_child(nose)

	# 闭着的嘴：一条横线。没有嘴的脸只有"可爱"和"空"两种读法，加一条线就是"没在笑"。
	var mouth := MeshInstance3D.new()
	mouth.name = "Mouth"
	var mouth_mesh := BoxMesh.new()
	mouth_mesh.size = Vector3(0.046, 0.005, 0.004)
	mouth.mesh = mouth_mesh
	mouth.material_override = _dark_mat
	mouth.position = Vector3(0.0, -0.062, 0.150)
	head_pivot.add_child(mouth)

	_make_eye(-1.0)
	_make_eye(1.0)
	_make_whiskers()

	tail_pivot = Node3D.new()
	tail_pivot.name = "TailPivot"
	tail_pivot.position = Vector3(0.17, 0.16, -0.12)
	add_child(tail_pivot)
	_make_tail()

func _make_ear(ear_name: String, pos: Vector3, out_deg: float) -> MeshInstance3D:
	var ear := MeshInstance3D.new()
	ear.name = ear_name
	var cone := CylinderMesh.new()
	cone.top_radius = 0.004
	cone.bottom_radius = 0.078
	cone.height = 0.18
	cone.radial_segments = 12
	cone.rings = 2
	ear.mesh = cone
	ear.material_override = _orange_mat
	ear.position = pos
	ear.rotation_degrees = Vector3(0.0, 0.0, out_deg)
	head_pivot.add_child(ear)
	return ear

func _make_eye(side: float) -> void:
	var eye := MeshInstance3D.new()
	eye.name = "Eye%s" % ("L" if side < 0.0 else "R")
	var mesh := SphereMesh.new()
	mesh.radius = 0.032
	mesh.height = 0.064
	eye.mesh = mesh
	eye.material_override = _eye_mat
	eye.position = Vector3(0.062 * side, 0.032, 0.142)
	# 眼白压扁一点：圆眼 = 萌，窄眼 = 在盯人。
	eye.scale = Vector3(1.0, 0.74, 1.0)
	head_pivot.add_child(eye)

	var pupil := MeshInstance3D.new()
	pupil.name = "Pupil%s" % ("L" if side < 0.0 else "R")
	var pupil_mesh := SphereMesh.new()
	pupil_mesh.radius = 0.0095
	pupil_mesh.height = 0.050
	pupil.mesh = pupil_mesh
	pupil.material_override = _dark_mat
	pupil.position = Vector3(0.062 * side, 0.032, 0.166)
	pupil.set_meta("base", pupil.position)
	head_pivot.add_child(pupil)
	if side < 0.0:
		pupil_l = pupil
		brow_l = _make_brow(side)
	else:
		pupil_r = pupil
		brow_r = _make_brow(side)

## 眉骨：内端压低的两道深色横条。这是"不高兴"最关键的一笔（没有它，圆头 + 大眼必然是萌的）。
func _make_brow(side: float) -> MeshInstance3D:
	var brow := MeshInstance3D.new()
	brow.name = "Brow%s" % ("L" if side < 0.0 else "R")
	var box := BoxMesh.new()
	box.size = Vector3(0.062, 0.011, 0.008)
	brow.mesh = box
	brow.material_override = _dark_mat
	brow.position = Vector3(0.064 * side, 0.078, 0.146)
	brow.rotation_degrees = Vector3(0.0, 0.0, 15.0 if side > 0.0 else -15.0)
	head_pivot.add_child(brow)
	return brow

func _make_whiskers() -> void:
	for side in [-1.0, 1.0]:
		for i in 2:
			var whisker := MeshInstance3D.new()
			whisker.name = "Whisker"
			var box := BoxMesh.new()
			box.size = Vector3(0.13, 0.0030, 0.0030)
			whisker.mesh = box
			whisker.material_override = _cream_mat
			whisker.position = Vector3(0.13 * side, -0.045 - float(i) * 0.028, 0.145)
			whisker.rotation_degrees = Vector3(0.0, -18.0 * side, 8.0 * side * (1.0 - float(i) * 2.0))
			head_pivot.add_child(whisker)

func _make_tail() -> void:
	var curve := [
		Vector3(0.0, 0.00, 0.00),
		Vector3(0.0, 0.02, -0.10),
		Vector3(0.0, 0.06, -0.19),
		Vector3(0.0, 0.12, -0.26),
		Vector3(0.0, 0.20, -0.31),
	]
	for i in curve.size():
		var bead := MeshInstance3D.new()
		bead.name = "Tail%d" % i
		var mesh := SphereMesh.new()
		mesh.radius = 0.034 - float(i) * 0.0035
		mesh.height = (0.034 - float(i) * 0.0035) * 2.0
		bead.mesh = mesh
		bead.material_override = _orange_mat
		bead.position = curve[i]
		tail_pivot.add_child(bead)
		if i == curve.size() - 1:
			tail_tip = bead

func _mat(hex: String, rough: float, metallic := 0.0, emission := 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(hex)
	mat.roughness = rough
	mat.metallic = metallic
	if emission > 0.0:
		mat.emission_enabled = true
		mat.emission = Color(hex)
		mat.emission_energy_multiplier = emission
	return mat

# ---------------------------------------------------------------- 表情 / 演出

func set_emotion(key: String, immediate := false) -> void:
	emotion = key if EMOTION_PARAMS.has(key) else "cold"
	if not _built:
		return
	var p: Dictionary = EMOTION_PARAMS[emotion]
	_ear_flat = p.ear
	_tail_amp = p.tail_amp
	_tail_speed = p.tail_speed
	_body_lower = p.lower
	_fur = p.fur
	_tilt = p.tilt
	_pupil_ratio = p.pupil
	_emotion_yaw = p.yaw
	_emotion_pitch = 0.0

	var ear_l_x := deg_to_rad(78.0 * _ear_flat)
	_apply_brow(float(p.get("brow", 15.0)))
	if immediate:
		ear_l.rotation.x = ear_l_x
		ear_r.rotation.x = ear_l_x
		_apply_body_state()
		for pupil in [pupil_l, pupil_r]:
			pupil.scale = Vector3(1.0, _pupil_ratio, 1.0)
	else:
		var t := create_tween().set_parallel(true)
		t.tween_property(ear_l, "rotation:x", ear_l_x, 0.28)
		t.tween_property(ear_r, "rotation:x", ear_l_x, 0.28)
		t.tween_property(self, "scale", Vector3.ONE * _fur, 0.20)
		t.tween_property(self, "position:y", -_body_lower, 0.20)
		for pupil in [pupil_l, pupil_r]:
			t.tween_property(pupil, "scale", Vector3(1.0, _pupil_ratio, 1.0), 0.20)

## 眉毛角度 = 情绪：内端越压低越凶（15° 是"不笑"，25° 是"要咬人"）。
func _apply_brow(deg: float) -> void:
	if brow_l == null or brow_r == null:
		return
	brow_l.rotation_degrees.z = -deg
	brow_r.rotation_degrees.z = deg
	var drop := 0.0018 * clampf(deg / 25.0, 0.0, 1.0)
	brow_l.position.y = 0.078 - drop
	brow_r.position.y = 0.078 - drop

func _apply_body_state() -> void:
	scale = Vector3.ONE * _fur
	position.y = -_body_lower

func _process(delta: float) -> void:
	if not _built:
		return
	_time += delta
	_tail_phase += delta * _tail_speed
	tail_pivot.rotation.y = deg_to_rad(_tail_amp) * sin(_tail_phase)
	if tail_tip != null:
		tail_tip.scale = Vector3.ONE * (1.0 + 0.10 * sin(_tail_phase * 3.0))
	_update_gaze(delta)

## 头部朝相机偏转（限位）+ 瞳孔跟随，对视 = 博弈感。
func _update_gaze(delta: float) -> void:
	if not look_enabled or head_pivot == null:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var dir := cam.global_position - head_pivot.global_position
	var horiz := Vector2(dir.x, dir.z).length()
	if horiz < 0.001:
		return
	var yaw := clampf(atan2(dir.x, dir.z), deg_to_rad(-30.0), deg_to_rad(30.0))
	var pitch := clampf(-atan2(dir.y, horiz), deg_to_rad(-18.0), deg_to_rad(18.0))
	yaw += deg_to_rad(_emotion_yaw)
	pitch += deg_to_rad(_emotion_pitch)
	var k := 1.0 - exp(-delta * 8.0)
	head_pivot.rotation.y = lerp_angle(head_pivot.rotation.y, yaw, k)
	head_pivot.rotation.x = lerp_angle(head_pivot.rotation.x, pitch, k)
	head_pivot.rotation.z = lerp_angle(head_pivot.rotation.z, deg_to_rad(_tilt), k)

	# 头部被限位时，瞳孔继续往相机的方向偏一点。
	var local_cam := head_pivot.to_local(cam.global_position)
	var offset := Vector3(
		clampf(local_cam.x * 0.04, -0.010, 0.010),
		clampf(local_cam.y * 0.05, -0.008, 0.008),
		0.0
	)
	for pupil in [pupil_l, pupil_r]:
		var base: Vector3 = pupil.get_meta("base")
		pupil.position = base + offset

func world_head_height() -> float:
	return head_pivot.global_position.y if head_pivot != null else 0.0
