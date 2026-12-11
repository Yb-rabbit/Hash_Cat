extends SceneTree
## 开场终端开始页自检（scenes/menu/TerminalBoot.tscn）。
## godot --headless --path . --script res://tests/test_terminal_boot.gd
## 退出码 0 = 全部通过。
##
## 守的是「契约」：主场景指向它、节点在、@export 接上、演出能跑完 / 能跳过、
## 菜单文案与对齐、开始不切场景（go_to_game 关着）、设置**只动音量**、退出只发信号。
## 外观（颜色 / 字号 / 日志文案）随便改，不该红的不会红。

const Settings = preload("res://scripts/settings.gd")
const GameSession = preload("res://scripts/game_session.gd")

const SCENE_PATH := "res://scenes/menu/TerminalBoot.tscn"
const GAME_PATH := "res://scenes/HOUSE3D.tscn"
const TUT_PATH := "res://scenes/TutorialShow.tscn"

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
	Sfx.teardown()          # 菜单会播放音效（滑条 / 打乱 / 淡入）：摘掉 8 个播放器
	# 同 test_tutorial_show：playback 由混音线程按真实时间回收，等引擎帧没用。
	OS.delay_msec(250)
	quit(0 if fails == 0 else 1)

func _key(code: int) -> InputEventKey:
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = code
	return event

## 属性名存在性：用来确认「画面（窗口化 / 全屏）」那一套真的没迁移过来。
func _has_prop(obj: Object, prop: String) -> bool:
	for info in obj.get_property_list():
		if str(info.get("name", "")) == prop:
			return true
	return false

func _run() -> void:
	print("== 开场终端开始页自检（TerminalBoot.tscn）==")

	# ---- 主场景必须指向这个页（工程设置被编辑器覆盖过就会红）----
	var main_scene := str(ProjectSettings.get_setting("application/run/main_scene"))
	_check(main_scene == SCENE_PATH, "run/main_scene 指向开场终端页（现在是 %s）" % main_scene)

	var packed := load(SCENE_PATH) as PackedScene
	_check(packed != null, "TerminalBoot.tscn 可加载")
	if packed == null:
		_finish()
		return

	var menu = packed.instantiate()
	_check(menu is Control, "根节点是 Control")
	_check(menu.theme != null, "挂了自己的主题（theme/terminal_boot.tres）")
	menu.go_to_game = false                    ## 测试里别真切场景 / 别真退出
	menu.persist_settings = false               ## 也别写玩家真实的 user://settings.cfg
	menu.type_speed = 2000.0                    ## 演出参数拧到底：测试不用等几十秒
	menu.line_pause = 0.0
	menu.menu_delay = 0.0
	menu.menu_fade = 0.01
	get_root().add_child(menu)
	await process_frame
	menu.size = Vector2(1280, 720)              ## headless 的根视口不是 1280×720，钉死再量
	await process_frame
	## 基准要在 _ready 之后取：Settings.ensure_loaded() 刚从玩家存档读过画面模式
	var fullscreen_before := Settings.fullscreen

	# ---- 节点：名字是对外契约 ----
	var log_label: Node = menu.get_node_or_null("Center/Window/Body/Log")
	var window: Node = menu.get_node_or_null("Center/Window")
	var menu_col: Node = menu.get_node_or_null("Center/Window/Body/Menu")
	var cursor: Node = menu.get_node_or_null("Center/Window/Body/PromptRow/Cursor")
	var start_btn: Node = menu.get_node_or_null("Center/Window/Body/Menu/StartButton")
	var set_btn: Node = menu.get_node_or_null("Center/Window/Body/Menu/SettingsButton")
	var quit_btn: Node = menu.get_node_or_null("Center/Window/Body/Menu/QuitButton")
	var settings_layer: Node = menu.get_node_or_null("SettingsLayer")
	_check(log_label is RichTextLabel, "日志区 Log 是 RichTextLabel")
	_check(window is PanelContainer, "窗体 Window 是 PanelContainer")
	_check(menu_col is VBoxContainer, "菜单 Menu 是 VBoxContainer（↑↓ 顺序 = 子节点顺序）")
	_check(cursor is Label and (cursor as Label).text == "▌", "光标 Cursor = 「▌」")
	_check(settings_layer is Control and not (settings_layer as Control).visible,
		"设置层开局收着")

	var rich := log_label as RichTextLabel
	_check(rich.bbcode_enabled, "日志开了 BBCode")
	_check(rich.fit_content, "日志 fit_content（高度跟着内容走）")
	_check(not rich.scroll_active, "日志 scroll_active = false")
	_check(rich.mouse_filter == Control.MOUSE_FILTER_IGNORE, "日志 mouse_filter = IGNORE（不挡悬停）")
	_check((window as Control).theme_type_variation == &"TermWindow", "窗体用 TermWindow 主题变体")

	_check(start_btn is BaseButton and set_btn is BaseButton and quit_btn is BaseButton,
		"三行菜单都是 BaseButton")
	_check((start_btn as Control).text == "开始游戏", "菜单 1 = 开始游戏")
	_check((set_btn as Control).text == "设置", "菜单 2 = 设置")
	_check((quit_btn as Control).text == "退出", "菜单 3 = 退出")
	_check(start_btn.focus_mode != Control.FOCUS_NONE, "菜单可获焦（方向键 / 手柄能选）")
	_check((start_btn as Control).theme_type_variation == &"TermButton", "菜单用 TermButton 主题变体")

	# ---- 连接层：@export 都接上了 ----
	_check(menu.log_label == log_label and menu.menu == menu_col and menu.cursor == cursor,
		"日志 / 菜单 / 光标引用指对了")
	_check(menu.start_button == start_btn and menu.settings_button == set_btn
		and menu.quit_button == quit_btn, "三个菜单按钮引用指对了")
	_check(menu.settings_layer == settings_layer and menu.settings_card != null,
		"设置层 / 设置卡引用指对了")
	_check(menu.close_settings_button != null and menu.music_slider != null
		and menu.sfx_slider != null and menu.music_value != null and menu.sfx_value != null,
		"关闭按钮 / 两条滑块 / 两个数字引用指对了")
	_check(menu.game_scene != null, "game_scene 已经指向目标场景")
	_check(menu.game_scene is PackedScene and str((menu.game_scene as PackedScene).resource_path) == GAME_PATH,
		"game_scene = HOUSE3D.tscn")

	# ---- 菜单猫：纯几何剪影，画在窗体角落，**一个输入都不吃** ----
	var cat_node: Node = menu.get_node_or_null("Center/Window/CatWatch")
	_check(cat_node is Control, "窗体里有 CatWatch（菜单猫）")
	_check(cat_node != null and (cat_node as Control).mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"菜单猫 mouse_filter = IGNORE（绝不挡「开始游戏」）")
	_check(menu.cat == cat_node, "菜单猫引用 cat 接上了")
	_check(cat_node != null and not bool(cat_node.call("is_cat_shown")),
		"开场打字时猫收着（不抢戏）")

	# ---- 「画面：窗口化 / 全屏」没有迁移过来 ----
	_check(not _has_prop(menu, "fullscreen_button") and not _has_prop(menu, "windowed_button"),
		"没有 fullscreen / windowed 按钮（画面那一块不迁移）")
	_check(not _has_prop(menu, "display_status"), "没有窗口状态小字（display_status）")
	_check(menu.get_node_or_null("Center/Window/Body/DisplayRow") == null, "设置卡里没有「画面」行")

	# ---- 演出：能跑完，跑完后菜单可点 ----
	var shown := false
	for _i in 900:
		await process_frame
		if menu._menu_shown:
			shown = true
			break
	_check(shown, "开场演出能跑完（菜单淡入）")
	var faded := false
	for _i in 120:
		await process_frame
		if (menu_col as Control).modulate.a >= 0.99:
			faded = true
			break
	_check(faded, "菜单淡入到不透明（a=%.2f）" % (menu_col as Control).modulate.a)
	_check(rich.visible_characters == -1, "日志最终全文可见")
	_check(not (start_btn as BaseButton).disabled, "演出结束后按钮解锁")
	_check(cat_node != null and bool(cat_node.call("is_cat_shown")),
		"菜单淡入后猫才露面（跟菜单同一条时间线）")

	# ---- 跳过：任意键立刻铺满 ----
	menu._prepare_show()
	_check((menu_col as Control).modulate.a == 0.0, "重摆演出：菜单又藏起来了")
	_check(cat_node != null and not bool(cat_node.call("is_cat_shown")),
		"重摆演出：猫也跟着收起来")
	_check((start_btn as BaseButton).disabled, "重摆演出：按钮先锁住（免得跳过那一下顺手点了开始）")
	menu._unhandled_input(_key(KEY_A))
	_check(menu._menu_shown and (menu_col as Control).modulate.a >= 0.99, "演出中按键 → 立刻跳过")
	_check(not (start_btn as BaseButton).disabled, "跳过后按钮立刻可点")
	_check(cat_node != null and bool(cat_node.call("is_cat_shown")), "跳过演出：猫立刻露面")

	# ---- 布局：贴满屏幕 = 1280×720 各留 40px → 窗体 1200×640 ----
	await process_frame
	await process_frame
	var frame_node: Node = menu.get_node_or_null("Center")
	_check(frame_node is MarginContainer, "Center 是 MarginContainer（四周留白，窗体才能吃满）")
	var r_window := (window as Control).get_global_rect()
	_check(absf(r_window.size.x - 1200.0) <= 2.0,
		"窗体宽 = 画面 − 2×40（%.1f / 期望 1200）" % r_window.size.x)
	_check(absf(r_window.size.y - 640.0) <= 2.0,
		"窗体高 = 画面 − 2×40（%.1f / 期望 640）" % r_window.size.y)
	_check(absf(r_window.position.x + r_window.size.x * 0.5 - 640.0) <= 4.0,
		"窗体水平居中（中心 %.1f / 画面 640.0）" % (r_window.position.x + r_window.size.x * 0.5))
	_check(absf(r_window.position.y - 40.0) <= 2.0, "窗体上边留 40px（%.1f）" % r_window.position.y)
	_check(Rect2(Vector2.ZERO, Vector2(1280, 720)).encloses(r_window), "窗体在 1280×720 画面内")
	# 上限真生效：把上限压到 800（< 可用 1200）→ 窗体跟着变窄并继续居中
	menu.max_window_width = 800.0
	menu._fit_frame()
	await process_frame
	await process_frame
	var r_capped := (window as Control).get_global_rect()
	_check(absf(r_capped.size.x - 800.0) <= 2.0,
		"窗口尺寸上限生效（%.1f / 期望 800）" % r_capped.size.x)
	_check(absf(r_capped.position.x + r_capped.size.x * 0.5 - 640.0) <= 4.0,
		"撞上限后仍居中（中心 %.1f）" % (r_capped.position.x + r_capped.size.x * 0.5))
	menu.max_window_width = 1600.0
	menu._fit_frame()
	await process_frame
	await process_frame
	var r_start := (start_btn as Control).get_global_rect()
	var r_set := (set_btn as Control).get_global_rect()
	var r_quit := (quit_btn as Control).get_global_rect()
	_check(r_start.end.y <= r_set.position.y and r_set.end.y <= r_quit.position.y,
		"三行菜单自上而下不重叠")
	_check(absf(r_start.position.x + r_start.size.x * 0.5 - 640.0) <= 4.0, "菜单行跟着窗体居中")
	# 提示行（$ ▌）允许在编辑器里整行藏掉：hidden 时不该占位，露着就必须在菜单下方
	var row := menu.get_node_or_null("Center/Window/Body/PromptRow") as Control
	var hint := menu.get_node_or_null("Center/Window/Body/Hint") as Control
	if row != null and row.visible:
		_check(row.get_global_rect().position.y >= r_quit.end.y,
			"提示行在菜单下方（y=%.1f / 菜单底 %.1f）" % [row.get_global_rect().position.y, r_quit.end.y])
	else:
		_check(hint != null and hint.get_global_rect().position.y >= r_quit.end.y,
			"提示行藏起来后不占位，Hint 紧跟菜单（y=%.1f / 菜单底 %.1f）" % [
				hint.get_global_rect().position.y if hint != null else -1.0, r_quit.end.y])

	# ---- 菜单猫：头跟着看 / 三行三个歪头 / 绝不画出窗体 ----
	var r_cat: Rect2 = cat_node.call("cat_rect")
	_check(r_cat.size.x > 40.0 and r_cat.size.y > 40.0,
		"猫真占了块地方（%.0f×%.0f）" % [r_cat.size.x, r_cat.size.y])
	_check(Rect2(Vector2.ZERO, (window as Control).size).encloses(r_cat),
		"猫画在窗体内（%s / 窗体 %s）" % [r_cat, (window as Control).size])
	var lim := float(cat_node.get("head_follow_deg"))
	var up_deg := float(cat_node.call("head_deg_for_point", r_cat.position + Vector2(20, 30)))
	var dn_deg := float(cat_node.call("head_deg_for_point",
		r_cat.position + Vector2(20, r_cat.size.y - 10)))
	_check(absf(up_deg) <= lim + 0.01 and absf(dn_deg) <= lim + 0.01,
		"头偏角夹在 ±%.0f° 内（上 %.1f / 下 %.1f）" % [lim, up_deg, dn_deg])
	_check(absf(up_deg - dn_deg) > 4.0, "鼠标在上 / 在下头朝不同方向（%.1f / %.1f）" % [up_deg, dn_deg])
	var tilts: Array = []
	for i in 3:
		tilts.append(float(cat_node.call("tilt_for_row", i)))
	_check(tilts[0] != tilts[1] and tilts[1] != tilts[2] and tilts[0] != tilts[2],
		"三行菜单三个歪头角度（%.0f / %.0f / %.0f）" % [tilts[0], tilts[1], tilts[2]])
	cat_node.call("set_hover_row", 0)
	_check(int(cat_node.call("hover_row")) == 0, "鼠标压第 1 行 → 猫知道是第 1 行")
	cat_node.call("set_hover_row", -1)
	_check(absf(float(cat_node.call("tilt_for_row", -1))) < 0.01, "离开菜单 → 不歪头")
	# ---- 菜单猫的玩法：一只猫 + 毛线球（看鼠标 / 扔球 / 追 / 扑 / 舔毛 / 绝不出界） ----
	_check(float((cat_node.get("body_color") as Color).s) > 0.35,
		"猫是彩色的毛色（饱和度 %.2f：别退回深灰剪影）" % float((cat_node.get("body_color") as Color).s))
	var yaw_l := float(cat_node.call("head_yaw_for_point", r_cat.position + Vector2(8, r_cat.size.y * 0.5)))
	var yaw_r := float(cat_node.call("head_yaw_for_point", r_cat.position + Vector2(r_cat.size.x - 8, r_cat.size.y * 0.5)))
	_check(yaw_l < yaw_r - 4.0, "鼠标在左 / 在右 → 头往左 / 往右转（%.1f / %.1f）" % [yaw_l, yaw_r])
	_check(not bool(cat_node.get("balls_enabled")),
		"毛线球默认关着（菜单别搞太杂：点空白处不该掉出球来）")
	_check(int(cat_node.call("ball_count")) == 0, "一开始地上没有球")
	cat_node.set("balls_enabled", true)      # 下面专测球的玩法：先打开开关
	cat_node.set("groom_chance", 0.0)        # 这几段只验「追 → 蹲 → 扑」，别让舔毛吃掉窗口
	cat_node.call("throw_ball", r_cat.position + Vector2(r_cat.size.x * 0.22, r_cat.size.y * 0.82))
	_check(int(cat_node.call("ball_count")) == 1, "点窗体空白处 → 扔出一颗毛线球")
	var ball_p: Vector2 = cat_node.call("ball_pos", 0)
	_check(r_cat.has_point(ball_p), "球落在猫的活动区里（%s）" % ball_p)
	_check(String(cat_node.call("cat_state")) == "chase",
		"球一落地它就追过去（现在 %s）" % cat_node.call("cat_state"))
	var pos_before: Vector2 = cat_node.call("cat_pos")
	for _i in 40:
		cat_node.call("tick", 0.05)
	var pos_now: Vector2 = cat_node.call("cat_pos")
	_check(absf(pos_now.x - pos_before.x) > 30.0,
		"它真的朝球挪了（x %.1f → %.1f，球在 %.1f）" % [pos_before.x, pos_now.x, ball_p.x])
	var in_pounce := false
	for _i in 90:      # 看 4.5 秒：拍完球会先玩 1.2s、回 IDLE 停 0.35s，然后才再扑
		cat_node.call("tick", 0.05)
		if String(cat_node.call("cat_state")) == "pounce":
			in_pounce = true
	_check(in_pounce, "走到球跟前会蹲一下扑上去")
	var pos_after: Vector2 = cat_node.call("cat_pos")
	_check(r_cat.has_point(pos_after), "追 / 扑全程没跑出活动区（%s）" % pos_after)
	for _i in 5:
		cat_node.call("throw_ball", r_cat.get_center())
	_check(int(cat_node.call("ball_count")) == int(cat_node.get("ball_max")),
		"球最多 %d 颗，多的旧的先走" % int(cat_node.get("ball_max")))
	cat_node.set("groom_chance", 1.0)
	cat_node.call("set_state_now", "play")
	for _i in 30:
		cat_node.call("tick", 0.05)
	_check(String(cat_node.call("cat_state")) == "groom",
		"玩完会低头舔毛（现在 %s）" % cat_node.call("cat_state"))
	cat_node.set("groom_chance", 0.35)
	# ---- 收起 / 露面：淡出淡入，不是瞬切 ----
	cat_node.set("fade_out_time", 0.20)   # 演出那条线会把它压成 menu_fade=0.01（为了跑得快），
	cat_node.set("fade_in_time", 0.30)    # 这里按正常时长验「淡得连续」
	cat_node.call("set_cat_visible", false)
	_check(float(cat_node.call("alpha_now")) > 0.9, "刚收起时还没躲掉（淡出是渐变的，不是一帧消失）")
	var mid_out := -1.0
	for _i in 40:
		cat_node.call("tick", 0.02)
		var a_out := float(cat_node.call("alpha_now"))
		if a_out > 0.05 and a_out < 0.95:
			mid_out = a_out
	_check(mid_out > 0.0, "淡出是连续的（抓到中间值 a=%.2f）" % mid_out)
	for _i in 20:
		cat_node.call("tick", 0.02)
	_check(absf(float(cat_node.call("alpha_now"))) < 0.001, "淡出淡到全透明")
	_check(int(cat_node.call("ball_count")) == 0, "淡完之后球才收走（画面里不会「跳」一下没）")
	cat_node.call("set_cat_visible", true)
	_check(float(cat_node.call("alpha_now")) < 0.05, "再露面是重新淡进来（不是一闪就全亮）")
	var mid_in := -1.0
	for _i in 40:
		cat_node.call("tick", 0.02)
		var a_in := float(cat_node.call("alpha_now"))
		if a_in > 0.05 and a_in < 0.95:
			mid_in = a_in
	_check(mid_in > 0.0, "淡入也是连续的（抓到中间值 a=%.2f）" % mid_in)
	# ---- 眨眼：0 → 1 → 0，有「眯下去」的中间态（原来只有睁 / 闭两个值）----
	cat_node.set("_blink_next", 0.0)
	var mid_blink := -1.0
	for _i in 30:
		cat_node.call("tick", 0.01)
		var b_k := float(cat_node.call("blink_now"))
		if b_k > 0.1 and b_k < 0.9:
			mid_blink = b_k
	_check(mid_blink > 0.0, "眨眼有中间态（抓到 %.2f，不是硬睁硬闭）" % mid_blink)

	# ---- 开始：go_to_game 关着时只走流程，不切场景 ----
	# 打字速度放慢：专门抓"点开始游戏时整页从头重放"（只比对最终文本抓不到过程）。
	menu.type_speed = 30.0
	var log_len_before_ask := rich.get_parsed_text().length()
	(start_btn as BaseButton).pressed.emit()
	await process_frame
	_check(current_scene == null, "go_to_game 关着时不切场景（测试不污染）")

	# ---- 校验方式：点「开始游戏」→ **三行按钮原地换文案** ----
	# 玩家原话："直接更新按钮跟它们对应的属性（这样也保持位置风格统一）？视觉上能保持
	# 只有三个按钮在执行运作不是更好吗"。所以这一页永远只有那三行按钮。
	_check(menu._asking_mode, "点「开始游戏」→ 进入校验方式询问")
	_check(menu.get_node_or_null("Center/Window/Body/ModeRow") == null,
		"没有第二排按钮（ModeRow 已删，屏幕上只有三行）")
	_check((menu_col as Control).visible, "询问时三行菜单仍在（不藏起一套再换另一套）")
	_check((start_btn as Control).text == "经典模式", "第 1 行原地变成「经典模式」")
	_check((set_btn as Control).text == "无尽校验", "第 2 行原地变成「无尽校验」")
	_check((quit_btn as Control).text == "返回", "第 3 行原地变成「返回」")
	_check((start_btn as Control).custom_minimum_size == Vector2(0, 44)
		and (set_btn as Control).custom_minimum_size == Vector2(0, 44)
		and (quit_btn as Control).custom_minimum_size == Vector2(0, 44),
		"三行尺寸没变（还是 0×44 通栏）")
	_check((start_btn as Button).alignment == HORIZONTAL_ALIGNMENT_LEFT
		and (start_btn as Control).theme_type_variation == &"TermButton",
		"三行仍左对齐 + TermButton（位置风格统一）")
	# 顶上那套 `mount / OK / READY / WAITING...` 是标题 / 背景：**一律不清屏**
	# （玩家原话："保留上面那些文本不动，变的是下面三个按钮跟对应那条待选"）。
	var typed := false
	var min_vc := 1 << 30
	for _i in 400:
		await process_frame
		if rich.visible_characters >= 0:
			min_vc = mini(min_vc, rich.visible_characters)
		if rich.get_parsed_text().contains("待选"):
			typed = true
			break
	_check(typed, "询问时终端继续输出（`$ ./hash-cat --verify` + `校验方式… 待选`）")
	_check(min_vc >= log_len_before_ask,
		"只打新行，没有从第 0 个字重放（最小可见字数 %d ≥ 询问前 %d）" % [
			min_vc, log_len_before_ask])
	menu.type_speed = 2000.0
	var log_now := rich.get_parsed_text()
	_check(log_now.contains("--verify") and log_now.contains("待选"), "这次的两行都在")
	_check(log_now.contains("mount") and log_now.contains("READY")
		and log_now.contains("WAITING"),
		"顶上那套标题 / 启动日志原样留着（不清屏）")
	# 三行仍自上而下 / 居中 / 通栏（多打两行只会让整块跟着日志往下走一点，风格不变）
	var rr_start := (start_btn as Control).get_global_rect()
	var rr_set := (set_btn as Control).get_global_rect()
	var rr_quit := (quit_btn as Control).get_global_rect()
	_check(rr_start.end.y <= rr_set.position.y and rr_set.end.y <= rr_quit.position.y,
		"询问时三行仍自上而下不重叠")
	_check(absf(rr_start.position.x + rr_start.size.x * 0.5 - 640.0) <= 4.0,
		"询问时三行仍随窗体居中（中心 %.1f）" % (rr_start.position.x + rr_start.size.x * 0.5))
	_check(rr_start.size.x >= r_start.size.x - 1.0,
		"询问时三行仍是通栏宽（%.1f / 询问前 %.1f）" % [rr_start.size.x, r_start.size.x])

	# Esc 不再是一条退路：想退只能点第 3 行「返回」
	menu._unhandled_input(_key(KEY_ESCAPE))
	await process_frame
	_check(menu._asking_mode and (start_btn as Control).text == "经典模式",
		"询问态按 Esc 不打断（还停在「经典模式 / 无尽校验 / 返回」）")

	# 防误触：摊开那一刻的余波（双击 / Enter 连发）不算选择
	menu.ask_grace = 5.0
	menu._ask_at = Time.get_ticks_msec()
	menu._on_menu_row(0)
	_check(menu._asking_mode, "grace 之内点第 1 行不算选择（还停在询问态）")
	menu.ask_grace = 0.0
	menu._ask_at = 0

	var seen_mode: Array = []
	menu.mode_chosen.connect(func(k: int) -> void: seen_mode.append(k))
	GameSession.mode = RunRules.Kind.CLASSIC
	GameSession.mode_picked = false
	var log_before_pick := rich.get_parsed_text()
	(start_btn as BaseButton).pressed.emit()
	for _i in 60:
		await process_frame
	_check(rich.get_parsed_text() == log_before_pick,
		"选完不再追加「已选 …」（「待选」保持原样，选哪个靠按钮高亮说）")
	_check(GameSession.mode == RunRules.Kind.CLASSIC and GameSession.mode_picked,
		"点第 1 行「经典模式」→ 记下经典 + mode_picked")
	_check(seen_mode.size() == 1 and int(seen_mode[0]) == RunRules.Kind.CLASSIC,
		"点第 1 行「经典模式」→ 发 mode_chosen(经典)")
	_check((start_btn as Control).text == "开始游戏" and (quit_btn as Control).text == "退出",
		"选完文案自动复原（回到 开始 / 设置 / 退出）")
	_check(current_scene == null, "go_to_game 关着时选了也不切场景")
	# 再走一遍「无尽」那条路（go_to_game 关着时这一页不锁死，能反复问）
	GameSession.mode_picked = false
	menu.start_game()
	await process_frame
	(set_btn as BaseButton).pressed.emit()
	for _i in 30:
		await process_frame
	_check(GameSession.mode == RunRules.Kind.ENDLESS and GameSession.mode_picked,
		"点第 2 行「无尽校验」→ 记下无尽 + mode_picked")
	_check(seen_mode.size() == 2 and int(seen_mode[1]) == RunRules.Kind.ENDLESS,
		"点第 2 行「无尽校验」→ 发 mode_chosen(无尽)")
	# 无尽不进教程（教程演的是经典三局那套）：终端机错乱一下直接进屋。
	_check(menu.next_scene_path() == GAME_PATH,
		"选无尽 → 跳过教程，直接进屋（%s）" % menu.next_scene_path())
	# 经典**每次都先演 2D 教程**：tutorial_seen 只表示"演过"，不表示"以后不许再演"
	# （玩家机器上它早就是 true，于是"经典模式的 2D 教学"被这道门吞掉了）。
	GameSession.mode = RunRules.Kind.CLASSIC
	Settings.tutorial_seen = true
	_check(menu.next_scene_path() == TUT_PATH,
		"选经典 → 先演 2D 教程（tutorial_seen=true 也照演：%s）" % menu.next_scene_path())
	Settings.tutorial_seen = false
	_check(menu.next_scene_path() == TUT_PATH,
		"选经典 → 先演 2D 教程（没看过也演：%s）" % menu.next_scene_path())
	# 第 3 行「返回」：文案换回主菜单（Esc 已经不是退路了，见上）
	# 反复进出询问**不许**把同样的两行再刷一遍（玩家原话："选开始游戏的时候还是会被重新输出?"）
	var log_before_reask := rich.get_parsed_text()
	menu.start_game()
	await process_frame
	_check(menu._asking_mode, "再点「开始游戏」→ 又进询问态")
	_check(rich.get_parsed_text() == log_before_reask, "再进询问 → 终端不重复输出同样的两行")
	(quit_btn as BaseButton).pressed.emit()
	_check(not menu._asking_mode, "点第 3 行「返回」→ 回到主菜单")
	_check((start_btn as Control).text == "开始游戏" and (set_btn as Control).text == "设置"
		and (quit_btn as Control).text == "退出", "返回后三行文案复原")

	# ---- 设置：只有音量，且不碰窗口 ----
	var music_index := AudioServer.get_bus_index(Settings.BUS_MUSIC)
	var sfx_index := AudioServer.get_bus_index(Settings.BUS_SFX)
	_check(music_index >= 0 and sfx_index >= 0, "Music / SFX 两条总线都在")
	(set_btn as BaseButton).pressed.emit()
	await process_frame
	_check((settings_layer as Control).visible, "点「设置」→ 设置卡打开")
	_check(menu.music_slider.has_focus(), "焦点落在第一条滑块上")

	var size_before := DisplayServer.window_get_size()
	menu.music_slider.value = 40.0
	_check(Settings.music == 40, "音乐滑块 40 → Settings.music = 40")
	_check(music_index >= 0 and absf(AudioServer.get_bus_volume_db(music_index) - linear_to_db(0.4)) < 0.05,
		"音乐 40 → Music 总线 %.2f dB" % (AudioServer.get_bus_volume_db(music_index) if music_index >= 0 else 0.0))
	_check((menu.music_value as Label).text == "40", "滑块右边数字跟着变成 40")

	menu.sfx_slider.value = 0.0
	_check(Settings.sfx == 0, "音效滑块 0 → Settings.sfx = 0")
	_check(sfx_index >= 0 and AudioServer.is_bus_mute(sfx_index), "音效 0 → SFX 总线静音")
	menu.sfx_slider.value = 100.0
	_check(sfx_index >= 0 and not AudioServer.is_bus_mute(sfx_index), "音效拉回 100 → 解除静音")
	# 拖滑条会响刻度声（dial）—— 至少响过一次，说明菜单音效真的接上了
	_check(Sfx.played_count() > 0, "菜单拖滑条响过 %d 声" % Sfx.played_count())

	_check(DisplayServer.window_get_size() == size_before,
		"调音量不改窗口尺寸（本页不调 Settings.apply_display）")
	_check(Settings.fullscreen == fullscreen_before, "画面模式全程没被改过")

	menu._unhandled_input(_key(KEY_ESCAPE))
	_check(not (settings_layer as Control).visible, "Esc 关设置卡")
	_check((set_btn as BaseButton).has_focus(), "关掉后焦点回到「设置」")

	# ---- 退出：只发信号，不真退 ----
	var quits: Array = []
	menu.quit_requested.connect(func() -> void: quits.append(true))
	(menu.quit_button as BaseButton).pressed.emit()
	_check(quits.size() == 1, "点「退出」→ 发出 quit_requested")

	# ---- 复原，别把状态带给后面 ----
	Settings.reset()
	Settings.apply()
	menu.queue_free()
	await process_frame
	await process_frame
	_finish()

