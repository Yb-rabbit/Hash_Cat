extends SceneTree
## 开场终端开始页自检（scenes/menu/TerminalBoot.tscn）。
## godot --headless --path . --script res://tests/test_terminal_boot.gd
## 退出码 0 = 全部通过。
##
## 守的是「契约」：主场景指向它、节点在、@export 接上、演出能跑完 / 能跳过、
## 菜单文案与对齐、开始不切场景（go_to_game 关着）、设置**只动音量**、退出只发信号。
## 外观（颜色 / 字号 / 日志文案）随便改，不该红的不会红。

const Settings = preload("res://scripts/settings.gd")

const SCENE_PATH := "res://scenes/menu/TerminalBoot.tscn"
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

	# ---- 跳过：任意键立刻铺满 ----
	menu._prepare_show()
	_check((menu_col as Control).modulate.a == 0.0, "重摆演出：菜单又藏起来了")
	_check((start_btn as BaseButton).disabled, "重摆演出：按钮先锁住（免得跳过那一下顺手点了开始）")
	menu._unhandled_input(_key(KEY_A))
	_check(menu._menu_shown and (menu_col as Control).modulate.a >= 0.99, "演出中按键 → 立刻跳过")
	_check(not (start_btn as BaseButton).disabled, "跳过后按钮立刻可点")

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

	# ---- 开始：go_to_game 关着时只走流程，不切场景 ----
	(start_btn as BaseButton).pressed.emit()
	await process_frame
	_check(current_scene == null, "go_to_game 关着时不切场景（测试不污染）")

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

