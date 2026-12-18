extends SceneTree
## headless 规则自检（2D 版升级后）：
## godot --headless --path . --script res://tests/test_rules.gd
## 退出码 0 = 全部通过。

var fails := 0
var checks := 0
var rng := RandomNumberGenerator.new()

func _initialize() -> void:
	rng.seed = 20261202
	print("== 恶猫轮盘 2D 规则自检（恶魔轮盘基线）==")
	_test_loader()
	_test_hp_by_round()
	_test_run_rules()
	_test_sudden_death()
	_test_settlement()
	_test_reload_keeps_turn()
	_test_items()
	_test_item_limits()
	_test_ai_decisions()
	_test_tell()
	_test_match_flow()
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

func _new_battle(seed_value: int, hp_max := 4) -> Battle:
	var gen := RandomNumberGenerator.new()
	gen.seed = seed_value
	var b := Battle.new(gen, hp_max)
	b.start()
	return b

## 把枪膛钉死成指定序列（0 新鲜 / 1 过期），回到玩家行动、生命满、无道具状态干扰。
func _pin(b: Battle, chamber: Array) -> void:
	b.chamber = chamber.duplicate()
	b.chamber_index = 0
	b.knows_current = [false, false]
	b.known_suit = [-1, -1]
	b.known_pos = [{}, {}]
	b.skip_next = [false, false]
	b.buttered = [false, false]
	b.skipped = []
	b.sawed = [false, false]
	b.hp = [b.hp_max, b.hp_max]
	b.state = Rules.State.ACTION_SELECT
	b.current = Rules.PLAYER

## 经典第 N 局的干净对局：带上本场规则（断缆、道具池、血量全按规则来），生命回满。
func _classic_battle(round_index: int) -> Battle:
	var gen := RandomNumberGenerator.new()
	gen.seed = 20261200 + round_index
	var rules := RunRules.classic()
	rules.begin_run(gen)
	var b := Battle.new(gen)
	b.setup(rules, round_index)
	b.start()
	return b

## 数一数流水里有几行含某个词（用来断言「只播一次」）。
func _count_with(lines: Array, needle: String) -> int:
	var n := 0
	for line in lines:
		if str(line).find(needle) >= 0:
			n += 1
	return n

# ---------------------------------------------------------------- 装填

func _test_loader() -> void:
	print("[装填：2~8 条 / 必含新鲜与过期 / 不合规重抽]")
	var gen := RandomNumberGenerator.new()
	gen.seed = 7
	var ok := true
	var sizes := {}
	for i in 300:
		var pool := Loader.make_warehouse(gen)
		var stage := Loader.draw_stage(gen, pool)
		var chamber: Array = stage.chamber
		sizes[chamber.size()] = true
		if chamber.size() < Rules.CHAMBER_MIN or chamber.size() > Rules.CHAMBER_MAX:
			ok = false
			break
		if not Loader.is_valid(chamber):
			ok = false
			break
		if int(stage.fresh) + int(stage.expired) != chamber.size():
			ok = false
			break
	_check(ok, "300 次装填都在 2~8 条之间且必含新鲜与过期")
	_check(sizes.size() >= 5, "装填条数覆盖多个档位（%d 种）" % sizes.size())

	# 仓库里只剩新鲜 → 必须重抽到合格（触发兜底）
	var forced: Array = []
	for i in 16:
		forced.append(Rules.Suit.FRESH)
	var stage2 := Loader.draw_stage(gen, forced)
	_check(Loader.is_valid(stage2.chamber), "仓库只剩新鲜时也能凑出「至少一条过期」")
	_check(int(stage2.redraws) > 0, "不合格样本触发了重抽（%d 次）" % int(stage2.redraws))

	# 洗牌：同一次装填里顺序不是「先新鲜后过期」的固定排布
	var ordered := true
	for i in 50:
		var stage3 := Loader.draw_stage(gen, Loader.make_warehouse(gen))
		var first := int(stage3.chamber[0])
		for j in range(1, stage3.chamber.size()):
			if int(stage3.chamber[j]) != first:
				ordered = false
		if not ordered:
			break
	_check(not ordered, "装填顺序是洗过的（不是按类型排布）")

	# 道具抽取：2~4 张、上限 8
	var items := [[], []]
	Loader.refill(gen, items)
	_check(items[0].size() >= Rules.DRAW_MIN and items[0].size() <= Rules.DRAW_MAX, "玩家首发 2~4 张道具")
	_check(items[1].size() >= Rules.DRAW_MIN and items[1].size() <= Rules.DRAW_MAX, "猫首发 2~4 张道具")
	var seven: Array = []
	for i in 7:
		seven.append(Rules.GLOVES)
	var res := Loader.draw_items(gen, Rules.ITEM_POOL, seven, 4)
	_check(res.added.size() == 1 and int(res.discarded) == 3, "持有 7 张再抽 4 张：入包 1、丢弃 3（上限 8）")

	# 空池（经典第 1 局就是这个局面）：抽 0 张什么都不做，误传正数也只是全丢弃，不能崩
	var none := Loader.draw_items(gen, [], [], 0)
	_check(none.added.is_empty() and int(none.discarded) == 0, "空池抽 0 张：不入包、不丢弃")
	var over := Loader.draw_items(gen, [], [], 4)
	_check(over.added.is_empty() and int(over.discarded) == 4, "空池误抽 4 张：不崩，全部计为丢弃")

# ---------------------------------------------------------------- 每局生命

func _test_hp_by_round() -> void:
	print("[每局生命：2 / 4 / 6，首局固定 2]")
	_check(Rules.hp_max_for_round(1) == 2, "默认曲线第 1 局 2")
	_check(Rules.hp_max_for_round(2) == 4, "默认曲线第 2 局 4")
	_check(Rules.hp_max_for_round(3) == 6, "默认曲线第 3 局 6")
	var gen := RandomNumberGenerator.new()
	gen.seed = 5
	var flow := MatchFlow.new(gen)
	flow.start_match()
	var first := flow.hp_max()
	_check(flow.round_index == 1 and first == 2,
		"开局第 1 局、生命上限固定 2（实际 %d）" % first)
	_check(flow.battle.hp_max == first, "对局血量 = MatchFlow 报的上限")
	_check(flow.battle.hp[0] == first and flow.battle.hp[1] == first, "双方生命都回满且相等")
	_check(flow.battle.current == Rules.PLAYER, "每局玩家先手（猫是后手，负责装填）")

# ---------------------------------------------------------------- 规则层：模式 / 血量 / 道具阶梯

func _test_run_rules() -> void:
	print("[RunRules：经典 / 无尽 / 道具阶梯]")
	var gen := RandomNumberGenerator.new()
	gen.seed = 31

	# 经典：开局就把三局血量排好
	var classic := RunRules.classic()
	classic.begin_run(gen)
	var seq := classic.hp_sequence()
	_check(seq.size() == 3, "经典开局就把三局血量排好")
	_check(seq[0] == 2, "经典首局固定 2（实际 %d）" % seq[0])
	_check(seq[1] == 4 and seq[2] == 6, "经典第 2/3 局固定 4 / 6")
	_check(classic.next_hp_preview(1) == seq[1], "遮罩预告的「下一局上限」不是瞎猜")
	_check(classic.next_hp_preview(3) == -1, "最后一局之后没有下一局预告")
	_check(classic.rounds == 3 and classic.wins_needed == 3, "经典：三局、三局全胜才算通关")
	_check(classic.reload_first == -1, "经典：换弹后沿用上一发结果")
	_check(classic.chamber_min(3) == 2 and classic.chamber_max(3) == 8, "经典装填始终 2~8")

	# 抽张数固定 0 / 2 / 4：第 1 局空手，血量高低也不再临时加牌
	_check(classic.draw_min(1, 2) == 0 and classic.draw_max(1, 2) == 0, "经典第 1 局抽 0 张")
	_check(classic.draw_min(2, 4) == 2 and classic.draw_max(2, 4) == 2, "经典第 2 局固定 2 张")
	_check(classic.draw_min(3, 6) == 4 and classic.draw_max(3, 6) == 4, "经典第 3 局固定 4 张")
	_check(classic.draw_max(1, 2) == classic.draw_max(1, 6), "经典抽张数不看血量（已无脆局加成）")

	# 经典道具池：空 → 基础四张 → 全开七张
	_check(classic.items_for_round(1).is_empty(), "经典第 1 局桌上一张道具都没有")
	_check(classic.items_for_round(2).size() == 4, "经典第 2 局只有基础四张")
	_check(classic.items_for_round(3).size() == 7, "经典第 3 局全开 7 张")
	var base_pool: Array = classic.items_for_round(2)
	_check(base_pool.has(Rules.TISSUE) and base_pool.has(Rules.GLOVES)
		and base_pool.has(Rules.GUM) and base_pool.has(Rules.BUTTER),
		"基础四张 = 纸巾 / 手套 / 口香糖 / 黄油")
	_check(not base_pool.has(Rules.RED_CROSS) and not base_pool.has(Rules.HEADPHONES),
		"第 2 局还没有大红叉与耳机")
	_check(classic.items_for_round(3).has(Rules.SAUSAGE)
		and classic.items_for_round(3).has(Rules.HEADPHONES)
		and classic.items_for_round(3).has(Rules.RED_CROSS), "第 3 局三张解锁牌全在")
	var unlock: Array = Rules.ITEM_UNLOCK
	_check(unlock[0] == Rules.RED_CROSS and unlock[1] == Rules.HEADPHONES
		and unlock[2] == Rules.SAUSAGE, "解锁顺序：大红叉 → 耳机 → 火腿肠")

	# 无尽：首轮 3、之后 2~5 游走、封顶 5
	var egen := RandomNumberGenerator.new()
	egen.seed = 41
	var endless := RunRules.endless()
	endless.begin_run(egen)
	_check(endless.hp_for_round(1, egen) == 3, "无尽首轮 3 点生命")
	_check(endless.rounds == -1 and endless.wins_needed == 0, "无尽：不限局数、没有通关条件")
	_check(endless.reload_first == Rules.PLAYER, "无尽：每次装填后由玩家先手")
	_check(endless.next_hp_preview(3) == -1, "无尽不预告下一轮血量")
	_check(endless._walk_hp(2, egen) == 3, "2 血必定回升到 3（不会连着两轮 2）")

	var walk := RunRules.endless()
	walk.begin_run(egen)
	var counts := {2: 0, 3: 0, 4: 0, 5: 0}
	var total := 3000
	var lo := 99
	var hi := 0
	for i in total:
		var v := walk.hp_for_round(i + 1, egen)
		counts[v] = int(counts.get(v, 0)) + 1
		lo = mini(lo, v)
		hi = maxi(hi, v)
	_check(lo >= 2 and hi <= 5, "无尽血量恒在 2~5（实际 %d~%d）" % [lo, hi])
	var share2 := float(counts[2]) / float(total)
	_check(share2 >= 0.09 and share2 <= 0.20, "2 血长期占比约 1/7（实际 %.3f）" % share2)
	_check(counts[2] <= counts[3] and counts[2] <= counts[4] and counts[2] <= counts[5],
		"2 血是四种血量里出现最少的")

	# 无尽道具阶梯与装填曲线
	_check(endless.items_for_round(1).size() == 4, "无尽第 1 轮 4 张")
	_check(endless.items_for_round(2).size() == 5, "无尽第 2 轮 5 张")
	_check(endless.items_for_round(3).size() == 6, "无尽第 3 轮 6 张")
	_check(endless.items_for_round(4).size() == 7, "无尽第 4 轮全开")
	_check(endless.items_for_round(1) == Rules.ITEM_BASE, "无尽第 1 轮只有基础四张")
	_check(endless.items_for_round(2).has(Rules.RED_CROSS), "无尽第 2 轮先放大红叉")
	_check(endless.items_for_round(3).has(Rules.HEADPHONES)
		and not endless.items_for_round(3).has(Rules.SAUSAGE), "无尽第 3 轮上耳机、火腿肠还没到")
	var endless_full: Array = endless.items_for_round(4)
	_check(endless_full.has(Rules.RED_CROSS) and endless_full.has(Rules.HEADPHONES)
		and endless_full.has(Rules.SAUSAGE), "无尽第 4 轮三张解锁牌全在")
	_check(endless.chamber_min(1) == 2 and endless.chamber_max(1) == 8, "无尽第 1 轮装填 2~8")
	_check(endless.chamber_min(7) == 5, "无尽第 7 轮装填下限抬到 5")
	# 无尽仍是 2~4 的区间，且薄血轮次各多抽 1 张（脆局保护只留在无尽）
	_check(endless.draw_min(1, 3) == 2 and endless.draw_max(1, 3) == 4, "无尽 3 血轮抽 2~4 张")
	_check(endless.draw_min(1, 2) == 3 and endless.draw_max(1, 2) == 5, "无尽 2 血轮各多抽 1 张（3~5）")

	# 「继续」加码：三连胜后 +1，封顶 HP_BONUS_MAX（5 → 7）；经典不吃这个加成。
	var bonus := RunRules.endless()
	bonus.begin_run(egen)
	_check(bonus.hp_bonus == 0, "加码：开局没有加成")
	bonus.bump_hp()
	_check(bonus.hp_bonus == 1, "加码：继续一次 → +1")
	bonus.bump_hp()
	bonus.bump_hp()
	_check(bonus.hp_bonus == RunRules.HP_BONUS_MAX, "加码：封顶 +2（不会无限涨）")
	var bhi := 0
	for i in 400:
		bhi = maxi(bhi, bonus.hp_for_round(i + 1, egen))
	_check(bhi == RunRules.HP_ENDLESS_CAP + RunRules.HP_BONUS_MAX,
		"加码：血量上限真的抬到 7（实际最高 %d）" % bhi)
	var classic_bump := RunRules.classic()
	classic_bump.begin_run(egen)
	classic_bump.bump_hp()
	_check(classic_bump.hp_bonus == 0, "加码：经典调 bump_hp() 不生效（血量序列开局就排死了）")

	# 同名上限：小池里不会堆成一片同名牌
	var it := RandomNumberGenerator.new()
	it.seed = 51
	var bag: Array = []
	var worst := 0
	for i in 60:
		var res := Loader.draw_items(it, Rules.ITEM_BASE, bag, 4)
		for id in res.added:
			bag.append(id)
		for id in bag:
			var n := 0
			for other in bag:
				if other == id:
					n += 1
			worst = maxi(worst, n)
		if bag.size() >= Rules.ITEM_CAP - 1:
			bag = []
	_check(worst <= Rules.ITEM_SAME_CAP, "同名道具最多 %d 张（实测最多 %d 张）" % [Rules.ITEM_SAME_CAP, worst])

	# 接线：Battle 真的按规则取血量 / 道具池 / 装填区间 / 换弹先手
	var bgen := RandomNumberGenerator.new()
	bgen.seed = 77
	var eb := Battle.new(bgen)
	eb.setup(RunRules.endless(), 5)
	eb.start()
	_check(eb.hp_max >= 2 and eb.hp_max <= 5, "无尽第 5 轮的血量在 2~5（实际 %d）" % eb.hp_max)
	_check(eb.hp[0] == eb.hp_max and eb.hp[1] == eb.hp_max, "无尽双方同血、一起回满")
	_check(eb.item_pool().size() == 7, "无尽第 5 轮道具池全开 7 张（实际 %d）" % eb.item_pool().size())
	_check(eb.chamber_min() == 4, "无尽第 5 轮装填下限抬到 4")
	_check(eb.chamber.size() >= eb.chamber_min() and eb.chamber.size() <= eb.chamber_max(),
		"实际装填量落在本轮区间里（%d 条）" % eb.chamber.size())
	_check(eb._reload_first(Rules.AI) == Rules.PLAYER, "无尽：换弹后由玩家先手（覆盖上一发结果）")

	var cb := Battle.new(bgen)
	var cr := RunRules.classic()
	cr.begin_run(bgen)
	cb.setup(cr, 1)
	cb.start()
	_check(cb.item_pool().is_empty(), "经典第 1 局的对局里道具池是空的")
	_check(cb.items[0].is_empty() and cb.items[1].is_empty(), "经典第 1 局开局双方都没有道具")
	_check(cb.draw_min() == 0 and cb.draw_max() == 0, "经典第 1 局抽 0 张（空池不会崩）")
	_check(cb.chamber_min() == Rules.CHAMBER_MIN and cb.chamber_max() == Rules.CHAMBER_MAX,
		"经典装填区间仍是 2~8")
	_check(cb._reload_first(Rules.AI) == Rules.AI, "经典：换弹后沿用上一发结果")

	# 第 3 局：全开七张池、开局各 4 张 —— 冒烟常在第 1 局就判负，这条把最后一段补上
	var c3 := Battle.new(bgen)
	var cr3 := RunRules.classic()
	cr3.begin_run(bgen)
	c3.setup(cr3, 3)
	c3.start()
	_check(c3.item_pool().size() == 7, "经典第 3 局的道具池全开 7 张")
	_check(c3.items[0].size() == 4 and c3.items[1].size() == 4, "经典第 3 局开局双方各 4 张")

# ---------------------------------------------------------------- 断缆（sudden death）

func _test_sudden_death() -> void:
	print("[断缆：第 3 局褪色电量 → 回血失效，伤害照常 1 点（不再一击必杀）]")
	var classic := RunRules.classic()
	classic.begin_run(rng)
	_check(classic.cable_cut_at(1) == 0 and classic.cable_cut_at(2) == 0, "经典前两局没有缆线")
	_check(Rules.HP_FADED == 2 and classic.cable_cut_at(3) == 2, "经典第 3 局的断缆线 = 最后 2 格褪色电量")
	_check(classic.cable_cut_at(4) == 0, "经典没有第 4 局，缆线也归零")
	_check(classic.items_for_round(3).has(Rules.GUM), "第 3 局道具池里仍发口香糖（只废不删）")

	var endless_rules := RunRules.endless()
	endless_rules.begin_run(rng)
	_check(endless_rules.cable_cut_at(3) == 0 and endless_rules.cable_cut_at(9) == 0,
		"无尽没有缆线（原版 Double or Nothing 也没有）")

	# 第 3 局 6 血：扣到 3 还没断，扣到 2 就断
	var b := _classic_battle(3)
	_pin(b, [1, 1, 1, 0, 0, 0])
	_check(b.cable_cut_at() == Rules.HP_FADED, "带规则的第 3 局认得断缆线")
	b.hp = [3, 6]
	b.items = [[Rules.GUM], []]
	_check(not b.in_sudden_death(Rules.PLAYER), "3/6 还没断缆")
	_check(b.item_usable(Rules.PLAYER, Rules.GUM).ok, "断缆前口香糖照常可用")

	b.hp = [2, 6]
	_check(b.in_sudden_death(Rules.PLAYER), "掉到 2/6 = 只剩褪色电量，已断缆")
	var gum := b.item_usable(Rules.PLAYER, Rules.GUM)
	_check(gum.ok, "断缆后口香糖**仍可点**：能吃，只是回不上血")
	var used := b.use_item(Rules.GUM)
	_check(used.ok and not bool(used.get("healed", true)),
		"断缆后嚼下去：成功，但 healed = false（演出层据此跳「?」）")
	_check(not b.items[Rules.PLAYER].has(Rules.GUM), "牌照样被吃掉（不是卡在手里）")
	_check(int(b.hp[Rules.PLAYER]) == 2, "血一点没涨")

	# 断缆后**不再一击必杀**：伤害照常 1 点（第 3 局双方都是 6 点血，一发一发打）
	b = _classic_battle(3)
	_pin(b, [1, 0, 0, 0])
	b.hp = [2, 6]
	var res := b.request_shoot(Rules.Target.SELF)
	_check(int(b.hp[Rules.PLAYER]) == 1, "断缆后自射过期：只掉 1 点（2 → 1）")
	_check(int(res.get("damage", 0)) == Rules.DAMAGE, "伤害上报 Rules.DAMAGE，不是「剩下的全部」")
	_check(not res.has("lethal") and not bool(res.get("round_over", false)),
		"不再有 lethal，本局也不结束")

	b = _classic_battle(3)
	_pin(b, [1, 0, 0, 0])
	b.hp = [6, 2]
	res = b.request_shoot(Rules.Target.ENEMY)
	_check(int(b.hp[Rules.AI]) == 1 and not bool(res.get("round_over", false)),
		"断缆后射对面：同样只掉 1 点（6 → 1 之前先掉到 1）")

	b = _classic_battle(3)
	_pin(b, [0, 1, 0, 0])
	b.hp = [2, 6]
	res = b.request_shoot(Rules.Target.SELF)
	_check(int(b.hp[Rules.PLAYER]) == 2 and not bool(res.get("round_over", false)),
		"断缆后打自己一发新鲜：不掉血，也不结束")

	# 剪线那一刻：只播一次，且进流水（说的是「回血失效」，不是「致命」）
	var log_lines: Array = []
	b = _classic_battle(3)
	b.logged.connect(func(t: String) -> void: log_lines.append(t))
	_pin(b, [1, 1, 0, 0, 0, 0])
	b.hp = [3, 6]
	res = b.request_shoot(Rules.Target.SELF)
	_check(int(res.get("cut", -1)) == Rules.PLAYER, "刚跨进褪色电量：结果里带上是哪一侧断缆")
	_check(_count_with(log_lines, "褪色电量") == 1, "断缆那一刻流水只记一条")
	b.current = Rules.PLAYER
	b.state = Rules.State.ACTION_SELECT
	b.request_shoot(Rules.Target.SELF)
	_check(_count_with(log_lines, "褪色电量") == 1, "之后每一发都不再重复宣布剪线")
	_check(_count_with(log_lines, "致命") == 0, "流水里不再出现「致命」（一击必杀已废弃）")

	# 规则不许泄漏到第 2 局和无尽
	var r2 := _classic_battle(2)
	_pin(r2, [1, 1, 1, 1])
	r2.hp = [2, 4]
	r2.items = [[Rules.GUM], []]
	_check(not r2.in_sudden_death(Rules.PLAYER) and r2.item_usable(Rules.PLAYER, Rules.GUM).ok,
		"第 2 局打到 2/4 照样能回血（断缆只属于最后一局）")

	var gen := RandomNumberGenerator.new()
	gen.seed = 20261205
	var erules := RunRules.endless()
	erules.begin_run(gen)
	var eb := Battle.new(gen)
	eb.setup(erules, 9)
	eb.start()
	_pin(eb, [1, 1, 1, 1])
	eb.hp = [1, eb.hp_max]
	eb.items = [[Rules.GUM], []]
	_check(not eb.in_sudden_death(Rules.PLAYER) and eb.item_usable(Rules.PLAYER, Rules.GUM).ok,
		"无尽第 9 轮薄血照样能回血（无尽没有缆线）")

	# 猫也不会对着断缆的一方嚼口香糖
	b = _classic_battle(3)
	_pin(b, [1, 0, 0, 0])
	b.hp = [6, 2]
	b.items = [[], [Rules.GUM]]
	b.current = Rules.AI
	var d := Ai.next_decision(b, rng)
	_check(d.action != "item" or str(d.item) != Rules.GUM, "断缆后 AI 不会去嚼那张没用的口香糖")

# ---------------------------------------------------------------- 结算表

func _test_settlement() -> void:
	print("[四格结算表]")
	var b := _new_battle(11, 4)
	_pin(b, [1, 0, 0, 0])
	b.request_shoot(Rules.Target.ENEMY)
	_check(b.hp[Rules.AI] == 3 and b.hp[Rules.PLAYER] == 4, "过期 × 射对面：对方 -1")
	_check(b.current == Rules.AI, "过期 × 射对面：换人")

	b = _new_battle(12, 4)
	_pin(b, [1, 0, 0, 0])
	b.request_shoot(Rules.Target.SELF)
	_check(b.hp[Rules.PLAYER] == 3 and b.hp[Rules.AI] == 4, "过期 × 射自己：自扣 1")
	_check(b.current == Rules.AI, "过期 × 射自己：换人")

	b = _new_battle(13, 4)
	_pin(b, [0, 1, 0, 0])
	b.request_shoot(Rules.Target.ENEMY)
	_check(b.hp[Rules.AI] == 4 and b.hp[Rules.PLAYER] == 4, "新鲜 × 射对面：不扣血")
	_check(b.current == Rules.AI, "新鲜 × 射对面：换人")

	b = _new_battle(14, 4)
	_pin(b, [0, 1, 0, 0])
	b.request_shoot(Rules.Target.SELF)
	_check(b.hp[Rules.PLAYER] == 4 and b.hp[Rules.AI] == 4, "新鲜 × 射自己：不扣血")
	_check(b.current == Rules.PLAYER and b.state == Rules.State.ACTION_SELECT, "新鲜 × 射自己：额外回合")

	# 局终：生命归零
	b = _new_battle(15, 2)
	_pin(b, [1, 0])
	b.hp = [2, 1]
	var res := b.request_shoot(Rules.Target.ENEMY)
	_check(b.state == Rules.State.ROUND_OVER, "生命 ≤ 0 立即局终")
	_check(res.get("round_over", false) and int(res.result.winner) == Rules.PLAYER, "对方死亡 → 玩家拿下本局")

	b = _new_battle(16, 2)
	_pin(b, [1, 0])
	b.hp[Rules.PLAYER] = 1
	b.request_shoot(Rules.Target.SELF)
	_check(b.state == Rules.State.ROUND_OVER and b.hp[Rules.PLAYER] == 0, "自射致死同样局终，且生命不为负")

# ---------------------------------------------------------------- 重装 / 行动权

func _test_reload_keeps_turn() -> void:
	print("[弹尽重装与行动权]")
	var b := _new_battle(21, 4)
	_pin(b, [0])
	b.request_shoot(Rules.Target.SELF)
	_check(b.chamber.size() >= Rules.CHAMBER_MIN and b.chamber_index == 0, "最后一条打空后重新装填")
	_check(Loader.is_valid(b.chamber), "重装的薄荷仍然必含新鲜与过期")
	_check(b.current == Rules.PLAYER and b.state == Rules.State.ACTION_SELECT, "新鲜自射后弹尽重装：本方继续")

	b = _new_battle(22, 4)
	_pin(b, [0])
	b.request_shoot(Rules.Target.ENEMY)
	_check(b.current == Rules.AI and b.state == Rules.State.ACTION_SELECT, "新鲜射敌后弹尽重装：行动权归对方")

# ---------------------------------------------------------------- 七张道具

func _test_items() -> void:
	print("[七张道具]")
		# 纸巾（手锯）：下一枪 +1，打自己也一样，打完失效
	var b := _new_battle(31, 6)
	_pin(b, [1, 1, 0, 0])
	b.items[Rules.PLAYER] = [Rules.TISSUE]
	_check(b.use_item(Rules.TISSUE).ok, "纸巾可用")
	_check(b.sawed[Rules.PLAYER] == true, "纸巾：下一枪进入加伤状态")
	_check(not b.item_usable(Rules.PLAYER, Rules.TISSUE).ok, "已加伤时纸巾禁用（不能叠加）")
	b.request_shoot(Rules.Target.ENEMY)
	_check(b.hp[Rules.AI] == 4, "打对面：过期 2 点（6 → 4）")
	_check(b.sawed[Rules.PLAYER] == false, "开完这一枪，加伤失效")

	# 手锯对「打自己」同样生效
	b = _new_battle(38, 6)
	_pin(b, [1, 0, 0])
	b.items[Rules.PLAYER] = [Rules.TISSUE]
	b.use_item(Rules.TISSUE)
	b.request_shoot(Rules.Target.SELF)
	_check(b.hp[Rules.PLAYER] == 4, "打自己：过期同样扣 2 点（6 → 4）")

	# 风味口香糖
	b = _new_battle(32, 4)
	_pin(b, [0, 1, 0])
	b.hp[Rules.PLAYER] = 2
	b.items[Rules.PLAYER] = [Rules.GUM]
	_check(b.use_item(Rules.GUM).ok, "口香糖可用")
	_check(b.hp[Rules.PLAYER] == 3, "口香糖回 1 点生命")
	b.hp[Rules.PLAYER] = 4
	b.items[Rules.PLAYER] = [Rules.GUM]
	_check(not b.item_usable(Rules.PLAYER, Rules.GUM).ok, "满血时口香糖禁用")

	# 黄油：对方整个回合被跳过
	b = _new_battle(33, 4)
	_pin(b, [0, 1, 0, 0])
	b.items[Rules.PLAYER] = [Rules.BUTTER]
	b.use_item(Rules.BUTTER)
	b.request_shoot(Rules.Target.ENEMY)
	_check(b.current == Rules.PLAYER and b.state == Rules.State.ACTION_SELECT, "黄油：对方整个回合被跳过")
	_check(b.skip_next[Rules.AI] == false, "黄油标记被消耗")
	_check(b.skipped == [Rules.AI], "黄油：被跳过的人记进 skipped，播报权交给 main")
	b.request_shoot(Rules.Target.SELF)      ## 第 2 发没跳过谁，名单要清空
	_check(b.skipped.is_empty(), "黄油：跳过名单不跨回合累积")

	# 黄油不能连围：跳过对面之后、它还没真的行动，这段时间内不能再围它 ——
	# 否则「跳过 → 自己多一回合 → 再围 → 再跳过」能把对面锁到弹匣打空。
	b = _new_battle(37, 6)
	_pin(b, [1, 1, 1, 1])
	b.items[Rules.PLAYER] = [Rules.BUTTER, Rules.BUTTER]
	_check(b.use_item(Rules.BUTTER).ok, "黄油：围住对面")
	_check(b.buttered[Rules.AI], "黄油：围困记录挂上")
	b.request_shoot(Rules.Target.ENEMY)              ## 猫被跳过，回到玩家
	var late := b.item_usable(Rules.PLAYER, Rules.BUTTER)
	_check(not late.ok, "黄油：它还没行动，不能再围（%s）" % late.reason)
	b.request_shoot(Rules.Target.ENEMY)              ## 这一枪猫真的接回合
	_check(b.current == Rules.AI, "黄油：跳过只买一回合，第二枪后确实换人")
	_check(b.buttered[Rules.AI] == false, "黄油：它动过了，围困记录作废")
	b.request_shoot(Rules.Target.ENEMY)              ## 猫开枪，回到玩家
	_check(b.current == Rules.PLAYER, "黄油：一枪换回玩家")
	_check(b.item_usable(Rules.PLAYER, Rules.BUTTER).ok, "黄油：对面行动过，可以重新围")

	# 规则层不再自己播「被黄油围住」：这句原先在 request_shoot() 内部发出，
	# 紧跟其后的「开枪结果」会当场覆盖，玩家一帧都看不到（现在由 main._after_skips 播）。
	b = _new_battle(36, 4)
	_pin(b, [0, 1, 0, 0])
	b.items[Rules.PLAYER] = [Rules.BUTTER]
	var heard: Array = []
	b.notice.connect(func(t: String) -> void: heard.append(t))
	b.use_item(Rules.BUTTER)
	b.request_shoot(Rules.Target.ENEMY)
	var leaked := ""
	for t in heard:
		if str(t).contains("黄油围住"):
			leaked = str(t)
	_check(leaked == "", "黄油：规则层不再抢 notice 说「被围住」")
	_check(b.skipped == [Rules.AI], "黄油：跳过名单能交到 main 手里")

	# 黄油不跨弹匣：围住后把这一弹匣打空，重装时必须解围
	# （否则「围住 → 打空 → 重装」会让对方在新弹匣的第一回合又被跳一次，一张黄油收两回合）
	b = _new_battle(35, 4)
	_pin(b, [0, 1])
	b.items[Rules.PLAYER] = [Rules.BUTTER]
	_check(b.use_item(Rules.BUTTER).ok, "黄油：围住对方")
	_check(b.skip_next[Rules.AI], "黄油：围住标记已挂上")
	b.request_shoot(Rules.Target.SELF)      ## 第 1 发新鲜自射 → 额外回合，围住标记还留着
	_check(b.current == Rules.PLAYER and b.skip_next[Rules.AI], "黄油：自射新鲜不消耗围住标记")
	_check(bool(b.request_shoot(Rules.Target.SELF).get("reloaded", false)), "打空弹匣触发重装")
	_check(b.skip_next[Rules.PLAYER] == false and b.skip_next[Rules.AI] == false, "黄油不跨弹匣：重装即解围")
	_check(b.current == Rules.AI and b.state == Rules.State.ACTION_SELECT, "重装后的先手没有被残留标记跳掉")
	_check(b.skipped.is_empty(), "黄油：重装解围不产生跳过名单")

	# 手套：看当前这一条
	b = _new_battle(34, 4)
	_pin(b, [1, 0, 0])
	b.items[Rules.PLAYER] = [Rules.GLOVES]
	b.use_item(Rules.GLOVES)
	_check(b.known_suit_of(Rules.PLAYER) == Rules.Suit.EXPIRED, "手套：看到当前是过期")
	_check(not b.item_usable(Rules.PLAYER, Rules.GLOVES).ok, "已知时手套禁用")
	_check(b.known_suit_of(Rules.AI) == -1, "手套是私知，对手不知道")

	# 手套 + 大红叉：弹出后「当前」换了一条，旧结论必须作废
	# （否则旧真假会被贴到新条上：UI 显示错的颜色，AI 的 known_suit_of 也会拿旧值去决策）
	b = _new_battle(44, 4)
	_pin(b, [1, 1, 0])
	b.items[Rules.PLAYER] = [Rules.GLOVES, Rules.RED_CROSS]
	b.use_item(Rules.GLOVES)
	_check(b.known_suit_of(Rules.PLAYER) == Rules.Suit.EXPIRED, "手套 + 大红叉：先确认当前是过期")
	b.use_item(Rules.RED_CROSS)
	_check(b.chamber_index == 1, "手套 + 大红叉：当前条被弹出，移到第 2 条")
	_check(not b.knows_current[Rules.PLAYER] and b.known_suit_of(Rules.PLAYER) == -1,
		"手套 + 大红叉：弹出后不再自称知道新的当前条")
	_check(b.known_suit_of(Rules.AI) == -1, "手套 + 大红叉：对手同样不知道")

	# 火腿肠：翻转当前状态。**只改，不揭示** ——
	# 翻转是双射，翻完告诉你结果 = 顺便告诉你原来是什么 = 白送一次手套。
	b = _new_battle(35, 4)
	_pin(b, [0, 1, 0])
	b.items[Rules.PLAYER] = [Rules.SAUSAGE]
	b.use_item(Rules.SAUSAGE)
	_check(int(b.chamber[0]) == Rules.Suit.EXPIRED, "火腿肠：新鲜翻成过期")
	_check(b.known_suit_of(Rules.PLAYER) == -1, "火腿肠：原本不知道 → 翻完仍然不知道（不代替手套）")

	# 原本就知道（手套看过）→ 翻完才配知道新色
	b = _new_battle(35, 4)
	_pin(b, [0, 1, 0])
	b.items[Rules.PLAYER] = [Rules.GLOVES, Rules.SAUSAGE]
	b.use_item(Rules.GLOVES)
	_check(b.known_suit_of(Rules.PLAYER) == Rules.Suit.FRESH, "火腿肠：手套先看过 → 知道是新鲜")
	b.use_item(Rules.SAUSAGE)
	_check(int(b.chamber[0]) == Rules.Suit.EXPIRED, "火腿肠：翻成过期")
	_check(b.known_suit_of(Rules.PLAYER) == Rules.Suit.EXPIRED, "火腿肠：原本知道 → 翻完知道新色")
	_check(b.known_pos[Rules.AI].is_empty(), "火腿肠：翻完对面一条都不知道")

	# 耳机：随机曝一条剩余薄荷
	b = _new_battle(36, 4)
	_pin(b, [1, 0, 1, 0])
	b.items[Rules.PLAYER] = [Rules.HEADPHONES]
	b.use_item(Rules.HEADPHONES)
	_check(b.known_pos[Rules.PLAYER].size() == 1, "耳机：揭示剩余某一条")
	var keys: Array = b.known_pos[Rules.PLAYER].keys()
	var idx: int = int(keys[0])
	_check(int(b.known_pos[Rules.PLAYER][idx]) == int(b.chamber[idx]), "耳机：报的位置与真假一致")

		# 大红叉拒绝（= 啤酒）：弹出当前这一条并公开，回合不结束
	b = _new_battle(37, 4)
	_pin(b, [1, 0, 0])
	b.items[Rules.PLAYER] = [Rules.RED_CROSS]
	var ejected := b.use_item(Rules.RED_CROSS)
	_check(bool(ejected.get("ejected", false)), "大红叉：返回「弹出」标记")
	_check(int(ejected.get("suit", -1)) == Rules.Suit.EXPIRED, "大红叉：公开弹出的是过期")
	_check(b.chamber_index == 1, "大红叉：消耗掉当前这一条")
	_check(b.current == Rules.PLAYER and b.state == Rules.State.ACTION_SELECT, "大红叉：回合不结束，仍是本人")
	_check(b.items[Rules.PLAYER].is_empty(), "大红叉：牌被消耗")

	# 弹出最后一条：重装后仍由本人继续
	b = _new_battle(39, 4)
	_pin(b, [0])
	b.items[Rules.PLAYER] = [Rules.RED_CROSS]
	b.use_item(Rules.RED_CROSS)
	_check(b.chamber.size() >= Rules.CHAMBER_MIN and b.chamber_index == 0, "大红叉弹空：重新装填")
	_check(b.current == Rules.PLAYER and b.state == Rules.State.ACTION_SELECT, "大红叉弹空：还是本人继续")

# ---------------------------------------------------------------- 道具规则

func _test_item_limits() -> void:
	print("[道具规则：牌是消耗品可连用 / 上限 8 / 局间清空]")
	var b := _new_battle(41, 4)
	_pin(b, [0, 1, 0, 0])
	b.hp[Rules.PLAYER] = 2
	b.items[Rules.PLAYER] = [Rules.GUM, Rules.GUM]
	_check(b.use_item(Rules.GUM).ok, "第一张口香糖可用")
	var second := b.use_item(Rules.GUM)
	_check(second.ok and int(b.hp[Rules.PLAYER]) == 4, "口香糖能连吃：2 → 4")
	_check(b.items[Rules.PLAYER].size() == 0, "两颗都吃掉了")

	var full: Array = []
	for i in Rules.ITEM_CAP:
		full.append(Rules.GLOVES)
	var res := Loader.draw_items(rng, Rules.ITEM_POOL, full, 2)
	_check(res.added.is_empty() and int(res.discarded) == 2, "道具格满 8 张时再抽全部丢弃")

	var gen := RandomNumberGenerator.new()
	gen.seed = 77
	var flow := MatchFlow.new(gen)
	flow.start_match()
	flow.battle.items[Rules.PLAYER] = ["a", "b", "c", "d", "e", "f", "g", "h"]
	flow.score = [1, 0]
	_check(flow.next_round(), "1:0 后可以进入下一局")
	_check(flow.round_index == 2 and flow.battle.hp_max == 4, "第 2 局生命上限 4")
	_check(flow.battle.items[Rules.PLAYER].size() == 2, "局间清空道具后第 2 局固定发 2 张")

# ---------------------------------------------------------------- 猫的决策

func _test_ai_decisions() -> void:
	print("[猫的决策]")
	var b := _new_battle(51, 6)
	_pin(b, [1, 0, 0])
	b.current = Rules.AI
	b.items = [[], []]
	var d := Ai.next_decision(b, rng)
	_check(d.action == "shoot" and int(d.target) == Rules.Target.SELF, "6 血、P=1/3 ≤ 50%：敢赌，自射")

	b = _new_battle(52, 6)
	_pin(b, [1, 1, 1, 0])
	b.current = Rules.AI
	b.items = [[], []]
	d = Ai.next_decision(b, rng)
	_check(int(d.target) == Rules.Target.ENEMY, "6 血、P=75% > 50%：不赌，射对面")

	b = _new_battle(53, 2)
	_pin(b, [1, 1, 0])
	b.current = Rules.AI
	b.hp[Rules.AI] = 1
	b.items = [[], []]
	d = Ai.next_decision(b, rng)
	_check(int(d.target) == Rules.Target.ENEMY, "1 血未知弹：永不赌")

	b = _new_battle(54, 4)
	_pin(b, [0, 0, 0, 0])
	b.current = Rules.AI
	b.items = [[], []]
	d = Ai.next_decision(b, rng)
	_check(int(d.target) == Rules.Target.SELF, "剩余全新鲜：自射白赚回合")

	b = _new_battle(55, 4)
	_pin(b, [1, 0, 0])
	b.current = Rules.AI
	b.hp[Rules.AI] = 2
	b.items = [[], [Rules.GUM]]
	d = Ai.next_decision(b, rng)
	_check(d.action == "item" and d.item == Rules.GUM, "残血先嚼口香糖")

	b = _new_battle(56, 4)
	_pin(b, [1, 0, 0])
	b.current = Rules.AI
	b.items = [[], [Rules.GLOVES]]
	d = Ai.next_decision(b, rng)
	_check(d.action == "item" and d.item == Rules.GLOVES, "不知道当前这一条：先戴手套")

	b = _new_battle(57, 4)
	_pin(b, [1, 0, 0])
	b.current = Rules.AI
	b.knows_current[Rules.AI] = true
	b.known_suit[Rules.AI] = Rules.Suit.EXPIRED
	b.items = [[], [Rules.BUTTER]]
	d = Ai.next_decision(b, rng)
	_check(d.action == "item" and d.item == Rules.BUTTER, "确定过期 + 对面满血：先围住对方")

# ---------------------------------------------------------------- 演出

func _test_tell() -> void:
	print("[演出与诈术]")
	_check(Tell.correct_emotion("attack") == Rules.EM_ALERT, "过期攻击 → alert（攻击前摇）")
	_check(Tell.correct_emotion("waste") == Rules.EM_COLD, "新鲜敷衍 → cold")
	_check(Tell.betray_emotion("attack") == Rules.EM_PRETEND, "诈术：攻击演成若无其事")
	_check(Tell.betray_emotion("waste") == Rules.EM_EDGE, "诈术：敷衍演成绷紧")
	for intent in ["attack", "waste", "item", "fake"]:
		var out := Tell.decide(intent, 6, rng)
		_check(out.text.length() > 0 and Rules.EMOTIONS.has(out.emotion), "意图 %s 的演出文案非空且表情合法" % intent)
	var gen := RandomNumberGenerator.new()
	gen.seed = 123
	var n := 20000
	var betrayed6 := 0
	var betrayed1 := 0
	for i in n:
		if Tell.decide("attack", 6, gen).betrayed:
			betrayed6 += 1
		if Tell.decide("attack", 1, gen).betrayed:
			betrayed1 += 1
	var r6 := float(betrayed6) / float(n)
	var r1 := float(betrayed1) / float(n)
	_check(absf(r6 - float(Rules.BETRAY_RATE[6])) <= 0.02, "6 血诈术率 %.3f ≈ 0.30" % r6)
	_check(absf(r1 - float(Rules.BETRAY_RATE[1])) <= 0.02, "1 血诈术率 %.3f ≈ 0.15" % r1)

# ---------------------------------------------------------------- 三局全胜

func _test_match_flow() -> void:
	print("[三局全胜 / 前两局救回 · 第 3 局才真死]")
	var gen := RandomNumberGenerator.new()
	gen.seed = 91
	var flow := MatchFlow.new(gen)
	flow.start_match()
	for i in 3:
		flow.battle.hp = [flow.battle.hp_max, 0]
		flow.on_round_ended({"winner": Rules.PLAYER, "hp": flow.battle.hp.duplicate(), "hp_max": flow.battle.hp_max})
		if not flow.over:
			_check(flow.next_round(), "第 %d 局后进入下一局" % (i + 1))
	_check(flow.over and flow.cleared and not flow.failed, "三局全胜：cleared = true")
	_check(flow.score[Rules.PLAYER] == 3, "局分 3 : 0")
	_check(flow.next_round() == false, "通关后不再开新局")

	gen = RandomNumberGenerator.new()
	gen.seed = 92
	flow = MatchFlow.new(gen)
	flow.start_match()
	flow.on_round_ended({"winner": Rules.PLAYER, "hp": [2, 0], "hp_max": 2})
	flow.next_round()
	# 经典第 1、2 局输掉 = 被救回来（原版除颤器还有电），整场不结束、局分也不记。
	flow.on_round_ended({"winner": Rules.AI, "hp": [0, 4], "hp_max": 4})
	_check(flow.revived and not flow.over and not flow.failed, "第 2 局输掉：被救回来，整场不结束")
	_check(flow.can_revive(), "第 2 局仍然「救得回来」（经典前两局）")
	_check(int(flow.score[Rules.AI]) == 0, "被救回来的那一局不记局分")
	_check(flow.next_round() and flow.round_index == 2 and not flow.revived, "重打第 2 局：局号不动")
	_check(flow.battle != null and flow.battle.hp_max == 4, "重打第 2 局：生命上限还是 4")
	# 第 3 局输掉 = 真死（缆线已断）：结算，从头来。
	flow.on_round_ended({"winner": Rules.PLAYER, "hp": [4, 0], "hp_max": 4})
	flow.next_round()
	_check(flow.round_index == 3, "进入第 3 局")
	flow.on_round_ended({"winner": Rules.AI, "hp": [0, 6], "hp_max": 6})
	_check(flow.over and flow.failed and not flow.cleared and not flow.revived, "第 3 局输掉：整场失败")
	_check(flow.next_round() == false, "失败后不再开新局")
	# 无尽：输一轮就一笔勾销回起点，没有「被救回来」这一说。
	gen = RandomNumberGenerator.new()
	gen.seed = 93
	flow = MatchFlow.new(gen, RunRules.endless())
	flow.start_match()
	flow.on_round_ended({"winner": Rules.AI, "hp": [0, flow.hp_max()], "hp_max": flow.hp_max()})
	_check(flow.over and flow.failed and not flow.revived, "无尽输一轮：直接结束，不救")
	_check(flow.next_round() == false, "无尽结束后不再开新轮")

# ---------------------------------------------------------------- 自动对局

func _test_auto_play() -> void:
	print("[300 场自动对局不变量]")
	var gen := RandomNumberGenerator.new()
	gen.seed = 99
	var done := 0
	var bad := ""
	for game in 300:
		var flow := MatchFlow.new(gen)
		flow.start_match()
		var guard := 0
		# 有了「被救回来重打同一局」，一场可能超过 3 次循环（最多 3 胜 + 若干次救回）。
		while not flow.over and guard < 24:
			guard += 1
			var results: Array = []
			var finished := _drive(flow, gen, results)
			if not finished:
				bad = "第 %d 场第 %d 局没能结束" % [game, flow.round_index]
				break
			if results.is_empty():
				bad = "第 %d 场没有收到 round_ended" % game
				break
			var b := flow.battle
			for side in 2:
				if int(b.hp[side]) < 0 or int(b.hp[side]) > b.hp_max:
					bad = "第 %d 场生命越界" % game
				if b.items[side].size() > Rules.ITEM_CAP:
					bad = "第 %d 场道具超上限" % game
			if bad != "":
				break
			flow.on_round_ended(results[0])
			if flow.over:
				break
			flow.next_round()
			if not Loader.is_valid(flow.battle.chamber):
				bad = "第 %d 场装填不合格" % game
				break
		if bad != "":
			break
		done += 1
	_check(bad == "", "自动对局不变量成立：%s" % ("ok" if bad == "" else bad))
	_check(done == 300, "300 场自动对局全部走完（失败场次也算结束）")

## 把一局打到 ROUND_OVER；results 收集 round_ended 的结果
func _drive(flow: MatchFlow, gen: RandomNumberGenerator, results: Array) -> bool:
	var b := flow.battle
	if b == null:
		return false
	b.round_ended.connect(func(r: Dictionary) -> void: results.append(r))
	var steps := 0
	while b.state != Rules.State.ROUND_OVER and steps < 3000:
		steps += 1
		if b.state != Rules.State.ACTION_SELECT:
			break
		if b.current == Rules.PLAYER:
			if gen.randf() < 0.5:
				var item := _pick_item(b, Rules.PLAYER, gen)
				if item != "" and b.use_item(item).ok:
					continue
			b.request_shoot(Rules.Target.SELF if gen.randf() < 0.5 else Rules.Target.ENEMY)
		else:
			var d := Ai.next_decision(b, gen)
			if str(d.action) == "item":
				if b.use_item(str(d.item)).ok:
					continue
				b.request_shoot(Rules.Target.ENEMY)
			else:
				b.request_shoot(int(d.target))
	return b.state == Rules.State.ROUND_OVER

## 随机挑一张当前可用的道具
func _pick_item(b: Battle, side: int, gen: RandomNumberGenerator) -> String:
	var entries := b.available_items(side)
	if entries.is_empty():
		return ""
	var start := gen.randi_range(0, entries.size() - 1)
	for i in entries.size():
		var entry: Dictionary = entries[(start + i) % entries.size()]
		var id := str(entry.id)
		if b.item_usable(side, id).ok:
			return id
	return ""