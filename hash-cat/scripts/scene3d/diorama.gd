extends Node3D
## 3D 灰盒 · 深夜大排档火锅摊对峙（只搭氛围，不含规则）。
## 运行：godot --path . res://scenes/Table3D.tscn
## 截图：godot --path . res://scenes/Table3D.tscn -- --shot=d:/.../shots/01.png [--mood=debt] [--turn=1]
##       [--still]（关呼吸，构图可复现）[--cat]（猫特写）[--shot-after=N]（抓演出中间帧）
##       [--cam=slot|jar|cat_face|cards…]（停到某个道具镜头）[--focus=N]（把 slot 特写挪到第 N 个盘位）
## 调试键：1 默认 / 2 疯批（同时发 account_recorded）/ 3 乖巧 / 4 只留锅光 / C 猫特写 / 空格 辣菜 / X 水菜

signal account_recorded(mood: String)

# ---------------------------------------------------------------- 尺度（米）
const TABLE_TOP_Y := 0.75
const TABLE_RADIUS := 0.80
const POT_RADIUS := 0.25
const POT_HEIGHT := 0.10
## 机位/构图全部交给 CameraRig（主视角在那里定死），这里只留桌面尺度。
const CAT_HEAD_Y := 1.08
const CAT_ROOT_Z := -0.95
const CAT_HEAD_LOCAL := Vector3(0.0, CAT_HEAD_Y, 0.22)
const PLATE_COUNT := Tray3D.SLOTS   ## 托盘 8 格：6 盘 + 加菜最多 2 只扣碗

# ---------------------------------------------------------------- 色板
const HEX_TABLE := "#6E4622"
const HEX_TRAY := "#4B2F1B"
const HEX_SOUP := "#D6301F"
const HEX_WARN := "#FF3B30"
const HEX_NIGHT := "#141428"
const HEX_FOG := "#1A1A2E"
const HEX_WARM := "#FFB26B"
const HEX_CAT := "#E8944A"

var env: Environment
var world_env: WorldEnvironment
var player_cam: Camera3D
var cat_cam: Camera3D
var camera_rig: CameraRig

var main_light: OmniLight3D
var pot_light: OmniLight3D
var cat_light: SpotLight3D
var neon_light: OmniLight3D
var neon_label: Label3D
var lantern_lights: Array[OmniLight3D] = []

var tray: Tray3D
var props: Props3D
var pot_flicker: PotFlicker
var cat: CatRig3D
var mood: MoodController
var steam: Array[SteamEmitter] = []
var plates: Array[Node3D] = []
var stacks: Array[PlateStack] = []

var plate_material: StandardMaterial3D
var food_material: StandardMaterial3D
var soup_material: StandardMaterial3D
var lantern_material: StandardMaterial3D
var card_labels: Array[Label3D] = []

var _rng := RandomNumberGenerator.new()
var _font: Font
var _next_reveal := 0
var _current_turn := 0

## 灰盒自带的调试键（1/2/3/4/C/空格/X）。玩法场景会把它关掉，避免和游戏操作抢键。
@export var debug_input := true

func _ready() -> void:
	_rng.seed = 20261126
	_font = _load_font()
	_build_environment()
	_build_cameras()
	_build_room()
	_build_table()
	_build_pot()
	_build_tray()
	_build_cat()
	_build_props()
	_build_ledger_props()
	_build_lights()
	_build_chopsticks()
	_build_mood()
	_apply_cmdline()

# ---------------------------------------------------------------- 环境 / 相机

func _build_environment() -> void:
	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(HEX_NIGHT)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#2B3150")
	env.ambient_light_energy = 0.12
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.45
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 1.1
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color(HEX_FOG)
	env.fog_density = 0.035
	env.fog_sky_affect = 0.0
	world_env.environment = env
	add_child(world_env)

func _build_cameras() -> void:
	player_cam = Camera3D.new()
	player_cam.name = "PlayerCam"
	player_cam.near = 0.03
	player_cam.fov = CameraRig.BASE_FOV
	player_cam.current = true
	add_child(player_cam)

	# 镜头导演：主视角构图、注意力转向、道具特写、震屏都由它管。
	camera_rig = CameraRig.new()
	camera_rig.name = "CameraRig"
	add_child(camera_rig)
	camera_rig.setup(player_cam)

	cat_cam = Camera3D.new()
	cat_cam.name = "CatCam"
	cat_cam.fov = 40.0
	cat_cam.near = 0.03
	cat_cam.position = Vector3(0.46, 1.18, -0.18)
	add_child(cat_cam)
	cat_cam.look_at(Vector3(0.0, 1.04, CAT_ROOT_Z + CAT_HEAD_LOCAL.z), Vector3.UP)
	cat_cam.current = false

# ---------------------------------------------------------------- 背景（低模 + 雾遮挡）

func _build_room() -> void:
	var dark := _mat("#181820", 0.98)
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(8.0, 8.0)
	_mesh(self, floor_mesh, Vector3.ZERO, dark, "Floor")

	var ceiling := BoxMesh.new()
	ceiling.size = Vector3(6.0, 0.10, 6.0)
	_mesh(self, ceiling, Vector3(0.0, 2.55, -0.6), _mat("#12121A", 1.0), "Ceiling")

	var back := BoxMesh.new()
	back.size = Vector3(6.0, 2.6, 0.12)
	_mesh(self, back, Vector3(0.0, 1.3, -2.9), _mat("#16161F", 1.0), "BackWall")

	var post_mesh := BoxMesh.new()
	post_mesh.size = Vector3(0.10, 2.6, 0.10)
	_mesh(self, post_mesh, Vector3(-1.55, 1.3, -2.1), dark, "PostL")
	_mesh(self, post_mesh, Vector3(1.55, 1.3, -2.1), dark, "PostR")
	var beam_mesh := BoxMesh.new()
	beam_mesh.size = Vector3(3.3, 0.10, 0.10)
	_mesh(self, beam_mesh, Vector3(0.0, 2.32, -2.1), dark, "Beam")

	# 灯笼 ×2：发光球 + 点光，Glow 靠它们和锅发光撑起来。
	lantern_material = _emissive("#FF7A3D", 0.9, 0.5)
	var ball := SphereMesh.new()
	ball.radius = 0.12
	ball.height = 0.24
	for side in [-1.0, 1.0]:
		var pos := Vector3(1.12 * side, 1.92, -1.62)
		_mesh(self, ball, pos, lantern_material, "Lantern")
		var light := OmniLight3D.new()
		light.name = "LanternLight"
		light.position = pos
		light.light_color = Color("#FF9A55")
		light.light_energy = 0.22
		light.omni_range = 1.8
		light.shadow_enabled = false
		add_child(light)
		lantern_lights.append(light)

	# 霓虹招牌：深色底板 + Label3D「辣」+ 红色点光，远处虚化即可。
	var board := BoxMesh.new()
	board.size = Vector3(0.66, 0.66, 0.04)
	_mesh(self, board, Vector3(0.0, 1.94, -2.83), _mat("#2A1114", 0.85), "NeonBoard")
	neon_label = _label3d("辣", 110, Color(HEX_WARN), 0.0038)
	neon_label.name = "NeonLabel"
	neon_label.position = Vector3(0.0, 1.94, -2.80)
	add_child(neon_label)

	neon_light = OmniLight3D.new()
	neon_light.name = "NeonLight"
	neon_light.position = Vector3(0.0, 1.86, -2.55)
	neon_light.light_color = Color(HEX_WARN)
	neon_light.light_energy = 0.45
	neon_light.omni_range = 2.0
	neon_light.shadow_enabled = false
	add_child(neon_light)

# ---------------------------------------------------------------- 桌 / 锅

func _build_table() -> void:
	var top := CylinderMesh.new()
	top.top_radius = TABLE_RADIUS
	top.bottom_radius = TABLE_RADIUS
	top.height = 0.06
	top.radial_segments = 48
	top.rings = 1
	_mesh(self, top, Vector3(0.0, TABLE_TOP_Y - 0.03, 0.0), _mat(HEX_TABLE, 0.92), "TableTop")

	var pedestal := CylinderMesh.new()
	pedestal.top_radius = 0.10
	pedestal.bottom_radius = 0.14
	pedestal.height = 0.70
	pedestal.radial_segments = 18
	_mesh(self, pedestal, Vector3(0.0, 0.35, 0.0), _mat("#6B421F", 0.95), "TablePedestal")

	var ring := TorusMesh.new()
	ring.inner_radius = TABLE_RADIUS - 0.02
	ring.outer_radius = TABLE_RADIUS + 0.01
	ring.rings = 32
	ring.ring_segments = 8
	_mesh(self, ring, Vector3(0.0, TABLE_TOP_Y - 0.005, 0.0), _mat("#5C3A1C", 0.9), "TableRim")

func _build_pot() -> void:
	var base_y := TABLE_TOP_Y
	var body := CylinderMesh.new()
	body.top_radius = POT_RADIUS
	body.bottom_radius = POT_RADIUS - 0.02
	body.height = POT_HEIGHT
	body.radial_segments = 40
	body.rings = 1
	_mesh(self, body, Vector3(0.0, base_y + POT_HEIGHT * 0.5, 0.0), _mat("#33333C", 0.55), "Pot")

	var rim := TorusMesh.new()
	rim.inner_radius = POT_RADIUS - 0.015
	rim.outer_radius = POT_RADIUS + 0.012
	rim.rings = 32
	rim.ring_segments = 8
	_mesh(self, rim, Vector3(0.0, base_y + POT_HEIGHT, 0.0), _mat("#494952", 0.5), "PotRim")

	# 红汤：顶面微微自发光，Glow 全靠它和灯笼。
	var soup := CylinderMesh.new()
	soup.top_radius = POT_RADIUS - 0.025
	soup.bottom_radius = POT_RADIUS - 0.025
	soup.height = 0.012
	soup.radial_segments = 40
	soup_material = _emissive(HEX_SOUP, 0.45, 0.6)
	_mesh(self, soup, Vector3(0.0, base_y + POT_HEIGHT + 0.002, 0.0), soup_material, "Soup")

	# 漂着的辣椒：小色块，帮「火锅」被一眼读出。
	var chili := SphereMesh.new()
	chili.radius = 0.018
	chili.height = 0.028
	var chili_mat := _mat("#8E1B12", 0.5)
	for i in 7:
		var a := TAU * float(i) / 7.0 + 0.4
		var r := 0.06 + _rng.randf() * 0.13
		var pos := Vector3(cos(a) * r, base_y + POT_HEIGHT + 0.014, sin(a) * r)
		var bit := _mesh(self, chili, pos, chili_mat, "Chili")
		bit.rotation_degrees = Vector3(0.0, _rng.randf_range(0.0, 360.0), 0.0)

func _build_tray() -> void:
	# 静态托盘：不再有转盘。队列顺序就是凹位顺序，看得见、数得清。
	tray = Tray3D.new()
	tray.name = "Tray"
	tray.position = Vector3(0.0, TABLE_TOP_Y, 0.0)
	add_child(tray)

	# 盘子：揭晓前外观完全一致（同一 mesh + 同一材质实例）。
	plate_material = _mat("#BFB198", 0.88)
	food_material = _mat("#DCC59B", 0.9)
	var plate_mesh := CylinderMesh.new()
	plate_mesh.top_radius = Tray3D.PLATE_RADIUS
	plate_mesh.bottom_radius = Tray3D.PLATE_RADIUS - 0.008
	plate_mesh.height = 0.018
	plate_mesh.radial_segments = 24
	plate_mesh.rings = 1
	var food_mesh := SphereMesh.new()
	food_mesh.radius = 0.045
	food_mesh.height = 0.055
	food_mesh.radial_segments = 16
	food_mesh.rings = 8

	for i in PLATE_COUNT:
		var root := Node3D.new()
		root.name = "Plate%d" % i
		root.position = Vector3.ZERO
		tray.slot_root(i).add_child(root)
		_mesh(root, plate_mesh, Vector3(0.0, 0.024, 0.0), plate_material, "Dish")
		_mesh(root, food_mesh, Vector3(0.0, 0.058, 0.0), food_material, "Food")
		plates.append(root)

	place_empty_stacks()

## 两叠空盘 = 两边的公开证据：0 = 你吃掉的，1 = 猫吃掉的。
func place_empty_stacks() -> void:
	var spots := [
		Vector3(-0.64, TABLE_TOP_Y, 0.26),
		Vector3(0.64, TABLE_TOP_Y, -0.26),
	]
	for i in spots.size():
		var s := PlateStack.new()
		s.name = "EatenStack%d" % i
		s.setup(plate_material, 0)
		s.position = spots[i]
		s.rotation_degrees = Vector3(0.0, float(i) * 23.0 - 11.0, 0.0)
		add_child(s)
		stacks.append(s)

# ---------------------------------------------------------------- 猫 / 道具

func _build_cat() -> void:
	cat = CatRig3D.new()
	cat.name = "Cat"
	cat.position = Vector3(0.0, 0.0, CAT_ROOT_Z)
	add_child(cat)

func _build_props() -> void:
	# 账本：扁盒子一本，翻开的一页用浅色薄盒表示。
	var ledger := Node3D.new()
	ledger.name = "Ledger"
	ledger.position = Vector3(0.42, TABLE_TOP_Y, -0.30)
	ledger.rotation_degrees = Vector3(0.0, 18.0, 0.0)
	add_child(ledger)
	var cover := BoxMesh.new()
	cover.size = Vector3(0.24, 0.018, 0.17)
	_mesh(ledger, cover, Vector3(0.0, 0.009, 0.0), _mat("#6B2B22", 0.85), "Cover")
	var page := BoxMesh.new()
	page.size = Vector3(0.225, 0.012, 0.155)
	_mesh(ledger, page, Vector3(0.0, 0.024, 0.0), _mat("#E8DCC4", 0.95), "Page")

	# 毛笔：细长圆柱横放，笔尖用收顶圆柱。
	var brush := Node3D.new()
	brush.name = "Brush"
	brush.position = Vector3(0.50, TABLE_TOP_Y + 0.012, -0.44)
	brush.rotation_degrees = Vector3(0.0, -22.0, 0.0)
	add_child(brush)
	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.008
	shaft.bottom_radius = 0.008
	shaft.height = 0.28
	shaft.radial_segments = 10
	var shaft_node := _mesh(brush, shaft, Vector3.ZERO, _mat("#3A2416", 0.8), "Shaft")
	shaft_node.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	var tip := CylinderMesh.new()
	tip.top_radius = 0.001
	tip.bottom_radius = 0.011
	tip.height = 0.06
	tip.radial_segments = 10
	var tip_node := _mesh(brush, tip, Vector3(0.17, 0.0, 0.0), _mat("#1B1410", 0.6), "Tip")
	tip_node.rotation_degrees = Vector3(0.0, 0.0, -90.0)

	# 牛奶：一杯。
	var glass := CylinderMesh.new()
	glass.top_radius = 0.030
	glass.bottom_radius = 0.027
	glass.height = 0.085
	glass.radial_segments = 18
	_mesh(self, glass, Vector3(0.63, TABLE_TOP_Y + 0.042, -0.12), _mat("#EFEAD8", 0.4), "Milk")

	# 道具卡：立在桌面左右，像摊开的菜单/牌，不挡锅也不出画。
	_make_card("猫眼窥视", "猫眼", Vector3(-0.60, TABLE_TOP_Y + 0.098, -0.10), 16.0)
	_make_card("纸箱扣", "纸箱", Vector3(0.60, TABLE_TOP_Y + 0.098, -0.10), -16.0)

func _make_card(title: String, short: String, pos: Vector3, yaw: float) -> void:
	var card := Node3D.new()
	card.name = "Card_" + short
	card.position = pos
	card.rotation_degrees = Vector3(-12.0, yaw, 0.0)
	add_child(card)
	var plane := QuadMesh.new()
	plane.size = Vector2(0.13, 0.18)
	var back := QuadMesh.new()
	back.size = Vector2(0.145, 0.195)
	_mesh(card, back, Vector3(0.0, 0.0, -0.002), _mat("#C9B48A", 0.9), "Back")
	var face := StandardMaterial3D.new()
	face.albedo_color = Color("#46394F")
	face.roughness = 0.85
	face.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mesh(card, plane, Vector3.ZERO, face, "Face")

	var label := _label3d(short, 44, Color("#FFD27A"), 0.00055)
	label.name = "Text"
	label.position = Vector3(0.0, 0.022, 0.003)
	card.add_child(label)
	card_labels.append(label)

	var sub := _label3d(title, 22, Color("#CFC8DC"), 0.00055)
	sub.name = "Sub"
	sub.position = Vector3(0.0, -0.050, 0.003)
	card.add_child(sub)
	card_labels.append(sub)

## 公开账本实体：辣 / 水筒、加菜罐、上火碟。所有数字都在桌上数，不靠字。
func _build_ledger_props() -> void:
	props = Props3D.new()
	props.name = "LedgerProps"
	add_child(props)
	props.build(TABLE_TOP_Y)

# ---------------------------------------------------------------- 灯光
func _build_lights() -> void:
	main_light = OmniLight3D.new()
	main_light.name = "MainWarm"
	# 主光从正上方挪到你这一侧的斜上方：桌子有明暗过渡，猫的那半张脸落到暗里。
	main_light.position = Vector3(-0.66, 1.88, 0.74)
	main_light.light_color = Color(HEX_WARM)
	main_light.light_energy = 0.62
	main_light.omni_range = 3.4
	main_light.shadow_enabled = true
	main_light.shadow_bias = 0.04
	add_child(main_light)

	pot_light = OmniLight3D.new()
	pot_light.name = "PotGlow"
	pot_light.position = Vector3(0.0, 0.99, 0.0)
	pot_light.light_color = Color("#FF6B35")
	pot_light.light_energy = 0.35
	pot_light.omni_range = 1.5
	pot_light.shadow_enabled = false
	add_child(pot_light)

	pot_flicker = PotFlicker.new()
	pot_flicker.name = "PotFlicker"
	add_child(pot_flicker)
	pot_flicker.setup(pot_light)

	cat_light = SpotLight3D.new()
	cat_light.name = "CatCold"
	# 冷光搬到猫身后偏右：脸上只留锅内暖光从下往上打（鬼光），眼睛靠自发光亮着。
	cat_light.position = Vector3(0.58, 1.78, -1.68)
	cat_light.light_color = Color("#BFD8FF")
	cat_light.light_energy = 1.55
	cat_light.spot_range = 3.0
	cat_light.spot_angle = 24.0
	cat_light.shadow_enabled = true
	add_child(cat_light)
	cat_light.look_at(Vector3(0.0, 1.02, -0.73), Vector3.UP)

	# 蒸汽 ×2：锅沿左右各一束，淡到只做体积感。
	_make_steam(Vector3(-0.06, TABLE_TOP_Y + 0.13, -0.04), 40)
	_make_steam(Vector3(0.06, TABLE_TOP_Y + 0.13, -0.02), 26)

func _make_steam(pos: Vector3, count: int) -> void:
	var s := SteamEmitter.new()
	s.name = "Steam"
	s.setup(0.10, count, 1.4)
	s.position = pos
	add_child(s)
	steam.append(s)

func _build_chopsticks() -> void:
	var wood := _mat("#4A2E18", 0.7)
	var stick := BoxMesh.new()
	stick.size = Vector3(0.008, 0.008, 0.32)
	for side in [-1.0, 1.0]:
		var node := MeshInstance3D.new()
		node.name = "Chopstick%s" % ("L" if side < 0.0 else "R")
		node.mesh = stick
		node.material_override = wood
		node.position = Vector3(0.24 * side, -0.26, -0.44)
		node.rotation_degrees = Vector3(-8.0, 0.0, 12.0 * side)
		player_cam.add_child(node)

# ---------------------------------------------------------------- 氛围 / 演出

func _build_mood() -> void:
	mood = MoodController.new()
	mood.name = "Mood"
	add_child(mood)
	mood.setup({
		"env": env,
		"main": main_light,
		"pot": pot_light,
		"pot_flicker": pot_flicker,
		"cat": cat_light,
		"neon": neon_light,
		"neon_label": neon_label,
		"cat_rig": cat,
		"steam": steam,
		"lanterns": lantern_lights,
		"soup": soup_material,
		"lantern": lantern_material,
		"card_labels": card_labels,
	})
	mood.apply("default", true)
	print("[diorama] 盘子 %d / 空盘叠 %d / 蒸汽 %d" % [plates.size(), stacks.size(), steam.size()])

func set_mood(key: String, immediate := false) -> void:
	if mood != null:
		mood.apply(key, immediate)

## 账本事件挂点：以后把 Battle 的记账 / 讨债宣言接到这里即可。
func on_account_recorded(key := "debt") -> void:
	account_recorded.emit(key)
	set_mood(key)

## 行动权：灯亮在行动方那一侧（0 = 你这边，1 = 猫那边）。
## 没有 HUD 文字时，「该谁动筷」就靠这盏灯 + 猫的视线读出来。
func set_turn(who: int) -> void:
	_current_turn = who
	if tray != null:
		tray.set_acting(who)

# ---------------------------------------------------------------- 玩法层接口（Presenter3D）

## 第 i 只盘子（0 ~ 5，随转盘一起转）。
func plate_root(i: int) -> Node3D:
	if plates.is_empty():
		return null
	return plates[clampi(i, 0, plates.size() - 1)]

func plate_world_pos(i: int) -> Vector3:
	var root := plate_root(i)
	return root.global_position if root != null else Vector3.ZERO

func plate_count() -> int:
	return plates.size()

## 把盘子恢复成「未揭晓」的同一外观（换盘 / 重开时调用）。
func reset_plate_visual(i: int) -> void:
	var root := plate_root(i)
	if root == null:
		return
	var dish := root.get_node_or_null("Dish") as MeshInstance3D
	var food := root.get_node_or_null("Food") as MeshInstance3D
	if dish != null:
		dish.material_override = plate_material
	if food != null:
		food.material_override = food_material

## 空盘叠顶上那一层的位置：吃掉的盘子往这儿飞（side = 谁吃的）。
func served_anchor(side: int = 0) -> Vector3:
	var idx := clampi(side, 0, stacks.size() - 1)
	if stacks.is_empty():
		return Vector3(-0.64, TABLE_TOP_Y, 0.26)
	var s := stacks[idx]
	var lift := PlateStack.PLATE_HEIGHT * (float(s.count) + 1.0)
	return s.global_position + Vector3(0.0, lift, 0.0)

## 公开证据：吃掉的盘子叠到对应一侧的盘堆上，谁都能数。
func add_served_plate(side: int = 0) -> void:
	if stacks.is_empty():
		return
	stacks[clampi(side, 0, stacks.size() - 1)].add_empty_plate()

## 回锅把一只盘子放回队列：只撤掉最上面一只，别清空整叠。
func pop_served_plate(side: int = 0) -> void:
	if stacks.is_empty():
		return
	stacks[clampi(side, 0, stacks.size() - 1)].pop_empty_plate()

func clear_served() -> void:
	for s in stacks:
		s.clear()

## 揭晓粉雾（辣红 / 水青），只做反馈不参与规则。
func puff_at(pos: Vector3, spicy: bool) -> void:
	_spawn_reveal(pos, spicy)

## 揭晓一只盘子：辣 = 红光 + 红烟；水 = 白绿 + 平静。
func reveal_plate(index: int, spicy: bool) -> void:
	if plates.is_empty():
		return
	var plate_root: Node3D = plates[clampi(index, 0, plates.size() - 1)]
	var dish := plate_root.get_node_or_null("Dish") as MeshInstance3D
	var food := plate_root.get_node_or_null("Food") as MeshInstance3D
	var dish_mat := _emissive("#FF2B1F" if spicy else "#8FFFC4", 2.6, 0.55)
	var food_mat := _mat("#7A1410", 0.7) if spicy else _mat("#CDEBC8", 0.85)
	if dish != null:
		dish.material_override = dish_mat
	if food != null:
		food.material_override = food_mat
	_spawn_reveal(plate_root.global_position + Vector3(0.0, 0.10, 0.0), spicy)
	_next_reveal = (index + 1) % plates.size()

func _spawn_reveal(pos: Vector3, spicy: bool) -> void:
	var puff := GPUParticles3D.new()
	puff.name = "RevealPuff"
	puff.position = pos
	puff.amount = 24
	puff.lifetime = 0.9
	puff.one_shot = true
	puff.explosiveness = 0.85
	puff.local_coords = false
	puff.visibility_aabb = AABB(Vector3(-0.5, -0.2, -0.5), Vector3(1.0, 1.2, 1.0))

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.05
	pm.direction = Vector3.UP
	pm.spread = 40.0
	pm.initial_velocity_min = 0.25
	pm.initial_velocity_max = 0.65
	pm.gravity = Vector3(0.0, -0.15, 0.0)
	pm.scale_min = 0.5
	pm.scale_max = 1.2
	pm.color = Color(1.0, 0.28, 0.22, 1.0) if spicy else Color(0.62, 1.0, 0.80, 1.0)
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 1))
	ramp.set_color(1, Color(1, 1, 1, 0))
	var ramp_tex := GradientTexture1D.new()
	ramp_tex.gradient = ramp
	pm.color_ramp = ramp_tex
	puff.process_material = pm

	var quad := QuadMesh.new()
	quad.size = Vector2(0.10, 0.10)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = SteamEmitter._make_soft_dot()
	quad.material = mat
	puff.draw_pass_1 = quad
	add_child(puff)
	puff.emitting = true
	get_tree().create_timer(1.8).timeout.connect(puff.queue_free)

# ---------------------------------------------------------------- 相机切换 / 输入

func show_cat_closeup() -> void:
	cat_cam.current = true

func show_player_view() -> void:
	player_cam.current = true

func _toggle_cat_cam() -> void:
	if cat_cam.current:
		show_player_view()
	else:
		show_cat_closeup()

func _unhandled_input(event: InputEvent) -> void:
	if not debug_input:
		return
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_1:
			set_mood("default")
		KEY_2:
			on_account_recorded("debt")
		KEY_3:
			set_mood("sweet")
		KEY_4:
			set_mood("focus")
		KEY_C:
			_toggle_cat_cam()
		KEY_SPACE:
			reveal_plate(_next_reveal, true)
		KEY_X:
			reveal_plate(_next_reveal, false)

# ---------------------------------------------------------------- 命令行（截图 / 氛围）

func _apply_cmdline() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		args = OS.get_cmdline_args()
	var mood_key := _arg(args, "--mood=")
	if mood_key != "":
		set_mood(mood_key, true)
	var turn := _arg(args, "--turn=")
	if turn != "":
		set_turn(int(turn))
	# --still：关掉手持呼吸和一切镜头运动，截图可复现（这是唯一会让构图变化的东西）。
	if args.has("--still") and camera_rig != null:
		camera_rig.enabled = false
		camera_rig.base()
	# --cat：切猫特写，用来单看脸/眼神（调试用）。
	if args.has("--cat"):
		cat_cam.current = true
	# --cam=slot|jar|cat_face|cards…：直接停到某个道具镜头，用来单看一处细节。
	# --focus=N：把 slot 特写挪到第 N 个盘位上（当前盘在队列里会一直往前挪）。
	var cam_name := _arg(args, "--cam=")
	if cam_name != "" and camera_rig != null:
		camera_rig.enabled = true
		var focus := Vector3.INF
		var focus_arg := _arg(args, "--focus=")
		if focus_arg != "":
			focus = plate_world_pos(int(focus_arg))
		camera_rig.insert(cam_name, 0.0, focus)
	var shot := _arg(args, "--shot=")
	if shot != "":
		var delay := _arg(args, "--shot-after=")
		_capture_shot(shot, float(delay) if delay != "" else 0.0)

func _arg(args: PackedStringArray, prefix: String) -> String:
	for raw in args:
		if raw.begins_with(prefix):
			return raw.substr(prefix.length())
	return ""

func _capture_shot(path: String, delay := 0.0) -> void:
	if DisplayServer.get_name() == "headless":
		push_warning("headless 模式无法截图，跳过：%s" % path)
		return
	## --shot-after=N：等 N 秒再拍，用来抓演出的中间帧（节拍、飞盘、揭碗）。
	if delay > 0.0:
		await get_tree().create_timer(delay).timeout
	var abs_path := path
	if not abs_path.is_absolute_path():
		abs_path = ProjectSettings.globalize_path("res://").path_join(abs_path)
	for i in 12:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var dir := abs_path.get_base_dir()
	if dir != "":
		DirAccess.make_dir_recursive_absolute(dir)
	var err := img.save_png(abs_path)
	print("[shot] %s -> %s" % [abs_path, error_string(err)])
	get_tree().quit(0 if err == OK else 1)

# ---------------------------------------------------------------- 节点工厂

func _mesh(parent: Node, mesh: Mesh, pos: Vector3, mat: Material, node_name: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	node.position = pos
	if node_name != "":
		node.name = node_name
	parent.add_child(node)
	return node

func _mat(hex: String, rough: float, metallic := 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(hex)
	mat.roughness = rough
	mat.metallic = metallic
	return mat

func _emissive(hex: String, energy: float, rough := 0.6) -> StandardMaterial3D:
	var mat := _mat(hex, rough)
	mat.emission_enabled = true
	mat.emission = Color(hex)
	mat.emission_energy_multiplier = energy
	return mat

func _label3d(text: String, size: int, color: Color, pixel: float) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = size
	label.pixel_size = pixel
	label.modulate = color
	label.outline_size = 12
	label.outline_modulate = Color(0.0, 0.0, 0.0, 0.85)
	if _font != null:
		label.font = _font
	return label

func _load_font() -> Font:
	var theme := load("res://theme/cat_theme.tres") as Theme
	if theme == null:
		return null
	return theme.default_font




