class_name AutoPilot
extends RefCounted
## `--auto3d` 用的自动代理 —— **只做「会用道具」这一件事**，故意不做得更强。
##
## 定位（别改错方向）：它不是 AI，只是「没人在键盘前时也能把整条流程跑完」的冒烟 / 抓图替身。
## **3D 的恶猫在别处**：`scripts/ai.gd` 的 `Ai.next_decision()` —— 由
## `house_game._ai_turn()` 每一拍问一次。那条线才读血量 / 私知 / 公开概率；
## 这边**只加道具意识**：不加全知作弊、不改规则
##（前两局输了被救回来重打同一局的节奏原样保留）。
##
## （历史：这句以前写的是 `scripts/scene3d/house_ai.gd` —— 那个文件从来没有过，
##   3D 的猫一直就是 `ai.gd`。别再照那句话去找。）
##
## 两个静态函数就是全部接口：
##   pick_target(b)       —— 开炮打谁（老逻辑：实弹 → 对面 / 空包 → 自己保回合）
##   plan_items(b, side)  —— 这一回合按什么顺序用哪些道具（保守表，见 plan_items 注释）
##
## 想换成别的脑子：另写一个文件、改 `house_game._auto_player_turn()` 里那两行调用即可，
## 场景 / 命令行 / 抓图工具一个字都不用动。

## 每回合最多用几张：再多会把一回合演成两分钟，也不像「手点道具」的节奏。
const MAX_PER_TURN := 2

## 纯信息牌（不影响胜负，只是让自己看得更清楚）：有就摸一张。
const INFO_ITEMS: Array[String] = [Rules.GLOVES, Rules.HEADPHONES, Rules.SAUSAGE]


## 开炮打谁：实弹（过期）打对面，空包（新鲜）打自己 —— 空包打自己能保住回合再来一发。
static func pick_target(b: Battle) -> int:
	if b == null:
		return Rules.Target.ENEMY
	return Rules.Target.SELF if b.current_suit() == Rules.Suit.FRESH else Rules.Target.ENEMY


## 这一回合该用哪些道具（按顺序返回）。每一张都先过 `item_usable()`，用不了的不出现。
##
## 保守表（刻意不用那些"一下子把局面掀翻"的打法）：
##   1. 这一发是实弹：血薄（≤2）先大红叉弹掉，否则纸巾擦枪 +1 打对面；
##   2. 信息牌（手套 / 耳机 / 火腿肠）：摸一张，纯看；
##   3. 黄油：对面血比我们多才围（对面更亏的时候）；
##   4. 口香糖：掉过血才嚼，满血嚼等于白扔。
static func plan_items(b: Battle, side: int) -> Array[String]:
	var out: Array[String] = []
	if b == null or b.state != Rules.State.ACTION_SELECT or b.current != side:
		return out
	var foe := 1 - side
	var suit := b.current_suit()
	var mine := int(b.hp[side])
	var foe_hp := int(b.hp[foe])
	var full := int(b.hp_max)
	# 1) 实弹这一发：保命优先，其次加伤（两张只能选一张：红叉会把这一发换成别的）
	if suit == Rules.Suit.EXPIRED:
		if mine <= 2 and _can(b, side, Rules.RED_CROSS):
			out.append(Rules.RED_CROSS)
		elif _can(b, side, Rules.TISSUE):
			out.append(Rules.TISSUE)
	# 2) 信息牌：一次只用一张（都用掉反而没得看得更远）
	if out.size() < MAX_PER_TURN:
		for id in INFO_ITEMS:
			if _can(b, side, id):
				out.append(id)
				break
	# 3) 黄油：对面更肥的时候围它
	if out.size() < MAX_PER_TURN and foe_hp > mine and _can(b, side, Rules.BUTTER):
		out.append(Rules.BUTTER)
	# 4) 口香糖：掉过血才嚼
	if out.size() < MAX_PER_TURN and mine < full and _can(b, side, Rules.GUM):
		out.append(Rules.GUM)
	return out


static func _can(b: Battle, side: int, id: String) -> bool:
	return bool(b.item_usable(side, id).get("ok", false))
