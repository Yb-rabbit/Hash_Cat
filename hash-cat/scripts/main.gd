extends Control
## 流程编排（2D 版升级后）：连接 Battle 状态机与 BattleUI，负责节拍、AI 回合循环与冒烟测试。
## 本文件不含任何规则判断，规则全部在 Battle / Ai / Loader / MatchFlow 中。
## 长按 Esc 回主界面：只发一个信号 + 切场景，同样不碰规则。

const PAUSE_READ := 0.45      ## 普通播报后的停留
const PAUSE_TELL := 0.80      ## AI 演出停留（让玩家有时间读破绽）
const PAUSE_ITEM := 0.30
const GameSession = preload("res://scripts/game_session.gd")
const MENU_SCENE := "res://scenes/StartMenu.tscn"
const ESC_HOLD := 0.9         ## 长按 Esc 多久算「要回主界面」（短按 / 误触不算）
const ESC_HINT := 0.25        ## 按住多久才浮出提示（点一下不会闪一行字）

signal home_requested         ## 长按 Esc 要回主界面：先发信号，再切场景（测试 / 截图据此断言）

var match_flow: MatchFlow
var ui: BattleUI
var _busy := false
var _autoplay := false
var _auto_rng := RandomNumberGenerator.new()
var _gen := 0                    ## 代际号：重开 / 换局时 +1，旧协程恢复后直接退出
var esc_hold_sec := ESC_HOLD     ## 长按阈值（测试可以调小）
var go_to_menu := true           ## 测试 / 截图时关掉，免得真的切场景
var _esc_held := 0.0             ## 这一轮已经按住多久（松开即清零）

func _ready() -> void:
	match_flow = MatchFlow.new(Rules.make_rng(_int_arg("--seed=")), _pick_mode())
	ui = BattleUI.new()
	ui.position = Vector2.ZERO
	add_child(ui)
	ui.shoot_requested.connect(_on_shoot)
	ui.item_requested.connect(_on_item)
	ui.overlay_pressed.connect(_on_overlay_pressed)

	_autoplay = _has_arg("--autoplay")
	if _autoplay:
		_auto_rng.seed = 20261202
	ui.anim = _anim_enabled()
	if _has_arg("--holdsec="):
		ui.hold_sec = _float_arg("--holdsec=")   # 覆盖两处「停住」的时长，0 = 不停

	match_flow.start_match()
	_bind_battle()
	_refresh()

	# 说明与日志默认收起（极简）；--helpopen / --logopen 仅供截图
	if _has_arg("--helpopen"):
		ui.toggle_help()
	if _has_arg("--logopen"):
		ui.toggle_log()

	ui.show_notice("第 1 %s开始：双方 %d 点生命。" % [match_flow.round_word(), match_flow.hp_max()])
	ui.push_log("第 1 %s · 双方 %d 点生命" % [match_flow.round_word(), match_flow.hp_max()])

	# 截图：--shotslow 时先开拍（--shotdelay 从装填演出开始计时），否则等演出结束再拍
	var shot_early := _has_arg("--shotslow") and _str_arg("--shot=") != ""
	if shot_early:
		_maybe_shot()

	await _play_load()

	if not shot_early:
		_maybe_shot()

	if _autoplay:
		print("[autoplay] 启动")
		_autoplay_step()

# ---------------------------------------------------------------- 绑定 / 刷新

func _bind_battle() -> void:
	var b := match_flow.battle
	if b == null:
		return
	b.notice.connect(func(text: String) -> void: ui.show_notice(text))
	b.logged.connect(func(text: String) -> void: ui.push_log(text))
	b.round_ended.connect(func(result: Dictionary) -> void: match_flow.on_round_ended(result))

func _refresh() -> void:
	if match_flow.battle == null:
		return
	ui.render(match_flow.battle, match_flow.score, match_flow.round_index, match_flow.rules.rounds)

## 装填演出：把「公开配比 → 封存顺序」演一遍。headless / autoplay / 截图下瞬完。
func _play_load() -> void:
	var gen := _gen
	var b := match_flow.battle
	if b == null:
		await get_tree().process_frame
		return
	var info := b.stage_info()
	# 装填流水在这里记：Battle._load() 在 start() 内部就跑完了，那时 UI 还没接上 logged
	# 信号（首次装填必丢）。每次装填都会走一遍 _play_load，这里是唯一不漏又不重的地方。
	ui.push_log("装填 %d · 新鲜 %d / 过期 %d" % [int(info.total), int(info.fresh), int(info.expired)])
	ui.set_busy(true, "装填中")
	_refresh()                                   # 先按新枪膛重建圆点，演出一开始就藏起来
	await ui.play_load(int(info.total), int(info.fresh), int(info.expired))
	if gen != _gen:
		return                                   # 被重开 / 换局打断：让新的一次自己收尾，别在这里抢 UI
	ui.set_busy(false)
	_refresh()

## 演出开关：headless / 冒烟 / 截图默认关；--shotslow 可给截图打开动画。
func _anim_enabled() -> bool:
	if _autoplay or _has_arg("--noanim"):
		return false
	if DisplayServer.get_name() == "headless":
		return false
	if _str_arg("--shot=") != "" and not _has_arg("--shotslow"):
		return false
	return true

func _pause(seconds: float) -> void:
	if _autoplay:
		seconds = 0.01
	await get_tree().create_timer(seconds).timeout

# ---------------------------------------------------------------- 玩家输入

func _on_shoot(target: int) -> void:
	if _busy:
		return
	var b := match_flow.battle
	if b == null or b.state != Rules.State.ACTION_SELECT or b.current != Rules.PLAYER:
		return
	_busy = true
	var gen := _gen

	var actor := b.current
	var suit := b.current_suit()
	var dmg := Rules.DAMAGE + (Rules.TISSUE_BONUS if bool(b.sawed[actor]) else 0)
	var dealt := dmg if suit == Rules.Suit.EXPIRED else 0        # 空包弹不掉血
	var victim := actor if target == Rules.Target.SELF else 1 - actor

	# 先瞄准（谁 → 谁）、再揭晓、最后扣扳机：演出只回放规则结果，不参与结算
	ui.set_player_emotion("edge")
	ui.set_busy(true)                 # 只锁按钮 + 淡化 pill，不再写「瞄准 / 揭晓」（准星已经说明了）
	await ui.play_intent(actor, victim)
	if gen != _gen:
		return
	await ui.reveal_dot(b.chamber_index, suit)
	if gen != _gen:
		return

	var res := b.request_shoot(target)
	dealt = int(res.get("damage", dealt))          # 断缆那一发是「剩下的全部」，不是 1 点
	await ui.play_shot(actor, victim, suit, dealt, int(b.hp[victim]))
	if gen != _gen:
		return
	if bool(res.get("reloaded", false)):
		await _play_load()
		if gen != _gen:
			return
	ui.show_notice(_shot_notice(_shot_text(actor, target, suit, dmg), res))
	ui.set_busy(false)
	await _after_skips(res)          # 黄油把谁的回合抹掉了：先化掉那块，再补一句
	if gen != _gen:
		return
	_refresh()
	await _pause(PAUSE_READ)
	if gen != _gen:
		return

	ui.set_player_emotion("cold")
	_busy = false

	if b.state == Rules.State.ROUND_OVER:
		_show_round_overlay()
		return
	if b.state == Rules.State.ACTION_SELECT and b.current == Rules.AI:
		_ai_turn_loop()

func _on_item(id: String) -> void:
	if _busy:
		return
	var b := match_flow.battle
	if b == null or b.state != Rules.State.ACTION_SELECT or b.current != Rules.PLAYER:
		return

	var gen := _gen
	var idx_before := b.chamber_index
	var res := b.use_item(id)
	if not bool(res.get("ok", false)):
		ui.show_notice(str(res.get("reason", "")))
		return

	_busy = true
	ui.set_player_emotion("tsundere")
	ui.set_busy(true, "用牌")

	# 先在猫身上贴标识（纸巾 / 手套 / 口香糖贴自己，黄油飞过去贴对方）
	await ui.play_item(id, Rules.PLAYER)
	if gen != _gen:
		return

	# 大红叉：先把「弹出这一条」演出来（要在 refresh 之前取位置，圆点可能被重建）
	if bool(res.get("ejected", false)):
		await ui.play_eject(idx_before, int(res.get("suit", -1)))
		if gen != _gen:
			return

	# 弹空 → 重装：走一遍装填演示
	if bool(res.get("reloaded", false)):
		await _play_load()
		if gen != _gen:
			return

	_refresh()
	ui.set_busy(true, "用牌")
	await _pulse_private(b, id)
	if gen != _gen:
		return
	ui.set_busy(false)
	_refresh()
	await _pause(PAUSE_ITEM)
	if gen != _gen:
		return
	ui.set_player_emotion("cold")
	_busy = false

	if b.state == Rules.State.ROUND_OVER:
		_show_round_overlay()
		return
	if b.state == Rules.State.ACTION_SELECT and b.current == Rules.AI:
		_ai_turn_loop()

## 私知道具用完后，把「我记住了哪几条」在枪膛上点亮（AI 用这几张牌不亮）。
func _pulse_private(b: Battle, id: String) -> void:
	var indices: Array = []
	match id:
		Rules.GLOVES, Rules.SAUSAGE:
			if bool(b.knows_current[Rules.PLAYER]):
				indices.append(b.chamber_index)
		Rules.HEADPHONES:
			for key in b.known_pos[Rules.PLAYER].keys():
				indices.append(int(key))
	if indices.is_empty():
		await get_tree().process_frame
		return
	await ui.pulse_dots(indices)

# ---------------------------------------------------------------- AI 回合

func _ai_turn_loop() -> void:
	_busy = true
	var b := match_flow.battle
	var guard := 0
	var gen := _gen

	while b.state == Rules.State.ACTION_SELECT and b.current == Rules.AI:
		guard += 1
		if guard > 80:
			push_error("AI 回合循环超过 80 次，已强制中断")
			break
		var decision := Ai.next_decision(b, match_flow.rng)

		if str(decision.action) == "item":
			var tell_item := Tell.decide("item", int(b.hp[Rules.AI]), match_flow.rng)
			ui.show_tell(tell_item.text, tell_item.emotion)
			await _pause(PAUSE_TELL)
			var idx_before := b.chamber_index
			var used := b.use_item(str(decision.item))
			if not bool(used.get("ok", false)):
				b.request_shoot(Rules.Target.ENEMY)
			ui.set_busy(true, "它用牌")
			if bool(used.get("ok", false)):
				await ui.play_item(str(decision.item), Rules.AI)
				if gen != _gen:
					return
			if bool(used.get("ejected", false)):
				await ui.play_eject(idx_before, int(used.get("suit", -1)))
				if gen != _gen:
					return
			if bool(used.get("reloaded", false)):
				await _play_load()
				if gen != _gen:
					return
			ui.set_busy(false)
			_refresh()
			await _pause(PAUSE_READ)
			if b.state == Rules.State.ROUND_OVER:
				break
			continue

		# 开枪：先演，后开
		var tell := Tell.decide(str(decision.intent), int(b.hp[Rules.AI]), match_flow.rng)
		ui.show_tell(tell.text, tell.emotion)
		_refresh()
		await _pause(PAUSE_TELL)

		var actor := b.current
		var suit := b.current_suit()
		var dmg := Rules.DAMAGE + (Rules.TISSUE_BONUS if bool(b.sawed[actor]) else 0)
		var dealt := dmg if suit == Rules.Suit.EXPIRED else 0
		var victim := actor if int(decision.target) == Rules.Target.SELF else 1 - actor
		ui.set_busy(true)             # 同上：不写「瞄准 / 揭晓」
		await ui.play_intent(actor, victim)
		if gen != _gen:
			return
		await ui.reveal_dot(b.chamber_index, suit)
		if gen != _gen:
			return
		var shot := b.request_shoot(int(decision.target))
		dealt = int(shot.get("damage", dealt))     # 断缆那一发是「剩下的全部」，不是 1 点
		await ui.play_shot(actor, victim, suit, dealt, int(b.hp[victim]))
		if gen != _gen:
			return
		if bool(shot.get("reloaded", false)):
			await _play_load()
			if gen != _gen:
				return
		ui.show_notice(_shot_notice(_shot_text(actor, int(decision.target), suit, dmg), shot))
		ui.set_busy(false)
		await _after_skips(shot)
		if gen != _gen:
			return
		_refresh()
		await _pause(PAUSE_READ)
		if gen != _gen:
			return

		if b.state != Rules.State.ACTION_SELECT or b.current != Rules.AI:
			break

	_busy = false
	if b.state == Rules.State.ROUND_OVER:
		_show_round_overlay()

# ---------------------------------------------------------------- 播报 / 结算

func _shot_text(actor: int, target: int, suit: int, damage: int) -> String:
	var who := Rules.side_name(actor)
	var at_self := target == Rules.Target.SELF
	if suit == Rules.Suit.EXPIRED:
		if at_self:
			return "过期！%s 把自己打了 %d 点。" % [who, damage]
		var other := "你" if actor == Rules.AI else "对面那只"
		return "过期！%s 打中%s，%d 点。" % [who, other, damage]
	if at_self:
		return "新鲜。%s 自己嚼了，再来一次。" % who
	return "新鲜。%s 的回合结束。" % who

## 断缆的两个瞬间要跟在开枪那句后面说清：刚被剪线（回血失效、下一发致命）、
## 以及真的被剪线打死（这一发是命，不是「掉 1 点」）。
func _shot_notice(text: String, res: Dictionary) -> String:
	if bool(res.get("lethal", false)):
		return text + " 缆线已断 —— 这一发就是命。"
	if int(res.get("cut", -1)) >= 0:
		return text + " 缆线被剪断：之后一发过期就致命，口香糖也不再回血。"
	return text

## 黄油把谁的回合整个抹掉了：先让耳朵上那块抖一下就化掉，再补一句「回合作废」。
##
## 规则层在 _after_check 里就把 skip_next 消费掉了（res.skipped 是那次的名单），
## 可那时还在 request_shoot() 内部，紧跟其后的是开枪结果和 AI 的 tell —— notice 会被
## 当场覆盖，玩家一帧都看不到（黄油原先就是这么静音的）。所以播报权收到这里。
##
## 调用点必须都在 _refresh() 之前：_sync_butter 一跑就把那块黄油同步删了，
## 抢在它前面才演得到「抖两下再化掉」。
func _after_skips(res: Dictionary) -> void:
	var list: Array = res.get("skipped", [])
	for raw in list:
		var side := int(raw)
		await ui.play_butter_melt(side)
		ui.show_notice("%s 被黄油围住，这一回合没了。" % Rules.side_name(side))
		await _pause(PAUSE_READ)

## 局终遮罩。三种局面三种说法，**一个比分都不写**（原版没有「几局几胜」那一套）：
##   被救回来（经典第 1、2 局输）→ 重打这一局；
##   真死 / 通关               → 结算，从头来；
##   中途赢了                 → 预告下一局的生命上限。
func _show_round_overlay() -> void:
	var b := match_flow.battle
	var player_won: bool = int(b.hp[Rules.AI]) <= 0
	var endless: bool = match_flow.rules.rounds < 0
	var word := match_flow.round_word()
	var title := ""
	var body := ""
	var button := "下一%s" % word

	if match_flow.revived:
		title = "被救回来了"
		body = "第 %d %s输了，但线上还有电。\n对面那只把电极按回你胸口 —— 这一%s，从头再来。" % [
			match_flow.round_index, word, word,
		]
		button = "重打这一%s" % word
	elif match_flow.over:
		if match_flow.cleared:
			title = "终局：你赢了"
			body = "三局全胜。\n对面那只把爪子收了回去。"
		elif endless:
			title = "终局：哈尽了"
			body = "撑到第 %d 轮。\n它把你的杯子又续满了。" % match_flow.round_index
		else:
			title = "终局：哈尽了"
			body = "第 %d %s，缆线已经断了。\n再来一场，从第 1 %s重新开始。" % [
				match_flow.round_index, word, word,
			]
		button = "再来一场"
	else:
		title = ("这一%s你赢了" if player_won else "这一%s对面赢了") % word
		var preview: int = match_flow.next_hp_preview()
		if preview > 0:
			body = "下一%s生命上限 %d，道具清空重抽。" % [word, preview]
		else:
			body = "下一%s血量由走势决定，继续。" % word

	ui.show_overlay(title, body, button)
	ui.push_log("第 %d %s %s" % [
		match_flow.round_index, match_flow.round_word(), "你赢" if player_won else "猫赢",
	])
	print("[flow] 局结束：%s | 救回=%s | 终局=%s" % [
		title, str(match_flow.revived), str(match_flow.over),
	])

func _on_overlay_pressed() -> void:
	_gen += 1
	var gen := _gen
	_busy = false
	ui.set_busy(false)
	ui.hide_overlay()
	ui.clear_tell()
	ui.clear_item_marks()                 # 换局：上一局身上的用牌记号别带到这一局
	ui.set_player_emotion("cold")
	ui.cat_ai.set_emotion("cold")
	var was_revived := match_flow.revived   # 被救回来 = 重打同一局，说法不一样
	if match_flow.over:
		match_flow.start_match()
		ui.clear_log()
	else:
		match_flow.next_round()
	_bind_battle()
	_busy = true
	await _play_load()
	if gen != _gen:
		return
	_busy = false
	ui.show_notice(("第 %d %s重新开始：双方 %d 点生命。" if was_revived
		else "第 %d %s开始：双方 %d 点生命。") % [
		match_flow.round_index, match_flow.round_word(), match_flow.hp_max(),
	])
	ui.push_log(("第 %d %s重新开始 · 双方 %d 点生命" if was_revived
		else "第 %d %s · 双方 %d 点生命") % [
		match_flow.round_index, match_flow.round_word(), match_flow.hp_max(),
	])

func _restart() -> void:
	_gen += 1
	var gen := _gen
	_busy = true
	ui.hide_overlay()
	ui.clear_tell()
	ui.clear_item_marks()                 # 重开：身上还贴着的用牌记号一起清掉
	ui.clear_log()
	match_flow.start_match()
	_bind_battle()
	await _play_load()
	if gen != _gen:
		return
	_busy = false
	ui.show_notice("重开：第 1 %s，双方 %d 点生命。" % [match_flow.round_word(), match_flow.hp_max()])
	ui.push_log("重开 · 第 1 %s · 双方 %d 点生命" % [match_flow.round_word(), match_flow.hp_max()])

# ---------------------------------------------------------------- 冒烟自动对战（--autoplay）

func _autoplay_step() -> void:
	var matches_done := 0
	while _autoplay:
		await _pause(0.05)
		## 无尽模式没有「通关」，跑到一定轮数就收尾，别让冒烟测试无限跑
		if match_flow.rules.rounds < 0 and not match_flow.over and match_flow.round_index > 40:
			print("[autoplay] 无尽模式跑到第 %d 轮，收尾" % match_flow.round_index)
			_autoplay = false
			get_tree().quit(0)
			return
		if ui.overlay_visible():
			if match_flow.over:
				matches_done += 1
				print("[autoplay] 第 %d 场结束：cleared=%s failed=%s 比分 %d:%d" % [
					matches_done, str(match_flow.cleared), str(match_flow.failed),
					int(match_flow.score[0]), int(match_flow.score[1]),
				])
				if matches_done >= 2:
					print("[autoplay] 冒烟测试完成，退出")
					_autoplay = false
					get_tree().quit(0)
					return
			_on_overlay_pressed()
			continue
		var b := match_flow.battle
		if b == null or b.state != Rules.State.ACTION_SELECT or _busy:
			continue
		if b.current == Rules.AI:
			_ai_turn_loop()
			continue
		var picked := ""
		if _auto_rng.randf() < 0.45:
			for entry in b.available_items(Rules.PLAYER):
				var id := str(entry.id)
				if bool(b.item_usable(Rules.PLAYER, id).ok):
					picked = id
					break
		if picked != "":
			_on_item(picked)
		else:
			# 残血时不再自射，尽量把冒烟测试打到后面几局
			var target := Rules.Target.SELF
			if int(b.hp[Rules.PLAYER]) <= 1 or _auto_rng.randf() < 0.45:
				target = Rules.Target.ENEMY
			_on_shoot(target)

# ---------------------------------------------------------------- 键位

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key := (event as InputEventKey).keycode
	match key:
		KEY_H:
			ui.toggle_help()
		KEY_L:
			ui.toggle_log()
		KEY_R:
			_restart()
		KEY_SPACE:
			_on_shoot(Rules.Target.SELF)
		KEY_ENTER, KEY_KP_ENTER:
			_on_shoot(Rules.Target.ENEMY)
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8:
			_use_slot(key - KEY_1)

func _use_slot(index: int) -> void:
	if _busy:
		return
	var id := ui.slot_id(index)
	if id != "":
		_on_item(id)

# ---------------------------------------------------------------- 长按 Esc 回主界面

## 轮询按键状态，而不是等「按下 / 松开」成对到达：echo、窗口失焦、别的节点吃掉事件，
## 都不会让它卡在「按住」上。松开那一刻清零，短按就等于什么都没发生。
func _process(delta: float) -> void:
	_update_esc_hold(Input.is_key_pressed(KEY_ESCAPE), delta)

func _update_esc_hold(held: bool, delta: float) -> void:
	if ui == null:
		return
	if not held:
		if _esc_held > 0.0:
			_esc_held = 0.0
			ui.set_esc_hint(false)
		return
	_esc_held += delta
	ui.set_esc_hint(_esc_held >= ESC_HINT, _esc_held / maxf(esc_hold_sec, 0.01))
	if _esc_held < esc_hold_sec:
		return
	_esc_held = 0.0
	ui.set_esc_hint(false)
	request_home()

## 回主界面：先发信号，再切场景。go_to_menu 关掉时只发信号（测试 / 截图不切场景）。
func request_home() -> void:
	home_requested.emit()
	if not go_to_menu:
		return
	_autoplay = false
	_gen += 1                    # 正在跑的协程恢复后自己退场，别跟新场景抢 UI
	get_tree().change_scene_to_file(MENU_SCENE)

# ---------------------------------------------------------------- 命令行参数

## 模式从哪来：命令行 > 开始页的选择（GameSession）> 经典。
## 这样 --autoplay / --shot / 直接跑 Main.tscn 都不受开始页影响，行为与以前一致。
func _pick_mode() -> RunRules:
	var kind := -1
	if _has_arg("--endless"):
		kind = RunRules.Kind.ENDLESS
	elif _has_arg("--classic"):
		kind = RunRules.Kind.CLASSIC
	if kind < 0:
		kind = GameSession.mode
	return RunRules.endless() if kind == RunRules.Kind.ENDLESS else RunRules.classic()

func _args() -> Array:
	var out: Array = []
	for raw in OS.get_cmdline_args():
		out.append(str(raw))
	for raw in OS.get_cmdline_user_args():
		out.append(str(raw))
	return out

func _has_arg(name: String) -> bool:
	for a in _args():
		if str(a) == name:
			return true
	return false

func _int_arg(prefix: String) -> int:
	for a in _args():
		var text := str(a)
		if text.begins_with(prefix):
			return int(text.substr(prefix.length()))
	return 0

func _float_arg(prefix: String) -> float:
	for a in _args():
		var text := str(a)
		if text.begins_with(prefix):
			return float(text.substr(prefix.length()))
	return 0.0

# ---------------------------------------------------------------- 截图（--shot=路径）

func _maybe_shot() -> void:
	var path := _str_arg("--shot=")
	if path.is_empty():
		return
	var delay := _float_arg("--shotdelay=")
	if delay > 0.0:
		await get_tree().create_timer(delay).timeout
	else:
		await get_tree().process_frame
		await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("[shot] 已保存 " + path)
	get_tree().quit(0)

func _str_arg(prefix: String) -> String:
	for a in _args():
		var text := str(a)
		if text.begins_with(prefix):
			return text.substr(prefix.length())
	return ""
