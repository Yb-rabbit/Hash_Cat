class_name Loader
extends RefCounted
## 装填器：薄荷装填（抽 2~8 + 校验 + 不合规整组重抽）与道具抽取。
## 全部是静态纯函数，随机源注入，headless 测试可直接断言。

# ---------------------------------------------------------------- 薄荷仓库

## 建一个薄荷仓库：每局 WAREHOUSE_FRESH 条新鲜 + WAREHOUSE_EXPIRED 条过期，洗牌。
static func make_warehouse(rng: RandomNumberGenerator) -> Array:
	var pool: Array = []
	_refill(pool, rng)
	return pool

## 从仓库抽一次装填。返回 {chamber, fresh, expired, redraws}。
## 规则：抽 lo~hi 条，必须同时含 ≥1 新鲜与 ≥1 过期；不合格整组塞回仓库重抽。
## chamber[0] 是最先被打出的那一条。
static func draw_stage(rng: RandomNumberGenerator, warehouse: Array,
		lo := Rules.CHAMBER_MIN, hi := Rules.CHAMBER_MAX) -> Dictionary:
	var chamber: Array = []
	var redraws := 0
	while true:
		var want := rng.randi_range(lo, hi)
		if warehouse.size() < want:
			_refill(warehouse, rng)
		var picked: Array = []
		for i in want:
			var idx := rng.randi_range(0, warehouse.size() - 1)
			picked.append(warehouse[idx])
			warehouse.remove_at(idx)
		if is_valid(picked):
			shuffle(rng, picked)
			chamber = picked
			break
		redraws += 1
		if redraws >= Rules.MAX_REDRAW:
			shuffle(rng, picked)
			chamber = force_valid(picked)
			break
		for suit in picked:
			warehouse.append(suit)
	return {
		"chamber": chamber,
		"fresh": count_suit(chamber, Rules.Suit.FRESH),
		"expired": count_suit(chamber, Rules.Suit.EXPIRED),
		"redraws": redraws,
	}

# ---------------------------------------------------------------- 校验

static func is_valid(chamber: Array) -> bool:
	return count_suit(chamber, Rules.Suit.FRESH) >= Rules.FRESH_MIN \
		&& count_suit(chamber, Rules.Suit.EXPIRED) >= Rules.EXPIRED_MIN

## 极端参数（仓库里只剩一种）下的兜底：强行补一条缺失的那种。
static func force_valid(chamber: Array) -> Array:
	if chamber.size() < Rules.CHAMBER_MIN:
		chamber.resize(Rules.CHAMBER_MIN)
		chamber.fill(Rules.Suit.FRESH)
	if count_suit(chamber, Rules.Suit.FRESH) < Rules.FRESH_MIN:
		chamber[0] = Rules.Suit.FRESH
	if count_suit(chamber, Rules.Suit.EXPIRED) < Rules.EXPIRED_MIN:
		chamber[chamber.size() - 1] = Rules.Suit.EXPIRED
	return chamber

static func count_suit(chamber: Array, suit: int) -> int:
	var n := 0
	for s in chamber:
		if int(s) == suit:
			n += 1
	return n

## 统计剩余薄荷：{fresh, expired, total}
static func remaining(chamber: Array, from_index: int) -> Dictionary:
	var expired := 0
	for i in range(from_index, chamber.size()):
		if int(chamber[i]) == Rules.Suit.EXPIRED:
			expired += 1
	var total := maxi(0, chamber.size() - from_index)
	return {"expired": expired, "fresh": total - expired, "total": total}

# ---------------------------------------------------------------- 道具

## 抽道具。current 是已有道具（只读）；超出 ITEM_CAP 的部分直接丢弃。
## 同名最多 max_same 张（软限制：重抽几次仍撞就认了，免得小池抽成一片同名牌）。
## 池子为空（经典第 1 局）时一张都抽不出来：按「全部丢弃」返回，不会掉进 randi_range(0, -1)。
##
## 返回 {added: Array[String], discarded: int, discarded_ids: Array[String]}
##   discarded_ids 是**具体丢掉了哪几张**（3D 要把它摆出来再演「没了」）。
##   池子为空那条路连 id 都抽不到，所以只有计数、没有 ids —— 2D / 3D 都以计数为准。
static func draw_items(rng: RandomNumberGenerator, pool: Array, current: Array, count: int,
		max_same := Rules.ITEM_SAME_CAP) -> Dictionary:
	var added: Array = []
	var discarded_ids: Array = []
	if count <= 0:
		return {"added": added, "discarded": 0, "discarded_ids": discarded_ids}
	if pool.is_empty():
		return {"added": added, "discarded": count, "discarded_ids": discarded_ids}
	for i in count:
		var id := _pick(rng, pool, current, added, max_same)
		if current.size() + added.size() >= Rules.ITEM_CAP:
			discarded_ids.append(id)
		else:
			added.append(id)
	return {"added": added, "discarded": discarded_ids.size(), "discarded_ids": discarded_ids}

## 从池里抽一张；手里同名已达上限就重抽。空池返回 ""（调用方已先拦一次）。
static func _pick(rng: RandomNumberGenerator, pool: Array, current: Array, added: Array,
		max_same: int) -> String:
	if pool.is_empty():
		return ""
	var id: String = pool[rng.randi_range(0, pool.size() - 1)]
	if max_same <= 0:
		return id
	var tries := 0
	while tries < 6 and _count_id(current, id) + _count_id(added, id) >= max_same:
		id = pool[rng.randi_range(0, pool.size() - 1)]
		tries += 1
	return id

static func _count_id(bag: Array, id: String) -> int:
	var n := 0
	for x in bag:
		if x == id:
			n += 1
	return n

## 每次装填双方各抽 lo ~ hi 张，直接写回 items（Array[Array]）。
## 返回每侧的抽取结果，供 UI 播报：[{added, discarded}, {added, discarded}]
static func refill(rng: RandomNumberGenerator, items: Array, pool := Rules.ITEM_POOL,
		lo := Rules.DRAW_MIN, hi := Rules.DRAW_MAX) -> Array:
	var results: Array = []
	for side in 2:
		var n := rng.randi_range(lo, hi)
		var res := draw_items(rng, pool, items[side], n)
		for id in res.added:
			items[side].append(id)
		results.append(res)
	return results

# ---------------------------------------------------------------- 工具

## Fisher-Yates（自实现，不依赖全局随机）。
static func shuffle(rng: RandomNumberGenerator, arr: Array) -> Array:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
	return arr

static func _refill(warehouse: Array, rng: RandomNumberGenerator) -> void:
	warehouse.clear()
	for i in Rules.WAREHOUSE_FRESH:
		warehouse.append(Rules.Suit.FRESH)
	for i in Rules.WAREHOUSE_EXPIRED:
		warehouse.append(Rules.Suit.EXPIRED)
	shuffle(rng, warehouse)