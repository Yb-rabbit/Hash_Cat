class_name Presenter3D
extends Node3D
## 玩法层 → 桌面：把 Battle3D 的只读状态翻成 3D 表现。
##
##   槽位 i   ↔  deck[i]（队列第 i 张，顺序对玩家保密）
##   封条     ↔  plate.seasoned（黑黄胶带，公开可见）
##   扣碗     ↔  plate.unknown（真的扣一只碗，起菜时揭开）
##   辣签/水珠 ↔  plate.know[玩家]（只给自己看的那一枚筹码）
##   吃掉的盘 ↔ 对应那一边的空盘叠（公开证据，能数）
##
## 桌上不放任何说明文字：所有信息都是能被数的实物。
## 演出是一条串行队列（见 play），同一时刻只有一处在动。

const RING := Tray3D.SLOTS
const SEAL_Y := 0.0845    ## 封条压在菜团顶（菜面 0.0855），两头再斜着落到盘沿
const BOWL_Y := 0.020
const TOKEN_Y := 0.052    ## 筹码搁在盘子近侧边上

## 节拍表（秒）—— 一次投喂从起菜到换手的时间预算。
const BEAT_SERVE := 0.55
const BEAT_HOVER := 0.30
const BEAT_REVEAL := 0.45
const BEAT_REACT := 0.45
const BEAT_STACK := 0.40
const BEAT_ADVANCE := 0.35
const BEAT_TURN := 0.30

const HEX_SEAL := "#26221B"
const HEX_TAPE := "#E7C13A"
const HEX_SPICY := "#FF2B1F"
const HEX_WATER := "#8FFFC4"
const HEX_BOWL := "#2B2B33"

signal beat_finished(what: String)

var dio                       ## Diorama 根（弱类型：避免和 scene3d 互相依赖）
var battle: Battle3D

var seals: Array[Node3D] = []
var bowls: Array[Node3D] = []
var know_tokens: Array[Node3D] = []

var _queue: PackedStringArray = PackedStringArray()
var _draining := false
## 关掉演出（批量跑/测试）时，refresh 仍然即时同步，只是不播节拍。
var animate := true
var _font: Font
var _plate_mesh: CylinderMesh
var _food_mesh: SphereMesh
var _seen_uid := -1
var _reloads_seen := -1
var _eaten_seen := [0, 0]
var _defer_add := [0, 0]
var _epoch := 0

func setup(p_dio, p_battle: Battle3D) -> void:
	dio = p_dio
	battle = p_battle
	_font = _load_font()
	_build_meshes()
	_build_marks()
	_seen_uid = -1
	_reloads_seen = -1
	_eaten_seen = [0, 0]
	_defer_add = [0, 0]
	refresh()

# ---------------------------------------------------------------- 建标记

func _build_marks() -> void:
	if not seals.is_empty() or dio == null:
		return
	for i in RING:
		var root: Node3D = dio.plate_root(i)
		if root == null:
			continue
		seals.append(_make_seal(root))
		bowls.append(_make_bowl(root))
		know_tokens.append(_make_know_token(root))

## 黑黄封条：一条压在菜团上的胶带——中间一段平贴菜面，两头斜着压到盘沿。
## 三段拼起来才像"缠过去"，一整块平板悬在菜上方会被看成一块牌子。
func _make_seal(parent: Node3D) -> Node3D:
	var seal := Node3D.new()
	seal.name = "Seal"
	seal.position = Vector3(0.0, SEAL_Y, 0.0)
	seal.visible = false
	parent.add_child(seal)
	_tape_segment(seal, 0.034, Vector3(0.0, 0.0, 0.0), 0.0)
	_tape_segment(seal, 0.066, Vector3(0.037, -0.023, 0.0), -40.0)
	_tape_segment(seal, 0.066, Vector3(-0.037, -0.023, 0.0), 40.0)
	return seal

## 一段胶带：深色带子 + 中间一小块黄（黄黑相间 = 危险条纹的缩略）。
## 只有深色带子的话，暗场里什么都不剩。
func _tape_segment(parent: Node3D, length: float, pos: Vector3, rot_z_deg: float) -> void:
	var seg := Node3D.new()
	seg.position = pos
	seg.rotation_degrees = Vector3(0.0, 0.0, rot_z_deg)
	parent.add_child(seg)
	var band := BoxMesh.new()
	band.size = Vector3(length, 0.010, 0.040)
	seg.add_child(_mesh_node(band, Vector3.ZERO, _flat(HEX_SEAL)))
	var dash := BoxMesh.new()
	dash.size = Vector3(length * 0.62, 0.011, 0.038)
	seg.add_child(_mesh_node(dash, Vector3(0.0, 0.001, 0.0), _flat(HEX_TAPE)))

## 扣碗：一只真的碗倒扣在盘子上。未知盘就长这样，没有问号。
func _make_bowl(parent: Node3D) -> Node3D:
	var bowl := Node3D.new()
	bowl.name = "Bowl"
	bowl.position = Vector3(0.0, BOWL_Y, 0.0)
	bowl.visible = false
	parent.add_child(bowl)

	var body := CylinderMesh.new()
	body.top_radius = 0.038
	body.bottom_radius = 0.098
	body.height = 0.072
	body.radial_segments = 20
	body.rings = 1
	var mat := _flat(HEX_BOWL)
	mat.metallic = 0.25
	mat.roughness = 0.55
	bowl.add_child(_mesh_node(body, Vector3(0.0, 0.036, 0.0), mat))

	var knob := SphereMesh.new()
	knob.radius = 0.014
	knob.height = 0.018
	bowl.add_child(_mesh_node(knob, Vector3(0.0, 0.078, 0.0), _flat("#3E3E48")))
	return bowl

## 私知筹码：辣 = 一根立在盘沿的小辣椒；水 = 一颗水珠。只给自己看。
func _make_know_token(parent: Node3D) -> Node3D:
	var token := Node3D.new()
	token.name = "KnowToken"
	token.position = Vector3(0.0, TOKEN_Y, 0.068)
	token.visible = false
	parent.add_child(token)

	var chili := CapsuleMesh.new()
	chili.radius = 0.011
	chili.height = 0.052
	var chili_node := _mesh_node(chili, Vector3(0.0, 0.014, 0.0), _emissive(HEX_SPICY, 0.6))
	chili_node.name = "Chili"
	chili_node.rotation_degrees = Vector3(72.0, 0.0, 22.0)
	token.add_child(chili_node)

	var drop := SphereMesh.new()
	drop.radius = 0.014
	drop.height = 0.024
	var drop_node := _mesh_node(drop, Vector3(0.0, 0.010, 0.0), _emissive(HEX_WATER, 0.5))
	drop_node.name = "Drop"
	drop_node.scale = Vector3(1.0, 1.25, 1.0)
	token.add_child(drop_node)
	return token

func _build_meshes() -> void:
	_plate_mesh = CylinderMesh.new()
	_plate_mesh.top_radius = 0.085
	_plate_mesh.bottom_radius = 0.077
	_plate_mesh.height = 0.018
	_plate_mesh.radial_segments = 24
	_plate_mesh.rings = 1
	_food_mesh = SphereMesh.new()
	_food_mesh.radius = 0.045
	_food_mesh.height = 0.055
	_food_mesh.radial_segments = 16
	_food_mesh.rings = 8

# ---------------------------------------------------------------- 状态同步

## 全量刷新：槽位显隐、封条、扣碗、私知筹码、两叠空盘、桌上账本。
func refresh() -> void:
	if battle == null or seals.is_empty():
		return
	var shown_slots: int = mini(battle.plates_left(), RING)
	var deck: Array = battle.deck
	for i in RING:
		var root: Node3D = dio.plate_root(i)
		if root == null:
			continue
		var shown := i < shown_slots
		root.visible = shown
		var plate: Dictionary = deck[i] if i < deck.size() else {}

		var seasoned := bool(plate.get("seasoned", false))
		var unknown := bool(plate.get("unknown", false))
		seals[i].visible = shown and seasoned
		bowls[i].visible = shown and unknown

		var known := -1
		if not plate.is_empty():
			var know: Array = plate.get("know", [-1, -1])
			known = int(know[Battle3D.PLAYER])
		## 扣着的盘不露私知：碗都没揭，筹码无处可放。
		var show_know := shown and known != -1 and not unknown
		know_tokens[i].visible = show_know
		if show_know:
			var spicy := known == Effects.SPICY
			var chili := know_tokens[i].get_node_or_null("Chili")
			var drop := know_tokens[i].get_node_or_null("Drop")
			if chili != null:
				chili.visible = spicy
			if drop != null:
				drop.visible = not spicy

	_sync_slot_zero()
	_sync_eaten()
	if dio.tray != null:
		dio.tray.set_current(0)
	if dio.props != null:
		dio.props.sync(battle)

## 当前盘换了（吃完 / 撤盘 / 调包）就把 0 号位的外观擦干净，别把上一盘的颜色留下。
func _sync_slot_zero() -> void:
	var plate := battle.current_plate()
	var uid := int(plate.get("uid", -1))
	if uid == _seen_uid:
		return
	_seen_uid = uid
	if not plate.is_empty():
		dio.reset_plate_visual(0)

## 空盘叠 = 这一弹匣里「被吃掉」的盘数，按侧分开数。
## 正在飞的那一张由 _beat_eaten 落地时补上（_defer_add），避免同一只盘出现两次。
func _sync_eaten() -> void:
	if battle.reloads != _reloads_seen:
		_reloads_seen = battle.reloads
		_eaten_seen = [0, 0]
		_defer_add = [0, 0]
		_epoch = _epoch + 1
		dio.clear_served()
	for side in 2:
		var target: int = battle.eaten_by(side) - int(_defer_add[side])
		while int(_eaten_seen[side]) > target and int(_eaten_seen[side]) > 0:
			dio.pop_served_plate(side)
			_eaten_seen[side] = int(_eaten_seen[side]) - 1
		while int(_eaten_seen[side]) < target:
			dio.add_served_plate(side)
			_eaten_seen[side] = int(_eaten_seen[side]) + 1

# ---------------------------------------------------------------- 事件演出

## 事件进队列，串行播；调用方不用 await，也不会两段动画叠在一起。
func play(events: Array) -> void:
	if events.is_empty() or not animate:
		return
	for raw in events:
		_queue.append(str(raw))
	if not _draining:
		_drain()

## 重开时把没播完的节拍丢掉，避免旧动画往新一局里塞盘子。
func clear_queue() -> void:
	_queue.clear()
	_defer_add = [0, 0]
	_epoch = _epoch + 1

func is_busy() -> bool:
	return _draining

func _drain() -> void:
	_draining = true
	while not _queue.is_empty():
		var e: String = _queue[0]
		_queue.remove_at(0)
		await _beat(e)
	# 一串节拍播完：镜头回主视角，别把它留在某个盘子上。
	_cut_back(0.45)
	_draining = false

# ---------------------------------------------------------------- 镜头

## Presenter 不直接摸相机，所有机位/转向都走 CameraRig（唯一导演）。
func _cam():
	return dio.camera_rig if dio != null else null

func _aim(world_pos: Vector3, weight := 0.38, dur := 0.30) -> void:
	var rig = _cam()
	if rig != null:
		rig.look_at_world(world_pos, dur, weight)

func _cut(kind: String) -> void:
	var rig = _cam()
	if rig != null:
		rig.insert(kind)

func _cut_back(dur := 0.34) -> void:
	var rig = _cam()
	if rig != null:
		rig.restore(dur)

func _shake(amount := 0.012) -> void:
	var rig = _cam()
	if rig != null:
		rig.shake(amount)

func _beat(e: String) -> void:
	if e.begins_with("seasoned:"):
		await _beat_season()
	elif e.begins_with("reveal:"):
		await _beat_reveal(e.ends_with(Effects.content_text(Effects.SPICY)))
	elif e == "unknown_added" or e.begins_with("jar_opened:"):
		await _beat_jar()
	elif e.begins_with("eaten:"):
		await _beat_eaten(e)
	elif e.begins_with("discard:"):
		await _beat_discard()
	elif e.begins_with("recycle:"):
		await _beat_recycle()
	elif e.begins_with("heat:"):
		await _beat_heat(e)
	elif e.begins_with("turn:"):
		dio.tray.set_acting(int(e.substr(5)))
		await _wait(BEAT_TURN)
	elif e.begins_with("water_self:") or e.begins_with("water_opponent:") or e.begins_with("hit:"):
		await _wait(BEAT_REACT * 0.5)

## 下料：封条压上去（从大缩到原位，像被手按了一下）。镜头往这一盘偏一下。
func _beat_season() -> void:
	_aim(dio.plate_world_pos(0))
	pop_seal(0)
	await _wait(BEAT_HOVER)

## 揭晓：扣碗先抬起来，盘子亮色 + 冒汽；这就是「起菜」那一下。
## 镜头跟着这一盘走；辣的那一下镜头震一下（"手心出汗"而不是"哈哈哈"）。
func _beat_reveal(spicy: bool) -> void:
	_aim(dio.plate_world_pos(0))
	var bowl: Node3D = bowls[0] if not bowls.is_empty() else null
	if bowl != null and bowl.visible:
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(bowl, "position:y", BOWL_Y + 0.16, BEAT_REVEAL * 0.7).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(bowl, "rotation:z", 0.6, BEAT_REVEAL * 0.7)
		tw.chain().tween_callback(func() -> void: bowl.visible = false)
		await _wait(BEAT_REVEAL)
	else:
		await _wait(BEAT_REVEAL * 0.4)
	dio.reveal_plate(0, spicy)
	if spicy:
		_shake(0.014)
	await _wait(BEAT_REACT)

## 吃掉的盘：从槽位飞到那一边的空盘叠上，落定才算数。
func _beat_eaten(e: String) -> void:
	var parts := e.split(":")
	var side := int(parts[1]) if parts.size() >= 2 else 0
	var spicy := parts.size() >= 3 and parts[2] == Effects.content_text(Effects.SPICY)
	var from: Vector3 = dio.plate_world_pos(0)
	_aim(dio.served_anchor(side))
	var node := _make_live_plate(spicy)
	add_child(node)
	node.global_position = from
	_defer_add[side] = int(_defer_add[side]) + 1
	var epoch := _epoch

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(node, "global_position", dio.served_anchor(side) + Vector3(0.0, 0.03, 0.0), BEAT_STACK).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(node, "rotation:y", node.rotation.y + 1.6, BEAT_STACK)
	tw.chain().tween_callback(func() -> void:
		_defer_add[side] = maxi(0, int(_defer_add[side]) - 1)
		## 中途重开（epoch 变了）就只把飞行中的盘子丢掉，别往新一局里加。
		if epoch == _epoch and is_inside_tree():
			dio.add_served_plate(side)
			_eaten_seen[side] = int(_eaten_seen[side]) + 1
			dio.puff_at(dio.served_anchor(side), spicy)
		node.queue_free()
	)
	await _wait(BEAT_STACK)

## 撤盘：没人吃，从托盘上滑出去。
func _beat_discard() -> void:
	var node := _make_live_plate(false)
	add_child(node)
	node.global_position = dio.plate_world_pos(0)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(node, "global_position", dio.plate_world_pos(0) + Vector3(0.85, 0.12, 0.15), BEAT_ADVANCE * 1.6)
	tw.tween_property(node, "scale", Vector3(0.2, 0.2, 0.2), BEAT_ADVANCE * 1.6)
	tw.chain().tween_callback(node.queue_free)
	await _wait(BEAT_ADVANCE * 1.2)

## 加菜：罐盖跳一下，一只扣碗落进队尾槽位。硬切到罐口——这是"开了一罐"，值得一个特写。
func _beat_jar() -> void:
	_cut("jar")
	if dio.props != null and not dio.props.jar_lids.is_empty():
		var lid: Node3D = dio.props.jar_lids[0]
		var tw := create_tween()
		tw.tween_property(lid, "position:y", 0.19, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(lid, "position:y", 0.137, 0.18).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	var tail: int = clampi(battle.plates_left() - 1, 0, RING - 1)
	if tail < bowls.size():
		var bowl: Node3D = bowls[tail]
		bowl.position.y = BOWL_Y + 0.22
		var tw2 := create_tween()
		tw2.tween_property(bowl, "position:y", BOWL_Y, 0.26).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await _wait(BEAT_ADVANCE)
	_cut_back(0.26)

## 回锅：一只已吃的盘从空盘叠飞回队尾槽位（内容公开，所以飞的时候就是亮的）。
func _beat_recycle() -> void:
	var tail: int = clampi(battle.plates_left() - 1, 0, RING - 1)
	var node := _make_live_plate(true)
	add_child(node)
	node.global_position = dio.served_anchor(0) + Vector3(0.0, 0.10, 0.0)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(node, "global_position", dio.plate_world_pos(tail) + Vector3(0.0, 0.03, 0.0), BEAT_STACK).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(node, "rotation:y", node.rotation.y - 2.0, BEAT_STACK)
	tw.chain().tween_callback(node.queue_free)
	await _wait(BEAT_STACK)

## 上火 / 降火：对应那侧的光压一下，比数字更早被看到。镜头先看向那一碟炭。
func _beat_heat(e: String) -> void:
	var parts := e.split(":")
	if parts.size() >= 2:
		var side := int(parts[1])
		pop_heat(side)
		var spot := _heat_pos(side)
		if spot != Vector3.ZERO:
			_aim(spot)
	await _wait(BEAT_REACT)

## 那一侧上火碟的世界坐标（碟子里第一颗炭珠）。拿不到就返回 ZERO。
func _heat_pos(side: int) -> Vector3:
	if dio == null or dio.props == null:
		return Vector3.ZERO
	var beads: Array = dio.props.heat_beads
	var idx := clampi(side, 0, beads.size() - 1)
	if beads.is_empty() or beads[idx].is_empty():
		return Vector3.ZERO
	var bead = beads[idx][0]
	return bead.global_position if bead is Node3D else Vector3.ZERO

func _wait(seconds: float) -> void:
	if seconds <= 0.0:
		return
	await get_tree().create_timer(seconds).timeout
	beat_finished.emit("")

# ---------------------------------------------------------------- 小动作

func _make_live_plate(spicy: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "LivePlate"
	root.add_child(_mesh_node(_plate_mesh, Vector3.ZERO, _emissive(HEX_SPICY if spicy else HEX_WATER, 2.2)))
	root.add_child(_mesh_node(_food_mesh, Vector3(0.0, 0.034, 0.0), _flat("#7A1410" if spicy else "#CDEBC8")))
	return root

func pop_seal(i: int) -> void:
	if i >= 0 and i < seals.size():
		seals[i].visible = true
		pop(seals[i])

## 兼容旧调用：问号牌已经没有了，转成「扣碗弹一下」。
func pop_token(i: int) -> void:
	if i >= 0 and i < bowls.size():
		pop(bowls[i])

## 上火脉冲：把对应一侧的灯临时拉亮，比数字更早被看到。
func pop_heat(side: int) -> void:
	if dio == null:
		return
	var light: Light3D = dio.pot_light if side == Battle3D.PLAYER else dio.cat_light
	if light == null:
		return
	var base := light.light_energy
	var tw := create_tween()
	tw.tween_property(light, "light_energy", base * 2.6, 0.12)
	tw.tween_property(light, "light_energy", base, 0.35)

func pop(node: Node3D) -> void:
	if node == null or not node.visible:
		return
	node.scale = Vector3.ONE * 1.8
	var tw := create_tween()
	tw.tween_property(node, "scale", Vector3.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

# ---------------------------------------------------------------- 工厂

func _mesh_node(mesh: Mesh, pos: Vector3, mat: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	node.position = pos
	return node

func _flat(hex: String) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(hex)
	mat.roughness = 0.75
	return mat

func _emissive(hex: String, energy: float) -> StandardMaterial3D:
	var mat := _flat(hex)
	mat.emission_enabled = true
	mat.emission = Color(hex)
	mat.emission_energy_multiplier = energy
	return mat

func _load_font() -> Font:
	var theme := load("res://theme/cat_theme.tres") as Theme
	if theme == null:
		return null
	return theme.default_font
