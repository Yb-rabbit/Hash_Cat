extends SceneTree
## 开场教程自检（scenes/TutorialShow.tscn）。
## godot --headless --path . --script res://tests/test_tutorial_show.gd
## 退出码 0 = 全部通过。
##
## 守的契约：
##   ① 场景能加载、@export 引线都接上
##   ② BEATS 里每个 op 都在解释器白名单里（写错 op 会红，不会被静默跳过）
##   ③ 整段演出能在 headless 里跑完，**只发一次 finished**
##   ④ 跑完的血账 = 你 1 / 猫 2（你只在最后那一发被做局掉 1 点）→ 那时你只剩一条命
##   ⑤ 报号拿到了 #N 并写进 GameSession.serial
##   ⑥ skip() 只发 skipped，不再发 finished；Esc **已经不是跳过键**（教程不再收 Esc）
##   ⑦ 结尾的 dissolve：世界塌干净（world 0 / void 1），最后两句话打在黑底上而不是机箱里
##   ⑧ 收尾目标场景存在

const Settings = preload("res://scripts/settings.gd")
const GameSession = preload("res://scripts/game_session.gd")

const SCENE_PATH := "res://scenes/TutorialShow.tscn"
const GAME_PATH := "res://scenes/HOUSE3D.tscn"

var fails := 0
var checks := 0


func _initialize() -> void:
	_run()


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
	Sfx.teardown()          # 教程会播放音效：摘掉 8 个播放器
	# 停掉的 AudioStreamPlayback 由**混音线程按真实时间**回收，不是按引擎帧 —— 所以
	# create_timer / await process_frame 都白等（--fixed-fps 下引擎时间是快进的）。
	# 这里阻塞主线程 0.25s 真实时间，混音线程照常跑。
	OS.delay_msec(250)
	quit(0 if fails == 0 else 1)


func _make_page():
	var packed := load(SCENE_PATH) as PackedScene
	if packed == null:
		return null
	var page = packed.instantiate()
	page.go_to_game = false          ## 别真切场景
	page.persist_progress = false    ## 别真写 settings.cfg
	page.fast = true                 ## 所有等待只等一帧
	return page


func _run() -> void:
	print("== 恶猫轮盘 · 开场教程自检 ==")

	var packed := load(SCENE_PATH) as PackedScene
	_check(packed != null, "TutorialShow.tscn 可加载")
	if packed == null:
		_finish()
		return

	var page = _make_page()
	_check(page is Control, "根节点是 Control")
	_check(page.theme != null, "挂了自己的主题（theme/tutorial.tres）")
	get_root().add_child(page)
	await process_frame
	page.size = Vector2(1280, 720)   ## headless 根视口不是 1280×720，钉死再量
	await process_frame

	# ---- ① 引线 ----
	_check(page.say_text is RichTextLabel, "台词框 say_text 接上了")
	_check(page.choices is HBoxContainer, "按钮区 choices 接上了")
	_check(page.chambers is HBoxContainer, "枪膛 chambers 接上了")
	_check(page.seat_player is PanelContainer and page.seat_cat is PanelContainer,
		"两个席位接上了")
	_check(page.hp_player is HBoxContainer and page.hp_cat is HBoxContainer,
		"两边血格接上了")
	_check(page.flash is ColorRect, "闪屏接上了")
	_check(page.void_bg is ColorRect, "黑底 void_bg 接上了")
	_check(page.solo_text is RichTextLabel, "独白框 solo_text 接上了")
	_check(page.machine != null and page.plate != null, "机箱 / 铭牌接上了")

	# ---- ② BEATS 表合法 ----
	var ops: Array = page.beat_ops()
	var allowed: Array = page.OP
	var unknown: Array = []
	for op in ops:
		if not allowed.has(op):
			unknown.append(op)
	_check(unknown.is_empty(), "BEATS 里的 op 全在白名单里（未知：%s）" % str(unknown))
	_check(page.beats_size() >= 12, "BEATS 至少 12 拍（现在 %d）" % page.beats_size())
	for need in ["say", "roll", "load", "peek", "fire", "aim", "round", "dissolve", "end"]:
		_check(ops.has(need), "BEATS 用到了 op：%s" % need)

	# ---- ③④⑤ 整段跑完 ----
	var finished_count := [0]
	page.finished.connect(func() -> void: finished_count[0] += 1)
	var skipped_count := [0]
	page.skipped.connect(func() -> void: skipped_count[0] += 1)

	var waited := 0
	var lit_while_picking := 0        ## 等玩家选择时"还没打却亮着"的灯最多几颗（必须恒为 0）
	while waited < 6000 and not page.is_done():
		await process_frame
		waited += 1
		if page.is_picking():
			lit_while_picking = maxi(lit_while_picking, int(page.lit_dots()))
		# 替玩家点当前那组按钮的第 0 个（报号点 1、押一条点 ①、打自己、扣扳机…）
		if page.is_picking() and page.choice_count() > 0:
			page.click_choice(0)
	_check(page.is_done(), "整段演出跑完了（等了 %d 帧）" % waited)
	_check(lit_while_picking == 0,
		"等玩家选择时一颗未打的灯都不亮（光不提前暴露：最多亮过 %d 颗）" % lit_while_picking)
	_check(finished_count[0] == 1, "finished 只发一次（%d）" % finished_count[0])
	_check(skipped_count[0] == 0, "没被跳过时不发 skipped")
	# 教程开过炮、换过手、装填过、塌过 —— 至少该响过几声。
	# 只验「响过」不数次数：fast 模式下几次开火会挤在 40ms 内，被 Sfx.MIN_GAP 挡掉一部分。
	_check(Sfx.played_count() > 0, "教学里至少响了 %d 声音效" % Sfx.played_count())
	_check(page.serial_now() == 1, "报号拿到了 #1（%d）" % page.serial_now())
	_check(GameSession.serial == 1, "报号写进了 GameSession.serial（%d）" % GameSession.serial)
	var hp: Array = page.hp_now()
	_check(hp.size() == 2 and int(hp[0]) == 1 and int(hp[1]) == 2,
		"收场血账 = 你 1 / 猫 2（%s）" % str(hp))
	_check(page.turn_now() == 1, "被做局那一发之后，回合已经换给猫（%d）" % page.turn_now())
	_check(str(page.debug_state().get("round", "")) == "第 2 局",
		"局号翻到第 2 局（round_lab 路径接对了：%s）" % str(page.debug_state().get("round", "")))

	# ---- ⑦ 结尾：世界塌掉、只剩字 ----
	var st: Dictionary = page.debug_state()
	_check(page.is_solo(), "结尾走过了 dissolve（_solo = true）")
	_check(page.last_life_flashed(), "只剩一条命的那一下演过（HpLast 闪红）")
	_check(absf(float(st.get("world", 1.0))) <= 0.001,
		"机箱塌干净了（world = %.2f / 期望 0）" % float(st.get("world", 1.0)))
	_check(absf(float(st.get("void", 0.0)) - 1.0) <= 0.001,
		"黑底压到底（void = %.2f / 期望 1）" % float(st.get("void", 0.0)))
	var solo: String = str(st.get("solo", ""))
	var panel: String = str(st.get("say", ""))
	_check(solo.find("小猫咪") >= 0, "最后一句打在黑底上（solo = 「%s」）" % solo)
	# 独白是逐句替换的（和机箱面板一个规矩），所以这里验"面板停在那一枪之前那句"
	_check(panel.find("最后一条") >= 0, "机箱面板停在那一枪之前那句（say = 「%s」）" % panel)
	_check(panel.find("小猫咪") < 0, "机箱面板里没有留下最后那句")
	_check(not GameSession.from_tutorial,
		"go_to_game 关着时不留 from_tutorial 标记（不污染别的入口）")

	# ---- 布局：机箱撑满（1280×720 下留 48/40 的边）----
	await process_frame
	var r_machine := (page.machine as Control).get_global_rect()
	_check(absf(r_machine.size.x - 1184.0) <= 2.0,
		"机箱宽 = 画面 − 2×48（%.1f / 期望 1184）" % r_machine.size.x)
	_check(absf(r_machine.position.x - 48.0) <= 2.0, "机箱左边距 48（%.1f）" % r_machine.position.x)
	_check(Rect2(Vector2.ZERO, Vector2(1280, 720)).encloses(r_machine), "机箱在画面内")

	page.queue_free()
	await process_frame

	# ---- ⑥ skip 互斥 ----
	var page2 = _make_page()
	get_root().add_child(page2)
	await process_frame
	var fin2 := [0]
	var skip2 := [0]
	page2.finished.connect(func() -> void: fin2[0] += 1)
	page2.skipped.connect(func() -> void: skip2[0] += 1)
	# ---- ⑥ 没有 Esc 这条退路：教程不再处理 Esc ----
	# 玩家定的：手滑一下就跳掉整段 2D 教学，比"看不完"更糟；想跳过只能在开始页选「无尽校验」。
	_check(not page2.has_method("_unhandled_input"), "教程不再收 Esc（skip() 只留给自检 / 工具）")
	var esc := InputEventKey.new()
	esc.pressed = true
	esc.keycode = KEY_ESCAPE
	get_root().push_input(esc)
	await process_frame
	_check(not page2.is_done() and skip2[0] == 0 and fin2[0] == 0,
		"Esc 打进来既不跳过也不收尾（skipped=%d / finished=%d）" % [skip2[0], fin2[0]])
	page2.skip()
	await process_frame
	_check(skip2[0] == 1, "skip() → 发 skipped")
	_check(fin2[0] == 0, "skip() 之后不再发 finished")
	_check(current_scene == null, "go_to_game 关着时不切场景")
	page2.queue_free()
	await process_frame

	# ---- ⑦ 收尾目标 ----
	_check(load(GAME_PATH) != null, "收尾目标场景可加载：" + GAME_PATH)

	Settings.reset()
	_finish()
