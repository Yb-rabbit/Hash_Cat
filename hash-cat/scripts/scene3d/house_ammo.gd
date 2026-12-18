class_name HouseAmmo
extends Node3D
## 桌上那只弹药盒（glb 里的 AMMO_BOX_Root）—— 装填那一拍的**实体版**。
##
## 场景里的真实结构（tools/dump_nodes.gd 打出来的，别猜）：
##   AMMO_BOX_Root        世界 (0.90, 0.75, 0.052)
##     AMMO_BOX_Lid       局部 (0, 0.038, -0.064)
##                        **原点就在铰链上**（网格从原点往 +z 长 0.128、厚 0.005）
##                        → 开盖 = 绕自己的 X 轴转，绕着后缘翻起来，不会飞
##     AMMO_BOX_Inset     内衬顶面 y = 0.008（子弹坐在这上面）
##     AMMO_ROUND_1..8    **横躺的圆柱**：AABB (0.026, 0.026, 0.052)
##                        网格中心 (0, 0.021, ±0.029) —— 正好是槽位点
##                        1..4 = MAT_Shell_Live（红）/ 5..8 = MAT_Shell_Blank（蓝），纯色无贴图
##     AMMO_SLOT_1..8     (±0.045/±0.015, 0.021, ±0.029) = 2 排 × 4 列
##
## 所以这里只做一件事：**把子弹立起来、压到盒口以下 → 开盖给你看 → 合上**。
##
## 为什么必须压扁（不是「调调参数」）：盒口 = Wall 顶 **y = 0.038**、内衬顶 y = 0.008
## → **盒内只有 0.030 深**，而弹长 0.052。原样竖起来要高出 0.022（42%），
## **合盖那一下盖子会把子弹直接切断**。所以 stand_scale 把长轴压到 0.55（高 0.0286，
## 顶 0.0366，留 1.4mm 不碰盖）、直径压到 0.85（保住一发一格）。
##
## （旧注释说「横躺 0.052 > 列距 0.030，一发跨两格」是读错了轴 —— 长轴沿 z、列距沿 x，
##   横躺其实装得下。这里仍然竖立，是因为**立着才一眼数得清几蓝几红**。）
##
## 盒子里看到的是**配比**（几蓝几红），不是顺序（谁在第几发）—— 颜色是打乱的，不泄题。
##
## 规矩：不搬桌子上的东西、不改 glb、不加子节点；只动已有零件的 transform / visible /
## material_override / surface override 材质。找不到零件就整体降级成「什么都不做」
##（打印一行原因，绝不崩）。

## 盒子根（其余零件都按名字在它下面找）。
@export var box_path: NodePath = ^"../Room/AMMO_BOX_Root"
## 子弹 / 槽位名字的前缀，按 1..N 顺序配对（缺号就断在那儿）。
@export var round_prefix := "AMMO_ROUND_"
@export var slot_prefix := "AMMO_SLOT_"
## 盖子节点名（相对盒子根）。
@export var lid_name := "AMMO_BOX_Lid"

@export_group("姿态")
## 关掉 = 开合 / 停顿全部瞬完（headless / 自检 / 截图）。
@export var anim := true

## 竖立角度（度，绕零件自己的 X 轴）。-90 = 把原来躺着的那根轴立起来。
@export_range(-180.0, 180.0, 1.0) var stand_pitch := -90.0
## 子弹**底面**坐在多高（米，相对盒子根）。内衬顶面实测 y = 0.008。
@export var floor_y := 0.008

## 竖立后的缩放，**在旋转前的局部空间**：x/y = 直径、z = 弹轴长度。
##
## 为什么必须压：盒口（Wall 顶）y = 0.038、内衬顶 y = 0.008 → **内深只有 0.030**，
## 而弹长 0.052 —— 竖起来会高出 0.022（42%），**合盖时盖子直接把子弹切断**。
## 长轴压到 0.55 → 高 0.0286、顶 0.0366，留 1.4mm 不碰盖；
## 直径压到 0.85（0.0221）保住「一发一格」的间隙（列距 0.030）。
## 代价是长:径 = 1.29:1 的短胖壳 —— 要 2:1 只能去 Blender 把 Wall 加高。
@export var stand_scale := Vector3(0.85, 0.85, 0.55)

@export_group("翻盖（秒 / 度）")
## 开盖转到多少度（负数 = 向后上方翻）。
@export_range(-170.0, -30.0, 1.0) var lid_open_deg := -100.0
## 开盖用多久。
@export_range(0.0, 2.0, 0.01) var lid_open_t := 0.45
## **开盖之后停多久**：给玩家数清这一盒（4 秒 = 和计分板那 8 颗灯呼应）。
@export_range(0.0, 12.0, 0.1) var lid_hold := 4.0
## 合盖用多久。
@export_range(0.0, 2.0, 0.01) var lid_close_t := 0.45

@export_group("大红叉：弹出这一发（秒 / 米）")
## 只开**一条缝**的角度（不是全开的 -100°）。
## 全开是「装填」那一拍的姿态；这一拍只要盒口露出来、够那一发出去就行 ——
## 开太大等于把装填再演一遍，观看重点就从「那一发走了」变成了「盒子开了」。
@export_range(-90.0, -5.0, 1.0) var lid_peek_deg := -38.0
## 开缝用多久（秒）。合缝沿用 lid_close_t。
@export_range(0.0, 1.0, 0.01) var peek_t := 0.28
## 那一发抬起来、滑出盒口用多久（秒）。
@export_range(0.0, 2.0, 0.01) var eject_t := 0.55
## 出盒之后往下落、消失用多久（秒）。
@export_range(0.0, 2.0, 0.01) var eject_drop_t := 0.35
## 抬多高（米）。
@export var eject_lift := 0.075
## 朝相机方向出多远（米，+z = 朝座位那一侧）。
@export var eject_forward := 0.13
## 落下去多远（米，正数 = 往下）。
@export var eject_drop := 0.22

@export_group("颜色")
## 新鲜（空包弹）—— 模型自带那两个材质都取不到时的兜底色。
@export var fresh_color := Color(0.42, 0.72, 1.0)
## 过期（实弹）—— 同上。
@export var expired_color := Color(1.0, 0.36, 0.3)

## 盒身材质 —— **真正的面板在 Presenter 的「弹药盒 · 盒身材质」组**：
## 这个节点是运行时 `AmmoScript.new()` 建出来的，编辑器里点不到，所以参数挂在
## Presenter 上、`_ready` 里转发进来。下面这些只是「没被转发时的兜底值」。
##
## glb 里盒身是 MAT_CanAlu：**metallicFactor 字段缺失 = glTF 规范默认 1.0**、无贴图。
## 金属的漫反射≈0，能量全在镜面反射上 —— Compatibility 关掉 SSR 后拿不到反射就是
## 一块黑（reflect_warmup.gd 记过：黑 cubemap 时弹药盒反射只有 13.1/255），ACES 再把
## 暗部一压就更看不见。所以这里降成「半金属漆面」，让光走 albedo 漫反射：
## **不依赖探针**，任何 tonemap 下都站得住。
var restyle := true
## 盒身（盒壁 / 盖 / 底盘）：军灰绿。
var body_color := Color(0.29, 0.32, 0.27)
## 盒身金属度。**不是** 0.4 —— 那是「有反射源」的量级；0.15 = 85% 走漫反射。
var body_metallic := 0.05
var body_roughness := 0.45
## 自发光补偿：Compatibility 拿不到 SSR / GI / 探针反射，纯 metallic 的面会塌成死黑。
## 给一点点 emission，把「环境反射本该给的那部分能量」补回来 —— 不依赖任何后处理，
## 数值压在 glow 阈值（1.3）以下，不会冒光。0 = 关。
var body_emission := 0.06
## 内衬：模型里是近黑 (0.006)，开盖时一片黑洞，提一点看得到底。
var inset_color := Color(0.055, 0.06, 0.05)
var inset_roughness := 0.75
## 卡扣 / 铰链：五金件，留一点金属感（它们不和「大面」抢观感）。
var hardware_color := Color(0.42, 0.44, 0.46)
var hardware_metallic := 0.55
var hardware_roughness := 0.35
## 五金件的自发光补偿（比盒身略强：面积小，要靠它说「这是金属」）。
var hardware_emission := 0.10

var _rounds: Array[MeshInstance3D] = []
var _slots: Array[Node3D] = []
## 每发子弹**在 glb 里的原始 transform**（节点带 x 偏移，网格自带 y/z 偏移）。
## 复位必须还这个，不能归零 —— 归零等于把 8 发叠到 x=0 的两条线上。
var _rest: Array[Transform3D] = []
var _lid: Node3D = null
var _live_mat: Material = null      ## 实弹（红）：模型里 AMMO_ROUND_1 那份
var _blank_mat: Material = null     ## 空包（蓝）：模型里 AMMO_ROUND_5 那份
var _box: Node3D = null
var _lid_tw: Tween = null
var _rng := RandomNumberGenerator.new()
## 盒子里此刻摆着几发（`_arrange` 之后 = total；每开一枪 / 大红叉每弹一次 -1）。
## **和弹仓同源**：弹出去了就是没了，不是演出完又偷偷放回去。
var _loaded := 0
## 盒子里**还立着**的那几发（下标进 `_rounds`，顺序 = `_arrange` 的填充次序：
## 第 0 个在最靠镜头、最靠中间的槽位）。
##
## 每一发子弹只从这里被拿走，两个入口：
##   · 开炮 —— `consume_round()`（静默：盒子盖着，不演）
##   · 大红叉 —— `eject_round()`（开缝 → 抬出去 → 落下）
## ⚠️ 它必须和计分板那排灯是同一个数：**灯灭一颗 = 盒子里少一颗**。
##    以前只有大红叉会动盒子，开枪一发都不拿 ——「打了两枪再开红叉」时
##    灯排剩 2 颗、盒子还立着 4 发，玩家一眼就看到两个数对不上（2026-12 实机反馈）。
var _alive: Array[int] = []
## 盒身重刷过没有（`_resolve` 会重试，别每次都 duplicate 一遍材质）。
var _styled := false


func _ready() -> void:
	_rng.seed = 0x5EED
	_resolve()
	reset()
	if not ok():
		print("[ammo] 没接上（%s）：这一拍跳过" % str(box_path))


## 零件都找到了吗（找不到 = 调用方应该安静地跳过）。
## **会重试**：Ammo 是运行时挂在演出总控下面的，`_ready` 那一刻 `current_scene`
## 可能还没就位（headless 直接 add_child 自检就是这样），所以每次问都再找一次。
func ok() -> bool:
	if _rounds.is_empty():
		_resolve()
	if _rounds.is_empty():
		return false
	return _rounds.size() == _slots.size()


func box_point() -> Vector3:
	var n := _find_box()
	return n.global_position if n != null else Vector3.ZERO


## 找盒子：先按导出路径；找不到就在场景里按名字搜一遍。
## （这个节点是运行时挂在 Presenter 下面的，所以 `../Room/...` 这种相对路径不一定对 ——
##   名字兜底比让用户填一条正确的相对路径可靠。）
func _find_box() -> Node3D:
	if _box != null and is_instance_valid(_box):
		return _box
	_box = get_node_or_null(box_path) as Node3D
	if _box == null and is_inside_tree():
		var scene := get_tree().current_scene
		if scene != null:
			_box = scene.find_child("AMMO_BOX_Root", true, false) as Node3D
	return _box


## 把 1..N 的子弹和槽位按编号配对，顺便把盖子和两种材质收进来。
func _resolve() -> void:
	_rounds.clear()
	_slots.clear()
	_rest.clear()
	var box := _find_box()
	if box == null:
		return
	var i := 1
	while true:
		var r := box.get_node_or_null("%s%d" % [round_prefix, i]) as MeshInstance3D
		var s := box.get_node_or_null("%s%d" % [slot_prefix, i]) as Node3D
		if r == null or s == null:
			break
		_rounds.append(r)
		_slots.append(s)
		_rest.append(r.transform)
		i += 1
	if _rounds.is_empty():
		return
	_lid = box.get_node_or_null(lid_name) as Node3D
	_restyle_box(box)
	# 两种材质直接从模型上取（用户调好的亮度和质感，比我新建的贴场景）。
	# 1 号是实弹（红）、5 号是空包（蓝）—— 这是 Blender 里的分配，dump 出来的，别猜。
	_live_mat = _mat_of(_rounds[0])
	if _rounds.size() >= 5:
		_blank_mat = _mat_of(_rounds[4])
	if _live_mat == null:
		_live_mat = _flat(expired_color)
	if _blank_mat == null:
		_blank_mat = _flat(fresh_color)
	print("[ammo] 子弹 %d 发 / 槽位 %d 个 / 盖子%s" % [
		_rounds.size(), _slots.size(), "有" if _lid != null else "没找到",
	])
	reset()


## 取一个零件身上那份材质（override 优先，否则从网格资源里拿第 0 面）。
func _mat_of(mi: MeshInstance3D) -> Material:
	if mi == null:
		return null
	if mi.material_override != null:
		return mi.material_override
	if mi.mesh == null or mi.mesh.get_surface_count() <= 0:
		return null
	return mi.mesh.surface_get_material(0)


## 兜底纯色材质（模型上取不到时才用）。
func _flat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.42
	m.metallic = 0.05
	return m


## 盒身重刷：把 glb 里那身「纯金属」降成能看见的漆面。
##
## **只碰盒身零件**（盒壁 / 盖 / 底盘 / 卡扣 / 铰链 / 内衬）：`AMMO_ROUND_*` 一个像素
## 都不动 —— 子弹那两个材质 MAT_Shell_Live（红）/ MAT_Shell_Blank（蓝）是**玩法信息**
##（盒子里几蓝几红 = 配比，见 `_live_mat` / `_blank_mat`，stage_lab 就在数这个），
## 而且它们本来 metallic = 0、根本不黑，刷成金属黄铜等于把「这一发是新鲜还是过期」
## 抹掉，纯属自伤。
##
## 用 surface 级 override 而不是节点级：子弹的节点级 `material_override` 是
## `_arrange` / `eject_round` 的地盘（红 / 蓝），盒子零件用 surface 级互不干扰；
## 万一场景里已经有人给某个零件挂了节点级 override（它压过 surface 级），那就改它。
func _restyle_box(box: Node3D) -> void:
	if not restyle or _styled:
		return
	_styled = true
	var n := 0
	for child in box.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var nm := String(mi.name).to_lower()
		if "round" in nm:
			continue
		var already := mi.material_override
		if already is StandardMaterial3D:
			var d := (already as StandardMaterial3D).duplicate() as StandardMaterial3D
			_tune_box_mat(d, nm)
			mi.material_override = d
			n += 1
			continue
		for i in mi.mesh.get_surface_count():
			var src := mi.get_active_material(i)
			if not (src is StandardMaterial3D):
				continue
			var m := (src as StandardMaterial3D).duplicate() as StandardMaterial3D
			_tune_box_mat(m, nm)
			mi.set_surface_override_material(i, m)
			n += 1
	print("[ammo] 盒身重刷 %d 个面（metallic %.2f / roughness %.2f）" % [n, body_metallic, body_roughness])


## 按零件类别调一份材质。**有贴图就保留贴图**，只改金属度 / 粗糙度。
func _tune_box_mat(m: StandardMaterial3D, nm: String) -> void:
	if "inset" in nm:
		if m.albedo_texture == null:
			m.albedo_color = inset_color
		m.metallic = 0.0
		m.roughness = inset_roughness
	elif "clasp" in nm or "hinge" in nm:
		if m.albedo_texture == null:
			m.albedo_color = hardware_color
		m.metallic = hardware_metallic
		m.roughness = hardware_roughness
		_compensate(m, hardware_color, hardware_emission)
	else:
		if m.albedo_texture == null:
			m.albedo_color = body_color
		m.metallic = body_metallic
		m.roughness = body_roughness
		_compensate(m, body_color, body_emission)


## 自发光补偿：见 body_emission 的注释。energy <= 0 时整段不生效（= 关掉）。
func _compensate(m: StandardMaterial3D, c: Color, energy: float) -> void:
	if energy <= 0.0:
		return
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy


## 静息：子弹全隐藏 + 姿态复位 + 材质还原，盖子合上。
## 没装弹的盒子看起来就该是空的、关着的。
func reset() -> void:
	_loaded = 0
	_alive.clear()
	_kill_lid_tw()
	for k in _rounds.size():
		var r: MeshInstance3D = _rounds[k]
		r.visible = false
		# 还回 glb 里的原姿态（横躺 4×2）。**不能归零**：节点自带 x 偏移。
		r.transform = _rest[k] if k < _rest.size() else Transform3D()
		r.material_override = null
	if _lid != null:
		_lid.rotation.x = 0.0


## 装填那一拍：**子弹先摆好（在看不见的时候）→ 开盖 → 停 lid_hold → 合盖**。
## 参数就是「数量公开，顺序隐藏」：这里只拿得到配比，拿不到真实排列，也不该去问。
func present_sealed(total: int, fresh: int, expired: int) -> void:
	if not ok():
		return
	# 一行日志：冒烟里看得出来盒子在哪几局演过。
	# 默认 HouseGame.ammo_box_in_load = true → 每局装填末尾演一次（回座位之后，不聚焦）。
	print("[ammo] 开盖：%d 发（%d 新鲜 / %d 过期）" % [total, fresh, expired])
	_arrange(total, fresh, expired)
	await lid_open()
	await _tick(lid_hold)
	await lid_close()


## 大红叉：**盒子开一条缝 → 这一发抬起来、滑出盒口、落下 → 合缝。**
##
## 弹出去的是**最靠镜头的那一颗**（`_rounds` 按 `_arrange` 的填充次序摆，
## 第 0 发就落在「前排最靠中间」的槽位上）——
## **不点名第几发**：盒子里本来摆的就是打乱的配比，它不知道哪颗对应弹仓第 K 发，
## 也不该假装知道（假装 = 给玩家一条可以拿去算概率的假线索）。
##
## 这一拍只说一件事：**盒子里少了一发，而且这一发是什么色是公开的**。
## expired 只决定这颗上什么色，来自规则层（`use_item` 直接返回
## `{"ejected": true, "suit": ...}`）—— 公开信息，不算泄题。
##
## **剩下那几颗的颜色配比必须还是对的**（和 `consume_round` 同一条不变式：
## 3 蓝 1 红，弹掉一发过期之后盒里就该只剩 3 蓝）。最靠镜头那颗不一定正好是这个色 ——
## 所以在开缝**之前**（盖子还合着，看不见）先跟「同色的那一颗」对调颜色，再把它弹出去：
## 弹的仍是前排那颗（手感 / 动画不变），剩下的多重集 = 原配比 − 这一发公开的真假。
## 盒里本来就没这个色（火腿肠偷偷翻过等）→ 只好把它改色再弹（没有更好的选择）。
func eject_round(expired: bool) -> void:
	if not ok():
		return
	if _alive.is_empty():
		print("[ammo] 大红叉：盒子里没有可弹的了（0/%d），跳过" % _loaded)
		return
	var want: Material = _live_mat if expired else _blank_mat
	var front: int = _alive[0]
	if _rounds[front].material_override != want:
		var j := _alive_of(expired)
		if j >= 0:
			# 对调：同色那颗换成前排原来的颜色（它留在盒里），前排那颗换成这次公开的真假
			_rounds[_alive[j]].material_override = _rounds[front].material_override
		_rounds[front].material_override = want
	var r: MeshInstance3D = _rounds[_alive.pop_front()]
	Sfx.play(&"eject")               # 大红叉：盖子开一条缝 → 弹出一发
	print("[ammo] 大红叉：弹出第 %d 颗（%s），盒子里还剩 %d" % [
		_loaded - _alive.size(), "过期" if expired else "新鲜", _alive.size(),
	])
	# ① 开**一条缝** —— 不是全开（全开是「装填」的姿态，见 lid_peek_deg）
	await _lid_to(deg_to_rad(lid_peek_deg), peek_t)
	# ② 抬起来、滑出盒口（+z = 朝座位那一侧）
	var from := r.position
	var out := from + Vector3(0.0, eject_lift, eject_forward)
	if anim and eject_t > 0.0:
		var tw := create_tween()
		tw.tween_property(r, "position", out, eject_t) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		await tw.finished
	else:
		r.position = out
		await get_tree().process_frame
	# ③ 落下、消失 —— **不做淡出**：这一发已经出仓了，留在盒口反而像假的
	if anim and eject_drop_t > 0.0:
		var tw2 := create_tween()
		tw2.tween_property(r, "position", out + Vector3(0.0, -eject_drop, 0.0), eject_drop_t) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		await tw2.finished
	else:
		r.position = out + Vector3(0.0, -eject_drop, 0.0)
	r.visible = false
	# ④ 合缝（用 lid_close_t，不用 peek_t —— 合盖永远比开盖稳，也永远是同一种手感）
	await _lid_to(0.0, lid_close_t)


## 盒子里**同色**的那一颗（`eject_round` / `consume_round` 共用的取法）。
##
## `_alive` 的顺序 = `_arrange` 的填充次序（前排优先、同排居中优先），所以第一个匹配
## 就是「最靠镜头的那个颜色」。返回 `_alive` 里的下标；盒里没有这个色 → -1。
func _alive_of(expired: bool) -> int:
	var want: Material = _live_mat if expired else _blank_mat
	for i in _alive.size():
		if _rounds[_alive[i]].material_override == want:
			return i
	return -1


## 开炮那一发也要从盒子里拿走（**静默**：盒子在这一拍是合着的，不演、不出声）。
##
## **灯灭一颗 = 盒子里少一颗**。以前只有大红叉会动盒子、开枪一发都不拿 ——
## 于是「打了两枪再开红叉」时灯排剩 2 颗、盒子还立着装填时的 4 发，
## 玩家开缝那一下直接看到两个数对不上（2026-12 实机反馈）。
##
## expired = 这一发**公开**出来的真假（开炮揭晓 / 红叉公开，不是偷看规则层）：
## 优先拿**同色**的那一颗，盒子的「打乱配比」才跟得上玩家自己算得出的那份
## （3 蓝 1 红，打掉一发新鲜 → 剩下 2 蓝 1 红）。
## 盒子里已经没有这个色了（火腿肠偷偷翻过等）就退回拿下一颗 ——
## **绝不能「找不到同色就不拿」**：少拿一颗，就又和灯对不上了。
##
## 不提「第几发」：盒子摆的本来就是打乱的配比（见 eject_round 的同一段规矩）。
## 返回：这一发真的拿掉了吗（盒子没铺过 / 已经空了 → false，调用方不用管）。
func consume_round(expired := false) -> bool:
	if not ok() or _alive.is_empty():
		return false
	var k := _alive_of(expired)
	if k < 0:
		k = 0            # 没有同色也照拿（见上面：少拿一颗就又和灯对不上）
	var r: MeshInstance3D = _rounds[_alive[k]]
	_alive.remove_at(k)
	r.visible = false
	return true


## 静默重铺（不演盖子）：把盒子摆成「新弹匣的配比」，然后就停在那儿。
##
## 给 `present_load` 里**不演盒子**的那条路用（`show_box = false` /
## `ammo_box_in_load = false`）：以前只有 `present_sealed` 会 `_arrange`，
## 不演盒子的那几局盒子就一直停在旧配比上 —— 下一次大红叉一开缝，
## 里面摆的还是上一个弹匣。
func set_rounds(total: int, fresh: int, expired: int) -> void:
	if not ok():
		return
	_arrange(total, fresh, expired)


## 开盖。
func lid_open() -> void:
	await _lid_to(deg_to_rad(lid_open_deg), lid_open_t)


## 合盖。
func lid_close() -> void:
	await _lid_to(0.0, lid_close_t)


func _lid_to(rad: float, t: float) -> void:
	if _lid == null:
		await _tick(t)
		return
	_kill_lid_tw()
	if t <= 0.0 or not anim:
		_lid.rotation.x = rad
		return
	_lid_tw = create_tween()
	_lid_tw.tween_property(_lid, "rotation:x", rad, t) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await _lid_tw.finished


func _kill_lid_tw() -> void:
	if _lid_tw != null and _lid_tw.is_valid():
		_lid_tw.kill()
	_lid_tw = null


## 摆子弹：前 N 个槽位一格一发，**颜色打乱**（=「顺序未知」的视觉说法）。
func _arrange(total: int, fresh: int, expired: int) -> void:
	reset()
	var n := clampi(total, 0, mini(_rounds.size(), _slots.size()))
	if n <= 0:
		return
	_loaded = n
	var f := clampi(fresh, 0, n)
	var e := clampi(expired, 0, n - f)
	# 0 = 空包（蓝）/ 1 = 实弹（红），先排好再打乱 —— 打乱之后谁也读不出顺序。
	var tags: Array[int] = []
	for _k in f:
		tags.append(0)
	for _k in e:
		tags.append(1)
	while tags.size() < n:
		tags.append(0)
	_shuffle(tags)
	# 站位顺序：**先前排，再后排；同一排从中间往两边**。
	# 按 1..N 顺序填会让 5 发挤在左半边（第 5 发落到后排最左），看着像摆歪了。
	var order: Array[int] = []
	for k in _slots.size():
		order.append(k)
	order.sort_custom(_slot_near_first)
	for k in n:
		var r: MeshInstance3D = _rounds[k]
		_stand(r, _slots[order[k]])
		r.material_override = _blank_mat if tags[k] == 0 else _live_mat
		r.visible = true
		_alive.append(k)


## 槽位排序：前排优先（z 大 = 靠相机），同排从中间往两边（|x| 小的先）。
func _slot_near_first(a: int, b: int) -> bool:
	var pa: Vector3 = _slots[a].position
	var pb: Vector3 = _slots[b].position
	if absf(pa.z - pb.z) > 0.001:
		return pa.z > pb.z
	return absf(pa.x) < absf(pb.x)


## 一发子弹竖起来、落在槽位上：
##   · 绕自己的 X 轴转 stand_pitch（横躺 → 竖立），再套上 stand_scale 压扁
##   · **绕网格中心转 / 缩放**（节点原点和网格中心差 (0, 0.021, ±0.029)，直接转会甩出去）
##   · 底面贴到 floor_y，x / z 对齐槽位
func _stand(r: MeshInstance3D, slot: Node3D) -> void:
	var box := AABB()
	if r.mesh != null:
		box = r.mesh.get_aabb()
	var sc := stand_scale
	var b := Basis(Vector3.RIGHT, deg_to_rad(stand_pitch))
	var full := b * Basis.from_scale(sc)                  # 旋转 × 缩放（一次算完）
	var rc: Vector3 = full * box.get_center()             # 变换后的网格中心（相对节点原点）
	var half_h: float = box.size.z * 0.5 * sc.z           # 竖立后的半高（长轴是原来的 z）
	var target := Vector3(slot.position.x, floor_y + half_h, slot.position.z)
	r.transform = Transform3D(full, target - rc)


## Fisher–Yates（种子固定 → 同一条推演每次跑出来一样，方便回归）。
func _shuffle(arr: Array[int]) -> void:
	for k in range(arr.size() - 1, 0, -1):
		var j := _rng.randi_range(0, k)
		var tmp := arr[k]
		arr[k] = arr[j]
		arr[j] = tmp


func _tick(t: float) -> void:
	if t <= 0.0 or not anim:
		await get_tree().process_frame
		return
	await get_tree().create_timer(t).timeout
