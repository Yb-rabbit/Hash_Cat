extends Control
## 流程编排：连接 Battle 状态机与界面，处理读文案的停顿与 AI 回合循环。
## 本文件不含任何规则判断，规则全部在 Battle / Ai / Loader 中。

const PAUSE_READ := 0.45      ## 玩家开枪 / 普通播报后的停留
const PAUSE_TELL := 0.80      ## AI 演出停留（让玩家有时间读破绽）
const PAUSE_ITEM := 0.30

var match_flow: MatchFlow
var ui: BattleUI
var _busy := false
var _autoplay := false
var _auto_rng := RandomNumberGenerator.new()

func _ready() -> void:
	match_flow = MatchFlow.new(Rules.make_rng())
	ui = BattleUI.new()
	ui.position = Vector2.ZERO
	add_child(ui)
	ui.shoot_requested.connect(_on_shoot)
	ui.item_requested.connect(_on_item)
	ui.overlay_pressed.connect(_on_overlay_pressed)

	_autoplay = OS.get_cmdline_args().has("--autoplay")
	if _autoplay:
		_auto_rng.seed = 20261126

	match_flow.start_match()
	_bind_battle()
	_refresh()
	ui.show_notice("装填完毕。实弹 %d 发，虚弹 %d 发，顺序未知。" % [
		Rules.LIVE_COUNT, Rules.CHAMBER_SIZE - Rules.LIVE_COUNT,
	])
	if _autoplay:
		print("[autoplay] 启动")
		_autoplay_step()

# ---------------------------------------------------------------- 绑定

func _bind_battle() -> void:
	var b := match_flow.battle
	b.notice.connect(func(text: String) -> void: ui.show_notice(text))
	b.round_ended.connect(func(result: Dictionary) -> void: match_flow.on_round_ended(result))

func _refresh() -> void:
	var b := match_flow.battle
	if b == null:
		return
	ui.render(b, match_flow.score, match_flow.round_index)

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

	var actor := b.current
	var suit := b.current_bullet_suit()
	ui.set_player_emotion("edge")
	b.request_shoot(target)

	ui.show_notice(_shot_text(actor, target, suit))
	_refresh()
	await _pause(PAUSE_READ)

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

	var res := b.use_item(id)
	if not res.ok:
		ui.show_notice(res.reason)
		return

	_busy = true
	ui.set_player_emotion("tsundere")
	_refresh()
	await _pause(PAUSE_ITEM)
	ui.set_player_emotion("cold")
	_busy = false

# ---------------------------------------------------------------- AI 回合

func _ai_turn_loop() -> void:
	_busy = true
	var b := match_flow.battle
	var guard := 0

	while b.state == Rules.State.ACTION_SELECT and b.current == Rules.AI:
		guard += 1
		if guard > 60:
			# 兜底：AI 决策异常时不要静默卡死，直接报错并交还控制权
			push_error("AI 回合循环超过 60 次，已强制中断")
			break
		var decision := Ai.next_decision(b, match_flow.rng)

		if decision.action == "item":
			var tell := Tell.decide("item", b.hp[Rules.AI], match_flow.rng)
			ui.show_tell(tell.text, tell.emotion)
			await _pause(PAUSE_TELL)
			b.use_item(decision.item)
			ui.show_notice("对面那只用了%s。" % Rules.item_name(decision.item))
			_refresh()
			await _pause(PAUSE_READ)
			if b.state != Rules.State.ACTION_SELECT:
				break
			continue

		# 开枪：先演，后开
		var tell := Tell.decide(decision.intent, b.hp[Rules.AI], match_flow.rng)
		ui.show_tell(tell.text, tell.emotion)
		_refresh()
		await _pause(PAUSE_TELL)

		var actor := b.current
		var suit := b.current_bullet_suit()
		b.request_shoot(decision.target)
		ui.show_notice(_shot_text(actor, decision.target, suit))
		_refresh()
		await _pause(PAUSE_READ)

		# 哈自己出虚弹 → 行动权仍归 AI，必须继续决策，否则界面会静默卡死
		if b.state != Rules.State.ACTION_SELECT or b.current != Rules.AI:
			break

	_busy = false
	if b.state == Rules.State.ROUND_OVER:
		_show_round_overlay()

# ---------------------------------------------------------------- 播报 / 结算

func _shot_text(actor: int, target: int, suit: int) -> String:
	var who := Rules.side_name(actor)
	var at_self := target == Rules.Target.SELF
	if suit == Rules.Suit.LIVE:
		if at_self:
			return "实弹！%s对着自己……这一枪吃了下去。" % who
		var other := "对面那只" if actor == Rules.PLAYER else "你"
		return "实弹！%s一枪打中了%s。" % [who, other]
	return "空响。%s这一枪是虚的。" % who

func _show_round_overlay() -> void:
	var b := match_flow.battle
	var player_won: bool = b.hp[Rules.AI] <= 0
	var body := ""
	var title := ""
	var button := "下一局"

	if match_flow.over:
		title = "终局：你赢了" if match_flow.score[Rules.PLAYER] >= MatchFlow.WINS_NEEDED else "终局：你输了"
		body = "总比分 %d : %d\n%s" % [
			match_flow.score[Rules.PLAYER], match_flow.score[Rules.AI],
			"对面那只把爪子收了回去。" if player_won else "它舔了舔爪子，没看你。",
		]
		button = "再来一局"
	else:
		title = "这一局你赢了" if player_won else "这一局对面赢了"
		body = "比分 %d : %d\n下一局血量重置为 %d，道具清空重抽。" % [
			match_flow.score[Rules.PLAYER], match_flow.score[Rules.AI], Rules.HP_MAX,
		]

	ui.show_overlay(title, body, button)

	print("[autoplay] 局结束：%s | 比分 %d:%d | 终局=%s" % [title, match_flow.score[0], match_flow.score[1], str(match_flow.over)])

func _on_overlay_pressed() -> void:
	ui.hide_overlay()
	ui.clear_tell()
	ui.set_player_emotion("cold")
	ui.cat_ai.set_emotion("cold")
	if match_flow.over:
		match_flow.start_match()
	else:
		match_flow.next_round()
	_bind_battle()
	_refresh()
	ui.show_notice("装填完毕。实弹 %d 发，虚弹 %d 发，顺序未知。" % [
		Rules.LIVE_COUNT, Rules.CHAMBER_SIZE - Rules.LIVE_COUNT,
	])

# ---------------------------------------------------------------- 冒烟自动对战（--autoplay）

func _autoplay_step() -> void:
	var matches_done := 0
	while _autoplay:
		await _pause(0.05)
		if ui.overlay_visible():
			if match_flow.over:
				matches_done += 1
				print("[autoplay] 第 %d 场 BO3 完成，比分 %d:%d" % [
					matches_done, match_flow.score[0], match_flow.score[1],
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
			_ai_turn_loop()      # 兜底：正常情况下 AI 回合由 _on_shoot 内部连动推进
			continue
		var picked := ""
		if _auto_rng.randf() < 0.45:
			for entry in b.available_items(Rules.PLAYER):
				if b.item_usable(Rules.PLAYER, entry.id).ok:
					picked = entry.id
					break
		if picked != "":
			_on_item(picked)
		else:
			_on_shoot(Rules.Target.SELF if _auto_rng.randf() < 0.4 else Rules.Target.ENEMY)

