class_name HouseScoreboard
extends Node3D
## HOUSE3D 的计分机（glb 里的 CM_Root）：8 颗灯珠 + 左右两只铃 + 两块血量数字。
##
## 这里只有「长什么样」，没有任何规则判断：灯代表什么、什么时候亮，全由调用方决定。
## 所有零件都是 glb 里的现成件（按路径取），不改 glb、不给 Room 加子节点；
## 灯珠和铃的材质是**每颗独立复制一份**的（glb 里 8 颗灯共用 MAT_Lamp_Live / MAT_Lamp_Blank，
## 直接改会把 8 颗一起改掉）。
##
## 灯珠语义（左→右 = 第 1 发 → 第 8 发，左端靠玩家）：
##   OFF      没装（这一格不存在）
##   FRESH    新鲜（蓝）—— 装填时"分堆"用，洗完一定回落成 NEUTRAL
##   EXPIRED  过期（红）—— 同上
##   YELLOW   洗牌黄：中性色，只表示"这几发正在被打乱"
##   NEUTRAL  待打（暗白，不触发泛光）：真正可打的那几颗
## 颜色纪律：FRESH / EXPIRED 只允许出现在「公开配比」和「揭晓 / 私知」两处，
## 不能拿来表示剩余顺序，否则等于泄题。

enum Lamp { OFF, FRESH, EXPIRED, YELLOW, NEUTRAL }

## 灯珠节点（8 条，左→右）。留空则按 CM_Lamp_L0~L3、R0~R3 自动找。
@export var lamp_paths: Array[NodePath] = []

## 两只铃：L = 玩家侧（+Z），R = 猫侧（-Z）。用作"轮到谁"的提示。
@export var bell_player: NodePath = ^""
@export var bell_ai: NodePath = ^""

## 两块血量数字（Label3D，挂在正面两块门板上）。
@export var hp_label_player: NodePath = ^""
@export var hp_label_ai: NodePath = ^""

@export_group("颜色")
## 新鲜（空包弹）：冷蓝。
@export var fresh_color := Color(0.42, 0.72, 1.0)
## 过期（实弹）：红。
@export var expired_color := Color(1.0, 0.36, 0.3)
## 洗牌黄：中性，不指向任何一边。
@export var yellow_color := Color(1.0, 0.78, 0.25)
## 待打：暗暖白。能量压在 glow 阈值（Environment.glow_hdr_threshold = 1.3）以下，不冒光。
@export var neutral_color := Color(0.92, 0.88, 0.8)

@export_group("亮度")
## 亮档（新鲜 / 过期 / 洗牌黄）的自发光能量。环境 glow 很弱（intensity 0.15），
## 亮度主要靠这颗 8mm 小球自己，但别给太狠：9.0 实测会把周围照成一片白（像核爆）。
@export_range(0.0, 24.0, 0.05) var energy_lit := 4.5
## 暗档（待打）的能量：压在 glow 阈值（1.3）以下，看得出"亮着但没在发光"。
@export_range(0.0, 3.0, 0.05) var energy_dim := 1.0
## 铃在"轮到它"时亮到这个能量。
@export_range(0.0, 12.0, 0.05) var energy_bell_on := 2.4
## 铃在"不是它"时的能量。
@export_range(0.0, 3.0, 0.05) var energy_bell_off := 0.25

var _lamps: Array[MeshInstance3D] = []
var _lamp_mats: Array[StandardMaterial3D] = []
var _lamp_state: Array[int] = []
var _bells: Array[MeshInstance3D] = []
var _bell_mats: Array[StandardMaterial3D] = []
var _bell_rest: Array[Vector3] = []
var _labels: Array[Label3D] = []
var _hp := [0, 0]


func _ready() -> void:
	_resolve()
	clear_lamps()
	set_turn(-1)
	set_hp(Rules.PLAYER, 0)
	set_hp(Rules.AI, 0)


## 把 glb 里的零件接上。找不到的灯珠直接跳过（宁可少一颗，也不要 nil 崩）。
func _resolve() -> void:
	_lamps.clear()
	if lamp_paths.is_empty():
		for prefix in ["L", "R"]:
			for i in 4:
				lamp_paths.append(NodePath("../Room/CM_Root/CM_Lamp_%s%d" % [prefix, i]))
	for p in lamp_paths:
		var mi := get_node_or_null(p) as MeshInstance3D
		if mi == null:
			continue
		_lamps.append(mi)
		_lamp_mats.append(_own_material(mi))
		_lamp_state.append(Lamp.OFF)
	_bells.clear()
	_bell_mats.clear()
	_bell_rest.clear()
	for p in [bell_player, bell_ai]:
		var bi := get_node_or_null(p) as MeshInstance3D
		if bi == null:
			continue
		_bells.append(bi)
		_bell_mats.append(_own_material(bi))
		_bell_rest.append(bi.rotation)
	_labels.clear()
	for p in [hp_label_player, hp_label_ai]:
		var lb := get_node_or_null(p) as Label3D
		if lb != null:
			_labels.append(lb)


## 取一份只给这颗零件用的材质：glb 里同类零件共用材质，必须复制一份再改。
## 注意不能用 SHADING_MODE_UNSHADED —— 那个模式会把 emission 整条丢掉
## （实测：把 energy 从 3.2 拉到 9.0 反而更暗，只有 albedo 起作用），灯就"亮"不起来。
func _own_material(mi: MeshInstance3D) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.12, 0.12, 0.13)
	mat.emission_enabled = true
	mat.emission = Color(0.0, 0.0, 0.0)
	mat.emission_energy_multiplier = 0.0
	mi.material_override = mat
	return mat

# ---------------------------------------------------------------- 灯珠

func lamp_count() -> int:
	return _lamps.size()

func lamp_state(i: int) -> int:
	if i < 0 or i >= _lamp_state.size():
		return Lamp.OFF
	return int(_lamp_state[i])

## 亮着的灯数（FRESH / EXPIRED / YELLOW / NEUTRAL 都算亮）。
func lit_count() -> int:
	var n := 0
	for s in _lamp_state:
		if int(s) != Lamp.OFF:
			n += 1
	return n

func lamp_on(i: int, suit: int) -> void:
	if suit == Rules.Suit.EXPIRED:
		_set_lamp(i, Lamp.EXPIRED, expired_color, energy_lit)
	else:
		_set_lamp(i, Lamp.FRESH, fresh_color, energy_lit)

func lamp_yellow(i: int) -> void:
	_set_lamp(i, Lamp.YELLOW, yellow_color, energy_lit)

func lamp_neutral(i: int) -> void:
	_set_lamp(i, Lamp.NEUTRAL, neutral_color, energy_dim)

func lamp_off(i: int) -> void:
	_set_lamp(i, Lamp.OFF, Color(0.0, 0.0, 0.0), 0.0)

## 全部熄掉（新一局 / 装填前）。
func clear_lamps() -> void:
	for i in _lamp_state.size():
		lamp_off(i)

## 按"公开配比"从左往右填入：前 fresh 颗蓝，接着 expired 颗红，其余留黑。
## 只填槽位，不表示真实顺序（真实顺序此刻既没洗出来，也不该给）。
func fill_public(fresh: int, expired: int) -> void:
	clear_lamps()
	var i := 0
	for _k in maxi(0, fresh):
		if i < _lamps.size():
			lamp_on(i, Rules.Suit.FRESH)
			i += 1
	for _k in maxi(0, expired):
		if i < _lamps.size():
			lamp_on(i, Rules.Suit.EXPIRED)
			i += 1

## 只让「已经装进去的那几颗」变黄，空格保持黑 —— 黄灯自己也把"共几发"说了。
func yellow_lit() -> void:
	for i in _lamp_state.size():
		if int(_lamp_state[i]) != Lamp.OFF:
			lamp_yellow(i)

## 洗牌落位：亮着的全部转成中性暗白。
func settle_lit() -> void:
	for i in _lamp_state.size():
		if int(_lamp_state[i]) != Lamp.OFF:
			lamp_neutral(i)

## 最左边还亮着的那一颗（= 下一发的位置）；没有则 -1。
func first_lit() -> int:
	for i in _lamp_state.size():
		if int(_lamp_state[i]) != Lamp.OFF:
			return i
	return -1

## 熄掉最左边还亮着的那一颗，返回它的下标；没有则 -1。
func extinguish_next() -> int:
	var i := first_lit()
	if i >= 0:
		lamp_off(i)
	return i

func _set_lamp(i: int, state: int, color: Color, energy: float) -> void:
	if i < 0 or i >= _lamp_mats.size():
		return
	_lamp_state[i] = state
	var mat: StandardMaterial3D = _lamp_mats[i]
	if energy <= 0.0:
		mat.emission = Color(0.0, 0.0, 0.0)
		mat.emission_energy_multiplier = 0.0
		mat.albedo_color = Color(0.1, 0.1, 0.11)
		return
	mat.albedo_color = color.darkened(0.8)
	mat.emission = color
	mat.emission_energy_multiplier = energy

# ---------------------------------------------------------------- 血量数字

## 写下某一侧的血量（side: Rules.PLAYER / Rules.AI）。数字只由规则层给，这里不判断。
func set_hp(side: int, hp: int) -> void:
	var idx := 0 if side == Rules.PLAYER else 1
	_hp[idx] = maxi(0, hp)
	if idx < _labels.size():
		var lb: Label3D = _labels[idx]
		lb.text = str(_hp[idx])
		lb.visible = _hp[idx] > 0

func hp_of(side: int) -> int:
	return int(_hp[0] if side == Rules.PLAYER else _hp[1])

# ---------------------------------------------------------------- 轮到谁

## 亮起那一侧的铃、点亮那一侧的数字：side = Rules.PLAYER / Rules.AI，-1 = 都不亮。
## 只做"亮一点"，不写字、不闪 —— 谁先手仍然由 2D 的规则决定。
func set_turn(side: int) -> void:
	for k in _bells.size():
		var on := (k == 0 and side == Rules.PLAYER) or (k == 1 and side == Rules.AI)
		var mat: StandardMaterial3D = _bell_mats[k]
		mat.emission = Color(1.0, 0.82, 0.45) if on else Color(0.55, 0.45, 0.25)
		mat.emission_energy_multiplier = energy_bell_on if on else energy_bell_off
		mat.albedo_color = Color(0.72, 0.58, 0.28) if on else Color(0.32, 0.26, 0.14)
	for k in _labels.size():
		var lit := (k == 0 and side == Rules.PLAYER) or (k == 1 and side == Rules.AI)
		var lb: Label3D = _labels[k]
		lb.modulate = Color(1, 1, 1) if lit else Color(0.62, 0.62, 0.66)


## 铃被敲一下：绕自己原点轻摆再回位 —— 「轮到谁」的物理动静。
## 音效还没做，先让人**看见**它动了（交接那一拍就是靠这个 + 抬头 + 炮塔慢转）。
func bell_swing(side: int, deg := 6.0, t := 0.55) -> void:
	var idx := 0 if side == Rules.PLAYER else 1
	if idx >= _bells.size() or idx >= _bell_rest.size():
		return
	var b: Node3D = _bells[idx]
	var base: Vector3 = _bell_rest[idx]
	var tw := create_tween()
	tw.tween_property(b, "rotation", base + Vector3(0.0, 0.0, deg_to_rad(deg)), t * 0.35) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(b, "rotation", base, t * 0.65) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tw.finished

# ---------------------------------------------------------------- 自查

## 给测试用：把每颗灯的 (state, 自发光能量) 抖出来。
func dump_lamps() -> Array:
	var out: Array = []
	for i in _lamp_mats.size():
		out.append({
			"state": int(_lamp_state[i]),
			"energy": float(_lamp_mats[i].emission_energy_multiplier),
		})
	return out
