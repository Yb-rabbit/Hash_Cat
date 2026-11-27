class_name Ai3D
extends RefCounted
## 恶猫决策：只读 Battle3D，返回 {action: "card"|"feed", ...}。
## 所有返回的牌都先过 Battle3D.can_apply，调用方拿到的决策永远合法、可推进。
## 心情只调阈值：疯批更爱夹辣，乖巧更愿意自己吃（让棋）。

const THRESHOLD := 0.5

static func next_decision(b: Battle3D, rng: RandomNumberGenerator) -> Dictionary:
	if b.over or b.deck.is_empty():
		return _feed(Battle3D.Target.OPPONENT)

	var me := Battle3D.AI
	var foe := Battle3D.PLAYER
	var plate := b.current_plate()
	var known := b.known_by(me)
	var p := b.spicy_p()
	var seasoned := bool(plate.get("seasoned", false))

	# 1) 已知这一盘 → 直接按最优解，不再浪费牌
	if known == Effects.SPICY:
		return _feed(Battle3D.Target.OPPONENT)
	if known == Effects.WATER:
		return _feed(Battle3D.Target.SELF)

	# 2) 快爆了先降火
	if int(b.heat[me]) >= 2:
		var milk := _try_card(b, "milk", "self")
		if not milk.is_empty():
			return milk

	# 3) 概率模糊：先偷看，把不确定变成确定
	if p > 0.3 and p < 0.7 and not seasoned:
		var peek := _try_card(b, "peek", "plate")
		if not peek.is_empty():
			return peek

	# 4) 辣概率低：加辣，把这一盘变成确定的攻击
	if p < 0.45:
		var chili := _try_card(b, "chili", "plate")
		if not chili.is_empty():
			return chili

	# 5) 辣概率高：加水，自己吃白赚一个回合
	if p > 0.55:
		var water := _try_card(b, "water", "plate")
		if not water.is_empty():
			return water

	# 5.5) 回锅：想吃就回锅一份水，想喂就回锅一份辣（内容公开，所以挑得准）
	if rng.randf() < 0.5:
		var recycled := _try_recycle(b, p > THRESHOLD)
		if not recycled.is_empty():
			return recycled

	# 6) 诈唬封条（不改结果，只干扰你的推理）
	if not seasoned and rng.randf() < 0.35:
		var mustard := _try_card(b, "mustard", "plate")
		if not mustard.is_empty():
			return mustard

	# 7) 锁喉：对方上火已高，换一次让棋
	if int(b.heat[foe]) >= 2 and rng.randf() < 0.6:
		var lock := _try_card(b, "lock", "opponent")
		if not lock.is_empty():
			return lock

	# 8) 主决策：赌水就自己吃，赌辣就夹给对方
	var threshold := THRESHOLD
	match b.ledger.mood:
		Ledger3D.GOOD:
			threshold += 0.15
		Ledger3D.FERAL:
			threshold -= 0.15
	if p <= threshold:
		return _feed(Battle3D.Target.SELF)
	return _feed(Battle3D.Target.OPPONENT)

static func _try_card(b: Battle3D, id: String, target: String) -> Dictionary:
	if not b.hands[Battle3D.AI].has(id):
		return {}
	if not b.can_apply(Battle3D.AI, id, target)["ok"]:
		return {}
	return {"action": "card", "card": id, "target": target}

## 回锅：从已吃盘里挑一只（辣/水公开），把它的 index 一起带回去。
static func _try_recycle(b: Battle3D, prefer_spicy: bool) -> Dictionary:
	if not b.hands[Battle3D.AI].has("recycle"):
		return {}
	for choice in b.eaten_choices(b.eaten.size()):
		if (int(choice["content"]) == Effects.SPICY) != prefer_spicy:
			continue
		var options := {"eaten_index": int(choice["index"])}
		if not b.can_apply(Battle3D.AI, "recycle", "tail", options)["ok"]:
			return {}
		return {"action": "card", "card": "recycle", "target": "tail", "options": options}
	return {}

static func _feed(target: int) -> Dictionary:
	return {"action": "feed", "target": target, "card": ""}
