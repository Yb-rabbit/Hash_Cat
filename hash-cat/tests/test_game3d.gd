extends SceneTree
## headless 玩法自检（P0：纯逻辑）：
## godot --headless --path . --script res://tests/test_game3d.gd
## 退出码 0 = 全部通过。

var fails := 0
var checks := 0
var rng := RandomNumberGenerator.new()

func _initialize() -> void:
	rng.seed = 20261127
	print("== 恶猫转盘 3D 玩法自检（P0）==")
	_test_card_db()
	_test_deck()
	_test_heat()
	_test_water_extra_turn()
	_test_seasoning()
	_test_peek()
	_test_discard_and_swap()
	_test_insert_and_recycle()
	_test_ledger_accounting()
	_test_lock_and_milk()
	_test_limits()
	_test_ledger()
	_test_ai()
	_test_auto_play()
	print("--------------------------------")
	print("检查 %d 项，失败 %d 项" % [checks, fails])
	quit(0 if fails == 0 else 1)

# ---------------------------------------------------------------- 断言 / 夹具

func _check(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("  PASS  " + label)
	else:
		fails += 1
		printerr("  FAIL  " + label)

func _new_battle(seed_value: int) -> Battle3D:
	var gen := RandomNumberGenerator.new()
	gen.seed = seed_value
	var b := Battle3D.new(gen)
	b.start()
	return b

## 把牌堆钉成「前 spicy 张辣，其余水」，便于断言结算表。
func _pin_deck(b: Battle3D, spicy: int, total := 6) -> void:
	b.deck.clear()
	b.spicy_left = spicy
	b.water_left = total - spicy
	b.unknown_left = 0
	b.eaten = []
	b.discarded = []
	b.extra_stack = [Effects.SPICY, Effects.WATER]
	b.extra_drawn = 0
	b.extra_revealed = []
	for i in spicy:
		b.deck.append(b._make_plate(Effects.SPICY))
	for i in total - spicy:
		b.deck.append(b._make_plate(Effects.WATER))
	b.phase = Battle3D.Phase.SEASON
	b.current = Battle3D.PLAYER
	b.used = {0: {}, 1: {}}
	b.over = false
	b.winner = -1

# ---------------------------------------------------------------- 道具表

func _test_card_db() -> void:
	print("[道具表]")
	CardDB.reset()
	var n := CardDB.load_all(true)
	_check(n == 11, "自动扫描到 11 张道具（实际 %d）" % n)
	var bad_label := ""
	for spec in CardDB.all():
		if spec.label.length() > 4:
			bad_label = spec.label
	_check(bad_label.is_empty(), "所有牌面文字 ≤ 4 字")
	_check(CardDB.get_card("chili") != null, "chili 可查")
	_check(CardDB.get_card("nope") == null, "不存在的 id 返回 null")
	_check(CardDB.can_apply("nope", "plate")["ok"] == false, "未知牌不能使用")
	var target_ok := true
	for spec in CardDB.all():
		for t in spec.targets:
			if not CardDB.can_apply(spec.id, t)["ok"]:
				target_ok = false
	_check(target_ok, "11 张牌在各自目标下静态校验通过")
	_check(CardDB.by_category(CardDB.CAT_SEASON).size() == 5, "调味类 5 张")
	_check(CardDB.by_category(CardDB.CAT_INFO).size() == 1, "信息类 1 张")

# ---------------------------------------------------------------- 装盘

func _test_deck() -> void:
	print("[装盘与公开计数]")
	var ok := true
	var ratios := {}
	for i in 50:
		var b := _new_battle(1000 + i)
		if b.plates_left() != 6 or b.spicy_left + b.water_left != 6:
			ok = false
		if b.spicy_left < 3 or b.spicy_left > 5:
			ok = false
		ratios[b.spicy_left] = true
		if b.hands[0].size() != Battle3D.DRAW_ON_START or b.hands[1].size() != Battle3D.DRAW_ON_START:
			ok = false
	_check(ok, "50 次装盘均为 6 盘 / 辣数 3~5 / 双方各抽 2 张")
	_check(ratios.size() >= 2, "辣数确实在 3/4/5 之间变化（不会背板）")
	var b2 := _new_battle(7)
	_check(b2.current == Battle3D.PLAYER and b2.phase == Battle3D.Phase.SEASON, "开局玩家先手、处于调味阶段")

# ---------------------------------------------------------------- 上火 0/2/4

func _test_heat() -> void:
	print("[上火结算]")
	var b := _new_battle(21)
	_pin_deck(b, 2)
	b.feed(Battle3D.PLAYER, Battle3D.Target.SELF)
	_check(b.heat[Battle3D.PLAYER] == 2, "自己吃到辣：上火 +2")
	_check(b.current == Battle3D.AI, "吃到辣：换人")

	b.feed(Battle3D.AI, Battle3D.Target.SELF)
	_check(b.heat[Battle3D.AI] == 2, "猫自己吃到辣：同样 +2")

	var b2 := _new_battle(22)
	_pin_deck(b2, 2)
	b2.feed(Battle3D.PLAYER, Battle3D.Target.SELF)
	b2.feed(Battle3D.AI, Battle3D.Target.OPPONENT)
	_check(b2.heat[Battle3D.PLAYER] == 4, "第二口辣：上火到 4")
	_check(b2.over and b2.winner == Battle3D.AI, "上火满 4 立即出局，对方胜")
	_check(b2.phase == Battle3D.Phase.OVER, "结束后进入 OVER")
	_check(b2.feed(Battle3D.AI, Battle3D.Target.SELF)["ok"] == false, "结束后不能再投喂")

	var b3 := _new_battle(23)
	_pin_deck(b3, 0)
	b3.feed(Battle3D.PLAYER, Battle3D.Target.SELF)
	_check(b3.heat[Battle3D.PLAYER] == 0, "上火不会被水压到负数")

# ---------------------------------------------------------------- 水 = 白赚回合

func _test_water_extra_turn() -> void:
	print("[水：解辣 + 再来一次]")
	var b := _new_battle(31)
	_pin_deck(b, 0)
	b.heat[Battle3D.PLAYER] = 2
	var res := b.feed(Battle3D.PLAYER, Battle3D.Target.SELF)
	_check(b.heat[Battle3D.PLAYER] == 1, "自己吃到水：上火 −1")
	_check(res.last["extra_turn"], "自己吃到水：标记额外回合")
	_check(b.current == Battle3D.PLAYER, "自己吃到水：行动权还在自己")
	_check(b.phase == Battle3D.Phase.SEASON, "额外回合从调味阶段重新开始")

	var b2 := _new_battle(32)
	_pin_deck(b2, 0)
	b2.feed(Battle3D.PLAYER, Battle3D.Target.OPPONENT)
	_check(b2.current == Battle3D.AI and b2.heat[Battle3D.AI] == 0, "把水夹给对方：不掉血也换人")

# ---------------------------------------------------------------- 调味（封条 / 覆盖）

func _test_seasoning() -> void:
	print("[调味：封条与覆盖]")
	var b := _new_battle(41)
	_pin_deck(b, 0)                       ## 当前盘本来是水
	b.hands[Battle3D.PLAYER] = ["chili"]
	var res := b.apply(Battle3D.PLAYER, "chili", "plate")
	_check(res["ok"], "辣椒可以使用")
	_check(b.current_plate()["content"] == Effects.SPICY, "加辣把水盘覆盖成辣")
	_check(b.current_seasoned(), "加辣后盘上有封条")
	_check(b.known_by(Battle3D.PLAYER) == Effects.SPICY, "加辣的人知道内容")
	_check(b.known_by(Battle3D.AI) == -1, "对方只知道有封条，不知道内容")
	_check(b.spicy_left == 1 and b.water_left == 5, "覆盖后公开计数跟着改（水 −1、辣 +1）")

	b.hands[Battle3D.PLAYER].append("water")
	var again := b.apply(Battle3D.PLAYER, "water", "plate")
	_check(not again["ok"] and again["reason"].contains("封过条"), "同一盘不能贴第二枚封条")

	b.feed(Battle3D.PLAYER, Battle3D.Target.OPPONENT)
	_check(b.heat[Battle3D.AI] == 2, "覆盖后的辣确实结算给被夹的人")

	var b2 := _new_battle(42)
	_pin_deck(b2, 0)
	b2.hands[Battle3D.PLAYER] = ["mustard"]
	b2.apply(Battle3D.PLAYER, "mustard", "plate")
	_check(b2.current_seasoned(), "芥末会贴封条")
	_check(b2.current_plate()["content"] == Effects.WATER, "芥末不改内容")
	_check(b2.known_by(Battle3D.PLAYER) == -1 and b2.known_by(Battle3D.AI) == -1, "芥末不提供任何私知")

# ---------------------------------------------------------------- 掀盖

func _test_peek() -> void:
	print("[掀盖：私知]")
	var b := _new_battle(51)
	_pin_deck(b, 0)
	b.hands[Battle3D.PLAYER] = ["peek"]
	var res := b.apply(Battle3D.PLAYER, "peek", "plate")
	_check(res["ok"], "掀盖可以使用")
	_check(b.known_by(Battle3D.PLAYER) == Effects.WATER, "掀盖的人看到底料")
	_check(b.known_by(Battle3D.AI) == -1, "对方没看到")
	_check(b.current_seasoned() == false, "掀盖不产生封条")
	_check(b.hands[Battle3D.PLAYER].is_empty(), "掀盖消耗一张")

	b.hands[Battle3D.PLAYER] = ["peek"]
	b.used = {0: {}, 1: {}}          ## 绕过「同类每回合 1 张」，单独验证「看过的盘」
	var again := b.apply(Battle3D.PLAYER, "peek", "plate")
	_check(not again["ok"] and again["reason"].contains("看过"), "看过的盘不能再白看一张")

	## 连招：掀盖 → 冰水 → 自己吃 = 保送回合
	b.hands[Battle3D.PLAYER] = ["water"]
	var water := b.apply(Battle3D.PLAYER, "water", "plate")
	_check(water["ok"], "看过之后还能加冰水（覆盖成水）")
	var res2 := b.feed(Battle3D.PLAYER, Battle3D.Target.SELF)
	_check(res2.last["extra_turn"] and b.current == Battle3D.PLAYER, "掀盖 + 冰水 + 自己吃 = 保送回合")
	_check(b.heat[Battle3D.PLAYER] == 0, "整条连招不掉血")

# ---------------------------------------------------------------- 撤盘 / 调包

func _test_discard_and_swap() -> void:
	print("[撤盘与调包]")
	var b := _new_battle(61)
	_pin_deck(b, 2)
	b.heat[Battle3D.PLAYER] = 1
	b.hands[Battle3D.PLAYER] = ["discard"]
	b.apply(Battle3D.PLAYER, "discard", "plate")
	_check(b.plates_left() == 5, "撤盘后队列 −1")
	_check(b.heat[Battle3D.PLAYER] == 1, "撤盘不结算上火")
	_check(b.spicy_left == 1, "撤掉的辣从公开计数里扣除")
	_check(b.current == Battle3D.PLAYER, "撤盘不消耗行动权")
	_check(b.ledger.grudge == 1, "撤盘记 1 怨")

	var b2 := _new_battle(62)
	_pin_deck(b2, 1)
	b2.hands[Battle3D.PLAYER] = ["swap"]
	b2.apply(Battle3D.PLAYER, "swap", "plate")
	_check(b2.current_plate()["content"] == Effects.WATER, "调包把下一盘换到当前")
	_check(b2.plates_left() == 6, "调包不改变盘数")

# ---------------------------------------------------------------- 加菜 / 回锅

func _test_insert_and_recycle() -> void:
	print("[加菜与回锅]")
	var b := _new_battle(71)
	_pin_deck(b, 3)
	b.hands[Battle3D.PLAYER] = ["extra"]
	b.apply(Battle3D.PLAYER, "extra", "tail")
	_check(b.plates_left() == 7, "加菜后队列 7 盘")
	_check(b.unknown_left == 1, "多出来的那张是扣碗")
	_check(b.spicy_left + b.water_left == 6, "扣碗不进已知辣/水两堆")
	var bounds := b.spicy_bounds()
	_check(bounds["max"] - bounds["min"] == 1, "只加一只扣碗：辣数区间宽度 1（有界，不是无界随机）")
	_check(absf(b.spicy_p() - (float(b.spicy_left) + 0.5) / 7.0) < 0.001, "概率取区间中点（等价于半张）")
	_check(b.invariant_ok(), "加菜后守恒不变量成立")

	## 罐里只有 2 只：加满两次后配额见底
	b.hands[Battle3D.PLAYER] = ["extra"]
	b.used = {0: {}, 1: {}}
	_check(b.apply(Battle3D.PLAYER, "extra", "tail")["ok"], "第二次加菜仍可用（罐里 1 辣 1 水）")
	var full := b.spicy_bounds()
	_check(b.unknown_left == 2 and full["min"] == full["max"], "两只扣碗必是 1 辣 1 水：辣数精确")
	b.hands[Battle3D.PLAYER] = ["extra"]
	b.used = {0: {}, 1: {}}
	var third := b.apply(Battle3D.PLAYER, "extra", "tail")
	_check(not third["ok"] and str(third["reason"]).contains("罐"), "第三张加菜被配额挡住（%s）" % third["reason"])
	_check(b.invariant_ok(), "加满两次后不变量成立")

	## 回锅：选一只已吃盘，内容公开、数量守恒
	var b3 := _new_battle(72)
	_pin_deck(b3, 0)
	b3.hands[Battle3D.PLAYER] = ["recycle"]
	_check(b3.apply(Battle3D.PLAYER, "recycle", "tail")["ok"] == false, "没吃过盘时回锅不可用")
	b3.feed(Battle3D.PLAYER, Battle3D.Target.SELF)     ## 水 → 额外回合，仍在玩家手里
	_check(b3.eaten.size() == 1 and b3.eaten_by(Battle3D.PLAYER) == 1, "吃掉的水盘进我方空盘叠")
	b3.hands[Battle3D.PLAYER] = ["recycle"]
	var rec := b3.apply(Battle3D.PLAYER, "recycle", "tail")
	_check(rec["ok"], "有已吃盘时回锅可用")
	_check(b3.eaten.size() == 0 and b3.plates_left() == 6, "回锅把空盘放回队尾：空盘叠 −1、队列 +1")
	_check(b3.water_left == 6 and b3.unknown_left == 0, "回锅不再把公开内容变回未知（水计数回来了）")
	var back: Dictionary = b3.deck[b3.deck.size() - 1]
	_check(b3.last.get("content", -1) == Effects.WATER or int(back["content"]) == Effects.WATER, "回锅的确实是那张水盘")
	_check(int(back["know"][Battle3D.PLAYER]) == Effects.WATER and int(back["know"][Battle3D.AI]) == Effects.WATER, "回锅盘对双方公开")
	_check(bool(back["recycled"]) and not bool(back["unknown"]), "回锅盘带回锅签、不再是扣碗")
	_check(b3.invariant_ok(), "回锅后守恒不变量成立")

# ---------------------------------------------------------------- 公开账本（空盘 / 额外盘）

func _test_ledger_accounting() -> void:
	print("[公开账本：空盘与额外盘]")
	var b := _new_battle(73)
	_pin_deck(b, 4)
	_check(b.invariant_ok(), "开局不变量：6 盘 + 2 罐 = 8 份底料")
	_check(b.public_tally()["plates"] == 6 and b.public_tally()["jars"] == 2, "公开账本：托盘 6 盘 / 罐 2 只")

	b.feed(Battle3D.PLAYER, Battle3D.Target.OPPONENT)
	_check(b.eaten.size() == 1 and b.discarded.is_empty(), "吃掉一盘 → 只进 eaten（空盘叠），不进 discarded")

	var g := _new_battle(74)
	_pin_deck(g, 2)
	g.hands[Battle3D.PLAYER] = ["discard"]
	g.apply(Battle3D.PLAYER, "discard", "plate")
	_check(g.eaten.is_empty() and g.discarded.size() == 1, "撤盘只进 discarded：没人吃就不该长出空盘")
	_check(g.invariant_ok(), "撤盘后不变量成立")

	## 一条完整账本 trace：装盘 → 吃辣 → 加菜 → 回锅
	var t := _new_battle(75)
	_pin_deck(t, 4)
	print("  trace 装盘    辣%d 水%d 罐%d 盘%d eaten%d" % [t.spicy_left, t.water_left, t.extra_stack.size(), t.plates_left(), t.eaten.size()])
	t.feed(Battle3D.PLAYER, Battle3D.Target.SELF)          ## 吃辣 → 换猫
	print("  trace 吃辣    辣%d 水%d 罐%d 盘%d eaten%d" % [t.spicy_left, t.water_left, t.extra_stack.size(), t.plates_left(), t.eaten.size()])
	_check(t.invariant_ok(), "吃辣后：5 盘 + 1 空盘 + 2 罐 = 8")
	t.current = Battle3D.AI
	t.phase = Battle3D.Phase.SEASON
	t.used = {0: {}, 1: {}}
	t.hands[Battle3D.AI] = ["extra"]
	t.apply(Battle3D.AI, "extra", "tail")
	print("  trace 加菜    辣%d 水%d 罐%d 盘%d 未知%d" % [t.spicy_left, t.water_left, t.extra_stack.size(), t.plates_left(), t.unknown_left])
	_check(t.invariant_ok(), "加菜后：6 盘 + 1 空盘 + 1 罐 = 8")
	var bnd := t.spicy_bounds()
	_check(bnd["min"] == 3 and bnd["max"] == 4, "公开辣数区间 [3,4]（罐里还剩 1 只，可能辣可能水）")

	t.current = Battle3D.PLAYER
	t.phase = Battle3D.Phase.SEASON
	t.used = {0: {}, 1: {}}
	t.hands[Battle3D.PLAYER] = ["recycle"]
	t.apply(Battle3D.PLAYER, "recycle", "tail", {"eaten_index": 0})
	print("  trace 回锅    辣%d 水%d 罐%d 盘%d eaten%d 未知%d" % [t.spicy_left, t.water_left, t.extra_stack.size(), t.plates_left(), t.eaten.size(), t.unknown_left])
	_check(t.spicy_left + t.water_left + t.unknown_left == t.plates_left(), "不变量 A：辣 + 水 + 扣碗 = 盘数")
	_check(t.plates_left() + t.eaten.size() + t.discarded.size() + t.extra_stack.size() == Battle3D.PLATES + Battle3D.EXTRA_TOTAL, "不变量 B：盘 + 空盘 + 撤盘 + 罐 = 8")
	_check(t.eaten.is_empty() and t.plates_left() == 7 and t.spicy_left == 4, "回锅把辣盘放回：队列 7、辣 4、空盘叠清空")



func _test_lock_and_milk() -> void:
	print("[锁喉与牛奶]")
	var b := _new_battle(81)
	_pin_deck(b, 2)
	b.hands[Battle3D.PLAYER] = ["lock"]
	b.apply(Battle3D.PLAYER, "lock", "opponent")
	_check(b.skip_next[Battle3D.AI], "锁喉标记对方跳过")
	_check(b.ledger.grudge == 2, "锁喉记 2 怨")

	b.used = {0: {}, 1: {}}          ## 绕过「同类每回合 1 张」，单独验证「不能叠加锁」
	b.hands[Battle3D.PLAYER] = ["lock"]
	var twice := b.apply(Battle3D.PLAYER, "lock", "opponent")
	_check(not twice["ok"] and twice["reason"].contains("锁住"), "无法连续锁两次")

	b.feed(Battle3D.PLAYER, Battle3D.Target.OPPONENT)
	_check(b.current == Battle3D.PLAYER, "被锁的一次投喂直接跳回自己")
	_check(b.skip_next[Battle3D.AI] == false, "跳过标记被消耗")

	var b2 := _new_battle(82)
	_pin_deck(b2, 2)
	b2.heat[Battle3D.PLAYER] = 0
	b2.hands[Battle3D.PLAYER] = ["milk"]
	_check(b2.apply(Battle3D.PLAYER, "milk", "self")["ok"] == false, "没上火不能喝冰奶")
	b2.heat[Battle3D.PLAYER] = 3
	b2.hands[Battle3D.PLAYER] = ["milk"]
	b2.apply(Battle3D.PLAYER, "milk", "self")
	_check(b2.heat[Battle3D.PLAYER] == 2, "冰奶上火 −1")

	b2.heat[Battle3D.AI] = 2
	b2.hands[Battle3D.PLAYER] = ["feed_milk"]
	b2.apply(Battle3D.PLAYER, "feed_milk", "opponent")
	_check(b2.heat[Battle3D.AI] == 1, "喂奶帮对方降 1 火")
	_check(b2.ledger.favor == 3, "喂奶记 3 恩")
	_check(b2.ledger.mood == Ledger3D.GOOD, "恩够了猫变乖巧")

# ---------------------------------------------------------------- 手牌与同类限制

func _test_limits() -> void:
	print("[手牌与同类限制]")
	var b := _new_battle(91)
	_pin_deck(b, 0)
	b.hands[Battle3D.PLAYER] = ["chili", "chili"]
	_check(b.apply(Battle3D.PLAYER, "chili", "plate")["ok"], "第一张辣椒可用")
	var second := b.apply(Battle3D.PLAYER, "chili", "plate")
	_check(not second["ok"] and second["reason"].contains("用过"), "同类每回合只能 1 张")

	b._begin_turn(Battle3D.PLAYER)                    ## 走一次真正的回合重置
	b.deck[0] = b._make_plate(Effects.WATER)          ## 换一张没封条的盘，排除干扰
	b.spicy_left = 0
	b.water_left = 6
	b.hands[Battle3D.PLAYER] = ["chili"]
	_check(b.apply(Battle3D.PLAYER, "chili", "plate")["ok"], "新回合同类限制解除")

	var b2 := _new_battle(92)
	b2.hands[Battle3D.PLAYER] = []
	for i in 5:
		b2._draw(Battle3D.PLAYER)
	_check(b2.hands[Battle3D.PLAYER].size() == 2, "手牌上限 2，抽多了也不进包")
	_check(b2.hands[Battle3D.AI].size() <= 2, "猫的手牌同样受限")

	var b3 := _new_battle(93)
	_pin_deck(b3, 2)
	b3.hands[Battle3D.PLAYER] = ["chili"]
	_check(b3.apply(Battle3D.PLAYER, "chili", "self")["ok"] == false, "辣椒的目标只能是盘子")
	_check(b3.apply(Battle3D.PLAYER, "chili", "plate")["ok"], "目标正确时可用")
	_check(b3.apply(Battle3D.PLAYER, "chili", "plate")["ok"] == false, "牌用掉后不能再用")

# ---------------------------------------------------------------- 账本迟滞

func _test_ledger() -> void:
	print("[账本与心情迟滞]")
	var l := Ledger3D.new()
	l.add(Ledger3D.GRUDGE, 4)
	_check(l.value() == -4 and l.mood == Ledger3D.FERAL, "怨到 −4 进入疯批")
	l.add(Ledger3D.FAVOR, 2)
	_check(l.value() == -2 and l.mood == Ledger3D.NORMAL, "回到 −2 退出疯批（迟滞）")
	l.add(Ledger3D.FAVOR, 4)
	_check(l.value() == 2 and l.mood == Ledger3D.GOOD, "恩到 +2 进入乖巧")
	l.add(Ledger3D.GRUDGE, 2)
	_check(l.value() == 0 and l.mood == Ledger3D.NORMAL, "掉到 0 退出乖巧")
	l.reset()
	_check(l.value() == 0 and l.mood == Ledger3D.NORMAL, "reset 清空")

# ---------------------------------------------------------------- AI

func _test_ai() -> void:
	print("[恶猫决策]")
	var b := _new_battle(101)
	_pin_deck(b, 2)
	b.hands[Battle3D.AI] = []
	b.phase = Battle3D.Phase.SEASON
	b.current = Battle3D.AI
	b.deck[0]["content"] = Effects.SPICY
	b.deck[0]["know"] = [-1, Effects.SPICY]
	var d := Ai3D.next_decision(b, rng)
	_check(d["action"] == "feed" and d["target"] == Battle3D.Target.OPPONENT, "已知辣：夹给对方")

	b.deck[0]["content"] = Effects.WATER
	b.deck[0]["know"] = [-1, Effects.WATER]
	d = Ai3D.next_decision(b, rng)
	_check(d["action"] == "feed" and d["target"] == Battle3D.Target.SELF, "已知水：自己吃")

	_pin_deck(b, 0)
	b.current = Battle3D.AI
	b.phase = Battle3D.Phase.SEASON
	b.hands[Battle3D.AI] = ["chili"]
	d = Ai3D.next_decision(b, rng)
	_check(d["action"] == "card" and d["card"] == "chili", "辣概率低：先加辣")
	if d["action"] == "card":
		_check(b.can_apply(Battle3D.AI, str(d["card"]), str(d["target"]))["ok"], "猫给的牌永远合法")
	else:
		_check(false, "猫给的牌永远合法（这一手给了投喂）")

	b.hands[Battle3D.AI] = ["milk"]
	b.heat[Battle3D.AI] = 2
	d = Ai3D.next_decision(b, rng)
	_check(d["action"] == "card" and d["card"] == "milk" and d["target"] == "self", "上火 2 先喝奶")

# ---------------------------------------------------------------- 200 局自动对局

func _test_auto_play() -> void:
	print("[200 局自动对局]")
	var gen := RandomNumberGenerator.new()
	gen.seed = 99
	var stuck := false
	var finished := 0
	var max_plates := 0
	for game in 200:
		var b := Battle3D.new(gen)
		b.start()
		var steps := 0
		while not b.over and steps < 800:
			steps += 1
			if b.current == Battle3D.PLAYER:
				_player_act(b, gen)
			else:
				var d := Ai3D.next_decision(b, gen)
				var res: Dictionary
				if d["action"] == "card":
					res = b.apply(Battle3D.AI, d["card"], d["target"], d.get("options", {}))
				else:
					res = b.feed(Battle3D.AI, d["target"])
				if not res["ok"]:
					res = b.feed(Battle3D.AI, Battle3D.Target.OPPONENT)
				if not res["ok"]:
					stuck = true
					break
			if b.heat[0] < 0 or b.heat[0] > Battle3D.HEAT_MAX:
				stuck = true
			if b.heat[1] < 0 or b.heat[1] > Battle3D.HEAT_MAX:
				stuck = true
			if b.hands[0].size() > 2 or b.hands[1].size() > 2:
				stuck = true
			if b.spicy_left < 0 or b.water_left < 0 or b.unknown_left < 0:
				stuck = true
			if not b.invariant_ok():
				stuck = true
			max_plates = maxi(max_plates, b.plates_left())
			if stuck:
				break
		if stuck:
			break
		if not b.over:
			stuck = true
			break
		finished += 1
	_check(not stuck, "200 局全部推进到结束（无死锁、无越界、手牌 ≤ 2）")
	_check(finished == 200, "200 局都分出胜负（实际 %d）" % finished)
	_check(max_plates <= 10, "队列长度始终受控（最大 %d）" % max_plates)

## 玩家侧随机合法行动：45% 概率先调味，然后投喂。
func _player_act(b: Battle3D, gen: RandomNumberGenerator) -> void:
	if not b.hands[Battle3D.PLAYER].is_empty() and gen.randf() < 0.45:
		var card_id: String = b.hands[Battle3D.PLAYER][gen.randi_range(0, b.hands[Battle3D.PLAYER].size() - 1)]
		var spec := CardDB.get_card(card_id)
		if spec != null and not spec.targets.is_empty():
			var target: String = spec.targets[0]
			if b.can_apply(Battle3D.PLAYER, card_id, target)["ok"]:
				b.apply(Battle3D.PLAYER, card_id, target)
				return
	var target2 := Battle3D.Target.SELF if gen.randf() < 0.5 else Battle3D.Target.OPPONENT
	b.feed(Battle3D.PLAYER, target2)



