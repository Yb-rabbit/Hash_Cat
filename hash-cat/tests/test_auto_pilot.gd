extends SceneTree
## AutoPilot 自检：`--auto3d` 代理的**决策层**，全是纯逻辑，不建任何 Node。
## godot --headless --path . --script res://tests/test_auto_pilot.gd
##
## 守的是「代理会用手里的道具」这一条，以及**别超模**：每回合 ≤ 2 张、满血不嚼口香糖、
## 自己更肥时不围黄油 —— 这些"不用"的断言和"要用"的断言一样重要。

var fails := 0
var checks := 0

func _initialize() -> void:
	_run()

func _check(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("  PASS  " + label)
	else:
		fails += 1
		printerr("  FAIL  " + label)

func _finish() -> void:
	print("--------------------------------")
	print("检查 %d 项，失败 %d 项" % [checks, fails])
	quit(0 if fails == 0 else 1)

## 单局夹具：chamber 自己指定（每一发真假都是确定的），道具自己塞。
func _fixture(items: Array, chamber: Array, hp := 4, hp_max := 4) -> Battle:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var rules := RunRules.classic()
	rules.begin_run(rng)
	var b := Battle.new(rng)
	b.setup(rules, 2)                     ## 第 2 局：基础四张道具、血量 4
	b.hp_max = hp_max
	b.hp = [hp, hp_max]
	b.chamber = chamber.duplicate()
	b.chamber_index = 0
	b.items = [items.duplicate(), []]
	b.current = Rules.PLAYER
	b.state = Rules.State.ACTION_SELECT
	return b

func _run() -> void:
	print("== AutoPilot 自检（--auto3d 的决策层）==")

	# ---- 打谁：实弹打对面、空包打自己 ----
	var b1 := _fixture([], [Rules.Suit.EXPIRED, Rules.Suit.FRESH])
	_check(AutoPilot.pick_target(b1) == Rules.Target.ENEMY, "实弹（过期）→ 打对面")
	b1.chamber_index = 1
	_check(AutoPilot.pick_target(b1) == Rules.Target.SELF, "空包（新鲜）→ 打自己保回合")

	# ---- 纸巾：实弹前擦枪（打对面就是白赚一点）----
	var b2 := _fixture([Rules.TISSUE, Rules.GLOVES], [Rules.Suit.EXPIRED])
	var p2 := AutoPilot.plan_items(b2, Rules.PLAYER)
	_check(p2.has(Rules.TISSUE), "实弹这一发 → 计划里有纸巾")
	_check(p2.size() <= AutoPilot.MAX_PER_TURN,
		"每回合最多 %d 张（这次 %d）" % [AutoPilot.MAX_PER_TURN, p2.size()])

	# ---- 空包：不浪费纸巾（加了伤也是空炮）----
	var b3 := _fixture([Rules.TISSUE], [Rules.Suit.FRESH])
	_check(AutoPilot.plan_items(b3, Rules.PLAYER).is_empty(), "空包这一发 → 不用纸巾")

	# ---- 血薄 + 大红叉：先弹掉这一发，而且不并存纸巾 ----
	var b4 := _fixture([Rules.TISSUE, Rules.RED_CROSS], [Rules.Suit.EXPIRED], 2, 6)
	var p4 := AutoPilot.plan_items(b4, Rules.PLAYER)
	_check(p4.has(Rules.RED_CROSS), "只剩 2 血 + 实弹 → 先大红叉弹掉")
	_check(not p4.has(Rules.TISSUE), "弹掉这一发时不浪费纸巾（两张不并存）")

	# ---- 信息牌：有就摸一张，一次只用一张 ----
	var b5 := _fixture([Rules.GLOVES, Rules.HEADPHONES, Rules.SAUSAGE], [Rules.Suit.FRESH])
	var p5 := AutoPilot.plan_items(b5, Rules.PLAYER)
	var info_count := 0
	for id in p5:
		if AutoPilot.INFO_ITEMS.has(id):
			info_count += 1
	_check(info_count == 1, "信息牌一次只摸一张（这次 %d 张）" % info_count)

	# ---- 口香糖：满血不嚼 ----
	var b6 := _fixture([Rules.GUM], [Rules.Suit.FRESH], 4, 4)
	_check(not AutoPilot.plan_items(b6, Rules.PLAYER).has(Rules.GUM), "满血 → 不嚼口香糖（省一张）")
	b6.hp[Rules.PLAYER] = 3
	_check(AutoPilot.plan_items(b6, Rules.PLAYER).has(Rules.GUM), "掉过血 → 嚼口香糖回 1")

	# ---- 黄油：对面更肥才围 ----
	var b7 := _fixture([Rules.BUTTER], [Rules.Suit.FRESH], 2, 6)
	b7.hp = [2, 6]
	_check(AutoPilot.plan_items(b7, Rules.PLAYER).has(Rules.BUTTER), "对面血更多 → 黄油围它一手")
	b7.hp = [5, 2]
	_check(not AutoPilot.plan_items(b7, Rules.PLAYER).has(Rules.BUTTER), "自己更肥 → 不围（留着）")

	# ---- 没牌 / 不是你 / 不是选择阶段 ----
	var b8 := _fixture([], [Rules.Suit.EXPIRED])
	_check(AutoPilot.plan_items(b8, Rules.PLAYER).is_empty(), "手里没牌 → 计划为空")
	b8.current = Rules.AI
	_check(AutoPilot.plan_items(b8, Rules.PLAYER).is_empty(), "不是玩家回合 → 计划为空")
	b8.current = Rules.PLAYER
	b8.state = Rules.State.RESOLVE
	_check(AutoPilot.plan_items(b8, Rules.PLAYER).is_empty(), "不在选择阶段 → 计划为空")

	_finish()
