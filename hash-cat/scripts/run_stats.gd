extends RefCounted
## 一整场的统计（本场生灭，不落盘）。
##
## 只做计数，不做判断：house_game 把 Battle 的事件喂进来，结算终端把 to_dict() 画出来。
## 口径对标《恶魔轮盘》那一屏：打了几局、开了几枪、几发实几发空、朝自己几次、
## 谁挨了多少、用了哪些道具、走到第几局、耗时多久。
##
## 注意：这里直接用全局类 Rules（scripts/rules.gd 有 class_name），
## 别写成 `const Rules = preload(...)` —— 那会遮蔽全局类名。

var rounds := 0                ## 开过的局数
var round_caps: Array = []     ## 每局的生命上限（经典 2/4/6）
var shots := 0
var expired := 0               ## 实弹发数（⚠️ 这个游戏里「过期」才是真弹，见 Rules.Suit）
var fresh := 0                 ## 空包发数（「新鲜」是空包）
var at_self := 0
var at_enemy := 0
var taken := [0, 0]            ## 挨的伤害：0 玩家 / 1 猫
var given := [0, 0]            ## 打出的伤害（按开枪方）
var items_player := {}         ## id -> 次数
var items_cat := {}
var hp_final := [0, 0]
var hp_cap := 0
var cleared := false
var failed := false
var elapsed := 0.0
## 「最大分差」：两边累计吃到的伤害之差，取全程绝对值最大的那一刻。
## 用累计伤害而不是血量 —— 血量每局重置，分差也跟着每局清零，报出来的就只是
## 「最后一局」；玩家想知道的是「一整场谁一直压着谁」。
var lead_max := 0
var lead_you := false          ## 峰值那一刻是你领先吗（平手时保持上一次的值，不用）
var _t0 := 0


func reset() -> void:
	rounds = 0
	round_caps = []
	shots = 0
	expired = 0
	fresh = 0
	at_self = 0
	at_enemy = 0
	taken = [0, 0]
	given = [0, 0]
	items_player = {}
	items_cat = {}
	hp_final = [0, 0]
	hp_cap = 0
	cleared = false
	failed = false
	elapsed = 0.0
	lead_max = 0
	lead_you = false
	_t0 = Time.get_ticks_msec()


## 一局开始。rounds / round_caps 现在**不画进结算幕了**（玩家自己在板子上看着，
## 报一遍是噪音），只留给调试和统计。
func note_round(hp_max: int) -> void:
	rounds += 1
	round_caps.append(hp_max)
	hp_cap = hp_max


## 开出一枪：Battle.fired 的 info {actor, target, suit, damage, hp}
func note_shot(info: Dictionary) -> void:
	var suit: int = int(info.get("suit", 0))
	var target: int = int(info.get("target", 0))
	var damage: int = int(info.get("damage", 0))
	shots += 1
	if suit == Rules.Suit.EXPIRED:
		expired += 1
	else:
		fresh += 1
	if target == Rules.Target.SELF:
		at_self += 1
	else:
		at_enemy += 1
	if damage > 0:
		var actor: int = int(info.get("actor", 0))
		var victim: int = actor if target == Rules.Target.SELF else 1 - actor
		taken[victim] += damage
		given[actor] += damage
		# 分差 = 它挨的 − 你挨的（正数 = 你压着它）。逐发累计、只记峰值，
		# 所以「自己给自己一枪」也会把分差往回拉 —— 那本来就是你把自己打落后了。
		var gap: int = int(taken[1]) - int(taken[0])
		if absi(gap) > lead_max:
			lead_max = absi(gap)
			lead_you = gap > 0
	var hp: Array = info.get("hp", [])
	if hp.size() == 2:
		hp_final = [int(hp[0]), int(hp[1])]


func note_item(side: int, id: String) -> void:
	var bag: Dictionary = items_player if side == Rules.PLAYER else items_cat
	bag[id] = int(bag.get(id, 0)) + 1


func note_end(was_cleared: bool, was_failed: bool, hp: Array, hp_max: int) -> void:
	cleared = was_cleared
	failed = was_failed
	hp_cap = hp_max
	if hp.size() == 2:
		hp_final = [int(hp[0]), int(hp[1])]
	elapsed = float(Time.get_ticks_msec() - _t0) / 1000.0


## 道具明细：纸巾 2 × 手套 1（没有就是「—」）。
func item_line(side: int) -> String:
	var bag: Dictionary = items_player if side == Rules.PLAYER else items_cat
	if bag.is_empty():
		return "—"
	var parts := PackedStringArray()
	for id in bag.keys():
		parts.append("%s %d" % [Rules.item_name(str(id)), int(bag[id])])
	return " × ".join(parts)


func time_text() -> String:
	var total := int(round(elapsed))
	return "%d:%02d" % [total / 60, total % 60]


## 本场用得最多的那件道具 → [名字, 次数]；一件都没用过 → 空数组。
## 次数并列时取 items 里先出现的那个（Dictionary 保插入序，也就是「第一次拿到的」）。
func fav_item() -> Array:
	var best := ""
	var best_n := 0
	for id in items_player.keys():
		var n := int(items_player[id])
		if n > best_n:
			best = str(id)
			best_n = n
	if best.is_empty():
		return []
	return [Rules.item_name(best), best_n]


## 结算终端要画的全部内容（HUD 只管排版）。
func to_dict() -> Dictionary:
	return {
		"rounds": rounds,
		"caps": round_caps.duplicate(),
		"shots": shots,
		"expired": expired,
		"fresh": fresh,
		"at_self": at_self,
		"at_enemy": at_enemy,
		"taken_player": int(taken[0]),
		"taken_cat": int(taken[1]),
		"given_player": int(given[0]),
		"given_cat": int(given[1]),
		"items_player": item_line(Rules.PLAYER),
		"items_cat": item_line(Rules.AI),
		"fav_item": fav_item(),
		"lead_max": lead_max,
		"lead_you": lead_you,
		"hp": hp_final.duplicate(),
		"hp_cap": hp_cap,
		"cleared": cleared,
		"failed": failed,
		"time": time_text(),
	}
