extends Node
class_name HouseGame
## HOUSE3D 的流程驱动：把 MatchFlow / Battle 的「规则层事实」翻译成 3D 演出 + 鼠标意图。
##
## 这里一步规则都不判：谁先手、几条新鲜、扣多少血全是 Battle 说了算；
## 本文件只做三件事：
##   1. 按顺序把演出叫起来（进门 → 装填 → 发牌 → 行动 → 结算）
##   2. 把鼠标变成一次意图（点坦克 → 点环 = 开炮；点牌 → 点格 = 用牌）
##   3. 用 _gen 代际号挡住「上一局还没演完的协程」（换局时 +1，旧的自己退出）
##
## 幕（对应恶魔轮盘的节奏）：
##   ENTRY（进门）→ LOAD（装填）→ DEAL（发牌 / 摆放）→ ACTION（点坦克 → 点环）
##   → FIRE（开炮演出）→ 回到 ACTION 或 ROUND（结算）
##
## 2D 那边的正本是 scripts/main.gd；这里只是把 ui.play_* 换成 presenter.present_*。

@export_group("接线")
@export var entry: NodePath = ^"../Entry"
@export var presenter: NodePath = ^"../Presenter"
@export var cards: NodePath = ^"../CardsView"
@export var hud: NodePath = ^"../Hud"
@export var turret: NodePath = ^"../Turret"
@export var scoreboard: NodePath = ^"../Scoreboard"

@export_group("节拍")
## 进门落座后先静多久再开口（秒）—— 先让人看清这间屋子，别一进门就开打。
@export var entry_quiet := 1.0
## 局末停多久再开下一局（秒）。台词自己已经停 ~2.6s，这里只补一个收尾。
@export var round_pause := 1.2
## 一局打完就停在那儿（截图 / 调试）。
@export var stop_after_round := false

var match_flow: MatchFlow = null

var _entry: Node = null
var _pres: HousePresenter = null
var _cards: Node = null
var _hud: HouseHud = null
var _turret: HouseTurret = null
var _board: HouseScoreboard = null

var _busy := false              ## 正在演 / 正在等玩家（true 时不吃新的开枪请求）
var _armed := false             ## 目标环亮着（点了坦克、还没点环）
var _dealing := false           ## 正在发牌 / 摆放：这期间禁开炮（DEALING 门）
var _gen := 0                   ## 代际号：换局时 +1，旧协程看到不一致就直接 return
var _auto := false              ## --auto3d：玩家回合也自动打（headless 冒烟用）
var _clock := 0.0               ## 演出时钟（秒，跟着 delta 走；打印「幕用时」用）
var _ring_logged := false       ## 目标环屏幕坐标只打印一次（冒烟日志别刷屏）
var _turn_side := -99           ## 上一次「换手」是谁的回合：换手才演 handoff



func _process(delta: float) -> void:
	_clock += delta


func _ready() -> void:
	_entry = get_node_or_null(entry)
	_pres = get_node_or_null(presenter) as HousePresenter
	_cards = get_node_or_null(cards)
	_hud = get_node_or_null(hud) as HouseHud
	_turret = get_node_or_null(turret) as HouseTurret
	_board = get_node_or_null(scoreboard) as HouseScoreboard

	_auto = _has_arg("--auto3d")

	if _hud != null:
		_hud.tank_pressed.connect(_on_tank_pressed)
		_hud.target_pressed.connect(_on_target_pressed)
		_hud.targeting_canceled.connect(_on_target_canceled)
	if _cards != null:
		if _cards.has_signal("card_placed"):
			_cards.connect("card_placed", _on_card_placed)
		if _cards.has_signal("card_clicked"):
			_cards.connect("card_clicked", _on_card_clicked)
		if _cards.has_signal("cat_annoyed"):
			_cards.connect("cat_annoyed", _on_cat_annoyed)
		_cards.set("interactive", false)     # 发牌之前一张都不许点

	match_flow = MatchFlow.new(Rules.make_rng(_int_arg("--seed=")), null)
	match_flow.start_match()
	_bind()
	_await_entry()


func _bind() -> void:
	var b := _battle()
	if b == null:
		return
	# 每局 MatchFlow 都会 new 一个 Battle —— 所以这里必须幂等，并且每局都要重挂一次，
	# 不然「第 2 局之后比分不涨、整场永不结束」（刚踩过：一路跑到第 5 局）。
	if not b.round_ended.is_connected(_on_round_ended):
		b.round_ended.connect(_on_round_ended)
	if not b.logged.is_connected(_on_logged):
		b.logged.connect(_on_logged)


func _on_round_ended(result: Dictionary) -> void:
	match_flow.on_round_ended(result)


func _on_logged(text: String) -> void:
	print("[3d] " + text)


func _battle() -> Battle:
	return match_flow.battle if match_flow != null else null


# ---------------------------------------------------------------- 幕 0 / 1：进门 → 第一幕装填

## 等进门演完（门口桌上必须是空的，发牌一律在这之后）。
func _await_entry() -> void:
	var gen := _gen
	if _entry != null and _entry.has_signal("entered"):
		var on = _entry.get("enabled")
		if on == null or bool(on):
			if _auto and _entry.has_method("play_intro"):
				_entry.call("play_intro")      # 冒烟不等点击
			await _entry.entered
	if gen != _gen:
		return
	# 落座后先静一秒：看清这间屋子再开口（一进门就开打，看着像秒切）。
	await _wait(entry_quiet)
	if gen != _gen:
		return
	await _say_wait(&"entry")
	if gen != _gen:
		return
	_begin_round()


func _begin_round() -> void:
	var b := _battle()
	if b == null:
		return
	_bind()                     # 新的一局 = 新的 Battle，信号必须重挂
	if _cards != null:
		_cards.call("clear_all")
	if _board != null:
		_board.clear_lamps()
	print("[3d] 第 %d %s开始 · 血量上限 %d" % [
		match_flow.round_index, match_flow.round_word(), match_flow.hp_max(),
	])
	await _say_wait(&"round", [match_flow.round_index])
	await _play_load()
	_deal()


## 装填演出：数量 → 新鲜/过期 → 洗牌黄 → 落位。数字（发数）由 Battle 给。
## short = 换弹匣（一局中间那几次），停得短一点。
func _play_load(short := false) -> void:
	var gen := _gen
	var b := _battle()
	if b == null or _pres == null:
		await get_tree().process_frame
		return
	var info := b.stage_info()
	var t0 := _clock
	if _hud != null:
		_hud.say(&"reload", [int(info.get("total", 0))])
	print("[3d] 装填%s：%d 发（新鲜 %d / 过期 %d）" % [
		"（换弹）" if short else "", int(info.get("total", 0)),
		int(info.get("fresh", 0)), int(info.get("expired", 0)),
	])
	await _pres.present_load(
		int(info.get("total", 0)), int(info.get("fresh", 0)), int(info.get("expired", 0)), short)
	if gen != _gen:
		return
	print("[3d] 幕=装填 用时=%.2fs" % (_clock - t0))


# ---------------------------------------------------------------- 幕 3：发牌 / 摆放

## 猫那排先飞进去（公开信息），中间散你自己的牌，等玩家一张张搬空。
func _deal() -> void:
	var gen := _gen
	var b := _battle()
	if b == null or _cards == null:
		return
	var t0 := _clock
	_cards.call("clear_all")
	_cards.call("fly_to_row", 1, b.items[Rules.AI])
	var n := int(_cards.call("spread", b.items[Rules.PLAYER]))
	_dealing = true
	print("[3d] 发牌：中间 %d 张（你的）/ 猫那排 %d 张" % [n, b.items[Rules.AI].size()])
	if n <= 0:
		# 规则如此：经典第 1 局是空桌（RunRules.items_for_round(1) = []）。
		# 把「空」演出来 —— 拍一下桌子，别让它看着像坏了。
		print("[3d] 这局没有道具（规则：第 1 局空桌）")
		if _pres != null:
			await _pres.present_empty_table()
		if gen != _gen:
			return
		print("[3d] 幕=空桌 用时=%.2fs" % (_clock - t0))
		_after_placement()
		return
	await _present_turn()
	_cards.set("interactive", true)
	if _auto:
		# 冒烟：没人点牌，直接替你摆完（真跑的时候这里等你的手）。
		await _wait(0.12)
		if gen != _gen:
			return
		_cards.call("finish_placement")
	await _wait_placed(gen)
	if gen != _gen:
		return
	print("[3d] 幕=发牌 用时=%.2fs" % (_clock - t0))
	_after_placement()


## 等手牌全上桌。查状态、不信一次性信号 ——
## placement_done 是在 finish_placement() 里**同步**发出的，等我们挂上监听时早发过了，
## 那样 await 永远等不到（第 2 局就是这么卡死的：日志停在「发牌：中间 2 张」再无下文）。
func _wait_placed(gen: int) -> void:
	while gen == _gen and is_inside_tree():
		if int(_cards.call("pending_count")) <= 0 and int(_cards.call("held_index")) < 0:
			return
		await get_tree().process_frame


## 摆完了：该谁行动。
func _after_placement() -> void:
	_dealing = false
	_busy = false
	var b := _battle()
	if b == null:
		return
	if b.state == Rules.State.ROUND_OVER:
		_round_over()
		return
	print("[3d] 轮到%s" % ("你" if b.current == Rules.PLAYER else "猫"))
	if b.current == Rules.PLAYER:
		await _present_turn()
		_set_idle(true)
		if _auto:
			_auto_player_turn()
	else:
		await _present_turn()
		_ai_turn()


# ---------------------------------------------------------------- 幕 4：轮到你（点坦克 → 点环）

func _on_tank_pressed() -> void:
	if _busy or _dealing:
		return
	var b := _battle()
	if b == null:
		return
	if b.state != Rules.State.ACTION_SELECT or b.current != Rules.PLAYER:
		return
	_armed = true
	if _hud != null:
		_hud.arm(true)
		_hud.say(&"pick_target")
	if _turret != null:
		_turret.tracking = true            # 炮口开始跟着鼠标转
	if _cards != null:
		_cards.set("interactive", false)   # 选目标的这几秒别误点牌
	if _auto and _hud != null and not _ring_logged:
		_ring_logged = true
		print("[3d] 目标环屏幕位置：对面 %s / 自己 %s（视口 %s）" % [
			str(_hud.ring_screen(0)), str(_hud.ring_screen(1)),
			str(get_viewport().get_visible_rect().size),
		])


func _on_target_pressed(target: int) -> void:
	if _busy or not _armed:
		return
	_armed = false
	_player_fire(target)


func _on_target_canceled() -> void:
	_armed = false
	_set_idle(true)


## 回到「手刹」状态：炮口回零、环收掉、牌重新可点（如果这一拍允许点牌）。
func _set_idle(cards_clickable: bool) -> void:
	_armed = false
	if _hud != null:
		_hud.arm(false)
	if _turret != null:
		_turret.tracking = false
		_turret.rest(0.3)      # 平滑回零位（瞬移回零也是一次「诡异跳动」）
	if _cards != null:
		_cards.set("interactive", cards_clickable)


## 「该谁了」这一拍。**换手**才算一出戏：演 handoff（抬头看对面 / 回座位 + 铃 + 炮塔慢转）。
## 同一个人连续几发不算 —— 不然每发都要摇一次镜头，那就又碎了。
func _present_turn() -> void:
	var b := _battle()
	if b == null or _pres == null:
		return
	if _turn_side != b.current:
		_turn_side = b.current
		_busy = true
		var t0 := _clock
		await _pres.present_handoff(b.current)
		print("[3d] 幕=交接 用时=%.2fs（%s）" % [
			_clock - t0, "你" if b.current == Rules.PLAYER else "猫",
		])
		_busy = false
	_pres.present_turn(b.current)
	if _hud != null:
		_hud.say(&"your_turn" if b.current == Rules.PLAYER else &"ai_turn")


# ---------------------------------------------------------------- 幕 5：开炮

func _player_fire(target: int) -> void:
	var b := _battle()
	if b == null:
		return
	if b.state != Rules.State.ACTION_SELECT or b.current != Rules.PLAYER:
		return
	_busy = true
	_set_idle(false)
	var gen := _gen
	var res := await _shoot(Rules.PLAYER, target, gen)
	if gen != _gen:
		return
	_after_shot(res)


## 演一枪：request_shoot → 炮口转 → 那一条灯亮出真假 → 开炮 → 熄灯掉血。
## 只演不判：suit / hp 全从 Battle 拿。
func _shoot(actor: int, target: int, gen: int) -> Dictionary:
	var b := _battle()
	if b == null:
		return {}
	var suit := b.current_suit()
	var victim := actor if target == Rules.Target.SELF else 1 - actor
	var res := b.request_shoot(target)
	print("[3d] 开炮：%s → %s · %s" % [
		"你" if actor == Rules.PLAYER else "猫",
		"自己" if target == Rules.Target.SELF else "对面",
		"过期" if suit == Rules.Suit.EXPIRED else "新鲜",
	])
	# 它把炮口转过来 —— 这一句是「对手回合没有动作」的一半解释，得说出口。
	if _hud != null and actor == Rules.AI and target != Rules.Target.SELF:
		_hud.say(&"ai_aim")
	if _pres != null:
		await _pres.present_fire(actor, victim, suit, int(b.hp[victim]))
	if gen != _gen:
		return res
	if _hud != null:
		_hud.say(&"hit" if suit == Rules.Suit.EXPIRED else &"blank")
	if bool(res.get("reloaded", false)):
		await _play_load(true)
	return res


## 这一枪之后：局结束 / 弹匣空了 / 该谁。
func _after_shot(res: Dictionary) -> void:
	var b := _battle()
	if b == null:
		return
	if b.state == Rules.State.ROUND_OVER:
		_round_over()
		return
	if bool(res.get("reloaded", false)):
		_deal()                     # 新弹匣 = 新道具，重新发牌（_deal 自己会接下一幕）
		return
	_busy = false
	if b.current == Rules.PLAYER:
		await _present_turn()      # 换手：回座位 + 铃 + 台词
		_set_idle(true)
		if _auto:
			_auto_player_turn()
	else:
		await _present_turn()      # 换手：抬头看对面 + 铃 + 炮塔慢转过去
		_ai_turn()


# ---------------------------------------------------------------- 用牌

## 你把一张牌摆上了桌 —— **不是**用掉它（摆牌只是把它从中间搬到自己的格子里）。
## 真正的使用是再点它一下 → _on_card_clicked。
func _on_card_placed(slot: int, id: String) -> void:
	if _auto:
		print("[3d] 上桌：%02d %s" % [slot, id])


## 你点了桌上已经摆好的那张牌 = 要用它（和 2D 点道具按钮同一件事）。
## 用不了就抖一下留在原地；用掉了才收走 —— 这样「满血抽到纸巾」也不会把牌卡死在格子里、
## 更不会白丢一个回合。
func _on_card_clicked(slot: int, id: String) -> void:
	var b := _battle()
	if b == null or _cards == null:
		return
	if _dealing or _busy:
		return
	if b.state != Rules.State.ACTION_SELECT or b.current != Rules.PLAYER:
		return
	var gen := _gen
	var res := b.use_item(id)
	if not bool(res.get("ok", false)):
		print("[3d] 这张现在用不了：%s" % str(res.get("reason", "")))
		_cards.call("shake", slot)
		return
	print("[3d] 用牌：%s" % id)
	_cards.call("consume", slot)
	if bool(res.get("reloaded", false)):
		await _play_load(true)
		if gen != _gen:
			return
	if b.state == Rules.State.ROUND_OVER:
		_round_over()


## 点了猫那一排的牌：现在只是「它该生气了」，动效留给后面接。
func _on_cat_annoyed(_slot: int) -> void:
	pass


# ---------------------------------------------------------------- 猫的回合

func _ai_turn() -> void:
	var b := _battle()
	if b == null:
		return
	_busy = true
	var gen := _gen
	var guard := 0
	while b.state == Rules.State.ACTION_SELECT and b.current == Rules.AI:
		guard += 1
		if guard > 80:
			push_error("[3d] AI 回合循环超过 80 次，已强制中断")
			break
		var d: Dictionary = Ai.next_decision(b, match_flow.rng)
		if str(d.get("action", "")) == "item":
			var used := b.use_item(str(d.get("item", "")))
			if bool(used.get("ok", true)):
				if bool(used.get("reloaded", false)):
					await _play_load(true)
					if gen != _gen:
						return
					if _cards != null:
						_cards.call("fly_to_row", 1, b.items[Rules.AI])
				if b.state == Rules.State.ROUND_OVER:
					break
				continue
			# 用不出来就往下当它选择开枪（别在循环里卡死）
		var res := await _shoot(Rules.AI, int(d.get("target", Rules.Target.ENEMY)), gen)
		if gen != _gen:
			return
		if b.state != Rules.State.ACTION_SELECT or b.current != Rules.AI:
			break
	_busy = false
	if b.state == Rules.State.ROUND_OVER:
		_round_over()
		return
	await _present_turn()
	_set_idle(true)
	if _auto:
		_auto_player_turn()


# ---------------------------------------------------------------- 结算

func _round_over() -> void:
	var b := _battle()
	if b == null:
		return
	_busy = true
	_set_idle(false)
	var player_won: bool = int(b.hp[Rules.AI]) <= 0
	print("[3d] 第 %d %s结束：%s · 比分 %d : %d" % [
		match_flow.round_index, match_flow.round_word(), ("你赢" if player_won else "它赢"),
		int(match_flow.score[0]), int(match_flow.score[1]),
	])
	await _say_wait(&"win" if player_won else &"lose")
	if stop_after_round:
		return
	await _wait(round_pause)
	if match_flow.over:
		print("[3d] 整场结束：%s" % ("通关" if match_flow.cleared else "判负"))
		if _pres != null:
			print("[3d] 相机：%s" % _pres.camera_stats())
		return
	if not match_flow.next_round():
		return
	# 换局：代际号 +1 —— 上一局还挂着的协程看到它不一致就自己退出了。
	_gen += 1
	_busy = false
	_armed = false
	if _hud != null:
		_hud.clear()
	_begin_round()


# ---------------------------------------------------------------- 自动（headless 冒烟）

## --auto3d：玩家回合也自动选目标（知道是新鲜就打自己，否则打对面）。
## 这不是 AI，只为了没人在键盘前时也能把整条流程跑完。
func _auto_player_turn() -> void:
	var b := _battle()
	if b == null:
		return
	await get_tree().create_timer(0.05).timeout
	if b.state != Rules.State.ACTION_SELECT or b.current != Rules.PLAYER:
		return
	var suit := b.current_suit()
	var target := Rules.Target.SELF if suit == Rules.Suit.FRESH else Rules.Target.ENEMY
	# 走真路：先「点坦克」把环亮起来，再「点环」开炮（和手点同一套代码）。
	_on_tank_pressed()
	await get_tree().create_timer(0.1).timeout
	if _hud != null and _hud.is_armed():
		_on_target_pressed(target)


# ---------------------------------------------------------------- 小工具

## 等一小段（<= 0 就只让一帧过去）。
func _wait(t: float) -> void:
	if t <= 0.0:
		await get_tree().process_frame
		return
	await get_tree().create_timer(t).timeout


## 说一句并**等它读完**再往下走（判定在 hud 里；没有 hud 就只让一帧）。
func _say_wait(key: StringName, args := []) -> void:
	if _hud == null:
		await get_tree().process_frame
		return
	await _hud.say_wait(key, args)


# ---------------------------------------------------------------- 命令行

func _has_arg(name: String) -> bool:
	for a in OS.get_cmdline_args():
		if str(a) == name:
			return true
	for a in OS.get_cmdline_user_args():
		if str(a) == name:
			return true
	return false


func _int_arg(prefix: String) -> int:
	for a in OS.get_cmdline_args():
		var s := str(a)
		if s.begins_with(prefix):
			return int(s.substr(prefix.length()))
	for a in OS.get_cmdline_user_args():
		var s := str(a)
		if s.begins_with(prefix):
			return int(s.substr(prefix.length()))
	return 0

