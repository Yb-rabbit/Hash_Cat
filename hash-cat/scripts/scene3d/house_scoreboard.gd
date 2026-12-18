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

## 还没开局时计分机正中间写的东西（坐下看到 "-"，第 1 局开始才翻成 "1"）。
const ROUND_EMPTY := "-"

## 灯珠节点（8 条，左→右）。留空则按 CM_Lamp_L0~L3、R0~R3 自动找。
@export var lamp_paths: Array[NodePath] = []

## 两只铃：L = 玩家侧（+Z），R = 猫侧（-Z）。用作"轮到谁"的提示。
@export var bell_player: NodePath = ^""
@export var bell_ai: NodePath = ^""

## 两块血量数字（Label3D，挂在正面两块门板上）。
@export var hp_label_player: NodePath = ^""
@export var hp_label_ai: NodePath = ^""

@export_group("局号")
## 计分机正中间那块「第几局」的数字：glb 里没有这块板，运行时按两块血量数字的
## **中点**造一个 Label3D（同一字体、同一字号、同一朝向）——不往 Room 里加节点、
## 不改 glb、不改 tscn。字体/字号/像素比直接从血量数字上抄，所以永远一样大。
##
## **它是初始化工具，不是常驻数字**：显示本局局号 → 触发两侧血格 0→X → 淡出消失
## （见 fade_round）。留在板子上只会浮在机器前面挡视线，而且那个位置本来就是空的。
@export var round_label_font_size := 0   ## 0 = 抄血量数字的字号
## 局号颜色（暖白，和血量数字的白色区分开：它是「状态」，不是「生命」）。
@export var round_label_color := Color(1.0, 0.86, 0.52, 1.0)
## 局号在**两块血量数字中点**基础上再挪多少米（y）。0 = 正中间那条线上。
@export var round_label_lift := 0.0
## 局号沿它自己的朝向往外推多少米（正数 = 朝机器正面推出来）。
## **必须 > 0**：机正中间是凹进去的（z=0 在机器肚子里），和两边门板同深度的话
## 数字整个埋在机体里，一点都看不见。0.055 刚好浮在中央那块抽屉面板外面。
@export var round_label_forward := 0.055
## 局号「被砸一下」时冲大多少倍。
@export_range(1.0, 3.0, 0.05) var round_pop := 1.85
## 收走时淡出用多久（秒）。0 = 直接消失。
@export_range(0.0, 2.0, 0.01) var round_fade := 0.35

@export_group("颜色")
## 新鲜（空包弹）：冷蓝。**装填 / 揭晓**用这个。
@export var fresh_color := Color(0.42, 0.72, 1.0)
## 私知点名的「新鲜」（手套 / 耳机 / 火腿肠）—— 和装填用的 fresh_color 分开。
##
## ⚠️ 为什么不能拿 fresh_color 去乘私知能量（2026-12-18，「虚弹私知灯看不出是哪一发」）：
##   私知能量 = energy_lit(1.0) × gain(1.25) × private_boost(1.22) ≈ 1.525。
##   fresh_color 的 G=0.72 / B=1.0 一乘就是 (0.64, 1.10, 1.53) —— **G、B 双双越过 1.0**，
##   被 ACES（tonemap_mode 3，exposure 0.68）一起压进高光：上屏只剩「更白一点的冷白」，
##   亮度和三颗待打灯（neutral × energy_dim）几乎一样，色相也只是从暖白偏到冷白，
##   10mm 小球在 count 机位根本读不出来 —— 玩家压根不知道是哪一发。
##   这是和 expired_color 同一条铁律的**镜像**：那边是 R 饱和后抬 G/B 就变浅橙；
##   这边是 B 饱和、**G 本来就偏高**，一抬亮 → 泛白（越亮越白 = 降饱和）。
##   实锤：stage_lab 的 _stage_gloves / _stage_headphones 一直只跑了 Suit.EXPIRED，
##   这条路径从没被图验过（所以之前两轮修色没碰到它）。
## 修法同 expired_color：**只动颜色、不动亮度档位** —— R/G 压低保住饱和度，B 单独顶着 1.525。
##
## 候选实测（同一个 count 机位：1 颗私知蓝 + 3 颗装填蓝，逐像素取最亮值）：
##   fresh_private_color  上屏屏幕值       vs 装填蓝 (165,219,252) / 待打 (223,217,205)
##   (0.10, 0.46, 1.00)   (150,211,255)   几乎一样（S 41% vs 35%）—— 第一版，玩家仍看不出
##   (0.08, 0.30, 1.00)   (132,153,255)   明显更深的天蓝（S 48%、H 230° vs 203°）← **现在**
##   (0.04, 0.16, 1.00)   (119, 83,255)   发紫（G<R，H≈255°）—— 会读成第三种花色
##   (0.02, 0.05, 1.00)   (116, 38,255)   纯紫，不行
## **G 再往下压就紫了**：R 有一层 ~120 的环境底噪（球面反光）压不掉，G 一低于它色相就偏紫。
## 所以 G=0.30 是「仍读作蓝」的极限附近；S 最高也就 ~50%（对比私知红 73% 靠的是 G/B 贴 0）。
@export var fresh_private_color := Color(0.08, 0.30, 1.0)
## 过期（实弹）：红。
##
## ⚠️ 这个色修过两轮，两轮的教训都记在这儿，别再重蹈：
##
## 【第 1 轮 · 只压 G/B 不够，先看渲染把它洗成什么】
##   原值 (1.0, 0.36, 0.30) 源色是 S=69.8% / H=5.1° 的**正红** —— 选得没问题。
##   但上屏实测 (255,173,137) = S=46.3% / H=18.3°，成了**浅橙**。
##   原因：私知能量 1.52，线性 R = 1.52 溢出 1.0 被裁成 255；R 一旦顶死，
##   画面的「红」就由 G/B 决定，G/B 越高越橙。叠上暖木色的环境光（把 B 再压 ~30）
##   之后，H 从 5° 漂到 18°，正好和木桌 (180,140,100) / H=30° 挤在一起。
##
## 【第 2 轮 · 抬 B 去腾色相 —— 大错】
##   当时把 B 抬到 0.50 想借色相挪到 350°。结果上屏 (255,180,218)：
##   **S 从 46.3% 掉到 29.4%**，比装填的 38.3% 还淡 —— 因为 R 已饱和在 255，
##   抬 B 就是缩小 max−min，饱和度必然塌。看着就是「粉」+「一次性的浅色」，
##   玩家原话：「一个偏绿一个偏粉……跟普通灯都快没区别了」。
##   **铁律：R 饱和时，任何抬 B / 抬 G 的动作都是在降饱和，不是调色相。**
##
## 【现在的值】G/B 一路压到 0.04/0.03。实测迭代曲线（同一机位、逐像素）：
##   expired_color       上屏屏幕值      S      H      观感
##   (1.0, 0.36, 0.30)   (255,173,137)  46%   18°    浅橙（玩家：看不出）
##   (1.0, 0.30, 0.50)   (255,180,218)  29%   330°   粉（抬 B → 饱和度塌，玩家否掉）
##   (1.0, 0.12, 0.06)   (255,142, 74)  71%   23°    橙红
##   (1.0, 0.06, 0.04)   (255,130, 68)  73%   20°    朱红
##   (1.0, 0.04, 0.03)   预测 ≈(255,110,50) 80%  ≈16°  正红
##
## **关键结论：R 饱和在 255 之后，H 对 G 的收敛极慢** —— G 从 0.12 砍到 0.06，
## H 只从 23° 挪到 20°（因为 B 同步下降，(G−B)/(R−B) 变化被抵消了一部分）。
## 所以到 0.04/0.03 就停手：再往下压 G，红色会开始变暗、失去「比旁边亮」的优势，
## 换那 2° 不值得。**不要因为"看着太深"就把 G/B 抬回去** —— 抬回去就是又变浅橙。
@export var expired_color := Color(1.0, 0.04, 0.03)
## 洗牌黄：中性，不指向任何一边。
@export var yellow_color := Color(1.0, 0.78, 0.25)
## 待打：暗暖白。能量压在 glow 阈值（Environment.glow_hdr_threshold = 1.3）以下，不冒光。
@export var neutral_color := Color(0.92, 0.88, 0.8)

@export_group("亮度")
## 亮档（新鲜 / 过期 / 洗牌黄）的自发光能量。环境 glow 很弱（intensity 0.15），
## 亮度主要靠这颗 8mm 小球自己，但别给太狠：9.0 实测会把周围照成一片白（像核爆）。
##
## **HOUSE3D.tscn 覆盖成 1.0，是玩家手调的、他原话「看着很舒服」。别去压它。**
## 2026-12 我把它压到 0.45 想让私知跳出来 —— 完全无效，只把装填砸暗了。
## 失败过程记在下面 private_boost 那段里，动之前先看。
@export_range(0.0, 24.0, 0.05) var energy_lit := 4.5
## 私知在「energy_lit × gain」之上再乘的倍数。
## Presenter 的 private_gain 是全场粗调（1.25），这个是板子自己的细调。
##
## ⚠️ 2026-12「私知灯看不清」排查结论 —— 记下来免得再走一遍：
##
## 【走过一次的错路】把装填压下去，让私知相对突出。
##   当时改了 HOUSE3D.tscn：energy_lit 1.0 → 0.45、private_boost 1.02 → 2.2。
##   截图逐像素对比，实测：
##     私知  (255,167,130) → (255,168,132)   感知 191 → 192   ← 一个像素都没动
##     装填2 (131,195,238) → (37, 95,143)     感知 185 → 78    ← 砸掉了
##   原因：**私知灯珠的 R 通道早就饱和在 255**。能量 1.27 时线性 R = 1.27 > 1，
##   写进缓冲就裁成 255；再往上加 R 不动，只有 G/B 往上爬 —— 橙 → 粉 → 白，
##   越亮越像白色数字「2」和桌面高光。所以「提亮私知」在这条管线上是死路。
##   玩家当场否掉：「你设置的装填时灯亮玩家看着是很舒服的，改完灯变暗了，不对」。
##
## 【真正的病根】是颜色，不是亮度。私知走 expired_color，原来偏橙 (1.0,0.36,0.30)，
##   上屏色相 18°；木桌 (180,140,100) 色相 25° —— 同色系，直接融进背景。
##   装填的冷蓝色相 205°，和木桌互补，所以那一排天生抢眼。
##   这才是「三颗蓝灯看得很清楚、那个橙点像桌面反光」的真正原因。
##
## 【修法】只动颜色：expired_color 的 B 0.30 → 0.50，色相 18° → 350°（珊瑚粉）。
##   亮度一档都没动（玩家调好的 energy_lit = 1.0 保持原样），
##   私知从「木桌的颜色、只是更亮一点」变成「木桌上一块粉色」。
##
## 这里定 1.22 的唯一理由：stage_lab 判定私知必须 > energy_lit × 1.5，
## 而 R 已饱和，这 20% 只让 G/B 各升十几点，观感几乎不变。**别再往上加。**
@export_range(1.0, 3.0, 0.01) var private_boost := 1.22
## 暗档（待打）的能量：压在 glow 阈值（1.3）以下，看得出"亮着但没在发光"。
@export_range(0.0, 3.0, 0.05) var energy_dim := 1.0
## 铃在"轮到它"时亮到这个能量。
@export_range(0.0, 12.0, 0.05) var energy_bell_on := 2.4
## 铃在"不是它"时的能量（压得暗，对比才出来；原来是 0.25，两边几乎一样亮）。
@export_range(0.0, 3.0, 0.05) var energy_bell_off := 0.10
## 换手时铃的亮度**过渡**用多久（秒）。0 = 硬切 —— 以前就是硬切，看着像"啪一下没了"。
@export_range(0.0, 1.0, 0.01) var turn_fade := 0.25

@export_group("尺寸")
## 灯珠在 glb 里直径只有 8 mm（`CM_Lamp_*`，间距 26 mm）。
## 8 mm 在 count 近景只有 6~8 像素、玩家主视角 4 像素 —— 读不出「第几发」。
## 这里把球**静态**放大（只改节点 transform，不改 glb、不做动画、不进 _lamp_state）。
## 上限 3.0：24 mm 球在 26 mm 间距上会连成一条灯带，「哪一颗」就没了。
@export_range(1.0, 3.0, 0.05) var lamp_scale := 2.5

@export_group("熄灭（OFF 也要看得见）")
## OFF 时的自发光能量：几乎不发光，但让 8 个格位在黑机身上显形，
## 玩家才有「第 1 格 … 第 8 格」的刻度可以数。
@export_range(0.0, 1.0, 0.01) var energy_off := 0.12
## OFF 的灯色（暗琥珀，和蓝 / 红 / 黄都区分得开）。
@export var off_color := Color(0.62, 0.55, 0.46, 1.0)
## OFF 的底色（emission 之外还要有 albedo，凹槽边缘才吃得到一点环境光）。
@export var off_albedo := Color(0.30, 0.27, 0.24, 1.0)

@export_group("敲铃（只放缩，不旋转）")
## 铃被敲一下：横向胖 / 纵向扁的倍数（都填 1 = 不做动画）。
@export_range(0.9, 1.4, 0.01) var pulse_xz := 1.10
@export_range(0.6, 1.10, 0.01) var pulse_y := 0.86
## 敲一下用多久（秒）。
@export_range(0.1, 1.5, 0.01) var pulse_t := 0.34

@export_group("「?」那一跳（断缆后嚼了口香糖）")
## 换上的字。**用半角**：全角「？」在某些字体里会掉字形变成一个方块。
@export var unknown_char := "?"
## 那一跳的颜色（红）：玩家一眼就知道"出了事，但没回血"。
@export var unknown_color := Color(1.0, 0.34, 0.28, 1.0)

var _lamps: Array[MeshInstance3D] = []
var _lamp_mats: Array[StandardMaterial3D] = []
var _lamp_state: Array[int] = []
## 每颗灯珠各一条「亮度」tween（对面用私知时的故障闪动）。
##
## **tween / 动画里只许改 emission_energy_multiplier。**
## 教训：上一版用「放大 → 回基准」做脉动，玩家反馈「灯被搞得一直动、看不懂」——
## 尺寸变化读不出任何信息，只会让人觉得灯在报错。灯要说的话由**亮度和颜色**说。
## 尺寸只有一处例外：`lamp_scale` 在 _resolve() 里一次性摆定（见 _apply_lamp_scale）——
## 那是"道具多大"，不是"灯在说什么"，摆完就再也不变。
var _lamp_btw: Array[Tween] = []
## 现在有哪一颗被私知点亮（-1 = 没有）。只给调试 / 截图工具读，不参与任何判断。
var private_lit := -1
var _bells: Array[MeshInstance3D] = []
var _bell_mats: Array[StandardMaterial3D] = []
var _bell_rest_scale: Array[Vector3] = []
var _labels: Array[Label3D] = []
var _label_rest_scale: Array[Vector3] = []
var _label_turn_on: Array[bool] = []
var _hp := [0, 0]
var _hp_ready := [false, false]     ## 这一侧的数字有没有被写过（写过的 0 要显示成 "0"，不能当"没有"）
var _round_label: Label3D = null    ## 正中间那块局号（运行时造，见 _make_round_label）
var _round_text := ROUND_EMPTY
## 局号「该不该显示」（待机时只记这个，不上台）。
var _round_show := false
## **待机**：整台计分机没上电。
##
## 为什么要有：进场那一刻屋里是全黑的，玩家要先看合同、再抬头——计分机在这个
## 阶段必须是暗的。「-」和「0」要是提前挂上去，玩家还没签字就先看到比分了
## （见 争议.md 十七）。所以待机期间**所有写入只记真相、不显形**，
## 等 present_round_start 把镜头探到板子前面时才 wake() 一次性放出来。
var _standby := true
var _round_tw: Tween = null
var _round_rest_scale := Vector3.ONE
var _turn := -1                     ## 现在轮到哪一侧（-1 = 都不亮）
var _turn_tw: Tween = null
var _pulse_tw: Array = []           ## 每只铃各一条放缩 tween（连敲要能顶掉上一条）
var _label_tw: Array = []           ## 血量数字的弹跳 tween
# 一次亮度过渡的起点/终点（材料值 + 数字调制），由 set_turn 填、_apply_turn 读。
var _tr_e0: Array = []
var _tr_e1: Array = []
var _tr_c0: Array = []
var _tr_c1: Array = []
var _tr_a0: Array = []
var _tr_a1: Array = []
var _tr_m0: Array = []
var _tr_m1: Array = []


func _ready() -> void:
	_resolve()
	clear_lamps()
	set_turn(-1)
	# **进场先全黑**：计分板要等玩家签完合同、抬头看它时才启动。
	# 「-」和「0」都由 present_round_start 在合同之后才写上去。
	hide_all()
	standby()


## 全部收掉：局号 + 两块血量数字。进场 / 换场时用。
## **不创建任何东西** —— 局号 Label 是懒创建的，这里只在它已存在时隐藏。
func hide_all() -> void:
	if _round_label != null:
		_round_label.visible = false
	for lb in _labels:
		if lb != null:
			lb.visible = false
			lb.text = ""
	_hp = [0, 0]


# ---------------------------------------------------------------- 待机 / 上电

## 现在是不是待机（没上电）。
func in_standby() -> bool:
	return _standby


## 收回暗里：数字 / 局号 / 8 颗灯珠 / 两只铃**全部不显示**。
## 一场归零、重开时调（见 HouseGame._reset_match）。写入的真相一起清掉 ——
## 归零就是归零，之后 wake() 从零开始。
func standby() -> void:
	_standby = true
	_round_show = false
	_hp_ready = [false, false]
	hide_all()
	for mi in _lamps:
		if mi != null:
			mi.visible = false
	for bi in _bells:
		if bi != null:
			bi.visible = false


## 上电：把**已经记下的**真相一次性显形（数字 / 局号 / 灯珠 / 铃）。
##
## 已经上电时是空操作 —— 所以它可以被随便调（每局开局、被救回来都调一次）。
func wake() -> void:
	if not _standby:
		return
	_standby = false
	for mi in _lamps:
		if mi != null:
			mi.visible = true
	for bi in _bells:
		if bi != null:
			bi.visible = true
	for idx in _labels.size():
		var lb: Label3D = _labels[idx]
		if lb == null:
			continue
		var ready := bool(_hp_ready[idx]) if idx < _hp_ready.size() else false
		lb.scale = _label_rest_scale[idx] if idx < _label_rest_scale.size() else lb.scale
		lb.text = str(int(_hp[idx])) if ready else ""
		lb.visible = ready
		var lit := bool(_label_turn_on[idx]) if idx < _label_turn_on.size() else true
		lb.modulate = _turn_label_color(lit)
	if _round_label != null:
		_round_label.text = _round_text
		_round_label.scale = _round_rest_scale
		_round_label.modulate = round_label_color
		_round_label.visible = _round_show


## 把 glb 里的零件接上。找不到的灯珠直接跳过（宁可少一颗，也不要 nil 崩）。
func _resolve() -> void:
	_lamps.clear()
	_lamp_btw.clear()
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
		_apply_lamp_scale(mi)
		_lamp_state.append(Lamp.OFF)
	_lamp_btw.resize(_lamps.size())
	_bells.clear()
	_bell_mats.clear()
	_bell_rest_scale.clear()
	for p in [bell_player, bell_ai]:
		var bi := get_node_or_null(p) as MeshInstance3D
		if bi == null:
			continue
		_bells.append(bi)
		_bell_mats.append(_own_material(bi))
		_bell_rest_scale.append(bi.scale)      # 敲铃只改 scale，改完一定回这个基准
	_pulse_tw.resize(_bells.size())
	_labels.clear()
	_label_rest_scale.clear()
	_label_turn_on.clear()
	for p in [hp_label_player, hp_label_ai]:
		var lb := get_node_or_null(p) as Label3D
		if lb != null:
			_labels.append(lb)
			_label_rest_scale.append(lb.scale)
			_label_turn_on.append(false)
	_label_tw.resize(_labels.size())
	_make_round_label()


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


## 绕**网格自己的 AABB 中心**把灯珠放大 —— 不能直接写 `mi.scale`：
## glb 里 8 颗灯的顶点是带偏移烘进 mesh 的（节点 translation 全是 0），
## 直接缩放会连位置一起放大 2.5 倍，8 颗灯会被甩到 CM_Root 外面去。
## 幂等：只由 mesh 的 AABB 算，重复调用结果一样（改 lamp_scale 后要重启才生效）。
func _apply_lamp_scale(mi: MeshInstance3D) -> void:
	if mi.mesh == null or is_equal_approx(lamp_scale, 1.0):
		return
	var c := mi.mesh.get_aabb().get_center()
	mi.transform = Transform3D(Basis().scaled(Vector3.ONE * lamp_scale),
		c * (1.0 - lamp_scale))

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
	private_lit = -1

## 熄掉一颗 = 变成**看得见的暗格位**，不是"彻底消失"。
## 全黑的话 8 个位置贴在黑机身上是隐形的，玩家连"第几格"都数不出来，
## 灯亮了一颗也读不出那是"第 4 发"。留一点琥珀微光，灯排才是刻度尺。
## 仍然写 Lamp.OFF：first_lit / lit_count / fill_public / settle_lit 一个都不受影响。
func lamp_off(i: int) -> void:
	if i < 0 or i >= _lamp_state.size():
		return
	_lamp_state[i] = Lamp.OFF
	_kill_lamp_tw(i)          ## 上一局的故障抖动不能漏到熄灭态
	var mat: StandardMaterial3D = _lamp_mats[i]
	mat.emission = off_color
	mat.emission_energy_multiplier = energy_off
	mat.albedo_color = off_albedo

## 全部熄掉（新一局 / 装填前）。
## 顺手把尺寸抖动和提亮过渡收回去：上一局的私知高亮不能漏到这一局。
func clear_lamps() -> void:
	for i in _lamp_state.size():
		lamp_off(i)
	lamps_rest()      ## 灯此刻全是 OFF，这一句实际作用只是「把所有抖动 / 提亮收回原位」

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

# ---------------------------------------------------------------- 私知语言（手套 / 耳机 / 火腿肠）

## 私知高亮：**一颗**灯亮起来，比装填更亮。**静止** —— 不放大、不抖动、不闪。
##
## 这是私知和装填两种语言的分界：
##   装填 = 从左到右逐颗亮起的**顺序**（交代"这一轮有几发、配比多少"）
##   私知 = 一颗**更亮的**灯（你花掉一张牌换来的答案，必须一眼看见是哪一颗）
##
## 唯一的区别手段是**亮度和颜色**。尺寸永远交给场景里手摆的那个值：
## 上一版用"放大 → 回基准"做脉动，玩家反馈"灯被搞得一直动、看不懂" ——
## 尺寸变化读不出任何信息，只会让人觉得灯在报错。
##
## **绝不写 _lamp_state** —— first_lit / lit_count / fill_public / settle_lit /
## extinguish_next 全部不受影响，复原之后世界回到原样。
##
## suit < 0 时给中性白：亮着、更亮，但一个颜色都不给（火腿肠用）。
func lamp_private(i: int, suit: int, gain := 1.9) -> void:
	if i < 0 or i >= _lamp_mats.size():
		return
	## 先顶掉这颗灯可能在跑的故障闪动，否则它会在我们写完之后接着改亮度。
	_kill_lamp_tw(i)
	var color := neutral_color
	if suit == Rules.Suit.FRESH:
		color = fresh_private_color      ## 不是 fresh_color：那个一乘私知能量就冲白（见 fresh_private_color 注释）
	elif suit == Rules.Suit.EXPIRED:
		color = expired_color
	var mat: StandardMaterial3D = _lamp_mats[i]
	## 亮过 energy_lit：那是「装填 / 揭晓」的亮度，私知要比它高一档，
	## 玩家才知道这一颗不是装填留下的，是刚有人看过。
	mat.emission = color
	mat.emission_energy_multiplier = energy_lit * gain * private_boost
	mat.albedo_color = color.darkened(0.8)
	private_lit = i


## 对面用过私知道具：**整排灯故障** —— 所有亮着的灯亮度随机乱跳几下。
##
## 零音频场景里这是玩家唯一能察觉「它动了手脚」的通道。
## 给出去的只有「有动作」这一条信息 —— 而用牌本来就是公开的
## （日志写「对面用【手套】（你看不见）」），所以这不算多给；
## 但**一个颜色都不给、一颗都不点名**，否则等于替它把私知念出来。
##
## 为什么是「故障」而不是「提亮」：
##   提亮读起来像"这些灯本来就这样"，玩家会以为是装填留下的痕迹；
##   乱跳读起来像"信号被谁动过"，正好对上"它偷看了，但你看不出来"。
##   而且故障**故意覆盖 NEUTRAL 档**（本来暗白的那几颗也一起跳）——
##   这是故障语言，不是信息语言，所以不怕"看起来像全亮"。
##
## **只改 emission_energy_multiplier**：不碰 scale（永远）、不碰 _lamp_state。
func lamps_glitch(gain := 1.3, times := 4, step_t := 0.09) -> void:
	for i in _lamp_mats.size():
		var st := int(_lamp_state[i])
		if st == Lamp.OFF:
			continue
		## 基准亮度按**状态**算，不读当前材料值 —— 否则连用两张会一路乘上去，
		## 跳几下之后灯球白成一片，复原时又回不到正确亮度。
		var base := energy_lit if (st == Lamp.FRESH or st == Lamp.EXPIRED
			or st == Lamp.YELLOW) else energy_dim
		_glitch_lamp(i, base, gain, times, step_t)


## 按当前 _lamp_state 把每颗灯复原到常规亮度（颜色和亮度都由状态决定）。
## **兜底方法**：黑幕、换局、结算、演出被打断 —— 随便调；调完世界就是对的。
func lamps_rest() -> void:
	for i in _lamp_mats.size():
		_kill_lamp_tw(i)
		match int(_lamp_state[i]):
			Lamp.FRESH:
				lamp_on(i, Rules.Suit.FRESH)
			Lamp.EXPIRED:
				lamp_on(i, Rules.Suit.EXPIRED)
			Lamp.YELLOW:
				lamp_yellow(i)
			Lamp.NEUTRAL:
				lamp_neutral(i)
			_:
				lamp_off(i)


## 一颗灯「故障」：亮度在基准上下随机跳 times 次，最后精确落回基准。
## 写的是 emission_energy_multiplier —— 颜色不动（颜色留在材质里，由状态决定）。
##
## 为什么随机：规律的呼吸会被读成"正常动画"，随机才像故障。
func _glitch_lamp(i: int, base: float, gain: float, times: int, step_t: float) -> void:
	if i < 0 or i >= _lamp_mats.size():
		return
	if times <= 0 or step_t <= 0.0:
		return
	var mat: StandardMaterial3D = _lamp_mats[i]
	_kill_lamp_tw(i)
	var tw := create_tween()
	var lo := maxf(base * (1.0 - 0.55 * gain), 0.0)
	var hi := base * (1.0 + 0.55 * gain)
	for _k in times:
		tw.tween_property(mat, "emission_energy_multiplier",
			randf_range(lo, hi), step_t)
	## 收尾精确回基准：故障演完，亮度必须一分不差（否则连用两张会越跳越偏）。
	tw.tween_property(mat, "emission_energy_multiplier", base, step_t * 1.5)
	_lamp_btw[i] = tw


## 顶掉这颗灯还在跑的故障闪动（连用两张牌不能叠两条 tween 抢着写亮度）。
## **不碰尺寸**：尺寸从来没被我们改过，也没有"基准值"需要按回去。
func _kill_lamp_tw(i: int) -> void:
	if i < 0 or i >= _lamp_btw.size():
		return
	var tw: Tween = _lamp_btw[i]
	if tw != null and tw.is_valid():
		tw.kill()
	_lamp_btw[i] = null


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
##
## 0 也要显示成 "0"：以前 `visible = hp > 0`，于是开局两块门板是空的、玩家根本不知道
## 这一局有几格血。现在「写过一次」就算就位（_hp_ready），0 照样亮在那儿。
func set_hp(side: int, hp: int) -> void:
	var idx := 0 if side == Rules.PLAYER else 1
	_hp[idx] = maxi(0, hp)
	_hp_ready[idx] = true
	if idx >= _labels.size():
		return
	if _standby:
		return                     ## 没上电：只记真相，wake() 时再显形
	_kill_label_tw(idx)
	var lb: Label3D = _labels[idx]
	lb.scale = _label_rest_scale[idx] if idx < _label_rest_scale.size() else lb.scale
	lb.text = str(_hp[idx])
	lb.visible = true


## 某一侧血量数字那个 Label3D（黄油要糊到它脸上；挂在它下面 = 天然跟着门板朝向走）。
func hp_label(side: int) -> Label3D:
	var idx := 0 if side == Rules.PLAYER else 1
	if idx >= _labels.size():
		return null
	return _labels[idx]


## 数字先跳「?」再落回真实血量 —— 「这张牌确实动了，但没结果」。
##
## 用在：第 3 局断缆之后嚼口香糖。规则上牌被吃掉、动作也做完了，血却一点没涨；
## 如果数字干脆不动，玩家只会以为牌没用（2D 时代就是这样，一堆人以为卡住了）。
## 所以先把数字换成问号（半角，不会形变），再落回原数 —— 落差本身就是那句话。
##
## 值**立刻**落到 hp_after（真相）：中途被打断（换局 / 代际号变了）也不会留一个错数。
func hp_unknown(side: int, hp_after: int, hold := 0.55) -> void:
	var idx := 0 if side == Rules.PLAYER else 1
	_hp[idx] = maxi(0, hp_after)
	_hp_ready[idx] = true
	if idx >= _labels.size():
		return
	if _standby:
		return                     ## 没上电：记下真值就行，「?」那一跳等上台再说
	_kill_label_tw(idx)
	var lb: Label3D = _labels[idx]
	var rest: Vector3 = _label_rest_scale[idx] if idx < _label_rest_scale.size() else lb.scale
	var lit := bool(_label_turn_on[idx]) if idx < _label_turn_on.size() else true
	lb.visible = true
	lb.scale = rest
	lb.text = unknown_char
	lb.modulate = unknown_color
	if not is_inside_tree():
		lb.text = str(_hp[idx])
		lb.modulate = _turn_label_color(lit)
		return
	var tw := create_tween()
	tw.tween_property(lb, "scale", rest * 1.6, 0.06) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(hold)
	# 落回这一拍要做**两件事**：换回真数 + **把尺寸和颜色收回去**。
	# 以前只有前者 —— 「?」冲大到 1.6× 之后就再没人管它了，数字换回来时带着 1.6× 的
	# 尺寸定在那儿（玩家报的「从『?』变回数字卡在某一帧没更新完毕」就是这个）。
	# 三步同一拍起步，读起来是「举着的问号落下来、落下来的时候已经是真数了」。
	tw.tween_callback(func() -> void: lb.text = str(_hp[idx]))
	tw.parallel().tween_property(lb, "scale", rest, 0.16) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.parallel().tween_property(lb, "modulate", _turn_label_color(lit), 0.16)
	_label_tw[idx] = tw


## 血量**滚**到 to（整数递增）：开局 0 → X 用这个，别让数字"啪"地跳一下。
## 只负责动效与显示，值的真相还是规则层给的。dur <= 0 / 同值 → 直接写。
func roll_hp(side: int, to: int, dur := 0.35) -> void:
	var idx := 0 if side == Rules.PLAYER else 1
	var from := int(_hp[idx])
	var dst := maxi(0, to)
	_hp[idx] = dst
	_hp_ready[idx] = true
	if idx >= _labels.size():
		return
	if _standby:
		return                     ## 没上电：真值已经记下，上台时直接写成 dst
	var lb: Label3D = _labels[idx]
	_kill_label_tw(idx)
	lb.visible = true
	lb.scale = _label_rest_scale[idx] if idx < _label_rest_scale.size() else lb.scale
	if dur <= 0.0 or from == dst or not is_inside_tree():
		lb.text = str(dst)
		return
	lb.text = str(from)
	var tw := create_tween()
	tw.tween_method(
		func(v: float) -> void: lb.text = str(int(round(v))),
		float(from), float(dst), dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_label_tw[idx] = tw


## 把某一侧数字的弹跳 tween 掐掉（同一个数字上不许两条 tween fighting）。
##
## **掐完要把「动效残留」清零**：tween 被杀在半路上，它写到一半的尺寸/颜色不会自己回来
## ——「?」那一跳就会把数字留在 1.6× 的放大态，或者停在问号的红色上。
## 所以这里顺手按「基准尺寸 + 轮到时该有的颜色」复位；谁要改数字，先过这一道就干净了。
func _kill_label_tw(idx: int) -> void:
	if idx < _label_tw.size():
		var old = _label_tw[idx]
		if old is Tween and (old as Tween).is_valid():
			(old as Tween).kill()
		_label_tw[idx] = null
	if idx >= _labels.size():
		return
	var lb: Label3D = _labels[idx]
	lb.scale = _label_rest_scale[idx] if idx < _label_rest_scale.size() else lb.scale
	var lit := bool(_label_turn_on[idx]) if idx < _label_turn_on.size() else true
	lb.modulate = _turn_label_color(lit)


# ---------------------------------------------------------------- 局号（正中间）

## 造正中间那块局号数字。
##
## 位置不写死：取两块血量数字的**中点**（HpPlayer / HpAi 分别在 z = −0.135 / +0.135，
## 中点就是计分机正中间那道空档），朝向、字体、字号、像素比、描边全抄血量数字 ——
## 所以它看起来和那两块是同一台机器上的东西，而不是后贴上去的。
func _make_round_label() -> void:
	if _round_label != null or _labels.is_empty():
		return
	var src: Label3D = _labels[0]
	var basis: Basis = src.transform.basis
	var o: Vector3 = src.transform.origin
	if _labels.size() >= 2:
		o = (src.transform.origin + (_labels[1] as Label3D).transform.origin) * 0.5
	o.y += round_label_lift
	o += basis.z * round_label_forward     # 推到门板前面（朝向 = +Z）
	var lb := Label3D.new()
	lb.name = "RoundLabel"
	lb.transform = Transform3D(basis, o)
	lb.pixel_size = src.pixel_size
	lb.font = src.font
	lb.font_size = src.font_size if round_label_font_size <= 0 else round_label_font_size
	lb.outline_size = src.outline_size
	lb.outline_modulate = src.outline_modulate
	lb.double_sided = src.double_sided
	lb.modulate = round_label_color
	lb.text = _round_text
	lb.visible = true
	add_child(lb)
	_round_rest_scale = lb.scale
	_round_label = lb


## 写局号（"-" = 还没开局；"1" / "2" / "3" = 第几局）。
## pop = 翻页那一下要冲大再落回（2D 那边是"第几局"标签换字，这里是同一个意思）。
## 写完会重新点亮（上次可能已经被 fade_round 收走了）。
func set_round(text: String, pop := false) -> void:
	_round_text = text
	_round_show = true
	if _standby:
		return                     ## 没上电：记下「该显示什么」，wake() 时再亮
	if _round_label == null:
		return
	if _round_tw != null and _round_tw.is_valid():
		_round_tw.kill()
	_round_label.scale = _round_rest_scale
	_round_label.modulate = round_label_color
	_round_label.text = text
	_round_label.visible = true
	if pop:
		pop_round()


## 局号淡出并藏起来 —— 它是「初始化工具」，把两侧血格点亮之后就收走。
## 之后 set_round() 会把它重新点亮（下一局 / 被救回来重打）。
func fade_round(t := -1.0) -> void:
	_round_show = false
	if _standby:
		return
	if _round_label == null:
		return
	if _round_tw != null and _round_tw.is_valid():
		_round_tw.kill()
	var dur := round_fade if t < 0.0 else maxf(t, 0.0)
	if dur <= 0.0 or not is_inside_tree():
		_round_label.visible = false
		_round_label.modulate = round_label_color
		return
	_round_tw = create_tween()
	_round_tw.tween_property(_round_label, "modulate", Color(round_label_color, 0.0), dur)
	_round_tw.tween_callback(func() -> void:
		_round_label.visible = false
		_round_label.modulate = round_label_color)


## 局号现在显示着吗（自检用：初始化做完之后应该是 false）。
func round_visible() -> bool:
	return _round_label != null and _round_label.visible


## 现在写的局号（"-" 表示还没开局）。
func round_text() -> String:
	return _round_text


## 局号"被砸了一下"：冲大 + 闪白，再落回原尺寸（和 pop_hp 同一个路子）。
func pop_round() -> void:
	if _standby or _round_label == null:
		return
	if _round_tw != null and _round_tw.is_valid():
		_round_tw.kill()
	var lb := _round_label
	var base := _round_rest_scale
	var flash := round_label_color.lightened(0.7)
	flash.a = 1.0
	lb.scale = base
	_round_tw = create_tween()
	_round_tw.tween_property(lb, "scale", base * maxf(round_pop, 1.0), 0.06) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_round_tw.parallel().tween_property(lb, "modulate", flash, 0.06)
	_round_tw.tween_property(lb, "scale", base, 0.18) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_round_tw.parallel().tween_property(lb, "modulate", round_label_color, 0.18)


## 数字"被砸了一下"：冲大 + 闪白，再落回原尺寸。
## **只负责动效**，值由 set_hp 写（顺序必须是 set_hp 之后再 pop_hp）。
## 玩家被打中时，这个 pop 挂在「计分板特写」那一拍里 —— 数字是在特写上跳的，不是偷偷改的。
func pop_hp(side: int, amount := 1.8) -> void:
	if _standby:
		return
	var idx := 0 if side == Rules.PLAYER else 1
	if idx >= _labels.size():
		return
	var lb: Label3D = _labels[idx]
	if not lb.visible or _hp[idx] <= 0:
		return
	var base: Vector3 = _label_rest_scale[idx] if idx < _label_rest_scale.size() else lb.scale
	# 先掐上一条、顺便把残留清干净（尺寸/颜色），再从这里起跳 ——
	# 以前是「先算 flash、再掐」，起点可能停在半路的亮色/放大态上。
	_kill_label_tw(idx)
	var rest_mod := lb.modulate
	var flash := rest_mod.lightened(0.7)
	flash.a = 1.0
	lb.scale = base
	var tw := create_tween()
	tw.tween_property(lb, "scale", base * maxf(amount, 1.0), 0.06) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(lb, "modulate", flash, 0.06)
	tw.tween_property(lb, "scale", base, 0.16) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.parallel().tween_property(lb, "modulate", rest_mod, 0.16)
	if idx < _label_tw.size():
		_label_tw[idx] = tw

func hp_of(side: int) -> int:
	return int(_hp[0] if side == Rules.PLAYER else _hp[1])


## 这一侧的数字现在显示着吗（"0" 也要显示 —— 自检用：开局两块门板不许是空的）。
func hp_visible(side: int) -> bool:
	var idx := 0 if side == Rules.PLAYER else 1
	return idx < _labels.size() and _labels[idx].visible

# ---------------------------------------------------------------- 轮到谁

## 亮起那一侧的铃、点亮那一侧的数字：side = Rules.PLAYER / Rules.AI，-1 = 都不亮。
## 只做"亮一点"，不写字、不闪 —— 谁先手仍然由 2D 的规则决定。
##
## **亮度是过渡的**（turn_fade）：以前直接把 energy 从 2.4 拍到 0.25，那一帧就是
## "灯啪一下没了"。现在两边一起渐变，"换手"读得出来，不像在关灯。
func set_turn(side: int, t := -1.0) -> void:
	_turn = side
	var dur := turn_fade if t < 0.0 else maxf(t, 0.0)
	var on_emis := Color(1.0, 0.82, 0.45)
	var off_emis := Color(0.55, 0.45, 0.25)
	var on_albedo := Color(0.72, 0.58, 0.28)
	var off_albedo := Color(0.32, 0.26, 0.14)
	_tr_e0.clear()
	_tr_e1.clear()
	_tr_c0.clear()
	_tr_c1.clear()
	_tr_a0.clear()
	_tr_a1.clear()
	for k in _bell_mats.size():
		var on := (k == 0 and side == Rules.PLAYER) or (k == 1 and side == Rules.AI)
		var mat: StandardMaterial3D = _bell_mats[k]
		_tr_e0.append(float(mat.emission_energy_multiplier))
		_tr_e1.append(energy_bell_on if on else energy_bell_off)
		_tr_c0.append(mat.emission)
		_tr_c1.append(on_emis if on else off_emis)
		_tr_a0.append(mat.albedo_color)
		_tr_a1.append(on_albedo if on else off_albedo)
	_tr_m0.clear()
	_tr_m1.clear()
	for k in _labels.size():
		var lit := (k == 0 and side == Rules.PLAYER) or (k == 1 and side == Rules.AI)
		_label_turn_on[k] = lit
		_tr_m0.append(_labels[k].modulate)
		_tr_m1.append(_turn_label_color(lit))
	if _turn_tw != null and _turn_tw.is_valid():
		_turn_tw.kill()
	if dur <= 0.0 or not is_inside_tree():
		_apply_turn(1.0)
		return
	_turn_tw = create_tween()
	_turn_tw.tween_method(_apply_turn, 0.0, 1.0, dur) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## 一侧数字该有的颜色（轮到时亮白，不轮到时压灰）。
func _turn_label_color(lit: bool) -> Color:
	return Color(1, 1, 1) if lit else Color(0.62, 0.62, 0.66)


## 亮度过渡的第 w 帧（0 = 起点，1 = 终点）。起点/终点由 set_turn 存进 _tr_* 里。
func _apply_turn(w: float) -> void:
	for k in _bell_mats.size():
		if k >= _tr_e0.size():
			break
		var mat: StandardMaterial3D = _bell_mats[k]
		var c0: Color = _tr_c0[k]
		var c1: Color = _tr_c1[k]
		var a0: Color = _tr_a0[k]
		var a1: Color = _tr_a1[k]
		mat.emission_energy_multiplier = lerpf(float(_tr_e0[k]), float(_tr_e1[k]), w)
		mat.emission = c0.lerp(c1, w)
		mat.albedo_color = a0.lerp(a1, w)
	for k in _labels.size():
		if k >= _tr_m0.size():
			break
		var m0: Color = _tr_m0[k]
		var m1: Color = _tr_m1[k]
		_labels[k].modulate = m0.lerp(m1, w)


## 铃被敲一下：**只放缩，一帧都不转**。
## 以前是绕 Z 轴 ±6°（节点原点在铃身上 = 原地拧一下），那个读法太丑，整个删掉。
## 现在：横向胖、纵向扁 → 反向轻轻回弹 → 落回基准。看得出"被敲了"，没有转动的怪味。
func bell_pulse(side: int) -> void:
	var idx := 0 if side == Rules.PLAYER else 1
	if idx >= _bells.size() or idx >= _bell_rest_scale.size():
		return
	var b: Node3D = _bells[idx]
	var base: Vector3 = _bell_rest_scale[idx]
	if idx < _pulse_tw.size():
		var old = _pulse_tw[idx]
		if old is Tween and (old as Tween).is_valid():
			(old as Tween).kill()
	b.scale = base
	Sfx.play(&"bell", 12.0)          # 换手：敲一下那一侧的铃（bell.wav 本身就是两声「叮咚」）
	# +12dB 是硬编码的：文件峰值只有 -15.8dB（html 里铃只是装饰，这里是唯一的
	# 「轮到谁」听觉信号）。这行**以前一直是静音的** —— 工程里根本没有 bell.ogg。
	var squash := Vector3(base.x * pulse_xz, base.y * pulse_y, base.z * pulse_xz)
	var over := Vector3(
		base.x * (1.0 - (pulse_xz - 1.0) * 0.25),
		base.y * (1.0 + (1.0 - pulse_y) * 0.25),
		base.z * (1.0 - (pulse_xz - 1.0) * 0.25))
	var tw := create_tween()
	tw.tween_property(b, "scale", squash, maxf(pulse_t * 0.30, 0.03)) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(b, "scale", over, maxf(pulse_t * 0.35, 0.03)) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(b, "scale", base, maxf(pulse_t * 0.35, 0.03)) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if idx < _pulse_tw.size():
		_pulse_tw[idx] = tw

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
