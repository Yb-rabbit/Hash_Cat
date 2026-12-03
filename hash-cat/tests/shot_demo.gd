extends SceneTree
## 2D 演出截图辅助（不属于游戏逻辑）：揭晓 / 弹出 / 装填分堆 / 落位各拍一张。
## 用法：& $env:GODOT_PATH --path . --script res://tests/shot_demo.gd -- --noanim

func _initialize() -> void:
	_run()

func _run() -> void:
	# 开始页三层各拍一张：主页 → 匹配邀请 → 设置浮层。拍完就释放，免得和下面的对局截图叠在一起
	var menu_packed := load("res://scenes/StartMenu.tscn") as PackedScene
	if menu_packed != null:
		var menu = menu_packed.instantiate()
		menu.go_to_game = false
		menu.persist_settings = false        ## 截图不许写玩家的 settings.cfg
		get_root().add_child(menu)
		await process_frame
		await process_frame
		await _shot("shots/2d_start_menu.png")
		menu.start_button.pressed.emit()     ## 第 2 层：无尽匹配邀请（原版晕车药的位置）
		await process_frame
		await process_frame
		await _shot("shots/2d_start_invite.png")
		menu.show_main_page()
		menu.settings_button.pressed.emit()  ## 第 3 层：设置浮层（盖在主页上）
		await process_frame
		await process_frame
		await _shot("shots/2d_start_settings.png")
		menu.queue_free()
		await process_frame

	var packed := load("res://scenes/Main.tscn") as PackedScene
	var g = packed.instantiate()
	get_root().add_child(g)
	await process_frame
	await process_frame
	var ui = g.ui
	ui.anim = true
	ui.hold_sec = 0.0      # 工具自己的图不等 3 秒停留

	# 揭晓：亮满后「停住」的那三秒（拍到停留中间那一下，然后再按掉）
	ui.hold_sec = 3.0
	_probe_reveal(ui, 0, Rules.Suit.EXPIRED)
	await create_timer(0.9).timeout
	await _shot("shots/2d_reveal.png")
	var key := InputEventKey.new()
	key.pressed = true
	ui._input(key)                      # 相当于玩家点了一下：立刻继续
	await create_timer(0.25).timeout
	ui.hold_sec = 0.0

	# 大红叉弹出
	ui.play_eject(0, Rules.Suit.FRESH)
	await create_timer(0.20).timeout
	await _shot("shots/2d_eject.png")
	await create_timer(0.60).timeout

	# 装填：洗牌后圆点落位（分堆那张由 --shotslow 命令拍，见 README）
	g.ui.set_busy(true, "装填中")
	g._refresh()
	ui.play_load(8, 4, 4)
	await create_timer(0.72).timeout
	await _shot("shots/2d_load_drop.png")
	g.ui.set_busy(false)
	g._refresh()

	# 用牌标识全家福：六种记号一起贴（红叉和纸巾用同一个点，所以让红叉贴对面那只，别叠成一团）
	ui.clear_item_marks()
	var family: Array = []
	for pair in [[Rules.TISSUE, Rules.PLAYER], [Rules.GUM, Rules.PLAYER],
			[Rules.GLOVES, Rules.PLAYER], [Rules.HEADPHONES, Rules.PLAYER],
			[Rules.BUTTER, Rules.AI], [Rules.RED_CROSS, Rules.AI]]:
		var mark = ui._spawn_mark(str(pair[0]), int(pair[1]))
		if mark != null:
			mark.modulate.a = 1.0
			mark.scale = Vector2.ONE
			family.append(mark)
	await create_timer(0.2).timeout
	await _shot("shots/2d_marks.png")
	for m in family:
		(m as Node).queue_free()

	# 黄油：飞过去的那一帧 + 贴在对方耳朵上的结果
	ui.clear_item_marks()
	_probe_item(ui, Rules.BUTTER)
	await create_timer(0.20).timeout        # 全程 0.42s，这一帧差不多在弧顶
	await _shot("shots/2d_butter_fly.png")
	await create_timer(0.45).timeout        # 0.65s > 0.42 飞行 + 0.12 落定
	await _shot("shots/2d_butter_stick.png")

	# 黄油化掉：围困被消费的那一刻 —— 抖两下 → 压扁 → 淡出。三张连拍看手感。
	var battle = g.match_flow.battle
	ui.clear_item_marks()
	if battle != null:
		battle.skip_next = [false, false]
		battle.skip_next[Rules.AI] = true   ## 围困还生效，标记才留得住（否则 _sync_butter 秒清）
	await ui.play_item(Rules.BUTTER, Rules.PLAYER)
	await create_timer(0.2).timeout
	await _shot("shots/2d_butter_melt_a.png")      # 糊在耳朵上，还没动
	if battle != null:
		battle.skip_next = [false, false]
	ui.play_butter_melt(Rules.AI)                  ## 不 await：要拍中间那两拍
	await create_timer(0.16).timeout
	await _shot("shots/2d_butter_melt_b.png")      # 抖起来
	await create_timer(0.20).timeout
	await _shot("shots/2d_butter_melt_c.png")      # 压成一片、淡出路
	await create_timer(0.45).timeout

	# 日志面板：只记决策流水，一行一件事。这里铺满 12 行（= LOG_MAX），
	# 顺便验证加高后的面板放得下、不溢出。
	ui.clear_log()
	for line in [
		"第 1 局 · 双方 3 点生命",
		"装填 5 · 新鲜 3 / 过期 2",
		"你用【手套】→ 过期",
		"你 → 猫 · 过期 −1（猫 2/3）",
		"猫用【纸巾】· 下一枪 2",
		"猫 → 你 · 新鲜（空）",
		"你用【黄油】",
		"猫被黄油围住 · 跳过回合",
		"你用【大红叉拒绝】· 弹出过期",
		"猫 → 你 · 过期 −1（你 1/3）",
		"猫用【手套】（你看不见）",
		"你 自射 · 新鲜（空）",
	]:
		ui.push_log(str(line))
	ui.toggle_log()
	await create_timer(0.2).timeout
	await _shot("shots/2d_log.png")

	quit(0)

## 后台跑一次用牌演出（不 await），好在飞行途中截帧。
func _probe_item(ui, id: String) -> void:
	await ui.play_item(id, Rules.PLAYER)

func _shot(path: String) -> void:
	await process_frame
	var img: Image = get_root().get_texture().get_image()
	img.save_png(path)
	print("[shot] " + path)

## 后台跑一次 reveal（不 await），好让它停在「停住」那一拍上被拍到。
func _probe_reveal(ui, index: int, suit: int) -> void:
	await ui.reveal_dot(index, suit)
