class_name Battle3D
extends RefCounted
## 3D 版玩法核心（P0）：纯逻辑、零节点引用，headless 可直接跑。
##
## 脊椎：
##   装 6 盘（比例公开、顺序隐藏）
##   → 调味（拿起牌，任意张，不占行动）
##   → 投喂（自己吃 / 夹给它，唯一占行动的操作）
##   → 揭晓（辣 +2 上火 / 水 −1 且自己吃到水再来一回合）
## 结算只有 0 / 2 / 4 三档：水 0、辣 +2、上火满 4 出局。

const PLAYER := 0
const AI := 1
const SIDES := [0, 1]

const PLATES := 6
const SPICY_CHOICES := [3, 4, 5]   ## 每轮辣数从这三档随机，开局公开
const HEAT_MAX := 4
const HEAT_SPICY := 2
const HEAT_WATER := -1
const HAND_MAX := CardDB.HAND_MAX
const DRAW_ON_START := 2
const DRAW_ON_RELOAD := 1
## 加菜配额：本弹匣固定 1 辣 1 水，洗好后藏在锅后两只罐里。
## 公开信息是「罐子少几只 = 加了几次」，所以「未知」只影响位置、不影响总量上界。
const EXTRA_TOTAL := 2
const EXTRA_SPICY_COUNT := 1

enum Phase { SEASON, FEED, OVER }
enum Target { SELF, OPPONENT }

const SIDE_NAMES := {0: "你", 1: "对面那只"}

var rng: RandomNumberGenerator

## 未上桌的盘，deck[0] = 当前盘。
## 每张盘：{uid, content, seasoned, know:[玩家, 猫], unknown, from_extra, recycled}
var deck: Array = []
## 已吃掉的盘：只做公开证据（进受方空盘叠），不再是回收资源。
## 每项：{uid, content, side, from_extra}
var eaten: Array = []
## 已撤走的盘：公开揭晓后被端走，不进空盘叠（没人吃）。
var discarded: Array = []
## 加菜配额：洗好的 [辣, 水]，藏在锅后两只罐里。
var extra_stack: Array = []
## 已取走的罐数（公开：罐子少了几只）。
var extra_drawn := 0
## 已被吃掉的扣碗内容：公开后用来收紧辣/水上界。
var extra_revealed: Array = []
var heat: Array = [0, 0]
var hands: Array = [[], []]
var skip_next: Array = [false, false]
var current := PLAYER
var phase: int = Phase.SEASON
var over := false
var winner := -1

## 公开计数：未知盘单独计，不进辣/水两堆。
var spicy_left := 0
var water_left := 0
var unknown_left := 0
var reloads := 0

var used: Dictionary = {}        ## {side: {card_id: count}} 本回合用量
var events: Array = []           ## 事件流，供 presenter3d 翻译成演出
var last: Dictionary = {}        ## 最近一次投喂结果
var ledger := Ledger3D.new()

var _uid := 0

func _init(p_rng: RandomNumberGenerator = null) -> void:
	if p_rng != null:
		rng = p_rng
	else:
		rng = RandomNumberGenerator.new()
		rng.randomize()

# ---------------------------------------------------------------- 生命周期

func start() -> void:
	heat = [0, 0]
	hands = [[], []]
	skip_next = [false, false]
	over = false
	winner = -1
	reloads = 0
	events = []
	last = {}
	current = PLAYER
	ledger.reset()
	_load_deck()
	for side in SIDES:
		for i in DRAW_ON_START:
			_draw(side)
	_begin_turn(PLAYER)

## 重装：重新抽辣数、洗入、各抽 1 张；账本与手牌保留。
func _load_deck() -> void:
	deck = []
	eaten = []
	discarded = []
	extra_stack = [Effects.SPICY, Effects.WATER]
	_shuffle(extra_stack)
	extra_drawn = 0
	extra_revealed = []
	var spicy := int(SPICY_CHOICES[rng.randi_range(0, SPICY_CHOICES.size() - 1)])
	spicy_left = spicy
	water_left = PLATES - spicy
	unknown_left = 0
	var contents: Array = []
	for i in spicy:
		contents.append(Effects.SPICY)
	for i in PLATES - spicy:
		contents.append(Effects.WATER)
	_shuffle(contents)
	for content in contents:
		deck.append(_make_plate(content))
	reloads += 1
	events.append("reload:%d:%d" % [spicy, PLATES - spicy])

func _begin_turn(side: int) -> void:
	# 锁喉：被跳过的人直接让回行动权，最多连跳 4 次防死循环
	var guard := 0
	while skip_next[side] and guard < 4:
		skip_next[side] = false
		events.append("skipped:%d" % side)
		side = 1 - side
		guard += 1
	current = side
	phase = Phase.SEASON
	used = {0: {}, 1: {}}
	events.append("turn:%d" % current)

# ---------------------------------------------------------------- 只读信息（演出/UI 用）

func plates_left() -> int:
	return deck.size()

func current_plate() -> Dictionary:
	return deck[0] if not deck.is_empty() else {}

func current_seasoned() -> bool:
	var plate := current_plate()
	return bool(plate.get("seasoned", false))

func current_is_unknown() -> bool:
	var plate := current_plate()
	return bool(plate.get("unknown", false))

## 某侧对当前盘已知的内容；-1 = 不知道。私知只在这里体现。
func known_by(side: int) -> int:
	var plate := current_plate()
	if plate.is_empty():
		return -1
	var know: Array = plate.get("know", [-1, -1])
	return int(know[side])

func heat_left(side: int) -> int:
	return HEAT_MAX - int(heat[side])

func hand_of(side: int) -> Array:
	return hands[side]

func used_count(side: int, card_id: String) -> int:
	var bag: Dictionary = used.get(side, {})
	return int(bag.get(card_id, 0))

## 公开读数：辣数区间。加菜配额固定 1 辣 1 水，所以不确定只有两种形态：
##   只加了 1 只扣碗 → [辣, 辣+1]；加满 2 只 → 上界=下界（必是 1 辣 1 水）。
func spicy_bounds() -> Dictionary:
	var revealed_spicy := 0
	for c in extra_revealed:
		if int(c) == Effects.SPICY:
			revealed_spicy += 1
	var hidden_spicy := maxi(0, EXTRA_SPICY_COUNT - revealed_spicy)   ## 还在扣碗 + 罐子里的辣
	var jars := extra_stack.size()
	var low := maxi(0, hidden_spicy - jars)                      ## 罐子最多还能装下这么多
	var high := mini(unknown_left, hidden_spicy)
	return {"min": spicy_left + low, "max": spicy_left + high}

## 公开概率：取上界/下界中点，供 AI 与玩家读数。
func spicy_p() -> float:
	var total := plates_left()
	if total <= 0:
		return 0.0
	var bounds := spicy_bounds()
	return 0.5 * (float(bounds["min"]) + float(bounds["max"])) / float(total)

## 公开账本：每个数字都要能在桌上找到实体（辣签 / 水珠 / 扣碗 / 罐 / 空盘）。
func public_tally() -> Dictionary:
	return {
		"spicy": spicy_left,
		"water": water_left,
		"unknown": unknown_left,
		"jars": extra_stack.size(),
		"drawn": extra_drawn,
		"plates": plates_left(),
		"eaten": eaten.size(),
		"discarded": discarded.size(),
	}

## 某侧已经吃掉的盘数（分两叠摆放的公开证据）。
func eaten_by(side: int) -> int:
	var n := 0
	for e in eaten:
		if int(e.get("side", -1)) == side:
			n += 1
	return n

## 回锅候选：最近的几只已吃盘（带辣/水与谁吃的），供 UI / AI 选。
func eaten_choices(limit := 3) -> Array:
	var out: Array = []
	var i := eaten.size() - 1
	while i >= 0 and out.size() < limit:
		var e: Dictionary = eaten[i]
		out.append({"index": i, "content": int(e["content"]), "side": int(e.get("side", -1))})
		i -= 1
	return out

## 守恒不变量：任何时候都该成立。测试直接断言这两条。
func invariant_ok() -> bool:
	if spicy_left < 0 or water_left < 0 or unknown_left < 0:
		return false
	if spicy_left + water_left + unknown_left != deck.size():
		return false
	return deck.size() + eaten.size() + discarded.size() + extra_stack.size() == PLATES + EXTRA_TOTAL

func snapshot() -> Dictionary:
	return {
		"current": current,
		"phase": phase,
		"over": over,
		"winner": winner,
		"heat": heat.duplicate(),
		"hands": [hands[0].duplicate(), hands[1].duplicate()],
		"plates_left": plates_left(),
		"spicy_left": spicy_left,
		"water_left": water_left,
		"unknown_left": unknown_left,
		"spicy_bounds": spicy_bounds(),
		"extra_left": extra_stack.size(),
		"eaten": eaten.size(),
		"discarded": discarded.size(),
		"tally": public_tally(),
		"seasoned": current_seasoned(),
		"reloads": reloads,
		"ledger": ledger.value(),
		"mood": ledger.mood,
	}

# ---------------------------------------------------------------- 校验

func can_apply(side: int, card_id: String, target_kind: String, options := {}) -> Dictionary:
	if over:
		return _fail("已经结束")
	if side != current:
		return _fail("还没轮到你")
	if phase == Phase.OVER:
		return _fail("已经结束")
	var spec := CardDB.get_card(card_id)
	if spec == null:
		return _fail("没有这张牌")
	if not hands[side].has(card_id):
		return _fail("手里没有这张")
	if used_count(side, card_id) >= spec.max_per_turn:
		return _fail("本回合已经用过")
	if not spec.has_target(target_kind):
		return _fail("目标不对")
	if deck.is_empty():
		return _fail("没有当前盘")
	for eff in spec.effects:
		var res := _check_effect(side, eff, options)
		if not res["ok"]:
			return res
	return {"ok": true, "reason": ""}

func _check_effect(side: int, eff: Dictionary, options := {}) -> Dictionary:
	var op := str(eff.get("op", ""))
	var plate := current_plate()
	match op:
		Effects.SET_CONTENT, Effects.MARK_SEASONED:
			if bool(plate.get("seasoned", false)):
				return _fail("这盘已经封过条")
		Effects.REVEAL_BASE:
			if known_by(side) != -1:
				return _fail("这盘你已经看过了")
		Effects.SWAP_ORDER:
			if deck.size() < 2:
				return _fail("没有下一盘可换")
		Effects.INSERT_PLATE:
			var source := str(eff.get("source", "new"))
			if source == "eaten" or source == "served":
				if eaten.is_empty():
					return _fail("没有可回收的空盘")
				var idx := int(options.get("eaten_index", -1))
				if idx >= eaten.size():
					return _fail("没有这只空盘")
			elif extra_stack.is_empty():
				return _fail("加菜罐空了")
		Effects.HEAT:
			var who := str(eff.get("who", "self"))
			var target_side: int = side if who == "self" else 1 - side
			var delta := int(eff.get("delta", 0))
			if delta < 0 and int(heat[target_side]) <= 0:
				return _fail("没有上火可以降")
			if delta > 0 and int(heat[target_side]) >= HEAT_MAX:
				return _fail("已经满了")
		Effects.SKIP_TURN:
			if skip_next[1 - side]:
				return _fail("对方已经被锁住")
	return {"ok": true, "reason": ""}

func _fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}

# ---------------------------------------------------------------- 调味（不占行动）

## 用一张牌：只改当前盘或状态，不消耗行动权，投喂仍然是唯一结束回合的方式。
## options：{"eaten_index": i} 只给「回锅」用（选哪只已吃盘回炉，-1/缺省 = 最近一只）。
func apply(side: int, card_id: String, target_kind: String, options := {}) -> Dictionary:
	var gate := can_apply(side, card_id, target_kind, options)
	if not gate["ok"]:
		return gate
	var spec := CardDB.get_card(card_id)
	var start_index := events.size()
	for eff in spec.effects:
		_execute(side, eff, options)
	hands[side].erase(card_id)          ## 只删一张
	used[side][card_id] = used_count(side, card_id) + 1
	events.append("card:%s:%d" % [card_id, side])
	## 撤盘可能把队列掏空：立即重装，不能把人卡在「没有当前盘」
	_ensure_deck()
	return {
		"ok": true,
		"reason": "",
		"events": events.slice(start_index),
		"state": snapshot(),
	}

func _execute(side: int, eff: Dictionary, options := {}) -> void:
	var op := str(eff.get("op", ""))
	var plate := current_plate()
	match op:
		Effects.SET_CONTENT:
			var old_content := int(plate["content"])
			var new_content := Effects.content_value(str(eff.get("content", "spicy")))
			if not bool(plate.get("unknown", false)) and old_content != new_content:
				if old_content == Effects.SPICY:
					spicy_left = maxi(0, spicy_left - 1)
				else:
					water_left = maxi(0, water_left - 1)
				if new_content == Effects.SPICY:
					spicy_left += 1
				else:
					water_left += 1
			plate["content"] = new_content
			plate["seasoned"] = true
			plate["know"][side] = new_content
			plate["know"][1 - side] = -1        ## 对方只知道「被封过条」
			events.append("seasoned:%s" % Effects.content_text(new_content))
		Effects.MARK_SEASONED:
			plate["seasoned"] = true
			events.append("seasoned:unknown")   ## 芥末：贴条不改结果
		Effects.REVEAL_BASE:
			plate["know"][side] = int(plate["content"])
			events.append("peek:%d" % side)
		Effects.DISCARD_PLATE:
			var gone := _take_current("discard")
			events.append("discard:%s" % Effects.content_text(int(gone["content"])))
		Effects.INSERT_PLATE:
			var source := str(eff.get("source", "new"))
			if source == "eaten" or source == "served":
				_reinsert_eaten(options)
			else:
				_open_extra_jar()
		Effects.SWAP_ORDER:
			if deck.size() >= 2:
				var tmp = deck[0]
				deck[0] = deck[1]
				deck[1] = tmp
				events.append("swapped")
		Effects.HEAT:
			var who := str(eff.get("who", "self"))
			var target_side: int = side if who == "self" else 1 - side
			var delta := int(eff.get("delta", 0))
			heat[target_side] = clampi(int(heat[target_side]) + delta, 0, HEAT_MAX)
			events.append("heat:%d:%d" % [target_side, int(heat[target_side])])
			_check_bust()
		Effects.SKIP_TURN:
			skip_next[1 - side] = true
			events.append("locked:%d" % (1 - side))
		Effects.LEDGER:
			## 账本只记「玩家对猫」，猫对玩家的行为不进账。
			if side == PLAYER:
				ledger.add(str(eff.get("kind", "grudge")), int(eff.get("n", 0)))
				events.append("ledger:%s" % ledger.mood)
		Effects.DRAW:
			for i in int(eff.get("n", 1)):
				_draw(side)
		_:
			push_warning("未实现的算子：%s" % op)

# ---------------------------------------------------------------- 投喂（唯一占行动）

## target 用 Target.SELF / Target.OPPONENT，指「这一盘给谁吃」。
func feed(side: int, target: int) -> Dictionary:
	if over:
		return _fail("已经结束")
	if side != current:
		return _fail("还没轮到你")
	if deck.is_empty():
		_ensure_deck()
	if deck.is_empty():
		return _fail("没有当前盘")
	phase = Phase.FEED
	var start_index := events.size()
	var plate: Dictionary = deck[0]
	var content := int(plate["content"])
	var victim: int = side if target == Target.SELF else 1 - side
	var extra_turn := false

	## 事件顺序 = 演出节拍顺序：上菜 → 揭晓 → 结算 → 进叠。
	events.append("serve:%d:%d" % [side, victim])
	events.append("reveal:%s" % Effects.content_text(content))

	if content == Effects.SPICY:
		heat[victim] = mini(HEAT_MAX, int(heat[victim]) + HEAT_SPICY)
		events.append("hit:%d" % victim)
		if side == PLAYER and target == Target.OPPONENT:
			ledger.add("grudge", 2)      ## 你夹辣过去，它记仇
	elif target == Target.SELF:
		heat[side] = maxi(0, int(heat[side]) + HEAT_WATER)
		extra_turn = true
		events.append("water_self:%d" % side)
		if side == PLAYER:
			ledger.add("grudge", 1)      ## 它没占到便宜，记你一笔
	else:
		events.append("water_opponent:%d" % victim)
		if side == PLAYER:
			ledger.add("favor", 1)       ## 白送它一口汤 + 一个回合

	events.append("heat:%d:%d" % [victim, int(heat[victim])])
	_take_current("eaten", victim)
	events.append("eaten:%d:%s" % [victim, Effects.content_text(content)])
	last = {
		"actor": side,
		"target": target,
		"victim": victim,
		"content": content,
		"from_extra": bool(plate.get("from_extra", false)),
		"extra_turn": extra_turn,
		"heat": heat.duplicate(),
	}

	_check_bust()
	var result := {
		"ok": true,
		"reason": "",
		"events": events.slice(start_index),
		"last": last,
		"state": snapshot(),
	}
	if over:
		result["over"] = true
		result["winner"] = winner
		return result

	if deck.is_empty():
		_load_deck()
		for draw_side in SIDES:
			for i in DRAW_ON_RELOAD:
				_draw(draw_side)

	if extra_turn:
		_begin_turn(side)
	else:
		_begin_turn(1 - side)
	result["state"] = snapshot()
	return result

# ---------------------------------------------------------------- 内部

## 把当前盘从队列拿走。
## rule = "eaten" → 进空盘叠（谁吃的一目了然）；rule = "discard" → 被端走，不进叠。
func _take_current(rule := "eaten", side := -1) -> Dictionary:
	var plate: Dictionary = deck.pop_front()
	if bool(plate.get("unknown", false)):
		unknown_left = maxi(0, unknown_left - 1)
		if bool(plate.get("from_extra", false)):
			extra_revealed.append(int(plate["content"]))   ## 扣碗被吃 → 内容对双方公开
	elif int(plate["content"]) == Effects.SPICY:
		spicy_left = maxi(0, spicy_left - 1)
	else:
		water_left = maxi(0, water_left - 1)
	if rule == "discard":
		discarded.append({"uid": plate["uid"], "content": int(plate["content"])})
	else:
		eaten.append({
			"uid": plate["uid"],
			"content": int(plate["content"]),
			"side": side,
			"from_extra": bool(plate.get("from_extra", false)),
		})
	return plate

## 加菜：从锅后两只罐里取一份。内容玩家看不到，但配额是公开的 1 辣 1 水。
func _open_extra_jar() -> void:
	var content: int = extra_stack.pop_back()
	extra_drawn += 1
	var plate := _make_plate(content, true)
	plate["from_extra"] = true
	deck.append(plate)
	unknown_left += 1
	events.append("jar_opened:%d" % extra_stack.size())

## 回锅：把一只已吃盘放回队尾。吃过的内容本来就已经公开，所以不再「变回未知」。
func _reinsert_eaten(options: Dictionary) -> void:
	var idx := int(options.get("eaten_index", -1))
	if idx < 0 or idx >= eaten.size():
		idx = eaten.size() - 1
	var plate: Dictionary = eaten[idx]
	eaten.remove_at(idx)
	var content := int(plate["content"])
	plate["seasoned"] = false
	plate["unknown"] = false
	plate["recycled"] = true
	plate["know"] = [content, content]      ## 双方都知道这盘是什么
	deck.append(plate)
	if content == Effects.SPICY:
		spicy_left += 1
	else:
		water_left += 1
	events.append("recycle:%s" % Effects.content_text(content))

func _check_bust() -> void:
	if over:
		return
	for side in SIDES:
		if int(heat[side]) >= HEAT_MAX:
			over = true
			phase = Phase.OVER
			winner = 1 - side
			events.append("over:%d" % winner)
			return

func _draw(side: int) -> void:
	if hands[side].size() >= HAND_MAX:
		return
	var pool := CardDB.ids()
	if pool.is_empty():
		return
	var card_id: String = pool[rng.randi_range(0, pool.size() - 1)]
	hands[side].append(card_id)
	events.append("draw:%d:%s" % [side, card_id])

func _make_plate(content: int, unknown := false) -> Dictionary:
	_uid += 1
	return {
		"uid": _uid,
		"content": content,
		"seasoned": false,
		"know": [-1, -1],
		"unknown": unknown,
		"from_extra": false,
		"recycled": false,
	}

## 队列被掏空（撤盘 / 吃完）就立即重装：规则上 6 盘耗尽必须洗新牌，不能卡住回合。
func _ensure_deck() -> void:
	if over or not deck.is_empty():
		return
	_load_deck()
	for side in SIDES:
		for i in DRAW_ON_RELOAD:
			_draw(side)

func _shuffle(arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
