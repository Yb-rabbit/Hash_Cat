extends SceneTree
## headless 2D 场景自检（极简界面）：godot --headless --path . --script res://tests/test_main_scene.gd
## 退出码 0 = 全部通过。

const GameSession = preload("res://scripts/game_session.gd")

var fails := 0
var checks := 0
var _done_at := -1        ## 后台协程跑到哪一刻结束（用来测「停留被按键跳过」）

func _initialize() -> void:
	_run()

## 把 reveal_dot 放到后台跑（不 await），结束时记一笔时间戳。
func _probe_reveal(ui, index: int, suit: int) -> void:
	await ui.reveal_dot(index, suit)
	_done_at = Time.get_ticks_msec()

## 把 play_load 放到后台跑（不 await），好在装填演到一半时插一次「换局」。
func _probe_load(ui, total: int, fresh: int, expired: int) -> void:
	await ui.play_load(total, fresh, expired)

func _check(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("  PASS  " + label)
	else:
		fails += 1
		printerr("  FAIL  " + label)

func _finish() -> void:
	print("--------------------------------")
	print("检查 %d 项，失败 %d 项" % [checks, fails])
	quit(0 if fails == 0 else 1)

func _run() -> void:
	print("== 恶猫轮盘 2D 场景自检（极简界面）==")
	var packed := load("res://scenes/Main.tscn") as PackedScene
	_check(packed != null, "2D 场景可加载")
	if packed == null:
		_finish()
		return
	var g = packed.instantiate()
	get_root().add_child(g)
	await process_frame
	await process_frame

	_check(g.match_flow != null and g.match_flow.battle != null, "开局即创建对局")
	_check(g.ui != null, "界面层已挂载")
	var b: Battle = g.match_flow.battle
	_check(b.hp_max == 2, "第 1 局生命上限固定 2（实际 %d）" % b.hp_max)
	_check(g.match_flow.hp_max() == b.hp_max, "MatchFlow 报的上限与对局一致")
	_check(g.ui._round_label.text.begins_with("第 1 / 3 局"), "局数标签：第 1 / 3 局")

	# 极简默认：说明与日志都收起
	_check(not g.ui.help_visible(), "开场不展开使用说明（默认收起）")
	_check(not g.ui.log_visible(), "开场不展开日志（默认收起）")
	g.ui.toggle_help()
	_check(g.ui.help_visible(), "H 展开使用说明")
	g.ui.toggle_help()
	_check(not g.ui.help_visible(), "再按一次收起")
	g.ui.toggle_log()
	_check(g.ui.log_visible(), "L 展开日志")
	g.ui.toggle_log()
	_check(not g.ui.log_visible(), "再按一次收起")
	_check(g.ui._help_label.text.contains("三局全胜"), "使用说明写清了胜负条件")

	# 结构：血格 / 圆点 / 道具格 / 按钮 / pill
	_check(g.ui._hp_cells[0].size() == b.hp_max, "玩家血格数 = 本局生命上限")
	_check(g.ui._hp_cells[1].size() == b.hp_max, "猫的血格数 = 本局生命上限")
	_check(g.ui._dots.size() == b.chamber.size(), "圆点数量 = 装填条数")
	_check(b.chamber.size() >= Rules.CHAMBER_MIN and b.chamber.size() <= Rules.CHAMBER_MAX, "装填条数落在 2~8")
	_check(g.ui._item_buttons[0].size() == Rules.ITEM_CAP, "玩家道具格 8 个")
	_check(g.ui._item_buttons[1].size() == Rules.ITEM_CAP, "猫的道具格 8 个")
	_check(b.items[Rules.PLAYER].is_empty() and b.items[Rules.AI].is_empty(),
		"第 1 局双方都没有道具（空桌，纯薄荷对射）")
	_check(g.ui._shoot_self.text == "对自己 1", "按钮直接写伤害（默认 1 点）")
	_check(g.ui._pill_label.text == "你的回合", "行动 pill 显示你的回合")
	_check(g.ui._log_lines.size() > 0, "开场就写入日志（面板收起也留痕）")
	_check(not str(g.ui._log_lines[0]).contains("按 H 看规则"), "日志里不写操作说明：按 H 看规则 只留给帮助面板")
	_check(str(g.ui._log_lines[0]).contains("第 1"), "日志第一行是局数与生命（%s）" % str(g.ui._log_lines[0]))
	_check(g.ui._shoot_self.disabled == false, "轮到玩家时发射按钮可用")

	# 界面不写操作说明：按键（空格 / 回车）与「纸巾加成」这类细节只留在说明面板里
	_check(g.ui._shoot_self.tooltip_text.is_empty(), "对自己按钮不挂按键说明")
	_check(g.ui._shoot_enemy.tooltip_text.is_empty(), "对敌人按钮不挂「回车 / 纸巾加成」说明")
	_check(g.ui._help_button.text == "说明", "说明按钮不带「· H」后缀")
	_check(g.ui._log_button.text == "日志", "日志按钮不带「· L」后缀")
	_check(g.ui._help_label.text.contains("长按 Esc"), "说明面板写了长按 Esc 回主界面")
	_check(not g.ui._notice_label.text.contains("按 H"), "开场播报不写按键（按 H 看规则 只在说明面板）")
	_check(g.ui._esc_label != null and not g.ui._esc_label.visible, "长按提示默认不画（平时屏幕上零文字）")

	# 私知只点亮「该亮的那几条」：手套 = 当前一条，耳机 = 报过的那条。
	# 曾经的 bug：knows_current 被当成整排的钥匙 → 戴一次手套整排薄荷全透。
	var unknown_bg := Color(0.16, 0.16, 0.19)
	var cur := b.chamber_index
	var dot_bg := func(idx: int) -> Color:
		var sb := (g.ui._dots[idx] as Panel).get_theme_stylebox("panel") as StyleBoxFlat
		return sb.bg_color
	var dot_sb := func(idx: int) -> StyleBoxFlat:
		return (g.ui._dots[idx] as Panel).get_theme_stylebox("panel") as StyleBoxFlat
	b.known_pos = [{}, {}]
	b.knows_current[Rules.PLAYER] = true
	b.known_suit[Rules.PLAYER] = int(b.chamber[cur])
	g.ui.render(b, g.match_flow.score, g.match_flow.round_index, g.match_flow.rules.rounds)
	_check(not dot_bg.call(cur).is_equal_approx(unknown_bg), "手套：当前这一条被点亮")
	_check(dot_bg.call(cur).v > unknown_bg.v + 0.1, "手套：点亮的那一条底色明显亮于未知条")
	_check(dot_sb.call(cur).shadow_size > 0, "手套：点亮的那一条带外发光")
	if cur + 1 < b.chamber.size():
		_check(dot_bg.call(cur + 1).is_equal_approx(unknown_bg), "手套：下一条仍是未知色（不是整排透视）")
		_check(dot_sb.call(cur + 1).shadow_size == 0, "手套：没看的那一条不发光")

	b.knows_current = [false, false]
	b.known_suit = [-1, -1]
	b.known_pos[Rules.PLAYER] = {cur + 1: int(b.chamber[cur + 1])}
	g.ui.render(b, g.match_flow.score, g.match_flow.round_index, g.match_flow.rules.rounds)
	_check(not dot_bg.call(cur + 1).is_equal_approx(unknown_bg), "耳机：只点亮报过的那一条")
	_check(dot_bg.call(cur).is_equal_approx(unknown_bg), "耳机：没报过的当前条仍是未知色")

	b.known_pos = [{}, {}]
	g.ui.render(b, g.match_flow.score, g.match_flow.round_index, g.match_flow.rules.rounds)
	_check(dot_bg.call(cur).is_equal_approx(unknown_bg), "私知清空后圆点回到未知色")

	# 演出：headless 默认关，且只读战局状态
	_check(g.ui.anim == false, "headless 下演出默认关闭（测试 / 冒烟不受影响）")
	var chamber_before: Array = b.chamber.duplicate()
	var index_before: int = b.chamber_index
	var hp_before_all: Array = b.hp.duplicate()
	var nodes_before: int = g.ui._root.get_child_count()
	g.ui.hold_sec = 0.0            # 这两处「停住 3 秒」下面单独测，这里先跳过免得拖慢套件
	g.ui.anim = true
	await g.ui.play_load(b.chamber.size(), 1, 1)
	await g.ui.reveal_dot(b.chamber_index, b.current_suit())
	await g.ui.play_eject(b.chamber_index, b.current_suit())
	await g.ui.pulse_dots([b.chamber_index])
	await process_frame
	await process_frame
	_check(b.chamber == chamber_before and b.chamber_index == index_before, "演出不动枪膛（弹序与当前位置不变）")
	_check(b.hp == hp_before_all, "演出不动血量")
	_check(g.ui._root.get_child_count() == nodes_before, "装填 / 揭晓 / 弹出的临时节点都回收了")
	_check(g.ui._dots.size() == b.chamber.size(), "演出后圆点数量仍等于枪膛")
	var dots_ok := true
	for dot in g.ui._dots:
		var panel: Panel = dot
		if not is_equal_approx(panel.modulate.a, 1.0) or panel.scale != Vector2.ONE:
			dots_ok = false
	_check(dots_ok, "演出后圆点回到不透明原尺寸（不留半截动画）")

	# 开火演出（① 准星 → ③ 飞行 → ④ 命中 → ⑤ 掉血）：只回放，不改战局
	var hp_before_shot: Array = b.hp.duplicate()
	var chamber_before_shot: Array = b.chamber.duplicate()
	var index_before_shot: int = b.chamber_index
	var nodes_before_shot: int = g.ui._root.get_child_count()
	await g.ui.play_intent(Rules.PLAYER, Rules.AI)
	var aim: Control = g.ui._root.get_node_or_null("Reticle") as Control
	_check(aim != null, "瞄准时出现准星")
	_check(aim != null and (aim.position + aim.size * 0.5).distance_to(g.ui._cat_center(Rules.AI)) < 20.0,
		"准星套在被瞄准的那只身上")
	_check(aim != null and g.ui.cat_ai.modulate.r < 0.8 and g.ui.cat_player.modulate.r > 0.9,
		"开枪方提亮、目标压暗（帮忙读「谁开的枪」）")
	await g.ui.play_shot(Rules.PLAYER, Rules.AI, Rules.Suit.EXPIRED, 1, int(b.hp[Rules.AI]) - 1)
	await process_frame
	await process_frame
	_check(b.hp == hp_before_shot and b.chamber == chamber_before_shot and b.chamber_index == index_before_shot,
		"开火演出不动血量与枪膛（只回放结果）")
	_check(g.ui._root.get_node_or_null("Reticle") == null, "命中那一拍准星收起")
	_check(g.ui._root.get_child_count() == nodes_before_shot, "准星 / 子弹 / 白环 / 飘字的临时节点都回收了")
	_check(is_equal_approx(g.ui.cat_player.modulate.a, 1.0) and is_equal_approx(g.ui.cat_ai.modulate.a, 1.0),
		"开火演出后两只猫的亮度复原（不留压暗 / 闪红）")
	var cells_ok := true
	for cell in g.ui._hp_cells[Rules.AI]:
		var panel: Panel = cell
		if not is_equal_approx(panel.modulate.a, 1.0) or panel.scale != Vector2.ONE:
			cells_ok = false
	_check(cells_ok, "掉血演出后血格回到不透明原尺寸（不留半截动画）")

	# 自射：准星套自己，不再有任何额外高亮（以前血量 1 时「对自己」会变红框）
	await g.ui.play_intent(Rules.PLAYER, Rules.PLAYER)
	var self_aim: Control = g.ui._root.get_node_or_null("Reticle") as Control
	_check(self_aim != null and (self_aim.position + self_aim.size * 0.5).distance_to(g.ui._cat_center(Rules.PLAYER)) < 20.0,
		"自射时准星套在自己身上")
	_check(g.ui.cat_player.modulate == Color.WHITE and g.ui.cat_ai.modulate == Color.WHITE,
		"自射不做额外提亮 / 压暗（只靠准星说）")

	# 开火演出不再往 pill 里塞「瞄准 / 揭晓」：文案不动，只淡化 + 锁按钮
	g.ui.set_busy(true)
	_check(g.ui._pill_label.text == "你的回合" and g.ui._pill_panel.modulate.a < 0.7,
		"开火演出不改 pill 文案，只淡化")
	g.ui.set_busy(false)
	_check(is_equal_approx(g.ui._pill_panel.modulate.a, 1.0), "演出结束 pill 复原")
	await process_frame
	_check(g.ui._root.get_node_or_null("Reticle") == null, "set_busy(false) 兜底收走准星")

	var hp_keep := int(b.hp[Rules.PLAYER])
	b.hp[Rules.PLAYER] = 1
	g._refresh()
	_check(not g.ui._shoot_self.has_theme_stylebox_override("normal"), "血量 1 时「对自己」不再额外变红框")
	b.hp[Rules.PLAYER] = hp_keep
	g._refresh()

	var t_shot := Time.get_ticks_msec()
	g.ui.anim = false
	await g.ui.play_intent(Rules.PLAYER, Rules.AI)
	await g.ui.play_shot(Rules.PLAYER, Rules.AI, Rules.Suit.FRESH, 0, int(b.hp[Rules.AI]))
	await g.ui.play_damage(Rules.AI, 0, int(b.hp[Rules.AI]))
	_check(Time.get_ticks_msec() - t_shot < 300, "anim 关闭时开火演出只等一帧（headless 不被拖慢）")
	_check(g.ui._root.get_child_count() == nodes_before_shot, "anim 关闭时不建临时节点")
	g.ui.anim = true                  # 下面的「停留」还要用真动画计时

	# 停留（分堆 / 揭晓）：默认 3 秒看清，可点掉，也能被覆盖或关掉
	_check(BattleUI.CHIP_HOLD >= 3.0 and BattleUI.REVEAL_HOLD >= 3.0, "分堆与揭晓默认停住 3 秒")
	var t0 := Time.get_ticks_msec()
	await g.ui.play_load(b.chamber.size(), 1, 1)
	await g.ui.reveal_dot(b.chamber_index, b.current_suit())
	_check(Time.get_ticks_msec() - t0 < 1500, "hold_sec = 0 时两处停留直接跳过（不等 3 秒）")

	g.ui.hold_sec = 0.3
	var t1 := Time.get_ticks_msec()
	await g.ui.reveal_dot(b.chamber_index, b.current_suit())
	_check(Time.get_ticks_msec() - t1 >= 250, "hold_sec 覆盖生效（0.3 秒档真的停了一下）")

	g.ui.hold_sec = 3.0
	_done_at = -1
	var t2 := Time.get_ticks_msec()
	_probe_reveal(g.ui, b.chamber_index, b.current_suit())
	await create_timer(0.45).timeout          # 0.28 秒放大完才进入停留
	_check(g.ui._holding, "停留期间处于 holding 状态（等玩家看清）")
	var key := InputEventKey.new()
	key.pressed = true
	g.ui._input(key)
	var deadline := Time.get_ticks_msec() + 3000
	while _done_at < 0 and Time.get_ticks_msec() < deadline:
		await process_frame
	_check(_done_at >= 0 and _done_at - t2 < 1200, "按任意键立刻跳过停留（3 秒只是上限）")

	g.ui.hold_sec = -1.0
	var t3 := Time.get_ticks_msec()
	g.ui.anim = false
	await g.ui.reveal_dot(b.chamber_index, b.current_suit())
	_check(Time.get_ticks_msec() - t3 < 500, "anim 关闭时停留只等一帧（headless 不被 3 秒拖慢）")

	g.ui.anim = false
	g._refresh()

	# 演出期间重复输入只算一发
	b.chamber = [Rules.Suit.FRESH, Rules.Suit.FRESH]
	b.chamber_index = 0
	b.state = Rules.State.ACTION_SELECT
	b.current = Rules.PLAYER
	g._refresh()
	g._on_shoot(Rules.Target.SELF)
	g._on_shoot(Rules.Target.SELF)
	await create_timer(0.7).timeout
	_check(b.chamber_index == 1, "演出期间重复点击只打出一发")

	# 演出锁：按钮禁用 + pill 显示环节名
	g.ui.set_busy(true, "装填中")
	g._refresh()
	_check(g.ui._shoot_self.disabled and g.ui._shoot_enemy.disabled, "演出期间两颗发射按钮都禁用")
	_check(g.ui._pill_label.text == "装填中", "演出期间 pill 显示当前环节")
	g.ui.set_busy(false)
	g._refresh()
	_check(g.ui._pill_label.text == "你的回合", "演出结束 pill 回到回合提示")

	# 开枪：钉死一条新鲜薄荷并自射，玩家应继续行动
	b.chamber = [Rules.Suit.FRESH, Rules.Suit.EXPIRED]
	b.chamber_index = 0
	b.state = Rules.State.ACTION_SELECT
	b.current = Rules.PLAYER
	b.sawed = [false, false]
	g._refresh()
	var log_before: int = g.ui._log_lines.size()
	var hp_before: int = int(b.hp[Rules.PLAYER])
	g._on_shoot(Rules.Target.SELF)
	await create_timer(0.7).timeout
	_check(int(b.hp[Rules.PLAYER]) == hp_before, "新鲜自射不扣血")
	_check(b.current == Rules.PLAYER and b.state == Rules.State.ACTION_SELECT, "新鲜自射拿到额外回合")
	_check(g.ui._log_lines.size() > log_before, "开枪写进日志")

	# 日志是流水账，不是解说词：演出文案（「抽出纸巾把枪管擦亮…」）只上画面，
	# 看得见的东西（「抽到 N 张道具牌」）和解释性长句都不该进来。
	var joined := "\n".join(PackedStringArray(g.ui._log_lines))
	_check(not joined.contains("抽到"), "日志里不记抽牌（道具格看得见）")
	_check(not joined.contains("抽出纸巾"), "日志里没有道具的演出文案")
	_check(joined.contains("自射") or joined.contains("→"), "日志里记了开枪的走向")
	var longest := 0
	for line in g.ui._log_lines:
		longest = maxi(longest, str(line).length())
	_check(longest <= 26, "日志每行不超过 26 字（最长 %d）" % longest)

	# 私知牌：出了哪张牌是公开的，看清楚什么不是。
	b.items[Rules.PLAYER] = [Rules.GLOVES]
	b.items[Rules.AI] = [Rules.GLOVES]
	b.chamber = [Rules.Suit.FRESH, Rules.Suit.EXPIRED]
	b.chamber_index = 0
	b.state = Rules.State.ACTION_SELECT
	b.knows_current = [false, false]
	b.known_suit = [-1, -1]
	b.current = Rules.AI
	var res_ai := b.use_item(Rules.GLOVES)
	_check(bool(res_ai.get("ok", false)), "对面用手套：规则侧放行")
	var log_ai: String = str(g.ui._log_lines[g.ui._log_lines.size() - 1])
	_check(log_ai.contains("猫用【手套】"), "对面用手套：日志记了牌名（%s）" % log_ai)
	_check(log_ai.contains("你看不见"), "对面用手套：日志标了有信息你没看见（%s）" % log_ai)
	_check(not log_ai.contains("新鲜") and not log_ai.contains("过期"), "对面用手套：日志里漏不出真假")

	b.current = Rules.PLAYER
	b.knows_current = [false, false]
	b.known_suit = [-1, -1]
	var res_me := b.use_item(Rules.GLOVES)
	_check(bool(res_me.get("ok", false)), "自己用手套：规则侧放行")
	var log_me: String = str(g.ui._log_lines[g.ui._log_lines.size() - 1])
	_check(log_me.contains("你用【手套】→"), "自己用手套：日志写出结果（%s）" % log_me)

	# 道具：口香糖（文本 / 空格隐藏 / 生效）
	b.hp[Rules.PLAYER] = 1
	b.items[Rules.PLAYER] = [Rules.GUM]
	b.state = Rules.State.ACTION_SELECT
	b.current = Rules.PLAYER
	g._refresh()
	_check(g.ui._item_buttons[0][0].text.contains("风味口香糖"), "道具格显示卡牌文本")
	_check(g.ui._item_buttons[0][0].visible, "有牌的格子才出现")
	_check(not g.ui._item_buttons[0][1].visible, "空格不画（减少视觉噪音）")
	_check(g.ui.slot_id(0) == Rules.GUM, "槽位 id 与手牌一致")
	_check(g.ui._item_buttons[0][0].disabled == false, "可用道具的按钮可点")
	g._on_item(Rules.GUM)
	await create_timer(0.4).timeout
	_check(int(b.hp[Rules.PLAYER]) == 2, "点道具即生效（回 1 点）")
	_check(b.items[Rules.PLAYER].is_empty(), "用掉的道具离开手牌")

	# 纸巾（手锯）：按钮伤害数字立刻变 2，且不可叠加
	b.items[Rules.PLAYER] = [Rules.TISSUE, Rules.TISSUE]
	b.sawed = [false, false]
	b.state = Rules.State.ACTION_SELECT
	b.current = Rules.PLAYER
	b.chamber = [Rules.Suit.EXPIRED, Rules.Suit.FRESH]
	b.chamber_index = 0
	g._refresh()
	g._on_item(Rules.TISSUE)
	await create_timer(0.4).timeout
	_check(b.sawed[Rules.PLAYER], "纸巾：进入加伤状态")
	_check(g.ui._shoot_self.text == "对自己 2", "加伤后按钮显示 2 点（打自己也一样）")
	_check(g.ui._item_buttons[0][0].disabled, "已加伤时纸巾格置灰")
	g._refresh()
	_check(g.ui._pill_label.text == "你的回合", "用牌不消耗行动权，pill 仍是你的回合")

	# 用牌标识：形状 / 贴哪 / 常驻 / 开枪清账（挂在猫身上，不占 ui 的临时节点）
	g.ui.clear_item_marks()
	g.ui.anim = false                      # 先只查几何，不演
	var cat_p: Control = g.ui.cat_player
	var cat_a: Control = g.ui.cat_ai
	var kids_p := cat_p.get_child_count()
	var kids_a := cat_a.get_child_count()
	var m_tissue: Control = g.ui._spawn_mark(Rules.TISSUE, Rules.PLAYER)
	_check(m_tissue != null and m_tissue.size.y > m_tissue.size.x, "纸巾：白色竖条")
	_check(m_tissue != null and m_tissue.position.x + m_tissue.size.x * 0.5 > 115.0
		and m_tissue.position.y + m_tissue.size.y * 0.5 > 104.0, "纸巾：贴在猫头右下角")
	var m_gum: Control = g.ui._spawn_mark(Rules.GUM, Rules.PLAYER)
	_check(m_gum.size.x > m_gum.size.y, "口香糖：浅绿横条")
	var c_tissue := m_tissue.position + m_tissue.size * 0.5
	var c_gum := m_gum.position + m_gum.size * 0.5
	_check(c_tissue.distance_to(c_gum) < 2.0, "口香糖：叠在纸巾的同一个位置")
	var m_gloves: Control = g.ui._spawn_mark(Rules.GLOVES, Rules.PLAYER)
	_check(str(m_gloves.get_meta("shape")) == "hex", "手套：六边形")
	var c_gloves := m_gloves.position + m_gloves.size * 0.5
	_check(absf(c_gloves.x - 115.0) < 2.0 and c_gloves.y >= 164.0, "手套：在猫头正下方")
	var m_butter: Control = g.ui._spawn_mark(Rules.BUTTER, Rules.AI)
	_check(m_butter != null and m_butter.get_parent() == cat_a, "黄油：贴的是对方那只")
	var c_butter := m_butter.position + m_butter.size * 0.5
	_check(c_butter.x < 100.0 and c_butter.y < 70.0, "黄油：贴在左上角耳朵处")
	_check(m_butter.size.x >= 47.5 and m_butter.size.y >= 35.5, "黄油：放大到 48×36（三倍大）")
	var ear_half := 30.0 * (1.0 - (c_butter.y + 2.0) / 72.0)      # 左耳三角在黄油中心那一行的半宽
	_check(c_butter.x - m_butter.size.x * 0.5 < 71.0 - ear_half
		and c_butter.x + m_butter.size.x * 0.5 > 71.0 + ear_half, "黄油：盖住左耳主体（左右都超出去）")
	var m_cross: Control = g.ui._spawn_mark(Rules.RED_CROSS, Rules.PLAYER)
	_check(m_cross != null and str(m_cross.get_meta("shape")) == "cross", "大红叉：白底圆带红叉")
	var cross_discs := 0
	var cross_lines := 0
	if m_cross != null and m_cross.get_child_count() > 0:
		for child in m_cross.get_child(0).get_children():
			if child is Polygon2D:
				cross_discs += 1
			elif child is Line2D:
				cross_lines += 1
	_check(cross_discs >= 1 and cross_lines >= 3, "大红叉：一个圆底 + 两道红叉 + 一圈描边")
	var c_cross := m_cross.position + m_cross.size * 0.5
	_check(c_cross.distance_to(c_tissue) < 2.0, "大红叉：跟纸巾贴在同一个点")
	_check(not bool(m_cross.get_meta("stay")), "大红叉：演完就走，不常驻")
	var m_ant: Control = g.ui._spawn_mark(Rules.HEADPHONES, Rules.PLAYER)
	_check(m_ant != null and str(m_ant.get_meta("shape")) == "antenna", "耳机：监听天线")
	var ant_parts := 0
	if m_ant != null and m_ant.get_child_count() > 0:
		ant_parts = m_ant.get_child(0).get_child_count()
	_check(ant_parts >= 6, "耳机：杆 + 底座 + 顶球 + 描边 + 两道信号弧")
	var c_ant := m_ant.position + m_ant.size * 0.5
	_check(c_ant.x > 115.0 and c_ant.y < 104.0, "耳机：在猫头右上方")
	_check(not bool(m_ant.get_meta("stay")), "耳机：闪完就走，不常驻")
	_check(g.ui._mark_spec(Rules.SAUSAGE).is_empty(), "火腿肠暂时不贴标识")
	for m in [m_tissue, m_gum, m_gloves, m_butter, m_cross, m_ant]:
		(m as Node).queue_free()
	await process_frame
	await process_frame
	_check(cat_p.get_child_count() == kids_p and cat_a.get_child_count() == kids_a, "标识查完就回收（不留节点）")

	# 演一遍：纸巾常驻自己、黄油飞到对方；开枪那一刻两边一起清账
	g.ui.anim = true
	g.ui.hold_sec = 0.0
	var p_pos := cat_p.position
	var a_pos := cat_a.position
	await g.ui.play_item(Rules.TISSUE, Rules.PLAYER)
	_check(g.ui.mark_count(Rules.PLAYER) == 1, "纸巾：演完常驻在自己身上")
	_check(cat_p.get_node_or_null("ItemMark") != null, "常驻标识能按名字找到")
	await g.ui.play_item(Rules.BUTTER, Rules.PLAYER)
	_check(g.ui.mark_count(Rules.AI) == 1, "黄油：飞过去贴在对方身上")
	_check(g.ui.mark_count(Rules.PLAYER) == 1, "纸巾没被黄油的落地冲掉")
	var landed: Control = cat_a.get_node_or_null("ItemMark") as Control
	_check(landed != null and landed.size.x >= 47.5 and landed.size.y >= 35.5, "黄油：落地那枚和 spec 一样大")
	_check(cat_p.position == p_pos and cat_a.position == a_pos, "演完两只猫都回到原位（托起 / 歪头都收干净）")
	await g.ui.play_item(Rules.RED_CROSS, Rules.PLAYER)
	_check(g.ui.mark_count(Rules.PLAYER) == 1, "大红叉：演完不在身上留记号（纸巾还在）")
	await g.ui.play_item(Rules.HEADPHONES, Rules.PLAYER)
	_check(g.ui.mark_count(Rules.PLAYER) == 1, "耳机：演完不在身上留记号（纸巾还在）")
	_check(cat_p.get_child_count() == kids_p + 1, "红叉 / 天线都收走了，只剩纸巾那一枚")
	g.ui.clear_item_marks()
	await process_frame
	_check(g.ui.mark_count(Rules.PLAYER) == 0 and g.ui.mark_count(Rules.AI) == 0, "开枪清账：两边标识一起收走")
	_check(cat_p.get_child_count() == kids_p and cat_a.get_child_count() == kids_a, "清账后猫身上不留节点")

	# 黄油的生命周期跟着规则的 skip_next 走，不跟着「谁开的枪」走：
	# 玩家用黄油围住对面 → 自己再开一枪，那块黄油必须还糊在对面耳朵上（围困属于对面那一回合）。
	b.skip_next = [false, false]
	g.ui.anim = true
	g.ui.hold_sec = 0.0
	b.skip_next[Rules.AI] = true            # 规则在用牌那一刻就把 skip_next 置真
	await g.ui.play_item(Rules.BUTTER, Rules.PLAYER)
	g._refresh()
	_check(g.ui.mark_count(Rules.AI) == 1, "黄油：围困还在，标记就留在耳朵上")
	g.ui.anim = false
	await g.ui.play_shot(Rules.PLAYER, Rules.AI, Rules.Suit.FRESH, 0, int(b.hp[Rules.AI]))
	_check(g.ui.mark_count(Rules.AI) == 1, "黄油：自己开枪不解除对面的围困（标记不跟着走）")
	_check(g.ui.mark_count(Rules.PLAYER) == 0, "开枪仍会清掉自己身上的标记（纸巾那一类）")
	b.skip_next[Rules.AI] = false           # 对面那一回合被跳过 → 围困消费掉
	g._refresh()
	_check(g.ui.mark_count(Rules.AI) == 0, "黄油：围困消费后耳朵上那块化掉")
	_check(cat_a.get_node_or_null("ItemMark") == null, "黄油：化掉后不留节点")
	b.skip_next = [false, false]

	# 围困消费的那一刻由 main 主动演「化掉」：先摘册再抖散，_sync_butter 就抢不到它 ——
	# 否则玩家看到的是一块凭空消失的黄油（这正是当时报上来的「打掉后就没了」）。
	b.skip_next[Rules.AI] = true
	g.ui.anim = true
	g.ui.hold_sec = 0.0
	await g.ui.play_item(Rules.BUTTER, Rules.PLAYER)
	_check(g.ui.mark_count(Rules.AI) == 1, "黄油化掉前：耳朵上糊着一块")
	g.ui.play_butter_melt(Rules.AI)          ## 不 await：要看它刚开演那一拍
	_check(g.ui.mark_count(Rules.AI) == 0, "黄油化掉：一开演就从册上摘走（render 抢不到）")
	g._refresh()
	_check(g.ui.mark_count(Rules.AI) == 0, "黄油化掉：途中有 render 也不会冒出第二块")
	_check(cat_a.get_node_or_null("ItemMark") != null, "黄油化掉：节点还在演，没被当场删掉")
	await create_timer(0.9).timeout
	_check(cat_a.get_node_or_null("ItemMark") == null, "黄油化掉：演完不留节点")

	# anim 关着（headless / autoplay）：不建节点、不多等一拍
	g.ui.anim = true
	b.skip_next[Rules.AI] = true
	await g.ui.play_item(Rules.BUTTER, Rules.PLAYER)
	g.ui.anim = false
	await g.ui.play_butter_melt(Rules.PLAYER)   ## 玩家身上没黄油：空演，不该报错
	await g.ui.play_butter_melt(Rules.AI)
	await process_frame
	_check(cat_a.get_node_or_null("ItemMark") == null, "黄油化掉：anim 关着也立刻摘掉、不留节点")
	b.skip_next = [false, false]

	# main 在开枪收尾后替规则层补播这句（规则层自己发会被「开枪结果」当场覆盖）
	g.ui._notice_label.text = ""
	await g._after_skips({"skipped": [Rules.AI]})
	_check(g.ui._notice_label.text.contains("被黄油围住"), "黄油：main 在节拍上补播「被围住」")
	_check(g.ui._notice_label.text.contains("对面那只"), "黄油：补播点的是被围住的那一方")

	g.ui.anim = false
	await g.ui.play_item(Rules.TISSUE, Rules.PLAYER)
	await g.ui.play_item(Rules.BUTTER, Rules.PLAYER)
	await process_frame
	_check(g.ui.mark_count(Rules.PLAYER) == 0 and cat_p.get_child_count() == kids_p, "anim 关闭时不贴标识")
	_check(not g.ui._ammo_label.text.contains("新鲜"), "枪膛只写剩余数，不再罗列配比")

	# 布局：内容整体下移（猫的本地坐标不动，屏幕位置 = 本地 + LAYOUT_DY）
	_check(is_equal_approx(cat_p.position.y, 84.0), "布局：猫的本地坐标没被改动")
	var cat_screen_y: float = cat_p.get_global_rect().position.y - g.ui.global_position.y
	_check(is_equal_approx(cat_screen_y, 84.0 + BattleUI.LAYOUT_DY), "布局：内容整体下移了 LAYOUT_DY")
	var header_y: float = g.ui._round_label.get_global_rect().position.y - g.ui.global_position.y
	_check(header_y >= BattleUI.LAYOUT_DY, "布局：顶栏离开画面顶边")

	# 局终 pill
	b.state = Rules.State.ROUND_OVER
	g._refresh()
	_check(g.ui._pill_label.text == "本局结束", "局终 pill 显示本局结束")
	b.state = Rules.State.ACTION_SELECT
	# 局终遮罩 → 第 2 局（生命上限 4）
	b.hp[Rules.AI] = 0
	g.match_flow.on_round_ended({"winner": Rules.PLAYER, "hp": [2, 0], "hp_max": 2})
	g._show_round_overlay()
	await process_frame
	_check(g.ui.overlay_visible(), "局终遮罩出现")
	g._on_overlay_pressed()
	await process_frame
	_check(not g.ui.overlay_visible(), "点掉遮罩后继续")
	_check(g.match_flow.round_index == 2, "进入第 2 局")
	_check(g.match_flow.hp_max() == 4, "第 2 局生命上限 4")
	_check(g.ui._hp_cells[0].size() == 4, "血格随局重建为 4")

	# 第 3 局（生命上限 6）
	g.match_flow.on_round_ended({"winner": Rules.PLAYER, "hp": [4, 0], "hp_max": 4})
	g._on_overlay_pressed()
	await process_frame
	_check(g.match_flow.round_index == 3 and g.match_flow.hp_max() == 6, "第 3 局生命上限 6")
	_check(g.ui._hp_cells[0].size() == 6, "血格随局重建为 6")

	# 三局全胜 → 通关
	g.match_flow.on_round_ended({"winner": Rules.PLAYER, "hp": [6, 0], "hp_max": 6})
	_check(g.match_flow.over and g.match_flow.cleared, "第三胜 → 整场通关")
	g._show_round_overlay()
	await process_frame
	_check(g.ui.overlay_visible() and g.ui._overlay_title.text.contains("赢了"), "通关遮罩与标题正确")

	# 再来一场 → 第 1 局输了 = **被救回来**（原版除颤器还有电），不是判负
	g._on_overlay_pressed()
	await process_frame
	_check(g.match_flow.round_index == 1 and not g.match_flow.over, "再来一场：回到第 1 局")
	g.match_flow.on_round_ended({"winner": Rules.AI, "hp": [0, 2], "hp_max": 2})
	_check(g.match_flow.revived and not g.match_flow.over, "第 1 局输掉：被救回来，不判负")
	g._show_round_overlay()
	await process_frame
	_check(g.ui._overlay_title.text.contains("被救回来"), "救回遮罩标题正确")
	g._on_overlay_pressed()
	await process_frame
	_check(g.match_flow.round_index == 1 and not g.match_flow.revived, "重打第 1 局：局号不动")
	# 一路赢到第 3 局，第 3 局输掉才是真死
	g.match_flow.on_round_ended({"winner": Rules.PLAYER, "hp": [2, 0], "hp_max": 2})
	g._on_overlay_pressed()
	await process_frame
	_check(g.match_flow.round_index == 2 and g.match_flow.hp_max() == 4, "赢下第 1 局 → 第 2 局")
	g.match_flow.on_round_ended({"winner": Rules.PLAYER, "hp": [4, 0], "hp_max": 4})
	g._on_overlay_pressed()
	await process_frame
	_check(g.match_flow.round_index == 3 and g.match_flow.hp_max() == 6, "赢下第 2 局 → 第 3 局")
	g.match_flow.on_round_ended({"winner": Rules.AI, "hp": [0, 6], "hp_max": 6})
	_check(g.match_flow.over and g.match_flow.failed and not g.match_flow.revived,
		"第 3 局输 → 整场失败（缆线已断）")
	g._show_round_overlay()
	await process_frame
	_check(g.ui._overlay_title.text.contains("哈尽了"), "失败遮罩标题正确")

	# 连按 R 重开：装填演出还没演完就再重开。每次重开枪膛长度都不一样，
	# 旧写法 _drop_dots 用循环开始时的 _dot_count 取下标，圆点被换短时就会越界。
	g.ui.anim = true
	g.ui.hold_sec = 0.0
	for i in 8:
		g._restart()
		await process_frame
	for i in 90:
		await process_frame
	_check(g.ui._dots.size() == g.ui._dot_count, "连按重开：圆点数组与计数始终一致")
	_check(g.ui._dot_count == g.match_flow.battle.chamber.size(), "连按重开：圆点数仍等于枪膛条数")
	_check(g.ui.mark_count(0) == 0 and g.ui.mark_count(1) == 0, "连按重开：身上不留用牌记号")
	_check(not g.ui._holding, "连按重开：不会卡在「等玩家看清」那一拍")

	# 装填演到一半把枪膛换短（换局就是这么干的）：旧的那轮落下必须自己作废，
	# 而且无论这期间圆点被换过几次，数组和计数都不能脱节（脱节就是那个越界崩溃）。
	g.ui.hold_sec = 0.0
	_probe_load(g.ui, 8, 4, 4)
	await process_frame
	await process_frame
	g.ui._rebuild_dots(3)
	for i in 40:
		await process_frame
	_check(g.ui._dots.size() == g.ui._dot_count,
		"装填中途换短枪膛：圆点数组与计数始终一致（%d）" % g.ui._dots.size())
	_check(g.ui._dots.size() >= Rules.CHAMBER_MIN and g.ui._dots.size() <= Rules.CHAMBER_MAX,
		"装填中途换短枪膛：最后落在合法枪膛长度（%d）" % g.ui._dots.size())

	# 长按 Esc 回主界面：按住不到阈值什么也不发生（防误触），松开清零，按住够久只发一次信号。
	# go_to_menu 关掉时只发信号、不真的切场景（测试 / 截图都这么用）。
	_check(g.go_to_menu, "默认真的会切回主界面（go_to_menu 默认开）")
	var home_hits := [0]
	g.home_requested.connect(func() -> void: home_hits[0] += 1)
	g.go_to_menu = false
	g._update_esc_hold(true, 0.3)
	_check(home_hits[0] == 0, "长按 Esc 不够久：不回主界面（防误触）")
	_check(g.ui._esc_label.visible, "按住 Esc 浮出「回主界面」提示")
	_check(g.ui._esc_fill.visible and g.ui._esc_fill.size.x > 1.0, "按住 Esc 光条开始填充")
	var esc_fill_1: float = g.ui._esc_fill.size.x
	g._update_esc_hold(true, 0.3)
	_check(g.ui._esc_fill.size.x > esc_fill_1, "按住越久光条越长（%.0f → %.0f）" % [esc_fill_1, g.ui._esc_fill.size.x])
	g._update_esc_hold(false, 0.0)
	_check(not g.ui._esc_label.visible and not g.ui._esc_fill.visible, "松开 Esc 提示与光条一起消失")
	_check(is_zero_approx(g._esc_held), "松开 Esc 计时清零")
	g._update_esc_hold(true, g.esc_hold_sec)
	_check(home_hits[0] == 1, "长按 Esc 到位：请求回主界面（只发一次）")
	_check(g.is_inside_tree(), "go_to_menu 关掉时只发信号、不切场景")

	# 开始页（scenes/StartMenu.tscn）选过的模式要能传进对局；--endless / --classic 仍然优先。
	GameSession.mode = RunRules.Kind.ENDLESS
	var g2 = packed.instantiate()
	get_root().add_child(g2)
	await process_frame
	await process_frame
	_check(g2.match_flow.rules.rounds == -1, "开始页选无尽 → 对局不限局数")
	_check(g2.match_flow.battle.hp_max == 3,
		"开始页选无尽 → 首轮 3 点生命（实际 %d）" % g2.match_flow.battle.hp_max)
	_check(g2.ui._round_label.text.begins_with("第 1 轮"), "开始页选无尽 → 顶栏说「第 1 轮」")
	_check(g2.match_flow.battle.cable_cut_at() == 0, "开始页选无尽 → 没有断缆")
	GameSession.mode = RunRules.Kind.CLASSIC
	g2.queue_free()
	await process_frame

	_finish()
