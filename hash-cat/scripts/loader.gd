class_name Loader
extends RefCounted
## 装填器：弹匣生成 + 道具抽取。全部为纯函数（rng 注入），便于 headless 断言。

## 生成一个已洗牌的弹匣。
## 返回 Array[int]：0 = 虚弹，1 = 实弹，下标越小越先被打出。
static func build_chamber(rng: RandomNumberGenerator) -> Array:
	var chamber: Array = []
	chamber.resize(Rules.CHAMBER_SIZE)
	chamber.fill(Rules.Suit.BLANK)

	var positions: Array = []
	for i in Rules.CHAMBER_SIZE:
		positions.append(i)
	# Fisher-Yates（自实现，不依赖全局随机）
	for i in range(positions.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = positions[i]
		positions[i] = positions[j]
		positions[j] = tmp

	for k in Rules.LIVE_COUNT:
		chamber[positions[k]] = Rules.Suit.LIVE
	return chamber


## 抽道具。current 为已有的道具数组（会被读取，不修改）。
## 返回 {"added": Array[String], "discarded": int}
## 超出 Rules.MAX_ITEMS 的部分直接丢弃，已抽出但未入包的数量记入 discarded。
static func draw_items(rng: RandomNumberGenerator, pool: Array, current: Array, count: int) -> Dictionary:
	var added: Array = []
	var discarded := 0
	for i in count:
		var id: String = pool[rng.randi_range(0, pool.size() - 1)]
		if current.size() + added.size() >= Rules.MAX_ITEMS:
			discarded += 1
		else:
			added.append(id)
	return {"added": added, "discarded": discarded}


## 装填时双方各抽 RELOAD_MIN ~ RELOAD_MAX 件，直接写回 items（Array[Array]）。
## 返回每侧的抽取结果，供 UI 播报：[{added, discarded}, {added, discarded}]
static func refill(rng: RandomNumberGenerator, items: Array) -> Array:
	var results: Array = []
	for side in 2:
		var pool: Array = Rules.ITEM_POOL if side == Rules.PLAYER else Rules.ITEM_POOL_AI
		var n := rng.randi_range(Rules.RELOAD_MIN, Rules.RELOAD_MAX)
		var res := draw_items(rng, pool, items[side], n)
		for id in res.added:
			items[side].append(id)
		results.append(res)
	return results


## 统计剩余弹：返回 {"live": int, "total": int}
static func remaining(chamber: Array, from_index: int) -> Dictionary:
	var live := 0
	for i in range(from_index, chamber.size()):
		if chamber[i] == Rules.Suit.LIVE:
			live += 1
	return {"live": live, "total": max(0, chamber.size() - from_index)}
