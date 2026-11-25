extends SceneTree
## headless 规则自检：godot --headless --path . --script res://tests/test_rules.gd
## 退出码 0 = 全部通过。

var fails := 0
var checks := 0
var rng := RandomNumberGenerator.new()

func _initialize() -> void:
	rng.seed = 20261126
	print("== 恶猫转盘 规则自检 ==")
	_test_loader()
	_test_settlement()
	_test_round_hp_priority()
	_test_reload_keeps_turn()
	_test_peek_and_catnip()
	_test_box_skip()
	_test_item_limits()
	_test_item_carry_and_reset()
	_test_ai_turn_termination()
	_test_ai_budget()
	_test_tell()
	_test_auto_play()
	print("--------------------------------")
	print("检查 %d 项，失败 %d 项" % [checks, fails])
	quit(0 if fails == 0 else 1)

# ---------------------------------------------------------------- 断言

func _check(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("  PASS  " + label)
	else:
		fails += 1
		printerr("  FAIL  " + label)

func _new_battle(seed_value: int) -> Battle:
	var gen := RandomNumberGenerator.new()
	gen.seed = seed_value
	var b := Battle.new(gen)
	b.start()
	return b

## 把弹匣钉死成指定序列，便于断言结算表
func _pin_chamber(b: Battle, chamber: Array) -> void:
	b.chamber = chamber.duplicate()
	b.chamber_index = 0
	b.knows_current = [false, false]
	b.known_suit = [-1, -1]
	b.state = Rules.State.ACTION_SELECT
	b.current = Rules.PLAYER

func _count_live(chamber: Array) -> int:
	var n := 0
	for s in chamber:
		if s == Rules.Suit.LIVE:
			n += 1
	return n

# ---------------------------------------------------------------- 装填

func _test_loader() -> void:
	print("[装填]")
	var gen := RandomNumberGenerator.new()
	gen.seed = 7
	for i in 50:
		var chamber := Loader.build_chamber(gen)
		if chamber.size() != Rules.CHAMBER_SIZE or _count_live(chamber) != Rules.LIVE_COUNT:
			_check(false, "第 %d 次装填弹匣结构错误" % i)
			return
	_check(true, "50 次装填均为 6 发 / 2 实弹")

	var res := Loader.draw_items(gen, Rules.ITEM_POOL, ["", "", "", "", ""], 3)
	_check(res.added.size() == 1 and res.discarded == 2, "持有 5 件再抽 3 件：入包 1、丢弃 2")
	var res2 := Loader.draw_items(gen, Rules.ITEM_POOL, ["", "", "", "", "", ""], 3)
	_check(res2.added.size() == 0 and res2.discarded == 3, "持满 6 件再抽 3 件：全部丢弃")

	var items := [[], []]
	Loader.refill(gen, items)
	_check(items[0].size() >= Rules.RELOAD_MIN and items[0].size() <= Rules.RELOAD_MAX, "玩家首次装填得 2~3 件")
	_check(items[1].size() >= Rules.RELOAD_MIN and items[1].size() <= Rules.RELOAD_MAX, "AI 首次装填得 2~3 件")
	var ai_pool_ok := true
	for id in items[1]:
		if id == Rules.PEEK:
			ai_pool_ok = false
	_check(ai_pool_ok, "AI 抽池不含猫眼窥视（裁决 A5）")

# ---------------------------------------------------------------- 结算表

func _test_settlement() -> void:
	print("[结算表]")
	var b := _new_battle(11)

	_pin_chamber(b, [1, 0, 0, 0, 0, 0])
	b.request_shoot(Rules.Target.ENEMY)
	_check(b.hp[Rules.AI] == 2 and b.hp[Rules.PLAYER] == 3, "实弹 × 哈对方：对方 -1")
	_check(b.current == Rules.AI, "实弹 × 哈对方：换人")

	b = _new_battle(12)
	_pin_chamber(b, [1, 1, 0, 0, 0, 0])
	b.request_shoot(Rules.Target.SELF)
	_check(b.hp[Rules.PLAYER] == 2 and b.hp[Rules.AI] == 3, "实弹 × 哈自己：自己 -1")
	_check(b.current == Rules.AI, "实弹 × 哈自己：换人")

	b = _new_battle(13)
	_pin_chamber(b, [0, 1, 0, 0, 0, 0])
	b.request_shoot(Rules.Target.ENEMY)
	_check(b.hp[Rules.PLAYER] == 3 and b.hp[Rules.AI] == 3, "虚弹 × 哈对方：不扣血")
	_check(b.current == Rules.AI, "虚弹 × 哈对方：换人")

	b = _new_battle(14)
	_pin_chamber(b, [0, 1, 0, 0, 0, 0])
	b.request_shoot(Rules.Target.SELF)
	_check(b.hp[Rules.PLAYER] == 3 and b.hp[Rules.AI] == 3, "虚弹 × 哈自己：不扣血")
	_check(b.current == Rules.PLAYER, "虚弹 × 哈自己：本方继续")

# ---------------------------------------------------------------- 局终优先级

func _test_round_hp_priority() -> void:
	print("[局终判定]")
	var b := _new_battle(21)
	_pin_chamber(b, [1, 0, 0, 0, 0, 0])
	b.hp = [3, 1]
	var res := b.request_shoot(Rules.Target.ENEMY)
	_check(b.state == Rules.State.ROUND_OVER, "血 ≤ 0 立即局终")
	_check(res.get("round_over", false) and res.result.winner == Rules.PLAYER, "对方死亡 → 玩家局分")

	b = _new_battle(22)
	_pin_chamber(b, [1, 1, 0, 0, 0, 0])
	b.hp = [1, 3]
	b.request_shoot(Rules.Target.SELF)
	_check(b.state == Rules.State.ROUND_OVER, "自杀到 0 血同样局终")
	_check(b.hp[Rules.PLAYER] == 0, "血量不为负数")

# ---------------------------------------------------------------- 重装 / 行动权

func _test_reload_keeps_turn() -> void:
	print("[重装与行动权]")
	var b := _new_battle(31)
	_pin_chamber(b, [0, 0, 0, 0, 0, 1])
	b.chamber_index = 5
	b.request_shoot(Rules.Target.ENEMY)
	_check(b.chamber.size() == Rules.CHAMBER_SIZE and b.chamber_index == 0, "最后一发打空后重装")
	_check(_count_live(b.chamber) == Rules.LIVE_COUNT, "重装弹匣仍为 2 实弹")
	_check(b.current == Rules.AI and b.state == Rules.State.ACTION_SELECT, "实弹哈对方后弹空重装：行动权归对方")

	b = _new_battle(32)
	_pin_chamber(b, [0, 0, 0, 0, 0, 0])
	b.chamber_index = 5
	b.request_shoot(Rules.Target.SELF)
	_check(b.current == Rules.PLAYER and b.state == Rules.State.ACTION_SELECT, "虚弹哈自己后弹空重装：本方继续")

# ---------------------------------------------------------------- 窥视 / 猫薄荷

func _test_peek_and_catnip() -> void:
	print("[窥视与猫薄荷]")
	var b := _new_battle(41)
	_pin_chamber(b, [1, 0, 0, 0, 0, 0])
	b.items[Rules.PLAYER] = [Rules.PEEK]
	var res := b.use_item(Rules.PEEK)
	_check(res.ok and b.knows_current[Rules.PLAYER] and b.known_suit[Rules.PLAYER] == Rules.Suit.LIVE, "窥视揭示当前弹真假")
	_check(b.item_usable(Rules.PLAYER, Rules.PEEK).ok == false, "已窥视时窥视不可再用")
	_check(b.items[Rules.PLAYER].size() == 0, "窥视消耗一件")

	b.request_shoot(Rules.Target.ENEMY)
	_check(b.knows_current[Rules.PLAYER] == false, "当前弹用掉后窥视信息作废（裁决 A4）")

	b = _new_battle(42)
	_pin_chamber(b, [1, 0, 0, 0, 0, 0])
	b.items[Rules.PLAYER] = [Rules.CATNIP]
	var before := b.live_remaining()
	b.use_item(Rules.CATNIP)
	_check(b.chamber_index == 1, "猫薄荷弹飞当前这一发")
	_check(b.live_remaining() == before - 1, "猫薄荷后 P 分子分母同时 -1")
	_check(b.state == Rules.State.ACTION_SELECT and b.current == Rules.PLAYER, "猫薄荷不消耗行动权")

	b = _new_battle(43)
	_pin_chamber(b, [0])
	b.items[Rules.PLAYER] = [Rules.CATNIP]
	b.use_item(Rules.CATNIP)
	_check(b.chamber.size() == Rules.CHAMBER_SIZE and b.chamber_index == 0, "最后一发被弹飞 → 直接重装")
	_check(b.current == Rules.PLAYER and b.state == Rules.State.ACTION_SELECT, "重装后仍由本方行动")

# ---------------------------------------------------------------- 纸箱扣

func _test_box_skip() -> void:
	print("[纸箱扣]")
	var b := _new_battle(51)
	_pin_chamber(b, [0, 1, 0, 0, 0, 0])
	b.items[Rules.PLAYER] = [Rules.BOX]
	b.use_item(Rules.BOX)
	_check(b.skip_next[Rules.AI], "纸箱扣标记对手跳过")

	b.request_shoot(Rules.Target.ENEMY)   # 虚弹 → 换人 → AI 被跳过
	_check(b.current == Rules.PLAYER and b.state == Rules.State.ACTION_SELECT, "对手跳过回合，直接回到我方")
	_check(b.skip_next[Rules.AI] == false, "跳过标记被消耗")

	b = _new_battle(52)
	_pin_chamber(b, [0, 1, 0, 0, 0, 0])
	b.items[Rules.PLAYER] = [Rules.BOX, Rules.BOX]
	b.use_item(Rules.BOX)
	_check(b.item_usable(Rules.PLAYER, Rules.BOX).ok == false, "对手已被扣住时不能再扣")

# ---------------------------------------------------------------- 道具限制

func _test_item_limits() -> void:
	print("[道具限制]")
	var b := _new_battle(61)
	_pin_chamber(b, [0, 1, 0, 0, 0, 0])
	b.items[Rules.PLAYER] = [Rules.LICK, Rules.LICK]
	b.hp[Rules.PLAYER] = 1
	_check(b.use_item(Rules.LICK).ok, "1 血可以舔毛")
	_check(b.hp[Rules.PLAYER] == 2, "舔毛回 1 血")
	var second := b.use_item(Rules.LICK)
	_check(not second.ok and second.reason.contains("同名"), "同名道具不能连续使用（裁决 A2）")

	b.request_shoot(Rules.Target.ENEMY)   # 虚弹 → 换人（AI 回合），行动结束
	b.current = Rules.PLAYER
	b.state = Rules.State.ACTION_SELECT
	_check(b.use_item(Rules.LICK).ok, "开过枪后同名限制解除")

	b = _new_battle(62)
	_pin_chamber(b, [0, 1, 0, 0, 0, 0])
	b.items[Rules.PLAYER] = [Rules.LICK]
	b.hp[Rules.PLAYER] = 3
	var full := b.item_usable(Rules.PLAYER, Rules.LICK)
	_check(not full.ok and full.reason.contains("满"), "满血时舔毛禁用（裁决 A7）")
	b.hp[Rules.PLAYER] = 2
	b.use_item(Rules.LICK)
	_check(b.hp[Rules.PLAYER] == 3, "舔毛上限 3，不会溢出")

# ---------------------------------------------------------------- 道具累积 / 局间清空

func _test_item_carry_and_reset() -> void:
	print("[道具累积与局间重置（A1′）]")
	var b := _new_battle(63)
	b.items[Rules.PLAYER] = [Rules.LICK]
	var before: int = b.items[Rules.PLAYER].size()
	b.chamber_index = b.chamber.size()
	b._after_check(Rules.PLAYER)
	var gained: int = b.items[Rules.PLAYER].size() - before
	_check(gained >= Rules.RELOAD_MIN and gained <= Rules.RELOAD_MAX,
		"局内重装：在原有道具上继续叠加 2~3 件")
	_check(b.items[Rules.PLAYER].size() <= Rules.MAX_ITEMS, "局内累积不超过 6 件")

	b = _new_battle(64)
	b.items[Rules.PLAYER] = ["", "", "", "", "", ""]
	b.chamber_index = b.chamber.size()
	b._after_check(Rules.PLAYER)
	_check(b.items[Rules.PLAYER].size() == Rules.MAX_ITEMS, "持满 6 件时重装不再增加")

	var gen := RandomNumberGenerator.new()
	gen.seed = 65
	var match_flow := MatchFlow.new(gen)
	match_flow.start_match()
	_check(match_flow.round_index == 1, "开局为第 1 局")
	_check(match_flow.battle.hp[0] == Rules.HP_MAX and match_flow.battle.hp[1] == Rules.HP_MAX, "开局双方 3 血")
	_check(match_flow.battle.current == Rules.PLAYER, "每局玩家先手（裁决 A9）")

	match_flow.battle.items[Rules.PLAYER] = ["", "", "", "", "", ""]
	match_flow.battle.hp = [3, 1]
	var gen2 := RandomNumberGenerator.new()
	gen2.seed = 3
	match_flow.battle.rng = gen2
	_pin_chamber(match_flow.battle, [1, 0, 0, 0, 0, 0])
	var shot := match_flow.battle.request_shoot(Rules.Target.ENEMY)
	match_flow.on_round_ended(shot.result)
	_check(match_flow.score[Rules.PLAYER] == 1, "局分 +1")

	_check(match_flow.next_round(), "1:0 后可以进入下一局")
	_check(match_flow.round_index == 2, "局号递增")
	_check(match_flow.battle.current == Rules.PLAYER, "第二局仍玩家先手")
	_check(match_flow.battle.items[Rules.PLAYER].size() >= Rules.RELOAD_MIN
		and match_flow.battle.items[Rules.PLAYER].size() <= Rules.RELOAD_MAX,
		"局间道具清空后重抽 2~3 件")

	match_flow.score = [2, 0]
	match_flow.over = true
	_check(match_flow.next_round() == false, "比分到 2 后不再开新局")

# ---------------------------------------------------------------- AI 连动终止（回归：第 5 发后界面卡死）

func _test_ai_turn_termination() -> void:
	print("[AI 连动终止]")

	# 1) 规则层：虚弹哈自己 → 行动权仍归 AI
	var b := _new_battle(72)
	b.items = [[], []]
	_pin_chamber(b, [0, 1, 0, 0, 0, 0])
	b.current = Rules.AI
	b.request_shoot(Rules.Target.SELF)
	_check(b.state == Rules.State.ACTION_SELECT and b.current == Rules.AI,
		"虚弹哈自己后行动权仍归 AI（外层必须继续决策）")

	# 2) 按 main.gd 的循环形状推进：只要还是 AI 的回合就继续决策，直到交出行动权
	var steps := 0
	while b.state == Rules.State.ACTION_SELECT and b.current == Rules.AI:
		steps += 1
		if steps > 400:
			break
		var d := _ai_decision(b, steps)
		if d.action == "item":
			b.use_item(d.item)
		else:
			b.request_shoot(d.target)
	_check(b.state != Rules.State.ACTION_SELECT or b.current != Rules.AI,
		"AI 连动最终一定交出行动权（不会停在 AI 回合空转）")

	# 3) 200 次随机开局：双方轮转推进，验证不会出现「无法推进的停顿」
	var stuck := false
	for i in 200:
		var game := _new_battle(1000 + i)
		var spins := 0
		while game.state != Rules.State.ROUND_OVER:
			spins += 1
			if spins > 400:
				stuck = true
				break
			var res: Dictionary
			if game.current == Rules.AI:
				var act := _ai_decision(game, spins + i)
				if act.action == "item":
					res = game.use_item(act.item)
					if res.ok:
						continue          # 用道具不消耗行动权，继续决策
				else:
					res = game.request_shoot(act.target)
			else:
				res = game.request_shoot(Rules.Target.ENEMY)
			if not res.ok:
				stuck = true
				break
		if stuck:
			break
	_check(not stuck, "200 局自动轮转不出现无法推进的停顿")

# ---------------------------------------------------------------- AI 预算表

func _ai_decision(b: Battle, seed_value: int) -> Dictionary:
	var gen := RandomNumberGenerator.new()
	gen.seed = seed_value
	return Ai.next_decision(b, gen)

func _test_ai_budget() -> void:
	print("[AI 预算表]")
	var b := _new_battle(71)
	b.items = [[], []]           # 隔离道具，只看开枪决策
	_pin_chamber(b, [1, 0, 0, 0, 0, 0])
	b.current = Rules.AI
	b.hp = [3, 3]
	var d := _ai_decision(b, 1)
	_check(d.action == "shoot" and d.target == Rules.Target.SELF, "3 血 P=1/6 ≤ 50%：敢赌，哈自己")

	b.hp = [3, 1]
	d = _ai_decision(b, 2)
	_check(d.action == "shoot" and d.target == Rules.Target.ENEMY, "1 血未知弹：永不赌，哈对方（裁决 A6）")

	b.hp = [3, 3]
	_pin_chamber(b, [0, 0, 0, 0, 0, 0])
	d = _ai_decision(b, 3)
	_check(d.action == "shoot" and d.target == Rules.Target.SELF, "剩余全虚弹：必哈自己白赚一轮")

	_pin_chamber(b, [0, 0, 0, 0, 1, 1])
	b.chamber_index = 4
	d = _ai_decision(b, 4)
	_check(d.target == Rules.Target.ENEMY, "P=100%：绝不哈自己")

	_pin_chamber(b, [1, 0, 0, 0, 0, 0])
	b.knows_current[Rules.AI] = true
	b.known_suit[Rules.AI] = Rules.Suit.LIVE
	d = _ai_decision(b, 5)
	_check(d.target == Rules.Target.ENEMY and d.intent == "attack", "透视实弹：哈对方")

	b.knows_current[Rules.AI] = true
	b.known_suit[Rules.AI] = Rules.Suit.BLANK
	d = _ai_decision(b, 6)
	_check(d.target == Rules.Target.SELF, "透视虚弹：哈自己继续")

	# 道具优先级
	b = _new_battle(72)
	_pin_chamber(b, [1, 0, 0, 0, 0, 0])
	b.current = Rules.AI
	b.hp = [3, 2]
	b.items[Rules.AI] = [Rules.LICK]
	d = _ai_decision(b, 7)
	_check(d.action == "item" and d.item == Rules.LICK, "不满血先舔毛")

	b = _new_battle(73)
	_pin_chamber(b, [1, 0, 0, 0, 0, 0])
	b.current = Rules.AI
	b.hp = [3, 3]
	b.items[Rules.AI] = [Rules.BOX]
	b.knows_current[Rules.AI] = true
	b.known_suit[Rules.AI] = Rules.Suit.LIVE
	d = _ai_decision(b, 8)
	_check(d.action == "item" and d.item == Rules.BOX, "确定实弹 + 对方满血：先纸箱扣")

	# 1 血有猫薄荷 → 先烧未知弹
	b = _new_battle(74)
	_pin_chamber(b, [1, 1, 0])
	b.current = Rules.AI
	b.hp = [3, 1]
	b.items[Rules.AI] = [Rules.CATNIP]
	d = _ai_decision(b, 9)
	_check(d.action == "item" and d.item == Rules.CATNIP, "1 血高 P：用猫薄荷降低风险")

# ---------------------------------------------------------------- 演出

func _test_tell() -> void:
	print("[演出与诈术]")
	_check(Tell.correct_emotion("attack") == Rules.EM_ALERT, "实弹攻击 → alert（攻击前摇）")
	_check(Tell.correct_emotion("waste") == Rules.EM_COLD, "虚弹敷衍 → cold")
	_check(Tell.betray_emotion("attack") == Rules.EM_PRETEND, "诈术：实弹演成若无其事")
	_check(Tell.betray_emotion("waste") == Rules.EM_EDGE, "诈术：虚弹演成绷紧")

	for intent in ["attack", "waste", "item", "fake"]:
		var out := Tell.decide(intent, 3, rng)
		_check(out.text.length() > 0 and Rules.EMOTIONS.has(out.emotion), "意图 %s 的演出文案非空且表情合法" % intent)

	var gen := RandomNumberGenerator.new()
	gen.seed = 123
	var n := 40000
	var betrayed3 := 0
	var betrayed1 := 0
	for i in n:
		if Tell.decide("attack", 3, gen).betrayed:
			betrayed3 += 1
		if Tell.decide("attack", 1, gen).betrayed:
			betrayed1 += 1
	var r3 := float(betrayed3) / float(n)
	var r1 := float(betrayed1) / float(n)
	_check(absf(r3 - Rules.BETRAY_RATE[3]) <= 0.02, "满血诈术率 %.3f ≈ 0.30" % r3)
	_check(absf(r1 - Rules.BETRAY_RATE[1]) <= 0.02, "1 血诈术率 %.3f ≈ 0.15" % r1)

# ---------------------------------------------------------------- 自动对战

func _test_auto_play() -> void:
	print("[1000 局自动对战]")
	var gen := RandomNumberGenerator.new()
	gen.seed = 99
	var done := 0
	for game in 1000:
		var b := Battle.new(gen)
		b.start()
		var steps := 0
		while b.state != Rules.State.ROUND_OVER and steps < 3000:
			steps += 1
			if b.state != Rules.State.ACTION_SELECT:
				break
			if b.current == Rules.PLAYER:
				var target := Rules.Target.SELF if gen.randf() < 0.5 else Rules.Target.ENEMY
				b.request_shoot(target)
			else:
				var d := Ai.next_decision(b, gen)
				if d.action == "item":
					var used := b.use_item(d.item)
					if not used.ok:
						b.request_shoot(Rules.Target.ENEMY)
				else:
					b.request_shoot(d.target)
		if b.state != Rules.State.ROUND_OVER:
			_check(false, "第 %d 局未能在 3000 步内结束" % game)
			return
		if b.chamber.size() != Rules.CHAMBER_SIZE or b.chamber_index > b.chamber.size():
			_check(false, "第 %d 局弹匣状态异常" % game)
			return
		for side in 2:
			if b.hp[side] < 0 or b.hp[side] > Rules.HP_MAX:
				_check(false, "第 %d 局血量越界" % game)
				return
			if b.items[side].size() > Rules.MAX_ITEMS:
				_check(false, "第 %d 局道具超上限" % game)
				return
		done += 1
	_check(done == 1000, "1000 局全部正常结束，血量 / 弹匣 / 道具始终合法")
