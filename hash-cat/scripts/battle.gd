class_name Battle
extends RefCounted
## 单局状态机：零节点引用，只用信号向外广播。
## 流程：LOAD → TURN_START → ACTION_SELECT → RESOLVE → CHECK → (ROUND_OVER | LOAD | TURN_START)
##
## 规则基线对齐《恶魔轮盘》：生命 2/4/6；装填 2~8 条薄荷（必含新鲜与过期）；
## 过期扣 1 点并换人；新鲜打自己拿到额外回合；弹尽重装。
## 第 3 局最后 2 格是「褪色电量」：只剩这 2 格时缆线被剪断 —— 回血道具失效
## （口香糖还能嚼，但一点都回不上来）。**伤害仍是 1 点**：掉进褪色电量不会一击必杀，
## 照常一发一发打（2D 版遗留的 sudden death「这一发就是命」已废弃）。
## 纸巾 = 手锯（下一枪 +1，打自己也加，打完失效）；大红叉 = 啤酒（弹出当前并公开，回合不结束）。

signal state_changed(state: int)
signal told(text: String, emotion: String)      ## AI 演出（文案 + 表情 key）
signal notice(text: String)                     ## 中立播报（装填 / 道具 / 跳过 / 扣血）——只上画面中央那行大字
signal logged(text: String)                     ## 战况流水：一行一条决策，只进日志面板，不上提示条
signal fired(info: Dictionary)                  ## 开出一枪：{actor, target, suit, damage, hp}
signal reloaded(info: Dictionary)               ## 装填完成：{chamber, fresh, expired, items}
signal items_changed(side: int)                 ## 某侧道具数量变化
## 有人真的用掉了一张道具（成功那一次才发）。结算统计用。
signal item_used(side: int, id: String)
signal round_ended(result: Dictionary)          ## {winner, hp, hp_max, chamber}

var rng: RandomNumberGenerator

var hp_max: int = Rules.HP_DEFAULT          ## 本局生命上限（经典 2、4、6；无尽 2~5）
var hp: Array = [0, 0]
var rules: RunRules = null                      ## 本场规则；null = 单局夹具（测试直接 new Battle）
var round_index := 1                            ## 第几轮（1 起），规则按它给装填/道具阶梯
var items: Array = [[], []]                     ## Array[Array[String]]，每侧一个包
var warehouse: Array = []                       ## 薄荷仓库（本局持有，抽光补池）
var chamber: Array = []                         ## Array[int]，0 新鲜 1 过期
var chamber_index := 0
var current := Rules.PLAYER
var state: int = Rules.State.LOAD

var skip_next: Array = [false, false]           ## 黄油：跳过整个回合
var buttered: Array = [false, false]            ## 黄油：围过它、但它还没真的行动 —— 这期间不能再围
var sawed: Array = [false, false]               ## 纸巾（手锯）：下一枪 +1，打自己也加
var knows_current: Array = [false, false]       ## 手套：是否已知当前这一条
var known_suit: Array = [-1, -1]                ## 手套结果，-1 未知
var known_pos: Array = [{}, {}]                 ## 耳机：{chamber 下标: suit} 私知
var skipped: Array = []                         ## 上一次换人时被黄油跳过的人；main 取走演出
## 上一次装填「抽到了但留不住」的牌（每侧一串 id）：道具格满了 → Loader 直接丢掉。
## 规则上它们从来没进过 items，所以 2D 那边什么都不显示；3D 拿它演一拍
## 「多出来、留不住的牌」（摆出来 → 指上去能看清 → 当场没了）。
var last_discarded: Array = [[], []]

func _init(p_rng: RandomNumberGenerator = null, p_hp_max := 0) -> void:
	rng = p_rng if p_rng != null else Rules.make_rng()
	if p_hp_max > 0:
		hp_max = p_hp_max

## 接上本场规则与轮次：血量、装填区间、道具池、抽取张数全由 RunRules 决定。
## 不调它时（测试直接 new Battle）走 Rules 里的默认值，行为与从前一致。
func setup(p_rules: RunRules, p_round_index: int) -> void:
	rules = p_rules
	round_index = maxi(1, p_round_index)
	hp_max = rules.hp_for_round(round_index, rng)

# ---------------------------------------------------------------- 规则取值

func chamber_min() -> int:
	return rules.chamber_min(round_index) if rules != null else Rules.CHAMBER_MIN

func chamber_max() -> int:
	return rules.chamber_max(round_index) if rules != null else Rules.CHAMBER_MAX

func item_pool() -> Array:
	return rules.items_for_round(round_index) if rules != null else Rules.ITEM_POOL

func draw_min() -> int:
	return rules.draw_min(round_index, hp_max) if rules != null else Rules.DRAW_MIN

func draw_max() -> int:
	return rules.draw_max(round_index, hp_max) if rules != null else Rules.DRAW_MAX

## 本局最后几格算「褪色电量」（经典第 3 局 = 2）；前两局 / 无尽 / 单局夹具 = 0。
func cable_cut_at() -> int:
	return rules.cable_cut_at(round_index) if rules != null else 0

## 该侧是否已断缆（只剩褪色电量）：断缆后回血无效（伤害照常 1 点，不再一击必杀）。
## 用 hp 派生而不另存标记 —— 断缆后口香糖也回不上来，血量只降不升，状态天然粘住；
## 测试夹具直接改 hp 也能正确复现。
func in_sudden_death(side: int) -> bool:
	var at := cable_cut_at()
	return at > 0 and int(hp[side]) <= at

## 装填后的先手：规则说定就按规则（无尽偏向玩家），否则沿用上一发结果。
func _reload_first(fallback: int) -> int:
	if rules != null and rules.reload_first >= 0:
		return rules.reload_first
	return fallback

# ---------------------------------------------------------------- 生命周期

## 开始一局。p_hp_max > 0 时覆盖本局生命上限（测试夹具用；MatchFlow 走 setup）。
func start(p_hp_max := 0) -> void:
	if p_hp_max > 0:
		hp_max = p_hp_max
	if hp_max <= 0:
		hp_max = Rules.HP_DEFAULT
	hp = [hp_max, hp_max]
	items = [[], []]
	current = Rules.PLAYER
	skip_next = [false, false]
	buttered = [false, false]
	sawed = [false, false]
	_reset_knowledge()
	warehouse = Loader.make_warehouse(rng)
	_load()
	_begin_turn()

## 装填：后手抽 2~8 条薄荷（校验 + 重抽），再按本轮规则给双方抽道具
## （经典 0 / 2 / 4 张，无尽 2~4 张；第 1 局池子为空，一张都不发）。
func _load() -> void:
	var stage := Loader.draw_stage(rng, warehouse, chamber_min(), chamber_max())
	chamber = stage.chamber
	chamber_index = 0
	skip_next = [false, false]      ## 黄油只买到这一个弹匣里的一个回合，重装即解围
	buttered = [false, false]       ## 围困记录同样只算这一个弹匣
	_reset_knowledge()
	state = Rules.State.LOAD
	state_changed.emit(state)
	notice.emit("装填 %d 条薄荷：新鲜 %d · 过期 %d，顺序未知。" % [
		chamber.size(), int(stage.fresh), int(stage.expired),
	])
	# 装填的流水不在这里发：_load() 发生在 Battle.start() 内部，那时 UI 还没接上
	# logged 信号（首次装填必丢）。交给 main._play_load()，每次装填都会走一遍。
	var results := Loader.refill(rng, items, item_pool(), draw_min(), draw_max())
	last_discarded = [[], []]
	for side in 2:
		var res: Dictionary = results[side]
		var added: Array = res.added
		last_discarded[side] = (res.get("discarded_ids", []) as Array).duplicate()
		if int(res.discarded) > 0:
			notice.emit("%s 的道具格已满（%d/%d），%d 张被丢弃。" % [
				Rules.side_name(side), items[side].size(), Rules.ITEM_CAP, int(res.discarded),
			])
		if added.size() > 0:
			var names := PackedStringArray()
			for id in added:
				names.append(Rules.item_name(id))
			notice.emit("%s 抽到 %d 张道具牌：%s" % [Rules.side_name(side), added.size(), "、".join(names)])
		items_changed.emit(side)
	reloaded.emit({
		"chamber": chamber.duplicate(),
		"fresh": int(stage.fresh),
		"expired": int(stage.expired),
		"items": [items[0].duplicate(), items[1].duplicate()],
	})

func _begin_turn() -> void:
	skipped.clear()                 ## 跳过名单只算这一次换人的账
	var guard := 0
	while true:
		state = Rules.State.TURN_START
		state_changed.emit(state)
		if skip_next[current]:
			skip_next[current] = false
			skipped.append(current)
			logged.emit("%s被黄油围住 · 跳过回合" % Rules.side_tag(current))
			current = 1 - current
			guard += 1
			if guard < 4:
				continue
			break
		## 它真的要行动了：身上那条「已经被围过」的记录作废 —— 之后才能再围它。
		## 被跳过的人走的是上面的 continue，到不了这里，所以要等它真的动过才行。
		buttered[current] = false
		break
	state = Rules.State.ACTION_SELECT
	state_changed.emit(state)

# ---------------------------------------------------------------- 射击（占行动）

## 开枪。target 用 Rules.Target。过期伤害 = 1，纸巾（手锯）加成对「打自己」同样生效。
func request_shoot(target: int) -> Dictionary:
	if state != Rules.State.ACTION_SELECT:
		return {"ok": false, "reason": "现在不能射击"}
	if chamber_index >= chamber.size():
		return {"ok": false, "reason": "枪膛里没有薄荷"}

	var actor := current
	state = Rules.State.RESOLVE
	state_changed.emit(state)

	var suit: int = int(chamber[chamber_index])
	chamber_index += 1
	var next_actor := 1 - actor
	var victim := -1
	var damage := 0
	var extra_turn := false
	var cut_before := [in_sudden_death(0), in_sudden_death(1)]   ## 这一枪之前谁已经断缆
	if suit == Rules.Suit.EXPIRED:
		victim = actor if target == Rules.Target.SELF else 1 - actor
		## 断缆只让回血失效，**不改变伤害**：褪色电量照常一发一发打掉
		## （第 3 局双方都是 6 点血，没有"这一发就是命"那种一击必杀）。
		damage = Rules.DAMAGE + (Rules.TISSUE_BONUS if sawed[actor] else 0)
		hp[victim] = maxi(0, int(hp[victim]) - damage)
	else:
		if target == Rules.Target.SELF:
			next_actor = actor               ## 新鲜打自己 → 额外回合
			extra_turn = true

	_reset_knowledge()
	sawed[actor] = false                ## 手锯只加成这一枪，打完失效

	## 刚被打跨进褪色电量：这一枪之后缆线就被剪断（回血从此失效，伤害照旧 1 点）
	var cut_side := -1
	for side in 2:
		if int(hp[side]) > 0 and in_sudden_death(side) and not bool(cut_before[side]):
			cut_side = side
			break
	if cut_side >= 0:
		logged.emit("%s 断缆 · 只剩 %d 格褪色电量：回血从此失效（伤害照常 1 点）" % [
			Rules.side_tag(cut_side), cable_cut_at(),
		])

	fired.emit({
		"actor": actor,
		"target": target,
		"suit": suit,
		"damage": damage,
		"victim": victim,
		"extra_turn": extra_turn,
		"cut": cut_side,
		"hp": hp.duplicate(),
	})
	# 日志流水一行一件事：谁 → 谁、结果、还剩多少。空包不扣血所以不带括号。
	var arrow := " 自射" if target == Rules.Target.SELF else " → %s" % Rules.side_tag(1 - actor)
	if suit == Rules.Suit.EXPIRED:
		logged.emit("%s%s · 过期 −%d（%s %d/%d）" % [
			Rules.side_tag(actor), arrow, damage,
			Rules.side_tag(victim), int(hp[victim]), hp_max,
		])
	else:
		logged.emit("%s%s · 新鲜（空）" % [Rules.side_tag(actor), arrow])

	state = Rules.State.CHECK
	state_changed.emit(state)
	var res := _after_check(next_actor)
	res["damage"] = damage              ## 过期恒 1 点（+手锯），断缆也不加成
	res["cut"] = cut_side
	return res

# ---------------------------------------------------------------- 道具（不占行动）

## 使用道具。所有牌都不消耗行动权；大红叉（啤酒）弹出当前薄荷，回合仍然继续。
func use_item(id: String) -> Dictionary:
	var check := item_usable(current, id)
	if not check.ok:
		return check
	var actor := current
	items[actor].erase(id)
	var healed := true                  ## 只有口香糖会改它：断缆时 true → false（牌吃了但没回血）

	match id:
		Rules.TISSUE:
			sawed[actor] = true
			notice.emit("%s 抽出纸巾把枪管擦亮：下一枪 %d 点伤害，打自己也一样。" % [
				Rules.side_name(actor), Rules.DAMAGE + Rules.TISSUE_BONUS,
			])
			_log_item(actor, id, "· 下一枪 %d" % (Rules.DAMAGE + Rules.TISSUE_BONUS))
		Rules.GUM:
			## 缆线断了就回不上来：牌照吃、动作照做，一点血都不涨。
			## 有没有回血要往外说（healed）—— 演出层据此决定"数字正常涨"还是"跳 ? 变红"。
			if in_sudden_death(actor):
				healed = false
				notice.emit("%s 嚼了风味口香糖 —— 缆线已断，甜味救不了它（%d/%d）。" % [
					Rules.side_name(actor), int(hp[actor]), hp_max,
				])
				_log_item(actor, id, "· 没回血（缆线已断）")
			else:
				hp[actor] = mini(hp_max, int(hp[actor]) + 1)
				notice.emit("%s 嚼了风味口香糖，回 1 点生命（%d/%d）。" % [Rules.side_name(actor), int(hp[actor]), hp_max])
				_log_item(actor, id, "· 回 1（%d/%d）" % [int(hp[actor]), hp_max])
		Rules.BUTTER:
			skip_next[1 - actor] = true
			buttered[1 - actor] = true
			notice.emit("%s 抹开黄油：对方被围住，整个回合作废。" % Rules.side_name(actor))
			_log_item(actor, id)                ## 跳过本身等下一回合的 logged 那行去记
		Rules.GLOVES:
			knows_current[actor] = true
			known_suit[actor] = current_suit()
			notice.emit(_private_text(actor, "戴上手套摸了一眼：这一条是%s。" % Rules.suit_name(known_suit[actor])))
			_log_item(actor, id, "→ " + Rules.suit_name(known_suit[actor]))
		Rules.SAUSAGE:
			_flip_current(actor)
		Rules.HEADPHONES:
			_reveal_one(actor)
		Rules.RED_CROSS:
			var idx := chamber_index
			var ejected := current_suit()
			chamber_index += 1                              ## 弹出这一条（= 啤酒）
			known_pos[0].erase(idx)
			known_pos[1].erase(idx)
			## 「当前」换了：两边都没看过新的这一条，旧结论必须作废
			## （否则 UI 会把旧真假贴到新条上，AI 的 known_suit_of 也会拿到旧值去决策）
			knows_current = [false, false]
			known_suit = [-1, -1]
			notice.emit("%s 举起大红叉：这一条被弹出，是%s。" % [
				Rules.side_name(actor), Rules.suit_name(ejected),
			])
			_log_item(actor, id, "· 弹出" + Rules.suit_name(ejected))
			items_changed.emit(actor)
			item_used.emit(actor, id)
			state = Rules.State.CHECK
			state_changed.emit(state)
			## 没开枪：不换人；弹空则 _after_check 让本人重装后继续
			var ejected_res := _after_check(actor)
			ejected_res["ejected"] = true
			ejected_res["suit"] = ejected
			return ejected_res

	items_changed.emit(actor)
	item_used.emit(actor, id)
	return {"ok": true, "reason": "", "healed": healed}

## 道具是否可用；不可用时给出原因（UI 置灰 + tooltip 复用）。
func item_usable(side: int, id: String) -> Dictionary:
	if state != Rules.State.ACTION_SELECT:
		return {"ok": false, "reason": "现在不能使用道具"}
	if side != current:
		return {"ok": false, "reason": "还没轮到你"}
	if not items[side].has(id):
		return {"ok": false, "reason": "没有这张道具牌"}
	if chamber_index >= chamber.size():
		return {"ok": false, "reason": "枪膛里没有薄荷"}
	match id:
		Rules.TISSUE:
			if sawed[side]:
				return {"ok": false, "reason": "下一枪已经加过伤了"}
		Rules.GUM:
			## 断缆（褪色电量）**不再闸掉这张牌**：还能嚼，只是回不上血 —— 那件事由
			## use_item 返回的 healed 说，演出层负责让玩家看见"确实动了，但没结果"。
			if int(hp[side]) >= hp_max:
				return {"ok": false, "reason": "生命已满"}
		Rules.GLOVES:
			if knows_current[side]:
				return {"ok": false, "reason": "已经知道这一条了"}
		Rules.BUTTER:
			if buttered[1 - side]:
				return {"ok": false, "reason": "对方已经被围过一次了 —— 等它真的行动完再说"}
		Rules.HEADPHONES:
			if _unknown_indices(side).is_empty():
				return {"ok": false, "reason": "已经没有未知的薄荷"}
	return {"ok": true, "reason": ""}

## 某侧持有的道具清单（按种类聚合），供 UI 渲染道具格。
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

func expired_remaining() -> int:
	return int(remaining().expired)

func total_remaining() -> int:
	return int(remaining().total)

## 公开概率：剩余过期 / 剩余总数。
func expired_p() -> float:
	var total := total_remaining()
	if total <= 0:
		return 0.0
	return float(expired_remaining()) / float(total)

func current_suit() -> int:
	if chamber_index >= chamber.size():
		return -1
	return int(chamber[chamber_index])

## 某侧对当前这一条的结论（手套 / 火腿肠），-1 = 不知道。
func known_suit_of(side: int) -> int:
	if knows_current[side]:
		return int(known_suit[side])
	return -1

func stage_info() -> Dictionary:
	var rem := remaining()
	return {
		"size": chamber.size(),
		"index": chamber_index,
		"fresh": int(rem.fresh),
		"expired": int(rem.expired),
		"total": int(rem.total),
	}

# ---------------------------------------------------------------- 内部

## 火腿肠：翻转当前这一条。**只改，不揭示**。
##
## 翻转是确定性的（新鲜↔过期一一对应），所以「翻完告诉你结果」就等于
## 「顺便告诉你原来是什么」= 白送一次手套。只有翻之前就已经知道原值的
## （手套 / 耳机看过），翻完才配拿到新值；其余情况翻完仍然一无所知。
##
## 所以那两张私知牌的分工是：
##   手套 = 看一眼现在 → 知道
##   火腿肠 = 赌一把改掉 → 想把过期变成新鲜，但不知道自己赌成了没有
func _flip_current(actor: int) -> void:
	var idx := chamber_index
	if idx >= chamber.size():
		_log_item(actor, Rules.SAUSAGE)     ## 牌已经用掉但没东西可翻，也留一笔，别静默消失
		return
	var was: int = int(chamber[idx])
	var flipped: int = Rules.Suit.FRESH if was == Rules.Suit.EXPIRED else Rules.Suit.EXPIRED
	chamber[idx] = flipped
	## 不但要「他知道自己知道」，还要 known_suit 真的对得上原值（防脏数据）
	var knew: bool = bool(knows_current[actor]) and int(known_suit[actor]) == was
	knows_current = [false, false]
	known_suit = [-1, -1]
	known_pos[actor].erase(idx)
	known_pos[1 - actor].erase(idx)
	if knew:
		knows_current[actor] = true
		known_suit[actor] = flipped
		notice.emit(_private_text(actor, "火腿肠换了个味道：这一条变成%s。" % Rules.suit_name(flipped)))
		_log_item(actor, Rules.SAUSAGE, "→ " + Rules.suit_name(flipped))
	else:
		notice.emit(_private_text(actor, "火腿肠换了个味道：翻过去了，你还是没看清。"))
		_log_item(actor, Rules.SAUSAGE)

## 耳机：随机曝一条剩余薄荷（仅自己可见）。
func _reveal_one(actor: int) -> void:
	var candidates := _unknown_indices(actor)
	if candidates.is_empty():
		_log_item(actor, Rules.HEADPHONES)
		return
	var idx: int = int(candidates[rng.randi_range(0, candidates.size() - 1)])
	known_pos[actor][idx] = int(chamber[idx])
	notice.emit(_private_text(actor, "耳机里有人报了个数：从这一发往后第 %d 条是%s。" % [
		idx - chamber_index + 1, Rules.suit_name(chamber[idx]),
	]))
	_log_item(actor, Rules.HEADPHONES, "· 第 %d 条=%s" % [
		idx - chamber_index + 1, Rules.suit_name(chamber[idx]),
	])

## 还没被这侧看过的下标（耳机候选）。
func _unknown_indices(side: int) -> Array:
	var out: Array = []
	for i in range(chamber_index, chamber.size()):
		if not known_pos[side].has(i):
			out.append(i)
	return out

## 私知播报：猫用道具时不能把信息漏给玩家。
func _private_text(actor: int, text: String) -> String:
	if actor == Rules.PLAYER:
		return text
	return "对面那只动了动耳朵，没让你看见。"

## 私知牌：效果只有用的人自己知道，台词和日志都不能替它说出去。
## 公开方法（不是 _ 开头）：3D 演出层也要用它判断「这张该不该演成看不见」。
func is_private_item(id: String) -> bool:
	return id == Rules.GLOVES or id == Rules.SAUSAGE or id == Rules.HEADPHONES

## 用牌写一行流水。detail 是「可公开的效果」——纸巾下一枪几点、口香糖回了多少、
## 大红叉弹出什么，这些双方都看得见，照写。对面用私知牌时把 detail 整段换成
## 「（你看不见）」：**出了哪张牌是公开的，看清楚什么不是**。
func _log_item(actor: int, id: String, detail := "") -> void:
	var tag := Rules.side_tag(actor)
	var item := Rules.item_name(id)
	if actor != Rules.PLAYER and is_private_item(id):
		logged.emit("%s用【%s】（你看不见）" % [tag, item])
		return
	logged.emit("%s用【%s】%s" % [tag, item, detail])

func _reset_knowledge() -> void:
	knows_current = [false, false]
	known_suit = [-1, -1]
	known_pos = [{}, {}]

func _after_check(next_actor: int) -> Dictionary:
	if int(hp[0]) <= 0 or int(hp[1]) <= 0:
		var winner: int = Rules.AI if int(hp[0]) <= 0 else Rules.PLAYER
		state = Rules.State.ROUND_OVER
		state_changed.emit(state)
		var result := {
			"winner": winner,
			"hp": hp.duplicate(),
			"hp_max": hp_max,
			"chamber": chamber.duplicate(),
		}
		round_ended.emit(result)
		return {"ok": true, "round_over": true, "result": result}
	if chamber_index >= chamber.size():
		_load()
		current = _reload_first(next_actor)
		_begin_turn()
		return {"ok": true, "reloaded": true, "skipped": skipped.duplicate()}
	current = next_actor
	_begin_turn()
	## skipped 交给 main 在开枪演出收尾后播：_begin_turn 自己发 notice 会被紧跟的
	## 「开枪结果」当场覆盖，玩家一帧都看不到（黄油那次就是这么静音的）。
	return {"ok": true, "skipped": skipped.duplicate()}