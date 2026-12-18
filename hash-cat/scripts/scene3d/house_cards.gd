extends Node3D
## 桌面上的道具卡：中间散一手牌 → 你一张张抬起来放进自己的格子；猫那几张从中间飞进它自己那排。
##
## 三层分工（谁都不越界）：
##   HouseSlots  = 槽位 / 牌堆坐标（tools/dump_slots.gd 从场景 dump 出来的唯一真相）
##   HouseItems  = 某种道具长什么样（现在 7 个临时色块，以后换模型）
##   本文件      = 只做搬运和点选，不认识规则、不认识血量、不认识回合
##
## ⚠️ 重要：玩家不是在「挑」道具。牌是规则层（Loader.refill）先抽好的，
##   Battle.items[PLAYER] 里就是那几张；抬起 → 放进格子只是把它们搬到自己桌上，
##   改变不了抽到什么。所以这一步是摆放动作，不是选择，不算作弊。
##
## 交互（鼠标左键，零文字）：
##   点中间那堆里的牌   → 抬起（微微朝你倾），同时你名下第一个空格的候选位亮起来
##   再点自己的空格     → 飞进去（空格都收，顺序你自己定）
##   点猫那一排的牌     → 猫生气（cat_annoyed，只是表情信号，不动牌、不改规则）
##   点空白处           → 收摊：剩下的牌自动按最左空位入格
##
## 隐藏那 16 个标记方块是**运行时**做的，永不写回 Cards3D.tscn：
## 你在编辑器里照样能看见、能继续拖，游戏里它们一个都不出现。
## 中间那排 Pile_00… 占位模板同样在运行时藏掉（它们是发牌位置的「母版」，
## 位置早就烘进 HouseSlots 常量，运行时没人读 —— 露出来就是桌上一排白卡）。
##
## 用法（driver 那边）—— **只有这一个入口**：
##     cards_view.sync_hand(0, battle.items[Rules.PLAYER], &"fan")    # 你发牌：散在中间
##     cards_view.sync_hand(1, battle.items[Rules.AI],     &"deal")   # 猫发牌：飞进它那排
##     cards_view.sync_hand(0, battle.items[Rules.PLAYER], &"hold")   # 你用掉一张：只收那一张
##     cards_view.sync_hand(1, battle.items[Rules.AI],     &"hold")   # 猫用掉一张：同一份代码
##     await cards_view.placement_done                                 # 你放完 → 交回行动权
##
## ⚠️ 规矩：**流程里只准调 sync_hand**。set_hand / fly_to_row / spread / consume 只留给
##   测试和手工调试；直接调它们 = 绕过 diff，就会重演「牌用了不消失 / 一闪一闪 / 双份」那套。
##   桌上有什么永远等于 Battle.items[side] —— 3D 层不「发」牌，只「投影」。

const HouseSlots := preload("res://scripts/scene3d/house_slots.gd")
const HouseItems := preload("res://scripts/scene3d/house_items.gd")
const HouseSlotYaw := preload("res://scripts/scene3d/house_slot_yaw.gd")

const SIDE_PLAYER := 0
const SIDE_AI := 1
const PER_SIDE := 8

## 七件道具全名（`-- --debug-items` 用：一次把全部散在桌上，换模型时一眼看完）。
const ALL_ITEMS := ["tissue", "gum", "butter", "gloves", "red_cross", "sausage", "headphones"]

## 中间那堆抬起来的牌：pick() 抬起 / place() 入格 / 点空白收摊。
signal card_picked(index: int)
signal card_placed(slot: int, id: String)
## 点了桌上**已经摆好**的自己那张牌 = 要用它（真用不用由上层问规则；这里只报坐标）。
signal card_clicked(slot: int, id: String)
signal placement_done
## 点了猫那一排的牌（它该生气了 —— 动效交给上层）。
signal cat_annoyed(slot: int)
signal slot_hovered(slot: int)

@export_group("接线")
## Cards3D 的实例（HOUSE3D/Cards）。
@export var cards: NodePath = ^"../Cards"
## 藏掉那 16 个标记方块（它们只是给你拖位置用的）。
@export var hide_markers := true
## 收不收鼠标。上层在「不是发牌阶段」时把它关掉，免得误触。
@export var interactive := true
## 进场控制器（HouseEntry）：它还没演完之前，点牌一律不理 —— 免得「点一下进门」顺手抓走一张牌。
@export var entry: NodePath = ^"../Entry"

@export_group("卡")
## 卡相对标记方块的缩放：1 = 和标记块一样大。
@export_range(0.2, 3.0, 0.01) var card_scale := 1.0
## 抬离桌面多少米（防和桌布打架）。
##
## ⚠️ 它同时是**悬停发光框**的高度（_slot_xf），所以不许改成负数：
##   框沉进桌面就看不见了。要让道具贴地请用 sink。
@export_range(0.0, 0.02, 0.001) var lift := 0.002

## 落位时让道具**沉进桌面**多少米。0 = 和原来一样悬在 lift 高度上。
##
## 为什么需要它：lift 是从「标记方块原点 = 桌面」量起的
## （HouseSlots 全部 16 格 + PILE_CENTER 都是 y 0.7510），而 7 个 glb 的原点
## 又都严格落在底面（实测 AABB min.y = 0），所以道具底面正好悬在桌面上方 2 mm。
## 这点缝本来该由 SSAO 的接触暗部吃掉 —— 但 Compatibility 渲染器**不支持 SSAO**
## （HOUSE3D.tscn 里的 ssao_enabled = true 是死设置），桌面和道具之间于是只剩
## 方向阴影，2 mm 就成了一条亮带：看着像悬浮，光在底部「缺了个口」。
## 沉进几何体比补 SSAO 便宜：相交的边界本身就是那条「接触线」。
##
## 1.5 mm 的依据：薄件（火腿肠高 0.019、大红叉圆盘 0.0062）不会缺边，
## 厚件（纸巾 0.128）只切掉 1%，任何机位都看不出来。往深调别超过 0.004。
##
## ⚠️ 只给**牌**用（_card_xf / fan_transforms）。_slot_xf() 一行都不许加，
##    原因见上面 lift 的注释。
@export_range(0.0, 0.012, 0.0005) var sink := 0.0035

@export_group("中间散牌（你自己的手牌）")
## 相邻两张的间距 = 卡宽 × 这个倍数。1.6 = 紧凑一手牌；嫌散调小、嫌挤调大。
@export_range(1.1, 4.0, 0.05) var pile_gap := 1.6
## 纵向随机幅度：取样自你手摆的 Pile 的 z 散布，0 = 排成一条死线。
@export_range(0.0, 1.0, 0.05) var pile_wobble := 0.5
## 选中时抬多高（米）。
@export_range(0.0, 0.08, 0.001) var pick_lift := 0.03
## 选中时朝你倾多少度（0 = 平放不动，看不清牌面）。
@export_range(0.0, 60.0, 1.0) var pick_tilt := 18.0
## 抬起 / 放下用多久（秒）。
@export_range(0.0, 0.5, 0.01) var pick_time := 0.12
## 入格 / 飞走用多久（秒）。
@export_range(0.0, 0.8, 0.01) var fly_time := 0.28
## 用掉的牌从桌上收走用多久（秒）。
@export_range(0.0, 0.6, 0.01) var consume_time := 0.18

## 使用态：原地停多久再收走（秒）。**所有牌都走这一拍** ——
## 只有黄油另有专属的「抹开」脸，其余六张用通用的「冲大一下」。
## 0 = 不停，直接缩没（以前是这样，于是牌"啪"一下就没了）。
@export_range(0.0, 2.0, 0.05) var used_hold := 0.7
## 使用态：冲大到几倍（1.0 = 不放大，只停一下再收走）。
@export_range(1.0, 2.5, 0.05) var used_scale := 1.45
## 使用态：冲大用多久（秒）。
@export_range(0.02, 0.6, 0.01) var used_in := 0.12
## 使用态：顺手再绕竖轴拧多少度（0 = 不转）。
##
## 为什么要有这一下：耳机 / 大红叉的 glb 导入时就是**平躺着**的，槽位里再加偏转角
## 也只是「摆歪」，读不出「被摆弄过」。用掉的那一瞬绕 Y 拧一下，才看得出它动过。
## 只转 Y —— 立着的东西还是立着，不会翻倒。和冲大 / 上抬是同一条 tween 的并行分支，
## 三个属性（scale / position / rotation）各写各的，互不覆盖。
@export_range(0.0, 90.0, 1.0) var used_turn := 18.0
## 一次发好几张时，每张之间隔多久（秒）。
@export_range(0.0, 0.4, 0.01) var deal_step := 0.07

@export_group("多出来的牌（道具格已满，抽到也留不住的那几张）")
## 在桌上停多久再收走（秒）。这中间鼠标指上去镜头会推近一点点（present_item_peek）。
@export_range(0.0, 8.0, 0.1) var overflow_hold := 2.2
## 比手牌再往你这边（+z）推多少米 —— 一眼看出「它不在你那排格子里」。
@export var overflow_forward := 0.06

@export_group("验色（跑流程前先看色块落点用）")
## 打开 = 开局先发一手假牌（下面两个数组），和真对局无关。
@export var debug_deal := false
## 打开 = 假牌直接散在中间，可以立刻 F6 试「抬起 / 入格 / 点猫的牌」的手感。
@export var debug_spread := false
@export var debug_player: Array[String] = ["tissue", "gum", "butter"]
@export var debug_ai: Array[String] = ["red_cross", "sausage"]

var _cards: Node3D = null
var _entry: Node = null                           ## 进场控制器（还没演完之前不吃点击）
var _markers: Array[MeshInstance3D] = []          ## 16 个标记方块（下标 = side * 8 + i）
var _pile_templates: Array[MeshInstance3D] = []   ## 中间那排 Pile_00… 模板方块（纯占位，运行时只用来对照位置）
var _slots: Array = [[], []]                      ## 每侧 8 格：已是 Node3D 或 null
var _fan: Array = []                              ## 中间散着的牌：[{id, node, home}]
var _held := -1                                   ## 正在抬着的那张（_fan 下标），-1 = 没抬
var _glow: MeshInstance3D = null                  ## 空格候选位的高亮块
var _glow_slot := -1
var _done_sent := false
## 「被用掉的那张牌还在桌上演」的计数（使用态 + 缩没，见 _consume_node）。
##
## 为什么要有它：镜头**不能**在牌还在冲大的时候就转头去看计分机 —— 那不是
## 「它被用掉了」，那是「它闪了一下就没了」。HouseGame 每次用牌之后都会
## `await _cards.await_used_idle()` 再换镜头（见 争议.md 十七）。
var _used_playing := 0
## 还在**飞进来**的牌的条数（`_spawn_in_slot` / `_fan_add` 的入场 tween，见 arriving_busy）。
##
## 为什么要有它：入场 tween 以前是发出去就没人管（不返回、不登记）——
## 补来的牌还在半空，猫的下一拍已经拿 `card_at()` 的 `global_position` 当目标去够它
## （那个位置还是「玩家桌子中间那堆」的起点），紧接着用牌又在同一条节点上再开
## 使用态 tween 抢 transform / scale —— 读起来就是「补道具和使用道具黏在一块儿」。
## HouseGame 每次 `_sync_hands(false)` 之后都得等它归零才准让下一拍动（见 争议.md 十七）。
var _arriving := 0
## 每张牌**当前那条搬运 tween**：instance_id → {tw, arriving, node}。
## 后发的直接顶掉先发的：牌在半空被点走 / 被用掉时，不能两条 tween 抢同一个 transform。
var _motion_tw: Dictionary = {}
## 多出来、留不住的牌（道具格已满）：只活在这一条数组里，骗不进 _slots / _fan，
## 所以 pending_count / hand_count / place / _wait_placed 一律看不见它们。
var _overflow: Array = []


func _ready() -> void:
	_cards = get_node_or_null(cards) as Node3D
	if _cards == null:
		push_warning("[cards] 找不到 Cards 节点：%s" % str(cards))
		return
	_scan_markers()
	_scan_pile_templates()
	_entry = get_node_or_null(entry)
	if hide_markers:
		for m in _markers:
			m.visible = false
		for p in _pile_templates:
			p.visible = false
	for side in 2:
		_slots[side] = []
		for _i in PER_SIDE:
			_slots[side].append(null)
	set_process(false)
	print("[cards] 可见牌=%d 可见标记=%d 隐藏模板=%d" % [
		visible_card_count(), visible_marker_count(), _pile_templates.size(),
	])
	var want_all := _has_arg("--debug-items")
	var want_spread := debug_spread or _has_arg("--debug-spread") or want_all
	if want_spread or debug_deal:
		# 调试也不许抢跑：等进门演完再摆牌 —— 门口那张桌上必须是空的。
		await _wait_entry()
		if not is_inside_tree() or _cards == null:
			return
		if want_spread:
			var n := spread(ALL_ITEMS if want_all else debug_player)
			fly_to_row(SIDE_AI, debug_ai)
			print("[cards] 散牌：中间 %d 张（可点），猫 %d 张飞入，标记块已隐藏 = %s" % [
				n, debug_ai.size(), str(markers_hidden()),
			])
		else:
			set_hand(SIDE_PLAYER, debug_player)
			set_hand(SIDE_AI, debug_ai)
			print("[cards] 验色：玩家 %d 张 / 猫 %d 张，标记块已隐藏 = %s" % [
				hand_count(SIDE_PLAYER), hand_count(SIDE_AI), str(markers_hidden()),
			])


## 扫一遍两侧的 Slot_00..07：记下节点（要拿它的 mesh 尺寸）并藏起来。
func _scan_markers() -> void:
	_markers.clear()
	for side in 2:
		var group := _group(side)
		for i in PER_SIDE:
			var m := group.get_node_or_null("Slot_%02d" % i) as MeshInstance3D
			_markers.append(m)


## 中间那排 Pile_00… 是**纯占位模板**：发牌位置早就烘进 HouseSlots.PILE_CENTER /
## PILE_YAW_DEG / PILE_SPREAD_Z 了，运行时没有任何脚本读这些节点。露在桌上就是
## 「一排白卡」，所以和标记方块一起藏掉。**不删** —— tools/dump_slots.gd 还要读它们
## 来重新生成 HouseSlots，删了就报「中间散牌一个都没读到」。
func _scan_pile_templates() -> void:
	_pile_templates.clear()
	if _cards == null:
		return
	var group := _cards.get_node_or_null("Pile") as Node3D
	if group == null:
		return
	var i := 0
	while true:
		var mi := group.get_node_or_null("Pile_%02d" % i) as MeshInstance3D
		if mi == null:
			break
		_pile_templates.append(mi)
		i += 1


func _group(side: int) -> Node3D:
	if _cards == null:
		return null
	return _cards.get_node_or_null("PlayerSlots" if side == SIDE_PLAYER else "AiSlots") as Node3D


## 标记方块的尺寸（= 真卡该有多大）；读不到就给个默认。
func _marker_size(side: int, i: int) -> Vector3:
	var idx := side * PER_SIDE + i
	if idx < _markers.size():
		var m: MeshInstance3D = _markers[idx]
		if m != null and m.mesh is BoxMesh:
			return (m.mesh as BoxMesh).size
	return Vector3(0.12, 0.002, 0.16)


# ---------------------------------------------------------------- 直接摆牌（自检 / 老接口）

## 直接把某一侧摆满（不动中间那堆）。真流程走 spread() / fly_to_row()。
func set_hand(side: int, ids: Array) -> void:
	clear_hand(side)
	var n := mini(ids.size(), PER_SIDE)
	for i in n:
		_make_card(side, i, str(ids[i]))


## 收走某一侧摆着的卡。
func clear_hand(side: int) -> void:
	for i in PER_SIDE:
		var node: Node3D = _slots[side][i]
		if node != null and is_instance_valid(node):
			_kill_motion(node)
			node.queue_free()
		_slots[side][i] = null


## 两侧一起收（换局 / 重开时调），中间那堆也收。
func clear_all() -> void:
	clear_hand(SIDE_PLAYER)
	clear_hand(SIDE_AI)
	clear_fan()
	_clear_overflow_now()
	# 换局：还在飞的搬运 tween 也一起停掉（节点马上 queue_free，被顶掉的 tween
	# 不会发 finished —— 留着 _arriving 就会永远不归零，_wait_cards_settled 卡死）。
	for e in _motion_tw.values():
		var tw = e.get("tw")
		if tw != null and (tw as Tween).is_valid():
			(tw as Tween).kill()
	_motion_tw.clear()
	_arriving = 0
	# 换局：上一局还挂在 tween 上的「使用态」和「多出来的牌」一起清零。
	# 节点已经被 queue_free，它们的 tween 不会再发 finished —— 计数留着就会永远不归零。
	_used_playing = 0
	_done_sent = false


## 在某一侧第 i 格造一张卡（不碰 _fan）。
func _make_card(side: int, i: int, id: String) -> Node3D:
	if _cards == null or i < 0 or i >= PER_SIDE:
		return null
	var node := HouseItems.make_visual(id, _marker_size(side, i) * card_scale)
	if node == null:
		return null
	node.transform = _fit(node, _to_local(_card_xf(side, i, id)))
	node.name = "Card_%s_%02d_%s" % ["P" if side == SIDE_PLAYER else "A", i, id]
	_cards.add_child(node)
	_slots[side][i] = node
	return node


## 某一侧第 i 格的世界变换（位置 + 朝向）。
##
## 朝向 = HouseSlots.CARD_YAW_DEG（牌面本身的基准角）+ HouseSlotYaw 给的「随手摆」角度。
## **按格子给、不按牌给**：悬停发光框（_update_glow）拿的是空格子、没有 id 可算，
## 只有按格子才能让框和牌永远同一个朝向，不会错开（详见 house_slot_yaw.gd）。
func _slot_xf(side: int, i: int) -> Transform3D:
	var pts: Array = HouseSlots.NEAR if side == SIDE_PLAYER else HouseSlots.FAR
	if i < 0 or i >= pts.size():
		return Transform3D.IDENTITY
	var p: Vector3 = pts[i] + Vector3(0.0, lift, 0.0)
	var yaw: float = HouseSlots.CARD_YAW_DEG
	yaw += HouseSlotYaw.yaw_of(i) if side == SIDE_PLAYER else HouseSlotYaw.yaw_of_far(i)
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), p)


## 某一侧第 i 格**放上某件 id 的道具**时的世界变换 —— 造牌 / 飞进格子都走它。
##
## 和 `_slot_xf()` 只差一件事：随手角先夹进这件东西自己的上限（HouseSlotYaw.YAW_CAP_DEG）。
## 长件（大红叉 0.131×0.267、耳机、手套）按 ±14° 摆会压到邻格上，所以它们几乎摆正；
## 小件（纸巾 / 口香糖 / 黄油 / 火腿肠）照旧随手摆 —— 「死板」那件事还是靠它们解决的。
##
## 为什么不让 `_slot_xf()` 自己带 id：它还被悬停发光框用（那一格是空的，没有 id 可算）。
func _card_xf(side: int, i: int, id: String) -> Transform3D:
	var pts: Array = HouseSlots.NEAR if side == SIDE_PLAYER else HouseSlots.FAR
	if i < 0 or i >= pts.size():
		return Transform3D.IDENTITY
	var p: Vector3 = pts[i] + Vector3(0.0, lift - sink, 0.0)
	var yaw: float = HouseSlots.CARD_YAW_DEG
	yaw += HouseSlotYaw.yaw_for(id, i, side == SIDE_AI)
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), p)


# ---------------------------------------------------------------- 中间散牌（你自己的手牌）

## 把你自己那几张散在桌子中间：位置收敛成一手牌，偏转角取样自你手摆的 Pile。
## ids 原样来自 Battle.items[PLAYER] —— 这里只搬不选，改变不了抽到什么。
## 返回真正散出来几张；0 张时直接算「不用等玩家」。
func spread(ids: Array) -> int:
	clear_fan()
	_done_sent = false
	# 只散「桌上还放得下」的张数：已经摆着的 + 中间那堆 ≤ 8 格。
	# 不夹的话，满格时中间会多出摆不进去的牌 —— pending_count() 永远降不到 0，
	# _wait_placed 就把这一局卡死（见 争议.md 十七）。
	var n := mini(ids.size(), maxi(PER_SIDE - hand_count(SIDE_PLAYER), 0))
	if n <= 0:
		_done_sent = true
		return 0
	# 先造出来、量出每件真实占地，再排位置：模型化以后宽窄不一，
	# 还按标记块那一套固定间距排，不是挤成一坨就是散得像没人要。
	var made: Array[Node3D] = []
	var widest := _card_size().x
	for i in n:
		var node := HouseItems.make_visual(str(ids[i]), _card_size() * card_scale)
		made.append(node)
		if node != null:
			widest = maxf(widest, HouseItems.footprint_of(node).x)
	var xfs := fan_transforms(n, widest)
	for i in n:
		var node: Node3D = made[i]
		if node == null:
			continue
		var id := str(ids[i])
		node.transform = _fit(node, _to_local(xfs[i]))
		node.name = "Fan_%02d_%s" % [i, id]
		_cards.add_child(node)
		_fan.append({"id": id, "node": node, "home": xfs[i]})
	if _fan.is_empty():
		_done_sent = true
	return _fan.size()

## 一手牌的位置：以 Pile 中点为心、按 pile_gap 收紧（「拉紧凑」就调这一个数）；
## z 的摇晃和每张的偏转角取样自你在场景里摆的 Pile，保住手摆的随意感。
func fan_transforms(n: int, widest := -1.0) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	if n <= 0:
		return out
	var center: Vector3 = HouseSlots.PILE_CENTER
	var step := (widest if widest > 0.0 else _card_size().x) * pile_gap
	var yaws: Array = HouseSlots.PILE_YAW_DEG
	var zs: Array = HouseSlots.PILE_SPREAD_Z
	for i in n:
		var t := 0.0 if n <= 1 else float(i) / float(n - 1)
		var x := center.x + (float(i) - float(n - 1) * 0.5) * step
		var yaw := _sample(yaws, t)
		var z := center.z + _sample(zs, t) * pile_wobble
		out.append(Transform3D(
			Basis(Vector3.UP, deg_to_rad(yaw)),
			Vector3(x, center.y + lift - sink, z)))
	return out


## 按 0~1 的比例从模板数组里取样（下标对齐，不做插值：偏转角插值没意义）。
func _sample(arr: Array, t: float) -> float:
	if arr.is_empty():
		return 0.0
	var idx := clampi(int(round(t * float(arr.size() - 1))), 0, arr.size() - 1)
	return float(arr[idx])


## 收走中间那堆（抬着的那张也算）。
func clear_fan() -> void:
	for e in _fan:
		var node: Node3D = e.node
		if node != null and is_instance_valid(node):
			_kill_motion(node)
			node.queue_free()
	_fan.clear()
	_held = -1
	_clear_glow()
	set_process(false)


## 往中间那堆**补一张**（局内换弹新发的手牌）。
##
## 整堆重排一次（不是只把新的塞到最右边）：间距按张数重新算，读起来才是
## 「这一手牌多了一张」。已经在那儿的牌只是被挤开一点点，不会跳走。
func _fan_add(id: String) -> void:
	if _cards == null:
		return
	var node := HouseItems.make_visual(id, _card_size() * card_scale)
	_fan.append({"id": id, "node": node, "home": _fan_spot()})
	_done_sent = false                 ## 又多了要搬的牌 → placement_done 得再发一次
	var widest := _card_size().x
	for e in _fan:
		var n: Node3D = e.get("node")
		if n != null:
			widest = maxf(widest, HouseItems.footprint_of(n).x)
	var xfs := fan_transforms(_fan.size(), widest)
	for i in _fan.size():
		var e: Dictionary = _fan[i]
		var n: Node3D = e.get("node")
		if n == null:
			continue
		if not n.is_inside_tree():
			n.transform = _fit(n, _to_local(xfs[i]))
			n.name = "Fan_%02d_%s" % [i, str(e.id)]
			_cards.add_child(n)
		e["home"] = xfs[i]
		# arriving = true：这也是一条「飞进来」的入场 tween（玩家换弹补来的手牌），
		# 和猫那排的补牌一起算进 arriving_busy()。
		_tween_to(n, _to_local(xfs[i]), fly_time, deal_step * float(i), true)


## 猫那几张：从中间飞进它自己那一排（公开信息 —— 玩家看得见它拿到什么）。
func fly_to_row(side: int, ids: Array) -> void:
	clear_hand(side)
	var n := mini(ids.size(), PER_SIDE)
	if n <= 0:
		return
	var from := fan_transforms(n)
	for i in n:
		var id := str(ids[i])
		var node := HouseItems.make_visual(id, _marker_size(side, i) * card_scale)
		if node == null:
			continue
		node.transform = _fit(node, _to_local(from[i]))
		node.name = "Card_%s_%02d_%s" % ["P" if side == SIDE_PLAYER else "A", i, id]
		_cards.add_child(node)
		_slots[side][i] = node
		_tween_to(node, _to_local(_card_xf(side, i, id)), fly_time, deal_step * float(i))


# ---------------------------------------------------------------- 多出来、留不住的牌

## 道具格满了：规则层抽到这几张、又留不住（Loader.draw_items → discarded_ids）。
##
## 摆到桌子中间偏右、比手牌更靠你一点 → 停 overflow_hold 秒（鼠标指上去
## HouseGame 让镜头推近一点点，见 present_item_peek）→ **缩没**。
##
## ⚠️ 它们只活在 `_overflow` 里：不进 `_slots`、也不 join `_fan`。
## 这就是「同步杀掉、别污染道具计算」的实现方式 —— pending_count()（= _wait_placed
## 的放行条件）、hand_count()、place() 全都看不见它们；只有 item_under() 认它们，
## 好让底部那行名字 + 推近那一下说得出来「这是哪一张」。
func show_overflow(ids: Array, hold := -1.0) -> void:
	_clear_overflow_now()
	var n := mini(ids.size(), PER_SIDE)
	if n <= 0 or _cards == null:
		return
	var widest := _card_size().x
	var made: Array = []
	for i in n:
		var v := HouseItems.make_visual(str(ids[i]), _card_size() * card_scale)
		made.append(v)
		if v != null:
			widest = maxf(widest, HouseItems.footprint_of(v).x)
	var xfs := fan_transforms(n, widest)
	var off := Vector3(_card_size().x * (float(n) * 0.5 + 1.0), 0.0, overflow_forward)
	for i in n:
		var node: Node3D = made[i]
		if node == null:
			continue
		var id := str(ids[i])
		var home: Transform3D = xfs[i]
		home.origin += off
		node.transform = _fit(node, _to_local(home))
		node.name = "Over_%02d_%s" % [i, id]
		_cards.add_child(node)
		_overflow.append({"id": id, "node": node, "home": home})
	print("[cards] 道具格已满：%d 张留不住（%s）" % [
		_overflow.size(), "、".join(PackedStringArray(ids.slice(0, n))),
	])
	# 停一会儿让玩家看清（指上去还能推近看），然后收走。
	# 他提前动手摆牌（抬起一张）就让路 —— 别把「我在摆牌」卡在别人的演出后面。
	var left := overflow_hold if hold < 0.0 else hold
	while left > 0.0 and is_inside_tree() and not _overflow.is_empty():
		if _held >= 0:
			break
		await get_tree().process_frame
		left -= get_process_delta_time()
	_dismiss_overflow()


## 多出来的牌现在还有几张（调试 / 自检 / 抓图用）。
func overflow_count() -> int:
	return _overflow.size()


## 屏幕上这一点指着哪一张多出来的牌（-1 = 没有）。
func overflow_under(screen: Vector2) -> int:
	for i in range(_overflow.size() - 1, -1, -1):
		if _hit_node(_overflow[i].node as Node3D, screen):
			return i
	return -1


## 多出来的牌还在桌上吗（HouseGame 靠轮询这个状态等这一拍演完 ——
## 和 _wait_placed 同一个路子：查状态、不信一次性信号）。
func overflow_busy() -> bool:
	return not _overflow.is_empty()


## 收走多出来的那几张：走「缩没」（和桌上所有收牌同一个动作语言）。
func _dismiss_overflow() -> void:
	for e in _overflow:
		var node: Node3D = e.get("node")
		if node != null and is_instance_valid(node):
			_shrink_out(node, false)       ## used = false：这不算「使用态还在演」
	_overflow.clear()


## 立刻抹掉多出来的牌（换局 / 清场：不演动画，直接消失）。
func _clear_overflow_now() -> void:
	for e in _overflow:
		var node: Node3D = e.get("node")
		if node != null and is_instance_valid(node):
			_kill_motion(node)
			node.queue_free()
	_overflow.clear()


# ---------------------------------------------------------------- 唯一入口：投影

## 把某一侧「桌上」同步成 ids —— **3D 层唯一允许改「桌上有什么」的入口**。
## 发牌 / 用掉 / 换弹全走它；流程里**别**再直接 set_hand / fly_to_row / queue_free。
##
## layout 只决定「新牌从哪出现」，不影响 diff 逻辑：
##   &"fan"  ：玩家发牌 —— 散到桌子中间，你还得一张张搬进自己的格子
##   &"deal" ：整批铺进该侧卡位（从中间飞入）—— 猫发牌 / 谁换弹
##   &"hold" ：不动位置：多收少补，原地无动画 —— 用牌之后
##   &"quiet"：不动位置，而且**收牌不演「使用态」** —— 给那两件"演出里还会再出现一次
##             同一个物体"的道具（耳机 / 黄油）：桌上那张冲大 1.45× 的同时，镜头前
##             或计分板上又出现一只一片，玩家看到的是"同一个东西一小一大"（原话）。
##             它们的使用由演出层单独说（耳机贴脸 / 黄油糊分数），桌上这张安静退场。
##   &"refill"：**局内换弹**：已经摆好的牌原地不动，只把「新拿到的」补上来 ——
##             你这边散到桌子中间（还得你自己搬），猫那侧飞进它那排的空位。
##             以前换弹走 &"deal"/&"fan"，等于把你已经摆好的牌全抓回中间重摆一遍，
##             读起来就是「用过的东西又冒出来了」（见 争议.md 十七）。
func sync_hand(side: int, ids: Array, layout: StringName = &"hold", eaten_slot := -1) -> void:
	if _cards == null:
		return
	if layout == &"fan":
		spread(ids)
		return
	if layout == &"deal":
		fly_to_row(side, ids)
		return
	if layout == &"refill":
		_sync_diff(side, ids, false, side == SIDE_PLAYER, eaten_slot)
		return
	_sync_diff(side, ids, layout == &"quiet", false, eaten_slot)


## diff：把现有（fan + slots）收/补到 ids。
##   quiet  = true → 收走不演使用态（见 sync_hand 的说明）。
##   to_fan = true → 补上来的**散到桌子中间**（换弹后的新手牌：你自己搬进格子）；
##                   false → 直接进第一个空位（猫那排 / 原地补）。
func _sync_diff(side: int, ids: Array, quiet := false, to_fan := false, eaten_slot := -1) -> void:
	var want := _counts(ids)
	# 0) **先收「实际被点的那一格」** —— 同 id 多张时，只有这样才能保证「点哪张消失哪张」。
	#    规则层 Battle.items.erase(id) 删的是**数组第一个**，而下面第 2 步按计数抵到的是
	#    同 id 里**最靠右**那张（见 slot_of 的说明）—— 两边语义本来不一致。
	#    玩家把两张纸巾摆成 [纸巾, 口香糖, 纸巾] 再点左边那张：不收这一格的话，
	#    消失的会是右边那张，左边纹丝不动（点左、右消失，真穿帮）。
	#    猫侧同理：house_game 用 slot_of() 拿到的就是它要走过去的那一格，两边传同一个数。
	#    want 不用在这里扣 —— 传进来的 ids 已经不含被吃掉的那一张了。
	if eaten_slot >= 0 and eaten_slot < PER_SIDE:
		_consume_node(side, eaten_slot, quiet)
	# 1) 收走多出来的。fan 只属于玩家（还没搬上桌的那几张）。
	if side == SIDE_PLAYER:
		var i := _fan.size() - 1
		while i >= 0:
			var id := str(_fan[i].get("id", ""))
			var left := int(want.get(id, 0))
			if left > 0:
				want[id] = left - 1
			else:
				var node = _fan[i].get("node")
				_fan.remove_at(i)
				if _held == i:
					_held = -1
				elif _held > i:
					_held -= 1
				_release(node)
			i -= 1
	# 2) 收走卡位里多出来的（走使用态动画 —— 和玩家点牌是同一条路）
	for i in PER_SIDE:
		if i == eaten_slot:
			continue           # 第 0 步已经收过这一格了
		var id := _slot_id(side, i)
		if id.is_empty():
			continue
		var left := int(want.get(id, 0))
		if left > 0:
			want[id] = left - 1
		else:
			_consume_node(side, i, quiet)
	# 3) 补上缺的。**按 ids 的数组顺序**补 —— want 是计数字典，keys() 的顺序不是
	#    规则层的顺序；以前新牌总落在最左、和 2D 那边的手牌顺序对不上，就是这个。
	for raw in ids:
		var id := str(raw)
		var left := int(want.get(id, 0))
		if left <= 0:
			continue
		want[id] = left - 1
		if to_fan:
			_fan_add(id)
		elif _spawn_in_slot(side, id) == null:
			# 没有空位（ITEM_CAP = PER_SIDE = 8，正常到不了）——
			# **绝不能退回来塞进中间那堆**：那样 pending_count() 永远降不到 0，
			# _wait_placed 会一直等下去（这一局就再也点不动了）。
			break


## 在某一侧第一个空位造一张（没有空位就不造）。
##
## 新牌**从桌子中间飞进格子**（fly_time）：原地凭空长出一张，读起来像卡顿、
## 也像「它偷偷变多了」—— 换弹后补上来的那几张尤其要看得出「这是新发的」。
func _spawn_in_slot(side: int, id: String) -> Node3D:
	for i in PER_SIDE:
		if _slots[side][i] != null:
			continue
		var node := _make_card(side, i, id)
		if node == null:
			return null
		node.transform = _fit(node, _to_local(_fan_spot()))
		# arriving = true：换弹补上来的这张还在飞（见 arriving_busy）。
		_tween_to(node, _to_local(_card_xf(side, i, id)), fly_time, 0.0, true)
		return node
	return null


## 中间那堆「一张牌」该从哪儿起飞（发牌 / 补牌都从这儿出来）。
func _fan_spot() -> Transform3D:
	var xfs := fan_transforms(1)
	return xfs[0] if not xfs.is_empty() else _slot_xf(SIDE_PLAYER, 0)


## 直接把节点收掉（不走使用态）—— 清场 / 玩家还没搬上桌的那种。
func _release(node) -> void:
	if node != null and is_instance_valid(node):
		_kill_motion(node)
		(node as Node3D).queue_free()


## 统计一批 id 的张数（同 id 多张 = 计数 > 1）。
func _counts(ids: Array) -> Dictionary:
	var out := {}
	for x in ids:
		var k := str(x)
		out[k] = int(out.get(k, 0)) + 1
	return out


# ---------------------------------------------------------------- 抬起 / 入格

## 抬起中间那堆的第 i 张（再点同一张没用；点别的会先把手里那张放回去）。
func pick(i: int) -> void:
	if i < 0 or i >= _fan.size():
		return
	if _held == i:
		return
	if _held >= 0:
		_drop_held()
	_held = i
	var e: Dictionary = _fan[i]
	var home: Transform3D = e.home
	var xf := Transform3D(
		home.basis * Basis(Vector3.RIGHT, deg_to_rad(pick_tilt)),
		home.origin + Vector3(0.0, pick_lift, 0.0))
	_tween_to(e.node as Node3D, xf, pick_time)
	set_process(true)
	card_picked.emit(i)


## 把抬着的那张放进自己的第 slot 格（空格都收，顺序你自己定）。
func place(slot: int) -> void:
	if _held < 0 or _held >= _fan.size():
		return
	if slot < 0 or slot >= PER_SIDE or _slots[SIDE_PLAYER][slot] != null:
		return
	var e: Dictionary = _fan[_held]
	var id := str(e.id)
	var node := e.node as Node3D
	_slots[SIDE_PLAYER][slot] = node
	_fan.remove_at(_held)
	_held = -1
	_clear_glow()
	set_process(false)
	if node != null and is_instance_valid(node):
		node.name = "Card_P_%02d_%s" % [slot, id]
		_tween_to(node, _to_local(_card_xf(SIDE_PLAYER, slot, id)), fly_time)
	card_placed.emit(slot, id)
	if _fan.is_empty():
		_finish()


# ---------------------------------------------------------------- 用牌：收走 / 用不了抖一下

## 桌上某一格那张牌的 id（没有 → 空串）。名字形如 Card_P_03_red_cross → 取前缀后面的部分。
func card_id_at(slot: int) -> String:
	return _slot_id(SIDE_PLAYER, slot)


## 某一侧第 slot 格那张的 id（没有 → 空串）。名字形如 Card_P_03_red_cross。
func _slot_id(side: int, slot: int) -> String:
	var node := card_at(side, slot)
	if node == null or not is_instance_valid(node):
		return ""
	var head := "Card_%s_%02d_" % ["P" if side == SIDE_PLAYER else "A", slot]
	var n := str(node.name)
	return n.substr(head.length()) if n.begins_with(head) else ""


## 收走某一侧第 slot 格那张（使用态 → 停留 used_hold → 缩没）。
## 玩家点牌、猫用牌 **都走这一条**（sync_hand → _sync_diff → _consume_node），
## 所以两边动画永远一致。**只收节点** —— 规则层 Battle.items 已经由上层改完，这里不碰。
func consume(slot: int) -> String:
	return _consume_node(SIDE_PLAYER, slot)


## 收走某一侧第 slot 格那张（使用态 → 停留 used_hold → 缩没）。
## quiet = true：**跳过使用态**，直接缩没 —— 只给"演出层会另外再演一遍同一件东西"的那两张
## （耳机 / 黄油）。否则同一个物体会在同一时刻出现在两个尺度上（小的大的一张脸）。
func _consume_node(side: int, slot: int, quiet := false) -> String:
	var id := _slot_id(side, slot)
	if id.is_empty():
		return ""
	var node := card_at(side, slot)
	_slots[side][slot] = null
	_clear_glow()
	if node == null or not is_instance_valid(node):
		return id
	_used_playing += 1
	if quiet or used_hold <= 0.0:
		_shrink_out(node)
		return id
	_play_used_pose(node, HouseItems.make_used_visual(id))
	return id


## 「这张被用掉了」在桌上多留一拍。
##   face 非空（目前只有黄油「抹开的一片」）→ 换脸，原地停 used_hold 秒
##   face 为空 → 通用：原地冲大 used_scale 倍 + 轻轻抬一点，停 used_hold 秒
##
## 以前这里有个 `has_used_model(id)` 的门槛，于是除黄油外那六张牌用掉时
## "啪"一下就没了 —— 猫那边更是一点痕迹都不留，玩家只看到牌"少了一张"，
## 分不清是它用了、还是它扔了、还是自己看漏了。现在两边同一个动作语言。
func _play_used_pose(node: Node3D, face: Node3D) -> void:
	# 先顶掉这张牌还在跑的搬运 tween（飞入 / 抬起 / 入格）：不然它接着写 transform，
	# 和下面那条 scale / position / rotation 的使用态 tween 抢同一个节点（牌在半空冲大、抖）。
	_kill_motion(node)
	if face != null:
		face.transform = node.transform
		face.name = str(node.name) + "_USED"
		_cards.add_child(face)
		node.queue_free()
		var wait := create_tween()
		wait.tween_interval(used_hold)
		wait.tween_callback(_shrink_out.bind(face))
		return
	var start := node.transform
	var base: Vector3 = start.basis.get_scale()      # glb 模型自带 MODEL_SCALE，别写死 ONE
	## 起点角度用 rotation.y 而不是从 basis 反解：这里只有绕 Y 的偏转（_slot_xf 给的），
	## 没有 roll/pitch，欧拉分解出来的 y 就是它现在的朝向。
	var yaw0 := node.rotation.y
	var tw := create_tween()
	tw.tween_property(node, "scale", base * used_scale, used_in) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(node, "position",
		start.origin + Vector3(0.0, 0.012, 0.0), used_in)
	# 拧一下：只写 rotation:y，不碰 scale / position —— 三条并行分支互不覆盖。
	# 耳机 / 大红叉这些「平躺着」的模型就是靠这一下读出「被摆弄过」。
	if used_turn > 0.0:
		tw.parallel().tween_property(node, "rotation:y", yaw0 + deg_to_rad(used_turn), used_in) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(maxf(used_hold - used_in, 0.0))
	tw.tween_callback(_shrink_out.bind(node))


## 从桌上收走：向上飘一点 + 缩没。consume() 和「使用态」停留之后都用它。
## used = true 时占一份「使用态还在演」的计数（见 used_busy），演完自己减掉。
func _shrink_out(node: Node3D, used := true) -> void:
	if node == null or not is_instance_valid(node):
		return
	_kill_motion(node)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(node, "scale", Vector3.ONE * 0.02, consume_time) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_property(node, "position", node.position + Vector3(0.0, 0.05, 0.0), consume_time)
	if used:
		tw.finished.connect(_drop_used)
	tw.finished.connect(node.queue_free)


## 「使用态」演完一张：计数 -1（见 _consume_node）。
func _drop_used() -> void:
	_used_playing = maxi(_used_playing - 1, 0)


## 这张现在用不了：左右抖三下 —— 零文字下唯一能给的「不行」。
func shake(slot: int) -> void:
	var node := card_at(SIDE_PLAYER, slot)
	if node == null or not is_instance_valid(node):
		return
	var home := node.position
	var tw := create_tween()
	for i in 3:
		var off := 0.004 if i % 2 == 0 else -0.004
		tw.tween_property(node, "position", home + Vector3(off, 0.0, 0.0), 0.05)
	tw.tween_property(node, "position", home, 0.05)


## 收摊：抬着的放回去，剩下的一路按最左空格入位，然后发 placement_done。
func finish_placement() -> void:
	if _held >= 0:
		_drop_held()
	var guard := 0
	while not _fan.is_empty() and guard < PER_SIDE:
		var slot := _first_free_slot()
		if slot < 0:
			break
		_held = 0
		place(slot)
		guard += 1
	_finish()


func _finish() -> void:
	_clear_glow()
	set_process(false)
	if _done_sent:
		return
	_done_sent = true
	placement_done.emit()


## 把抬着的那张放回原来的位置（没入格）。
func _drop_held() -> void:
	if _held < 0 or _held >= _fan.size():
		_held = -1
		return
	var e: Dictionary = _fan[_held]
	_tween_to(e.node as Node3D, e.home, pick_time)
	_held = -1
	_clear_glow()


func _first_free_slot() -> int:
	for i in PER_SIDE:
		if _slots[SIDE_PLAYER][i] == null:
			return i
	return -1


## 动一张牌到某个本地变换（delay > 0 = 排队飞，发牌用）。
##
## **必须走 _fit**：这里收到的位姿（卡位 / 散牌 / 抬手）只有朝向和位置（单位基），
## 直接写进去会把 node.scale 抹成 1 —— 牌的尺寸就退回 glb 的原始尺寸了。
##
## 同一条节点上**后发的 tween 顶掉先发的**（_kill_motion）：牌还在飞就被点走 / 入格 /
## 用掉时，两条 tween 不能同时写 transform。被顶掉的要是入场那条，_arriving 当场减回去。
##
## arriving = true：这条是「新牌飞进来」的入场 tween（_spawn_in_slot / _fan_add），
## 计入 arriving_busy() —— HouseGame 要等它归零才准让下一拍动。
func _tween_to(node: Node3D, dst: Transform3D, t: float, delay := 0.0, arriving := false) -> void:
	if node == null or not is_instance_valid(node):
		return
	var to := _fit(node, dst)
	_kill_motion(node)
	if t <= 0.0 and delay <= 0.0:
		node.transform = to
		return
	var tw := create_tween()
	tw.tween_property(node, "transform", to, maxf(t, 0.01)) \
		.set_delay(delay).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	var id := node.get_instance_id()
	if arriving:
		_arriving += 1
	_motion_tw[id] = {"tw": tw, "arriving": arriving}
	tw.finished.connect(_motion_done.bind(id))


## 某张牌的搬运 tween 跑完了：把登记抹掉、入场计数减一。
## 被 kill 掉的 tween 不会发 finished —— 那种情况由 _kill_motion 当场记账。
func _motion_done(id: int) -> void:
	var e = _motion_tw.get(id)
	if e == null:
		return
	_motion_tw.erase(id)
	if bool(e.get("arriving", false)):
		_arriving = maxi(_arriving - 1, 0)


## 顶掉某张牌当前那条搬运 tween（飞入 / 抬起 / 入格 / 发牌）。
## 它是 _fan_add / _spawn_in_slot / pick / place / _drop_held 的 tween 与
## 使用态（_play_used_pose / _shrink_out）之间**唯一的仲裁**：谁后说谁说了算。
func _kill_motion(node: Node3D) -> void:
	if node == null or not is_instance_valid(node):
		return
	var id := node.get_instance_id()
	var e = _motion_tw.get(id)
	if e == null:
		return
	_motion_tw.erase(id)
	var tw = e.get("tw")
	if tw != null and (tw as Tween).is_valid():
		(tw as Tween).kill()
	if bool(e.get("arriving", false)):
		_arriving = maxi(_arriving - 1, 0)


## 把位姿套到牌上，**保住它自己的缩放**。
##
## 牌的尺寸是 HouseItems 按「标记块 × card_scale」算好、挂在 node.scale 上的；
## 而这里所有位姿都是单位基。直接 `node.transform = xf` 会把 scale 抹成 1，
## 后果是所有 glb 都按 Blender 里的原始尺寸出牌（实测 7 种差 1.5~2.9 倍）：
## 一手牌大小悬殊、互相压叠、越出格子 —— 玩家说的「发牌看着乱」就是这个。
func _fit(node: Node3D, xf: Transform3D) -> Transform3D:
	if node == null:
		return xf
	return xf.scaled_local(node.scale)


## 世界坐标 → Cards 本地坐标。HouseSlots 给的是世界坐标，Cards 挪过也不会错。
func _to_local(xf: Transform3D) -> Transform3D:
	if _cards != null and _cards.is_inside_tree():
		return _cards.global_transform.affine_inverse() * xf
	return xf


# ---------------------------------------------------------------- 鼠标（只认左键，零文字）

func _unhandled_input(event: InputEvent) -> void:
	if not interactive or _cards == null or _entry_blocking():
		return
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	_click(mb.position)


## 调试散布也守时序：等进门演完再摆（门口桌上空着）。没有 Entry / 它被 disabled 就立刻摆。
func _wait_entry() -> void:
	if _entry == null or not is_instance_valid(_entry):
		return
	if not _entry.has_signal("entered"):
		return
	var en = _entry.get("enabled")
	if en != null and not bool(en):
		return
	await _entry.entered


## 命令行参数（和 house_entry 的 _has_arg 一个路子）：`-- --debug-spread` 也能起调试散布。
func _has_arg(name: String) -> bool:
	for a in OS.get_cmdline_user_args():
		if str(a) == name:
			return true
	return false


## 进场还没演完 = 现在不吃任何点击（那一下是「进门」，不是「拿牌」）。
func _entry_blocking() -> bool:
	if _entry == null or not is_instance_valid(_entry):
		return false
	if _entry.has_method("is_done"):
		return not bool(_entry.is_done())
	return false


## 一次点击的裁决顺序：中间那堆 → 自己的空格（抬着牌时） → 自己已摆的牌（= 要用它）
## → 猫那排（生气） → 空白（放下手里那张）。
##
## **点空白绝不等于「替我摆完」**：这里以前末尾是 finish_placement()，于是抬着牌
## 点偏一下（最典型的是点到**已经占着牌的那一格**，free_slot_at 返回 -1）就会把
## 剩下的牌全部自动入位 —— 玩家原话「拿一个，其他的就都被一起点了」。
##
## 流程并不需要那个兜底：最后一张进格子时 place() 里 `_fan.is_empty()` 自己会走
## `_finish()` 发 placement_done，而 _wait_placed() 本来就是轮询 pending_count()。
## finish_placement() 仍然保留 —— 只给 `--auto3d` 冒烟和 stage_lab 这类「没人点」
## 的场合用。
func _click(pos: Vector2) -> void:
	var i := fan_at(pos)
	if i >= 0:
		pick(i)
		return
	if _held >= 0:
		var slot := free_slot_at(pos)
		if slot >= 0:
			place(slot)
			return
		# 抬着牌点到已经有牌的那一格：抖一下告诉你「这格占了」，别当成收摊。
		var busy := row_at(SIDE_PLAYER, pos)
		if busy >= 0:
			shake(busy)
			return
	else:
		var own := row_at(SIDE_PLAYER, pos)
		if own >= 0:
			card_clicked.emit(own, card_id_at(own))
			return
	var ai := row_at(SIDE_AI, pos)
	if ai >= 0:
		cat_annoyed.emit(ai)
		return
	# 点空白 = 只把手里那张放回去。剩下的牌玩家自己一张张搬。
	if _held >= 0:
		_drop_held()


## 抬着牌的时候，把「点下去就会落进去的那一格」点亮 —— 零文字下的唯一提示。
func _process(_delta: float) -> void:
	if not interactive or _held < 0 or _entry_blocking():
		_clear_glow()
		return
	var slot := free_slot_at(get_viewport().get_mouse_position())
	if slot < 0:
		_clear_glow()
		return
	if slot != _glow_slot:
		_glow_slot = slot
		slot_hovered.emit(slot)
	var glow := _ensure_glow()
	var xf := _slot_xf(SIDE_PLAYER, slot)
	glow.transform = _to_local(Transform3D(xf.basis, xf.origin + Vector3(0.0, 0.0015, 0.0)))
	glow.visible = true


## 屏幕上这一点点中的中间牌（-1 = 没点中）。后摆的在上层，先测。
func fan_at(screen: Vector2) -> int:
	for i in range(_fan.size() - 1, -1, -1):
		if _hit_node(_fan[i].node as Node3D, screen):
			return i
	return -1


## 屏幕上这一点点中的某一侧已入位的卡（-1 = 没有）。
func row_at(side: int, screen: Vector2) -> int:
	for i in range(PER_SIDE - 1, -1, -1):
		var node: Node3D = _slots[side][i]
		if node != null and is_instance_valid(node) and _hit_node(node, screen):
			return i
	return -1


## 屏幕上这一点指着哪个道具（返回 id，没有 = 空串）。玩家侧和猫那侧都查。
## 底部那行「名称 —— 用法」靠它。名字形如 Card_P_03_tissue / Card_A_01_red_cross。
##
## **多出来、留不住的那几张也算**：它们马上就要消失，玩家唯一能在消失前看清
## 「那是什么」的通道就是指着它（底部名字 + present_item_peek 推近一点点）。
func item_under(screen: Vector2) -> String:
	var ov := overflow_under(screen)
	if ov >= 0:
		return str(_overflow[ov].id)
	for side in 2:
		var i := row_at(side, screen)
		if i < 0:
			continue
		var node := card_at(side, i)
		if node == null or not is_instance_valid(node):
			continue
		var parts := str(node.name).split("_")
		if parts.size() >= 4:
			return "_".join(parts.slice(3))
		return str(node.name)
	return ""


func free_slot_at(screen: Vector2) -> int:
	for i in PER_SIDE:
		if _slots[SIDE_PLAYER][i] != null:
			continue
		var idx := SIDE_PLAYER * PER_SIDE + i
		if idx >= _markers.size() or _markers[idx] == null:
			continue
		if _hit_node(_markers[idx], screen, 0.006):
			return i
	return -1


## 射线 vs 那个小盒子（OBB）：不挂碰撞体 —— headless 里也能直接喂屏幕坐标验。
func _hit_node(node: Node3D, screen: Vector2, pad := 0.004) -> bool:
	var cam := get_viewport().get_camera_3d()
	if cam == null or node == null or not node.is_inside_tree():
		return false
	var inv := node.global_transform.affine_inverse()
	var o := inv * cam.project_ray_origin(screen)
	var d := inv.basis * cam.project_ray_normal(screen)
	var half := _node_half(node) + Vector3(pad, pad * 3.0, pad)
	return _ray_box(o - _node_center(node), d, -half, half)


func _node_half(node: Node3D) -> Vector3:
	var box := _node_box(node)
	if box.size.length() <= 0.0:
		return Vector3(0.04, 0.005, 0.06)
	return box.size * 0.5


func _node_center(node: Node3D) -> Vector3:
	return _node_box(node).get_center()


## 这个节点在自己局部空间里的包围盒。
## 模型根是 Node3D（网格挂在子节点上）—— 只认 MeshInstance3D 会让点击盒
## 退化成一个固定小方块，模型化的道具就点不着了（看着有、点不到）。
func _node_box(node: Node3D) -> AABB:
	if node == null:
		return AABB()
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			return mi.mesh.get_aabb()
	if not node.is_inside_tree():
		return AABB()
	return HouseItems.aabb_of(node)

## 射线和轴对齐盒相交（slab 法）。
func _ray_box(o: Vector3, d: Vector3, bmin: Vector3, bmax: Vector3) -> bool:
	var tmin := -INF
	var tmax := INF
	for axis in 3:
		var oa := o[axis]
		var da := d[axis]
		if absf(da) < 0.000001:
			if oa < bmin[axis] or oa > bmax[axis]:
				return false
			continue
		var t1 := (bmin[axis] - oa) / da
		var t2 := (bmax[axis] - oa) / da
		if t1 > t2:
			var tmp := t1
			t1 = t2
			t2 = tmp
		tmin = maxf(tmin, t1)
		tmax = minf(tmax, t2)
		if tmin > tmax:
			return false
	return tmax >= 0.0


# ---------------------------------------------------------------- 空格高亮

## 光标下那个格子的高亮块（懒造，只造一次）。
func _ensure_glow() -> MeshInstance3D:
	if _glow != null and is_instance_valid(_glow):
		return _glow
	var size := _card_size() * 1.16
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(size.x, 0.004, size.z)
	mi.mesh = box
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.45, 1.0, 0.7, 0.30)
	mat.emission_enabled = true
	mat.emission = Color(0.45, 1.0, 0.7)
	mat.emission_energy_multiplier = 1.2
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	_cards.add_child(mi)
	_glow = mi
	return mi


func _clear_glow() -> void:
	_glow_slot = -1
	if _glow != null and is_instance_valid(_glow):
		_glow.visible = false


## 卡该多大：直接读你摆的标记方块（第 0 格）的 mesh 尺寸。
func _card_size() -> Vector3:
	var s := _marker_size(SIDE_PLAYER, 0)
	if s.length() <= 0.0:
		return Vector3(0.064, 0.002, 0.089)
	return s


# ---------------------------------------------------------------- 查询（调试 / 测试用）

## 某一侧现在摆着几张。
func hand_count(side: int) -> int:
	var n := 0
	for i in PER_SIDE:
		var node: Node3D = _slots[side][i]
		if node != null and is_instance_valid(node):
			n += 1
	return n

## 第 i 个槽位上的节点（没有 → null）。
func card_at(side: int, i: int) -> Node3D:
	if i < 0 or i >= PER_SIDE:
		return null
	return _slots[side][i] as Node3D


## 某一侧「这个 id 在哪一格」（同 id 多张 → 返回**最后**那一格；找不到 → -1）。
##
## 为什么是最后一张：_sync_diff 按槽位顺序把 want 的计数一个个抵掉，
## 真正被 _consume_node 收走的是**计数抵完之后的第一个**，也就是同 id 里的最后一张。
## 猫要"看向自己将被用掉的那张"，必须按同一规则取 —— 否则它会盯着旁边那张。
func slot_of(side: int, id: String) -> int:
	var hit := -1
	for i in PER_SIDE:
		if _slot_id(side, i) == id:
			hit = i
	return hit


## 中间还散着几张（= 你还没搬完几张）。
func pending_count() -> int:
	return _fan.size()


## 中间第 i 张的 id（越界 → 空串）。
func fan_id_at(i: int) -> String:
	if i < 0 or i >= _fan.size():
		return ""
	return str(_fan[i].id)


## 现在抬着的是第几张（-1 = 没抬）。
func held_index() -> int:
	return _held


## 桌上还有牌在演「被用掉」吗（使用态 + 缩没）。
func used_busy() -> bool:
	return _used_playing > 0


## 还有牌**在空中飞进来**吗（`_spawn_in_slot` / `_fan_add` 的入场 tween）。
##
## **规矩和 used_busy 一样：牌演完，下一拍才准动。**
## 猫在 `_ai_turn` 里换完弹是直接 `continue` 的：以前没人等它，下一拍立刻
## `card_at()` 取到半空里那张（`global_position` 还是桌子中间的起点），
## 紧接着 `use_item` 又在同一条节点上开使用态 —— 「补道具」和「用道具」黏成一段。
## HouseGame 用 `_wait_cards_settled(gen)` 轮询它（见 争议.md 十七）。
func arriving_busy() -> bool:
	return _arriving > 0


## 还在空中的牌有几张（日志用；判定用 arriving_busy()）。
func arriving_count() -> int:
	return _arriving

## 标记方块现在是藏着的吗（验「关掉显示」有没有生效）。
func markers_hidden() -> bool:
	if _markers.is_empty():
		return false
	for m in _markers:
		if m != null and m.visible:
			return false
	return true


## 还露着的标记方块数（正常 = 0）。
func visible_marker_count() -> int:
	var n := 0
	for m in _markers:
		if m != null and is_instance_valid(m) and m.visible:
			n += 1
	return n


## 桌上真正露着的卡有几张（中间那堆 + 两侧入位的；开局 = 0）。
func visible_card_count() -> int:
	var n := 0
	for e in _fan:
		var node: Node3D = e.node
		if node != null and is_instance_valid(node) and node.visible:
			n += 1
	for side in 2:
		for i in PER_SIDE:
			var node: Node3D = _slots[side][i]
			if node != null and is_instance_valid(node) and node.visible:
				n += 1
	return n

