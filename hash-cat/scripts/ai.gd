class_name Ai
extends RefCounted
## AI 决策：只看公开信息 + 自己的私知，返回下一步动作，由外层（main.gd）执行并播演出。
## 优先级：回血 → 摸信息 → 已知过期加伤/围住 → 残血保命 → 开枪。

## 返回 {"action": "item", "item": id, "intent": "item"}
## 或   {"action": "shoot", "target": Rules.Target.*, "intent": "attack"|"waste"|"fake"}
static func next_decision(battle: Battle, rng: RandomNumberGenerator) -> Dictionary:
	var me := Rules.AI
	var foe := Rules.PLAYER
	var hp: int = int(battle.hp[me])
	var known := _known(battle, me)

	# 1) 残血先回血（断缆后嚼了也回不上来 —— 那张牌留着换信息，别白烧）
	if hp < battle.hp_max and not battle.in_sudden_death(me) \
			and battle.item_usable(me, Rules.GUM).ok:
		return {"action": "item", "item": Rules.GUM, "intent": "item"}

	# 2) 不知道当前这一条 → 先摸信息
	if known == -1:
		if battle.item_usable(me, Rules.GLOVES).ok:
			return {"action": "item", "item": Rules.GLOVES, "intent": "item"}
		if battle.item_usable(me, Rules.HEADPHONES).ok and rng.randf() < 0.5:
			return {"action": "item", "item": Rules.HEADPHONES, "intent": "item"}

	# 3) 已知过期：先加伤，再考虑把对方围住打连击
	if known == Rules.Suit.EXPIRED:
		if battle.item_usable(me, Rules.TISSUE).ok:
			return {"action": "item", "item": Rules.TISSUE, "intent": "item"}
		if battle.item_usable(me, Rules.BUTTER).ok and int(battle.hp[foe]) >= 2:
			return {"action": "item", "item": Rules.BUTTER, "intent": "item"}

	# 4) 残血不敢赌未知弹：大红叉弹出这一条（安全过一手 + 公开），或用火腿肠翻成新鲜来自射
	if hp <= 1 and known == -1:
		if battle.item_usable(me, Rules.RED_CROSS).ok:
			return {"action": "item", "item": Rules.RED_CROSS, "intent": "item"}
		if battle.item_usable(me, Rules.SAUSAGE).ok and battle.expired_p() >= 0.4:
			return {"action": "item", "item": Rules.SAUSAGE, "intent": "item"}

	# 5) 开枪
	var total := battle.total_remaining()
	var expired := battle.expired_remaining()
	var target := Rules.Target.ENEMY
	var intent := "attack"

	if known == Rules.Suit.EXPIRED:
		target = Rules.Target.ENEMY
		intent = "attack"
	elif known == Rules.Suit.FRESH:
		target = Rules.Target.SELF
		intent = "waste"
	elif expired <= 0:
		target = Rules.Target.SELF      ## 全是新鲜：自射白赚一回合
		intent = "waste"
	elif total > 0:
		var p := float(expired) / float(total)
		var threshold: float = Rules.GAMBLE_THRESHOLD.get(hp, 0.0)
		if p <= threshold:
			target = Rules.Target.SELF
			intent = "waste"

	# 残血攻击时偶尔演「装残」，给玩家读破绽的素材
	if intent == "attack" and hp <= 1 and rng.randf() < 0.35:
		intent = "fake"

	return {"action": "shoot", "target": target, "intent": intent}

## 自己对当前这一条的结论：只看自己的私知（手套 / 火腿肠）。
static func _known(battle: Battle, side: int) -> int:
	return battle.known_suit_of(side)