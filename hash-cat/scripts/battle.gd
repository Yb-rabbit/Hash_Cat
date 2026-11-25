class_name Battle
extends RefCounted
## 单局状态机：零节点引用，只用信号向外广播。
## 流程：LOADING → TURN_START → ACTION_SELECT → RESOLVE → CHECK → (ROUND_OVER | LOADING | TURN_START)

signal state_changed(state: int)
signal told(text: String, emotion: String)      ## AI 演出（文案 + 表情 key）
signal notice(text: String)                     ## 中立播报（道具、跳过、丢弃等）
signal fired(info: Dictionary)                  ## 开出一枪：{actor, target, suit, damage_target, hp}
signal reloaded(info: Dictionary)                ## 装填完成：{chamber, items}
signal items_changed(side: int)                 ## 某侧道具数量变化
signal round_ended(result: Dictionary)          ## {winner, hp, chamber}

var rng: RandomNumberGenerator

var hp: Array = [Rules.HP_MAX, Rules.HP_MAX]
var items: Array = [[], []]                     ## Array[Array[String]]，每侧一个包
var chamber: Array = []                         ## Array[int]，0 虚 1 实
var chamber_index := 0
var current := Rules.PLAYER
var state: int = Rules.State.LOADING
var last_item_used: Array = ["", ""]            ## 同名不可连用（裁决 A2）
var skip_next: Array = [false, false]           ## 纸箱扣：跳过下一回合
var knows_current: Array = [false, false]       ## 是否已窥视当前弹
var known_suit: Array = [-1, -1]                ## 窥视结果，-1 未知

func _init(p_rng: RandomNumberGenerator = null) -> void:
	rng = p_rng if p_rng != null else Rules.make_rng()

# ---------------------------------------------------------------- 生命周期

## 开始一局。carry_items 供测试注入；正式流程（A1′：局间清空重抽）传空数组。
func start(carry_items: Array = [[], []]) -> void:
	hp = [Rules.HP_MAX, Rules.HP_MAX]
	items = [carry_items[0].duplicate(), carry_items[1].duplicate()]
	current = Rules.PLAYER
	last_item_used = ["", ""]
	skip_next = [false, false]
	knows_current = [false, false]
	known_suit = [-1, -1]
	_load()
	_begin_turn()

func _load() -> void:
	chamber = Loader.build_chamber(rng)
	chamber_index = 0
	knows_current = [false, false]
	known_suit = [-1, -1]
	state = Rules.State.LOADING
	state_changed.emit(state)

	var results := Loader.refill(rng, items)
	for side in 2:
		var res: Dictionary = results[side]
		if res.discarded > 0:
			notice.emit("道具栏已满（%d/%d），%d 件被丢弃" % [items[side].size(), Rules.MAX_ITEMS, res.discarded])
		items_changed.emit(side)
	reloaded.emit({"chamber": chamber.duplicate(), "items": [items[0].duplicate(), items[1].duplicate()]})

func _begin_turn() -> void:
	var guard := 0
	while true:
		state = Rules.State.TURN_START
		state_changed.emit(state)
		items_changed.emit(current)
		if skip_next[current]:
			skip_next[current] = false
			notice.emit("%s被纸箱扣住，跳过这一回合" % Rules.side_name(current))
			current = 1 - current
			guard += 1
			if guard < 4:
				continue
		break
	state = Rules.State.ACTION_SELECT
	state_changed.emit(state)

# ---------------------------------------------------------------- 玩家 / AI 行动

## 开枪。target 用 Rules.Target。
func request_shoot(target: int) -> Dictionary:
	if state != Rules.State.ACTION_SELECT:
		return {"ok": false, "reason": "现在不能开枪"}

	var actor := current
	state = Rules.State.RESOLVE
	state_changed.emit(state)

	var suit: int = chamber[chamber_index]
	chamber_index += 1

	var next_actor := actor
	var damage_target := -1
	if suit == Rules.Suit.LIVE:
		damage_target = actor if target == Rules.Target.SELF else 1 - actor
		hp[damage_target] = maxi(0, hp[damage_target] - 1)
		next_actor = 1 - actor
	else:
		if target == Rules.Target.ENEMY:
			next_actor = 1 - actor

	# 这一发已用掉：窥视信息随之作废（裁决 A4）；连续同名道具限制随行动结束重置
	knows_current = [false, false]
	known_suit = [-1, -1]
	last_item_used[actor] = ""

	fired.emit({
		"actor": actor,
		"target": target,
		"suit": suit,
		"damage_target": damage_target,
		"hp": hp.duplicate(),
	})

	state = Rules.State.CHECK
	state_changed.emit(state)
	return _after_check(next_actor)

## 使用道具。不消耗行动权（用完仍须开枪）。
func use_item(id: String) -> Dictionary:
	var check := item_usable(current, id)
	if not check.ok:
		return check

	var actor := current
	items[actor].erase(id)
	last_item_used[actor] = id

	match id:
		Rules.PEEK:
			known_suit[actor] = chamber[chamber_index]
			knows_current[actor] = true
			notice.emit("%s偷看了一眼：这一发是%s。" % [
				Rules.side_name(actor),
				"实弹" if known_suit[actor] == Rules.Suit.LIVE else "虚弹",
			])
		Rules.CATNIP:
			chamber_index += 1
			knows_current = [false, false]
			known_suit = [-1, -1]
			notice.emit("猫薄荷把这一发弹飞了（真假不明）。")
			items_changed.emit(actor)
			if chamber_index >= chamber.size():
				state = Rules.State.CHECK
				state_changed.emit(state)
				return _after_check(actor)
			return {"ok": true, "reason": ""}
		Rules.LICK:
			hp[actor] = mini(Rules.HP_MAX, hp[actor] + 1)
			notice.emit("%s舔了三下，回 1 血。" % Rules.side_name(actor))
		Rules.BOX:
			skip_next[1 - actor] = true
			notice.emit("%s把纸箱扣在了对面头上。" % Rules.side_name(actor))

	items_changed.emit(actor)
	return {"ok": true, "reason": ""}

## 道具是否可用；不可用时给出原因（UI 置灰 + tooltip 复用）。
func item_usable(side: int, id: String) -> Dictionary:
	if state != Rules.State.ACTION_SELECT:
		return {"ok": false, "reason": "现在不能使用道具"}
	if side != current:
		return {"ok": false, "reason": "还没轮到"}
	if not items[side].has(id):
		return {"ok": false, "reason": "没有这件道具"}
	if last_item_used[side] == id:
		return {"ok": false, "reason": "同名道具不能连续使用"}
	match id:
		Rules.LICK:
			if hp[side] >= Rules.HP_MAX:
				return {"ok": false, "reason": "生命已满"}
		Rules.PEEK:
			if knows_current[side]:
				return {"ok": false, "reason": "已经知道这一发了"}
		Rules.BOX:
			if skip_next[1 - side]:
				return {"ok": false, "reason": "对手已经被扣住"}
	return {"ok": true, "reason": ""}

## 某侧持有的道具清单（按种类聚合），供 UI 渲染 2×3 格。
func available_items(side: int) -> Array:
	var out: Array = []
	for id in items[side]:
		var found := false
		for entry in out:
			if entry.id == id:
				entry.count += 1
				found = true
				break
		if not found:
			out.append({"id": id, "count": 1})
	return out

# ---------------------------------------------------------------- 查询

func remaining() -> Dictionary:
	return Loader.remaining(chamber, chamber_index)

func live_remaining() -> int:
	return remaining().live

func total_remaining() -> int:
	return remaining().total

func current_bullet_suit() -> int:
	if chamber_index >= chamber.size():
		return -1
	return chamber[chamber_index]

# ---------------------------------------------------------------- 内部

func _after_check(next_actor: int) -> Dictionary:
	if hp[0] <= 0 or hp[1] <= 0:
		var winner := Rules.AI if hp[0] <= 0 else Rules.PLAYER
		state = Rules.State.ROUND_OVER
		state_changed.emit(state)
		var result := {"winner": winner, "hp": hp.duplicate(), "chamber": chamber.duplicate()}
		round_ended.emit(result)
		return {"ok": true, "round_over": true, "result": result}

	if chamber_index >= chamber.size():
		_load()
		current = next_actor
		_begin_turn()
		return {"ok": true, "reloaded": true}

	current = next_actor
	_begin_turn()
	return {"ok": true}
