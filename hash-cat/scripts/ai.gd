class_name Ai
extends RefCounted
## AI 决策：遵守血量-预算表，道具优先，未知弹按阈值决定是否「赌」。
## 只读 Battle 状态，返回下一步动作，由外层（main.gd）执行并播演出。

## 返回 {"action": "item", "item": id, "intent": "item"}
## 或   {"action": "shoot", "target": Rules.Target.*, "intent": "attack"|"waste"|"fake"}
static func next_decision(battle: Battle, rng: RandomNumberGenerator) -> Dictionary:
	var me := Rules.AI
	var foe := Rules.PLAYER
	var known: int = battle.known_suit[me] if battle.knows_current[me] else -1
	var hp: int = battle.hp[me]

	# 1) 没满血先舔毛（1 血回血优先级最高）
	if hp < Rules.HP_MAX and battle.item_usable(me, Rules.LICK).ok:
		return {"action": "item", "item": Rules.LICK, "intent": "item"}

	# 2) 手握确定实弹 + 对方满血 → 纸箱扣，准备连开两枪
	if known == Rules.Suit.LIVE and battle.hp[foe] >= Rules.HP_MAX and battle.item_usable(me, Rules.BOX).ok:
		return {"action": "item", "item": Rules.BOX, "intent": "item"}

	# 3) 1 血不敢赌未知弹，但有猫薄荷 → 烧一发降低风险
	if hp <= 1 and known == -1 and battle.total_remaining() > 1 \
			and _p(battle) >= 0.5 and battle.item_usable(me, Rules.CATNIP).ok:
		return {"action": "item", "item": Rules.CATNIP, "intent": "item"}

	# 4) 开枪
	var total := battle.total_remaining()
	var live := battle.live_remaining()
	var target := Rules.Target.ENEMY
	var intent := "attack"

	if known == Rules.Suit.LIVE:
		target = Rules.Target.ENEMY
		intent = "attack"
	elif known == Rules.Suit.BLANK:
		target = Rules.Target.SELF
		intent = "waste"
	elif live <= 0:
		# 全是虚弹：哈自己白赚一轮
		target = Rules.Target.SELF
		intent = "waste"
	elif total > 0:
		var p := float(live) / float(total)
		var threshold: float = Rules.GAMBLE_THRESHOLD.get(hp, 0.0)
		if p <= threshold:
			# 赌：用未知弹哈自己，大概率空响还能连动
			target = Rules.Target.SELF
			intent = "waste"
		else:
			target = Rules.Target.ENEMY
			intent = "attack"

	# 残血攻击时偶尔演「装残」，给玩家读破绽的素材
	if intent == "attack" and hp <= 1 and rng.randf() < 0.35:
		intent = "fake"

	return {"action": "shoot", "target": target, "intent": intent}

static func _p(battle: Battle) -> float:
	var total := battle.total_remaining()
	if total <= 0:
		return 0.0
	return float(battle.live_remaining()) / float(total)
