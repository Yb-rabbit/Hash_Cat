extends Node3D
## 火锅店 · v5 场景 + v7 新道具 的 Godot 预览（静态观感 / 机位验收用，不含规则）
##
## 数据：v5 场景本身不重新烘焙，只把 v7 新加的道具追加进去（GLB 二进制合并）：
##   v5 基底 → assets/hotpot/HashCat_Hotpot_v5.glb
##   新道具 → 计分器 CM_* / 坦克 TANK* / 弹药盒 AMMO_* / 古董 CURIO_* / CAM_Opponent / CAM_Ammo
##   合并后 → assets/hotpot/HashCat_Hotpot_v7_merged.glb
##   v5 的 11 张贴图在合并文件里逐字节不变（墙面 / 桌面的烘图仍是 v5 那份，md5 已核对）。
##
## 贴图：Blender 里 8 个材质的反照率是噪波 / 砖墙节点驱动的，glTF 带不了节点图。
##   导出脚本把这 8 个材质各烘成一张图集（同材质的物体联合打包成一张 UV），Base Color 换成
##   那张图 —— 所以这里的材质一律用 glb 自带的，不再在 Godot 里补平色 / 三平面贴图。
##
## 灯光：glb 不带灯（export_lights=False）。这里吊灯处一盏朝下的聚光（投影，主光）+
##   前上方一盏朝下的柔光补光 + 后墙两盏洗墙光。Blender 的 16 盏灯是为了渲染分镜，实时预览不需要。
##
## 打开 scenes/HotpotPreview.tscn 按 F6 就能看。操作：
##   右键拖动 = 转头    W/A/S/D = 平移    Q/E = 降/升    Shift = 加速    滚轮 = 变焦
##   1 = 玩家机位（运镜末帧 126）  2 = 对面机位  3 = 俯瞰  4 = 弹药盒特写  5 = 运镜起点
##   6 = 门口  7 = 西窗特写
##   F = 播放自带运镜（CAM_PlayerAction，5.2 秒）    C = 飞行 / 步行切换    H = 开关提示条
##
## 截图（独立场景，不进游戏主流程）：
##   godot --path . res://scenes/HotpotPreview.tscn -- --shot=d:/x.png [--cam=player] [--t=1.0] [--still]
##   --cam= 可选：player / opponent / overview / ammo / entry / window

const ROOM: PackedScene = preload("res://assets/hotpot/HashCat_Hotpot_v7fix.glb")
const ANIM := "CAM_PlayerAction"
## 反射探针的「先连拍再锁定」补丁（首帧 UPDATE_ONCE 会拍到全黑 cubemap，见脚本注释）
const PROBE_WARMUP: Script = preload("res://scripts/scene3d/reflect_warmup.gd")
## 对面椅子上的猫：Idle 循环 + Hiss 哈气。预览里 G = 手动哈气，T = idle/hiss 循环切换。
const CAT: Script = preload("res://scripts/scene3d/cat_actor.gd")

# ---------------------------------------------------------------- 灯光预设（独立资源）
## 一个时刻 = presets/ 下的一个 .tres，文件名就是预设名（night.tres → "night"）。
##   · 启动用 DEFAULT_PRESET（default）
##   · 命令行指定：--preset=night
##   · 运行时按 P 循环切换，HUD 会显示当前预设名
## 加新时刻：复制一份 .tres 改数值、起个新文件名即可，不用改任何代码。
## 本脚本只负责把预设套到节点上，不存任何灯光数值。
const PRESET_DIR := "res://scripts/scene3d/presets/"
const DEFAULT_PRESET := "default"

var LIGHT: HotpotLighting = null
var _preset := ""
var _preset_names: PackedStringArray = []

const FLY_SPEED := 2.0
const RUN_MULT := 3.2
const MOUSE_SENS := 0.0022
const WALK_SPEED := 1.6                # 步行（C 键切换）时的速度，1.6 m/s ≈ 正常走路
const EYE_HEIGHT := 1.62               # 步行时相机离地高
const GRAVITY := 9.8
## 运镜是按 24 fps 导出的；开机取第 126 帧（= 运镜末帧，Blender 里 K 好的玩家机位）
const ANIM_FPS := 24.0

var room: Node3D
var cam: Camera3D
var anim: AnimationPlayer
var hud: Label
## 对面椅子上那只猫（HashCat_VoxelCat_v1.glb：Idle / Hiss）
var cat: Node3D

var _yaw := 0.0
var _pitch := 0.0
var _spawn := Transform3D()
var _playing := false
var _still := false
var _env: Environment
var _start_frame := 126.0
var _room_light: SpotLight3D
var _fill_light: SpotLight3D
var _washers: Array[SpotLight3D] = []
var _probe: ReflectionProbe
## 截图时用的是哪个 --cam= —— "cat" 要在按下快门那一刻重新对准猫（它会动）。
var _cam_which := ""

## 步行模式：一个贴着地面的 CharacterBody3D 当脚，相机跟着它走
var _walking := false
var _body: CharacterBody3D

# ---------------------------------------------------------------- 启动

func _ready() -> void:
	## 先定预设：下面的 _add_room_light() / _build_environment() 都要读 LIGHT
	_gather_presets()
	_load_preset(DEFAULT_PRESET)

	room = ROOM.instantiate()
	room.name = "Room"
	add_child(room)

	_add_room_light()
	_build_collision()
	_build_environment()
	_build_hud()
	_spawn_cat()

	cam = room.get_node_or_null("CAM_Player") as Camera3D
	if cam == null:
		push_error("glb 里没有 CAM_Player")
		return
	cam.current = true
	cam.near = 0.03
	_spawn = cam.global_transform
	_sync_look()

	anim = room.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for raw in _args():
		if raw.begins_with("--frame="):
			_start_frame = float(raw.substr(8))
	if anim != null:
		anim.animation_finished.connect(_on_anim_finished)
		# glTF 里 CAM_Player 的静置位姿是运镜起点（走廊），不是 Blender 的“主构图”。
		# 先取第 126 帧（运镜末帧）的位姿当出生点 = Blender 里 K 好的玩家机位。
		_goto_frame(_start_frame)
		_spawn = cam.global_transform

	_apply_cmdline()

# ---------------------------------------------------------------- 灯光预设

## 扫 presets/ 目录，把所有 .tres 的文件名（去扩展名）当预设名收集起来。
func _gather_presets() -> void:
	_preset_names.clear()
	var dir := DirAccess.open(PRESET_DIR)
	if dir == null:
		push_error("找不到预设目录：%s" % PRESET_DIR)
		return
	for f in dir.get_files():
		if f.ends_with(".tres"):
			_preset_names.append(f.get_basename())
	_preset_names.sort()
	print("[light] 可用预设：%s" % ", ".join(_preset_names))

## 换一套灯光预设：读资源 → 刷环境 → 重建灯光节点。场景几何不动。
func _load_preset(name: String) -> void:
	var path := PRESET_DIR + name + ".tres"
	if not ResourceLoader.exists(path):
		push_warning("没有这个预设：%s（可用：%s）" % [name, ", ".join(_preset_names)])
		return
	var res := load(path) as HotpotLighting
	if res == null:
		push_error("预设不是 HotpotLighting：%s" % path)
		return
	LIGHT = res
	_preset = name
	if _env != null:
		_apply_environment()      # 环境已建好：只刷字段
	if _room_light != null:
		_rebuild_lights()         # 灯光已建好：拆了重建
	_apply_probe()                # 探针已建好：只刷位置 / 尺寸
	print("[light] 预设 = %s" % name)

## P 键：按文件名顺序切下一套预设。
func _cycle_preset() -> void:
	if _preset_names.is_empty():
		return
	var i := _preset_names.find(_preset)
	_load_preset(_preset_names[(i + 1) % _preset_names.size()])
	if hud != null:
		hud.text = _hud_text()

## 拆掉旧的灯光节点再按新预设重建。用 free() 立即释放，否则同名节点会变成 RoomLight@2。
func _rebuild_lights() -> void:
	if is_instance_valid(_room_light):
		_room_light.free()
	_room_light = null
	if is_instance_valid(_fill_light):
		_fill_light.free()
	_fill_light = null
	for w in _washers:
		if is_instance_valid(w):
			w.free()
	_washers.clear()
	_add_room_light()

# ---------------------------------------------------------------- 主光：吊灯处朝下的聚光
## 位置取 LAMP_BULB（吊灯灯泡）的世界包围盒中心 —— 房间不在原点、天花板中央还挂着一个
## 半径 0.36 m 的灯罩，把灯放在「顶棚」高度会被灯罩整个挡住，只有天花板亮、屋里全黑。
## 同时把灯具自身设成不投射阴影，否则灯罩又会在灯泡外面加一层遮罩。
func _add_room_light() -> void:
	var pos := Vector3.ZERO
	var ceiling := room.get_node_or_null("CEILING") as MeshInstance3D
	if ceiling != null and ceiling.mesh != null:
		var box: AABB = ceiling.global_transform * ceiling.get_aabb()
		pos = box.get_center()
		pos.y = box.position.y - 0.85          # 没找到灯泡时的兜底高度
		print("[light] CEILING box=%s" % box)
	var bulb := room.get_node_or_null("LAMP_BULB") as MeshInstance3D
	if bulb != null and bulb.mesh != null:
		var bb: AABB = bulb.global_transform * bulb.get_aabb()
		pos = bb.get_center()
		print("[light] LAMP_BULB box=%s" % bb)
	for n in ["LAMP_BULB", "LAMP_SHADE", "LAMP_SHADE_IN", "LAMP_RIM", "LAMP_CAP", "LAMP_CORD"]:
		var mi := room.get_node_or_null(n) as MeshInstance3D
		if mi != null:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_room_light = SpotLight3D.new()
	_room_light.name = "RoomLight"
	_room_light.light_color = LIGHT.room_light_color
	_room_light.light_energy = LIGHT.room_light_energy
	_room_light.spot_range = LIGHT.room_light_range
	_room_light.spot_angle = LIGHT.room_light_angle
	_room_light.spot_angle_attenuation = LIGHT.room_light_angle_atten
	_room_light.spot_attenuation = 1.0         # 1.0 = 物理平方反比，越远越暗
	_room_light.shadow_enabled = LIGHT.room_light_shadow
	_room_light.shadow_bias = 0.05
	_room_light.shadow_normal_bias = 1.0
	_room_light.shadow_blur = LIGHT.room_light_shadow_blur
	## 4.3+ 才有 shadow_opacity：让投影别做到全黑，桌下还能看出地砖
	if "shadow_opacity" in _room_light:
		_room_light.set("shadow_opacity", LIGHT.room_light_shadow_opacity)
	add_child(_room_light)
	_room_light.global_position = pos
	## SpotLight3D 默认朝 -Z，要转成朝下（-Y）
	_room_light.global_basis = Basis.looking_at(Vector3.DOWN, Vector3.FORWARD)
	print("[light] RoomLight @ %s" % _room_light.global_position)
	_add_fill_light(pos)
	_add_wall_washers(pos)

## 洗墙：后墙（z 最小那一面）上方左右各一盏，斜下打。天花板底面由 CEILING 的包围盒推出来。
func _add_wall_washers(main_pos: Vector3) -> void:
	if not LIGHT.wash_enabled:
		print("[light] 洗墙已关闭（预设 %s）" % _preset)
		return
	var top := LIGHT.fill_height + 0.7
	var back_z := -1.75
	var ceiling := room.get_node_or_null("CEILING") as MeshInstance3D
	if ceiling != null and ceiling.mesh != null:
		var box: AABB = ceiling.global_transform * ceiling.get_aabb()
		top = box.position.y - LIGHT.wash_drop
		back_z = box.position.z + LIGHT.wash_inset
	## 房间左右以吊灯为中线（吊灯挂着的位置就是 Blender 那边房间的中轴）
	for sx in [-1.0, 1.0]:
		var w := SpotLight3D.new()
		w.name = "WallWash%s" % ("L" if sx < 0.0 else "R")
		w.light_color = LIGHT.wash_color
		w.light_energy = LIGHT.wash_energy
		w.spot_range = LIGHT.wash_range
		w.spot_angle = LIGHT.wash_angle
		w.spot_angle_attenuation = LIGHT.wash_angle_atten
		w.spot_attenuation = 1.0
		w.shadow_enabled = false
		add_child(w)
		w.global_position = Vector3(main_pos.x + LIGHT.wash_x * sx, top, back_z)
		## SpotLight3D 朝 -Z，looking_at 正好把 -Z 对准目标方向
		w.global_basis = Basis.looking_at(LIGHT.wash_dir.normalized(), Vector3.UP)
		_washers.append(w)
		print("[light] %s @ %s" % [w.name, w.global_position])

## 补光：主光那一盏在吊灯灯泡处（房间正中、2.35 m），地砖反照率低，地面几乎收不到光。
## 补光放在同一水平高度、往相机这一侧偏 1.4 m，不投影，只负责把地砖和桌下抬起来。
func _add_fill_light(main_pos: Vector3) -> void:
	if not LIGHT.fill_enabled:
		print("[light] 补光已关闭（预设 %s）" % _preset)
		return
	_fill_light = SpotLight3D.new()
	_fill_light.name = "FillLight"
	_fill_light.light_color = LIGHT.room_light_color
	_fill_light.light_energy = LIGHT.fill_energy
	_fill_light.spot_range = LIGHT.fill_range
	_fill_light.spot_angle = LIGHT.fill_angle
	_fill_light.spot_angle_attenuation = LIGHT.fill_angle_atten
	_fill_light.spot_attenuation = 1.0
	_fill_light.shadow_enabled = false            # 补光不投影，免得桌下多一层硬黑边
	add_child(_fill_light)
	_fill_light.global_position = Vector3(
		main_pos.x + LIGHT.fill_offset.x, LIGHT.fill_height, main_pos.z + LIGHT.fill_offset.z)
	_fill_light.global_basis = Basis.looking_at(Vector3.DOWN, Vector3.FORWARD)
	print("[light] FillLight @ %s" % _fill_light.global_position)


# ---------------------------------------------------------------- 碰撞
## 每个 MeshInstance3D 生成一份三角网格碰撞，挂在一个 StaticBody3D 下。
## 131 个 mesh 一次建完大约几毫秒，步行模式（C）撞墙靠它。
func _build_collision() -> void:
	var body := StaticBody3D.new()
	body.name = "RoomCollision"
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	var inv := body.global_transform.affine_inverse()
	var count := 0
	for node in room.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		var shape := mi.mesh.create_trimesh_shape()
		if shape == null:
			continue
		var cs := CollisionShape3D.new()
		cs.name = "CS_" + mi.name
		cs.shape = shape
		cs.transform = inv * mi.global_transform
		body.add_child(cs)
		count += 1
	print("[collision] %d 个三角网格碰撞体" % count)

# ---------------------------------------------------------------- 环境
func _build_environment() -> void:
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	_env = Environment.new()
	we.environment = _env
	add_child(we)
	_apply_environment()
	_build_probe()

## 把当前预设的环境 / 曝光 / 后处理数值刷进 _env。切预设时也走这里，所以节点不用重建。
func _apply_environment() -> void:
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = LIGHT.background_color
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = LIGHT.ambient_color
	_env.ambient_light_energy = LIGHT.ambient_energy
	_env.tonemap_mode = Environment.TONE_MAPPER_AGX      # Blender 那边也是 AgX
	_env.tonemap_exposure = LIGHT.exposure
	_env.ssao_enabled = LIGHT.ssao_enabled
	_env.ssao_radius = LIGHT.ssao_radius
	_env.ssao_intensity = LIGHT.ssao_intensity
	## 只有一盏灯之后，高光不会再满天飞，辉光只留一点点提暖，别糊成雾
	_env.glow_enabled = LIGHT.glow_enabled
	_env.glow_intensity = LIGHT.glow_intensity
	_env.glow_bloom = 0.0
	_env.glow_hdr_threshold = LIGHT.glow_hdr_threshold
	## 房间只有 6×5 m，能见度本来就好；雾只用来压一点远处走廊
	_env.fog_enabled = LIGHT.fog_enabled
	_env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	_env.fog_light_color = LIGHT.fog_color
	_env.fog_density = LIGHT.fog_density
	_env.fog_sky_affect = 0.0
	## 屏幕空间反射：补探针拍不到的动态细节（打枪时的枪口闪等）
	if "ssr_enabled" in _env:
		_env.set("ssr_enabled", LIGHT.ssr_enabled)
	if "ssr_max_steps" in _env:
		_env.set("ssr_max_steps", LIGHT.ssr_max_steps)

# ---------------------------------------------------------------- 反射探针
## 房间级 ReflectionProbe：在房间里拍一张 cubemap，盒子内的金属 / 玻璃拿它做间接反射。
##
## 两个坑（都是实测出来的，别再踩）：
##  1. UPDATE_ONCE 会在「第一个渲染帧」就拍，而那一帧 WorldEnvironment 还没生效、
##     灯也刚 add_child —— 拍到的是一张近乎全黑的 cubemap，之后永久锁死。
##     表现：弹药盒反射贡献 0（13.1 → 13.1，和关掉探针一模一样）。
##     所以先 UPDATE_ALWAYS 连拍十几帧，等画面稳定了再切成 UPDATE_ONCE。
##  2. interior 必须保持 true（= 只在包围盒内生效）。设成 false 会让它变成「全场反射源」，
##     把环境光算出来的高亮 specular 整个换成房间自己的暗 cubemap —— HOUSE3D 实测
##     桌面 116 → 44、墙裙 124 → 61、上墙 103 → 55，看起来像「灯全灭了」。
##     true 的话只给盒子里的金属补反射，墙面亮度一点不动。
func _build_probe() -> void:
	if not LIGHT.reflect_enabled:
		print("[reflect] 反射探针已关闭（预设 %s）" % _preset)
		return
	_probe = ReflectionProbe.new()
	_probe.name = "RoomReflection"
	## 先挂「连拍再锁定」补丁 —— add_child 时它的 _ready 才会跑，所以必须在 add_child 之前挂
	_probe.set_script(PROBE_WARMUP)
	add_child(_probe)
	_probe.box_projection = false         # 房间够大，盒子投影反而会拉歪反射
	_probe.interior = LIGHT.reflect_interior
	_probe.enable_shadows = LIGHT.reflect_shadows
	_apply_probe()


## 探针位置 / 尺寸从预设刷进来。天花板包围盒给 x/z 中线与 y 高度，找不到就用兜底值。
func _apply_probe() -> void:
	if not is_instance_valid(_probe):
		return
	_probe.size = LIGHT.reflect_size
	_probe.interior = LIGHT.reflect_interior
	_probe.enable_shadows = LIGHT.reflect_shadows
	if "blend_distance" in _probe:
		_probe.set("blend_distance", LIGHT.reflect_blend_distance)
	var pos := LIGHT.reflect_origin
	var ceiling := room.get_node_or_null("CEILING") as MeshInstance3D
	if ceiling != null and ceiling.mesh != null:
		var box: AABB = ceiling.global_transform * ceiling.get_aabb()
		pos = Vector3(box.get_center().x, box.position.y - LIGHT.reflect_drop, box.get_center().z)
	_probe.global_position = pos
	print("[reflect] probe @ %s size %s" % [pos, _probe.size])

# ---------------------------------------------------------------- 输入

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_RIGHT):
		_yaw -= event.relative.x * MOUSE_SENS
		_pitch = clampf(_pitch - event.relative.y * MOUSE_SENS, -1.45, 1.45)
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam.fov = maxf(15.0, cam.fov - 3.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam.fov = minf(90.0, cam.fov + 3.0)
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1: _respawn()
			KEY_2: _goto("CAM_Opponent")
			KEY_3: _goto("CAM_Overview")
			KEY_4: _goto("CAM_Ammo")
			KEY_5: _goto_frame(0.0)
			KEY_6: _goto("CAM_Entry")
			KEY_7: _goto("CAM_Window")
			KEY_F: _play_action()
			KEY_C: _toggle_walk()
			KEY_H: hud.visible = not hud.visible
			KEY_P: _cycle_preset()

## 飞行（默认）：相机自由平移。步行（C）：贴地走，撞墙会被挡住。
func _process(delta: float) -> void:
	if _still or _playing or cam == null or _walking:
		return
	var dir := Vector3.ZERO
	var basis := cam.global_basis
	if Input.is_physical_key_pressed(KEY_W): dir -= basis.z
	if Input.is_physical_key_pressed(KEY_S): dir += basis.z
	if Input.is_physical_key_pressed(KEY_A): dir -= basis.x
	if Input.is_physical_key_pressed(KEY_D): dir += basis.x
	if Input.is_physical_key_pressed(KEY_E): dir += Vector3.UP
	if Input.is_physical_key_pressed(KEY_Q): dir -= Vector3.UP
	if dir != Vector3.ZERO:
		var speed := FLY_SPEED * (RUN_MULT if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0)
		cam.global_position += dir.normalized() * speed * delta
	cam.global_basis = Basis.from_euler(Vector3(_pitch, _yaw, 0.0))

## 步行用的是 CharacterBody3D + move_and_slide，重力走 -Y，相机钉在 eye height。
func _physics_process(delta: float) -> void:
	if not _walking or _body == null or cam == null:
		return
	var b := Basis(Vector3.UP, _yaw)
	var dir := Vector3.ZERO
	if Input.is_physical_key_pressed(KEY_W): dir -= b.z
	if Input.is_physical_key_pressed(KEY_S): dir += b.z
	if Input.is_physical_key_pressed(KEY_A): dir -= b.x
	if Input.is_physical_key_pressed(KEY_D): dir += b.x
	dir.y = 0.0
	var speed := WALK_SPEED * (RUN_MULT if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0)
	var flat := Vector3.ZERO
	if dir.length() > 0.001:
		flat = dir.normalized() * speed

	var vel := _body.velocity
	vel.x = flat.x
	vel.z = flat.z
	if _body.is_on_floor():
		vel.y = -0.1                      # 轻微下压，避免在台阶边缘飘
	else:
		vel.y -= GRAVITY * delta
	_body.velocity = vel
	_body.move_and_slide()

	cam.global_position = _body.global_position + Vector3.UP * EYE_HEIGHT
	cam.global_basis = Basis.from_euler(Vector3(_pitch, _yaw, 0.0))


func _toggle_walk() -> void:
	if cam == null:
		return
	_walking = not _walking
	if _walking:
		_stop_action()
		if _body == null:
			_body = CharacterBody3D.new()
			_body.name = "Walker"
			var col := CollisionShape3D.new()
			var cap := CapsuleShape3D.new()
			cap.radius = 0.3
			cap.height = 1.7
			col.shape = cap
			col.position = Vector3(0, 0.85, 0)     # 胶囊中心离脚 0.85 m
			_body.add_child(col)
			_body.collision_layer = 2
			_body.collision_mask = 1               # 只和房间（layer 1）碰
			add_child(_body)
		_body.global_position = Vector3(cam.global_position.x,
			cam.global_position.y - EYE_HEIGHT, cam.global_position.z)
		_body.velocity = Vector3.ZERO
		cam.global_position = _body.global_position + Vector3.UP * EYE_HEIGHT
	_sync_look()
	hud.text = _hud_text()
	print("[walk] %s" % ("步行" if _walking else "飞行"))

## 换机位 / 播运镜前先退出步行，否则脚会把相机拽回去
func _leave_walk() -> void:
	if _walking:
		_walking = false
		hud.text = _hud_text()

# ---------------------------------------------------------------- 机位 / 运镜

func _sync_look() -> void:
	var e := cam.global_basis.get_euler()
	_pitch = e.x
	_yaw = e.y

## 把 glb 里另一台相机的位姿搬到玩家相机上（这样 WASD 始终对同一个相机生效）。
func _goto(cam_name: String) -> void:
	var other := room.get_node_or_null(cam_name) as Camera3D
	if other == null or other == cam:
		return
	_stop_action()
	_leave_walk()
	cam.global_transform = other.global_transform
	_sync_look()

## 取运镜第 frame 帧的机位（0 = 运镜起点，126 = 运镜末帧 = Blender 里 K 好的玩家机位）。
func _goto_frame(frame: float) -> void:
	if anim == null or not anim.has_animation(ANIM):
		return
	_stop_action()
	_leave_walk()
	anim.play(ANIM)
	anim.seek(frame / ANIM_FPS, true)
	var t := cam.global_transform
	anim.stop()
	cam.global_transform = t
	_sync_look()

func _respawn() -> void:
	_stop_action()
	_leave_walk()
	cam.global_transform = _spawn
	_sync_look()

## 播放 Blender 里那 125 帧的运镜（CAM_PlayerAction）。
func _play_action() -> void:
	if anim == null or not anim.has_animation(ANIM):
		return
	_leave_walk()
	_playing = true
	anim.play(ANIM)

func _stop_action() -> void:
	if _playing and anim != null:
		anim.stop()
		_playing = false

func _on_anim_finished(_name: String) -> void:
	_playing = false
	_sync_look()

# ---------------------------------------------------------------- HUD / 命令行

func _hud_text() -> String:
	var who := "切到步行" if not _walking else "切到飞行"
	return "右键拖动=转头  WASD=平移  Q/E=升降  Shift=加速  滚轮=变焦  C=%s\n1 玩家  2 对面  3 俯瞰  4 弹药盒  5 运镜起点  6 门口  7 西窗\nF=播放运镜  H=隐藏  P=切换灯光预设（当前 %s）  G=猫哈气  T=猫 idle/hiss 循环  L=猫扫视  K=猫用道具  U=猫倒地  I=猫起身  C=猫嚼口香糖" % [who, _preset]

## 对面椅子上的猫：.tscn 不动，运行时挂上去。落座 / 缩放 / 播 Idle 全在 cat_actor.gd 里自己干。
func _spawn_cat() -> void:
	cat = CAT.new()
	cat.name = "Cat"
	cat.set("debug_keys", true)      # 预览里 G = 手动哈气，T = idle/hiss 循环切换
	add_child(cat)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "HUD"
	add_child(layer)
	hud = Label.new()
	hud.name = "Hint"
	hud.position = Vector2(18, 14)
	hud.add_theme_color_override("font_color", Color(1, 1, 1, 0.82))
	hud.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	hud.add_theme_constant_override("shadow_offset_x", 1)
	hud.add_theme_constant_override("shadow_offset_y", 1)
	hud.text = _hud_text()
	layer.add_child(hud)

func _args() -> PackedStringArray:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		args = OS.get_cmdline_args()
	return args

func _apply_cmdline() -> void:
	var args := _args()
	if args.has("--still"):
		_still = true
		hud.visible = false
	var which := ""
	var shot := ""
	var delay := 0.35
	_cam_which = ""
	## 预设优先：先换预设（会重建灯光），后面的 --energy= 之类临时覆盖才叠得上
	for pre in args:
		if pre.begins_with("--preset="):
			_load_preset(pre.substr(9))
	for raw in args:
		if raw.begins_with("--cam="):
			which = raw.substr(6)
		elif raw.begins_with("--shot="):
			shot = raw.substr(7)
		elif raw.begins_with("--t="):
			delay = float(raw.substr(4))
		elif raw.begins_with("--energy="):
			_room_light.light_energy = float(raw.substr(9))
		elif raw.begins_with("--fill="):
			_fill_light.light_energy = float(raw.substr(7))
		elif raw.begins_with("--ambient="):
			_env.ambient_light_energy = float(raw.substr(10))
		elif raw.begins_with("--wash="):
			for w in _washers:
				w.light_energy = float(raw.substr(7))
		elif raw.begins_with("--exposure="):
			_env.tonemap_exposure = float(raw.substr(11))
		elif raw.begins_with("--ssr="):
			## --ssr=0 关掉屏幕空间反射，只留探针（排查反射到底是谁的功劳）
			if "ssr_enabled" in _env:
				_env.set("ssr_enabled", raw.substr(6) != "0")
		elif raw.begins_with("--probe="):
			## --probe=0 关掉反射探针
			if is_instance_valid(_probe):
				_probe.visible = raw.substr(8) != "0"
		elif raw.begins_with("--interior="):
			## --interior=1 让探针接管环境光（排查整屋压暗是不是它干的）
			if is_instance_valid(_probe):
				_probe.interior = raw.substr(11) != "0"
	## --cat=hiss：让猫直接进循环哈气（截图 / 对位用，正常玩是按 T）
	if args.has("--cat=hiss") and cat != null:
		cat.call("toggle_loop_hiss")
	## --cat=use：走一遍「找 → 定 → 探 → 缩回」（截图用，正常玩是按 K）
	if args.has("--cat=use") and cat != null:
		cat.call("debug_use")
	## --cat=scan：只扫视（截图用，正常玩是按 L）
	if args.has("--cat=scan") and cat != null:
		cat.call("debug_scan")
	## --cat=enter：入场（先站到东墙柜子边 → 站 1.1s 等玩家进门 → 跑 2.1s 进桌底 → 钻出来 → 坐稳）。
	## 正式场景里这一下由 Entry.intro_started 触发，这里手动等 4 秒再演。
	if args.has("--cat=enter") and cat != null:
		cat.call("prepare_entrance")
		cat.call("play_entrance", 4.0)     # 1.1s 站着 + 2.1s 跑（=3.2s）→ 剩下 0.8s 蜷在桌底
	## --cat=chew：嚼口香糖（头小幅上下摆，正常玩是按 C）—— 截图取任一相位看低头
	if args.has("--cat=chew") and cat != null:
		cat.call("chew")
	## --cat=hit：受击被砸飞（截图用，正常玩是按 U）。方向按坦克炮口算，跟正式局一致。
	if args.has("--cat=hit") and cat != null:
		cat.call("fall_down", -1.0, _tank_muzzle())
	## --cat=up：先被打飞，0.9 秒后自己爬起来（看「撑起来 → 坐直 → 坐实」那段）
	if args.has("--cat=up") and cat != null:
		cat.call("fall_down", -1.0, _tank_muzzle())
		get_tree().create_timer(0.9).timeout.connect(func() -> void: cat.call("get_up"))
	## --cat=fear：空包打空的「害怕」——缩一下、抖两下、再慢慢松开
	if args.has("--cat=fear") and cat != null:
		get_tree().create_timer(0.5).timeout.connect(func() -> void: cat.call("flinch"))
	## --dump：把关键家具的世界包围盒打出来（定入场起点 / 跑动路径用），打完就退。
	if args.has("--dump"):
		_dump_bounds()
	match which:
		"player": _goto_frame(_start_frame)     # 运镜末帧 = Blender 里 K 好的玩家机位
		"opponent": _goto("CAM_Opponent")
		"overview": _goto("CAM_Overview")
		"ammo": _goto("CAM_Ammo")
		"entry": _goto("CAM_Entry")
		"window": _goto("CAM_Window")
		"cat": _look_cat()
	_cam_which = which
	if shot != "":
		_take_shot(shot, delay)


## --cam=cat：贴到猫跟前（看开场站位 / 跑动 / 倒地用）。
## 机位放在猫的东南前方 1.5 m、高 1.05 m，朝它的肚子看 —— 截出来能看清姿势。
func _look_cat() -> void:
	if cat == null or cam == null:
		return
	_stop_action()
	_leave_walk()
	var p := cat.global_position
	var body := cat.get_node_or_null("VoxelCat") as Node3D   ## 节点在原点、模型才是「脚底那一点」
	if body != null:
		p = body.global_position
	var aim := Vector3(p.x, 0.42, p.z)
	cam.global_position = aim + Vector3(-1.05, 0.62, 1.05)
	cam.look_at(aim, Vector3.UP)
	_sync_look()
	print("[shot] 猫机位：眼 %s → 看 %s" % [cam.global_position, aim])

## 坦克在世界里的位置（当「炮弹来处」用）。
## --cat=hit / --cat=up 要按真实来向砸飞，和正式局（presenter 递 HouseTurret.muzzle_position()）一致。
## 找不到就返回 Vector3.INF —— fall_down 会退回「往它右手边栽」的兜底方向。
func _tank_muzzle() -> Vector3:
	var tank := find_child("TANK_Root", true, false) as Node3D
	return tank.global_position if tank != null else Vector3.INF

## --dump：打一圈关键家具的世界包围盒 —— 定猫的开场起点 / 跑动路径时量坐标用。
## 只认名字里带这些关键字的网格（BGJ_ = 博古架、TABLE = 桌子、CHAIR = 椅子、SEAT = 坐垫）。
func _dump_bounds() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var keys := ["BGJ_", "TABLE", "CHAIR", "SEAT", "STOOL", "COUNTER"]
	var hits := 0
	for node in room.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var nm := String(mi.name).to_upper()
		var keep := false
		for k in keys:
			if nm.begins_with(k) or nm.contains(k):
				keep = true
				break
		if not keep:
			continue
		var box: AABB = mi.global_transform * mi.get_aabb()
		print("[dump] %-28s pos=%s size=%s  x[%.2f,%.2f] y[%.2f,%.2f] z[%.2f,%.2f]" % [
			mi.name, box.position, box.size,
			box.position.x, box.position.x + box.size.x,
			box.position.y, box.position.y + box.size.y,
			box.position.z, box.position.z + box.size.z])
		hits += 1
	print("[dump] 命中 %d 个网格" % hits)
	if cat != null:
		var body := cat.get_node_or_null("VoxelCat") as Node3D
		print("[dump] cat 节点世界=%s  模型世界=%s" % [
			cat.global_position, body.global_position if body != null else Vector3.ZERO])
		if body != null:
			var cb := AABB()
			var first := true
			for n2 in body.find_children("*", "MeshInstance3D", true, false):
				var m2 := n2 as MeshInstance3D
				if m2 == null or m2.mesh == null:
					continue
				var bb: AABB = m2.global_transform * m2.get_aabb()
				cb = bb if first else cb.merge(bb)
				first = false
			print("[dump] cat 包围盒 pos=%s size=%s" % [cb.position, cb.size])
	get_tree().quit(0)


func _take_shot(path: String, delay: float) -> void:
	if DisplayServer.get_name() == "headless":
		push_warning("headless 模式无法截图，跳过：%s" % path)
		return
	await get_tree().create_timer(delay).timeout
	## --cam=cat 是「跟着猫」的：快门按下去之前再对一次，跑动 / 倒地中的姿势才截得到。
	if _cam_which == "cat":
		_look_cat()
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

