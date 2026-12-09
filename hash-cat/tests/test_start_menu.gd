extends SceneTree
## 开始页自检：StartMenu.tscn 的三层结构（主页面 / 匹配邀请 / 设置浮层）+ 连接层 + 布局 + 设置读写。
## godot --headless --path . --script res://tests/test_start_menu.gd
## 退出码 0 = 全部通过。
##
## 这里守的是"契约"：节点在不在、@export 引用接没接上、点了有没有干对应的事、布局在不在安全区。
## 外观（颜色 / 字号 / 文案字数 / 药片长什么样）随便改，不该红的不会红。

const GameSession = preload("res://scripts/game_session.gd")
const Settings = preload("res://scripts/settings.gd")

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

func _rect_of(node: Node) -> Rect2:
	return (node as Control).get_global_rect()

func _run() -> void:
	print("== 恶猫轮盘 开始页自检（StartMenu.tscn 三层）==")

	# ---- 启动场景必须是开始页（工程设置被编辑器覆盖过就会红） ----
	## 开始页已换成开场终端页 scenes/menu/TerminalBoot.tscn；
	## 旧 StartMenu.tscn 仍在，本文件其余部分继续自检它（旧流程的正本）。
	var main_scene := str(ProjectSettings.get_setting("application/run/main_scene"))
	_check(main_scene == "res://scenes/menu/TerminalBoot.tscn",
		"run/main_scene 指向开始页（现在是 %s）" % main_scene)

	var packed := load("res://scenes/StartMenu.tscn") as PackedScene
	_check(packed != null, "StartMenu.tscn 可加载")
	if packed == null:
		_finish()
		return

	var menu = packed.instantiate()
	_check(menu.go_to_game, "默认会真的进对局（玩家点一下就该开打）")
	menu.go_to_game = false                    ## 测试里别真切场景 / 别真退出
	menu.persist_settings = false              ## 也别写玩家真实的 user://settings.cfg
	get_root().add_child(menu)
	await process_frame
	await process_frame
	menu.size = Vector2(1280, 720)             ## headless 的根视口不是 1280×720，这里钉死再量
	await process_frame
	await process_frame

	# ---- 结构：节点名是对外契约（外观看你们，名字别随手改） ----
	_check(menu is Control, "根节点是 Control")
	var title: Node = menu.get_node_or_null("Layout/MainPage/Title")
	var start_btn: Node = menu.get_node_or_null("Layout/MainPage/StartButton")
	var set_btn: Node = menu.get_node_or_null("Layout/MainPage/SettingsButton")
	var quit_btn: Node = menu.get_node_or_null("Layout/MainPage/QuitButton")
	var invite: Node = menu.get_node_or_null("Layout/ModePage/InviteCard")
	var pill: Node = menu.get_node_or_null("Layout/ModePage/InviteCard/InviteRow/Pill")
	var hint: Node = menu.get_node_or_null("Layout/ModePage/ModeHint")
	var accept: Node = menu.get_node_or_null("Layout/ModePage/ModeRow/AcceptCard")
	var decline: Node = menu.get_node_or_null("Layout/ModePage/ModeRow/DeclineCard")
	var panel: Node = menu.get_node_or_null("SettingsWindow/Center/Panel")
	_check(title is Label, "主页面标题 Title 在")
	_check(hint is Label, "邀请页说明 ModeHint 在")
	_check(invite is PanelContainer, "邀请卡片 InviteCard 在")
	_check(pill is Control, "药片图形 Pill 在（原版晕车药的位置）")
	_check(panel is PanelContainer, "设置面板 Panel 在")

	_check(start_btn is BaseButton and set_btn is BaseButton and quit_btn is BaseButton,
		"主页面三个按钮都是 BaseButton")
	_check((start_btn as Control).text == "开始游戏", "按钮 1 文案 = 开始游戏")
	_check((set_btn as Control).text == "设置", "按钮 2 文案 = 设置")
	_check((quit_btn as Control).text == "退出", "按钮 3 文案 = 退出")
	_check(accept is BaseButton and not (accept as Control).text.is_empty(), "邀请页「接受」是按钮且有文案")
	_check(decline is BaseButton and not (decline as Control).text.is_empty(), "邀请页「婉拒」是按钮且有文案")
	_check(accept != decline, "接受 / 婉拒 是两个不同的节点")
	_check(start_btn.focus_mode != Control.FOCUS_NONE, "按钮可获焦（键盘 / 手柄能选）")

	# ---- 连接层：Inspector 的引用、主题、对局场景 ----
	_check(menu.main_page != null and menu.mode_page != null and menu.settings_window != null,
		"三层容器引用都接上了")
	_check(menu.start_button == start_btn and menu.settings_button == set_btn
		and menu.quit_button == quit_btn, "三个主页按钮引用指对了")
	_check(menu.accept_button == accept and menu.decline_button == decline, "邀请页两个按钮引用指对了")
	_check(menu.close_settings_button != null and menu.windowed_button != null
		and menu.fullscreen_button != null, "设置浮层的关闭 / 画面按钮引用指对了")
	_check(menu.music_slider != null and menu.sfx_slider != null, "音乐 / 音效滑块引用指对了")
	_check(menu.game_scene != null, "game_scene 已经指向对局场景")
	_check(menu.theme != null, "开始页挂了自己的主题（样式在 theme/start_menu.tres）")

	# ---- 第 1 层：主页面 ----
	_check(menu.main_page.visible and not menu.mode_page.visible and not menu.settings_window.visible,
		"开局只有主页面可见（邀请页与设置浮层都收着）")
	_check(menu.get_child(menu.get_child_count() - 1) == menu.settings_window,
		"设置浮层在节点最后（画在最上面，才盖得住主页）")
	_check((menu.start_button as BaseButton).has_focus(), "开局焦点落在「开始游戏」")

	# ---- 三个按钮自上而下 + 都在安全区内 + 横向居中 ----
	await process_frame
	var r_start := _rect_of(start_btn)
	var r_set := _rect_of(set_btn)
	var r_quit := _rect_of(quit_btn)
	var r_title := _rect_of(title)
	_check(r_title.end.y <= r_start.position.y, "标题在按钮列上方")
	_check(r_start.end.y <= r_set.position.y and r_set.end.y <= r_quit.position.y,
		"三个按钮自上而下不重叠")
	var screen := Rect2(Vector2.ZERO, Vector2(1280, 720))
	_check(screen.encloses(r_title) and screen.encloses(r_start) and screen.encloses(r_quit),
		"标题与三个按钮都在 1280×720 安全区内")
	var center: float = r_start.position.x + r_start.size.x * 0.5
	_check(absf(center - 640.0) <= 4.0, "按钮列水平居中（中心 %.1f / 画面 640.0）" % center)

	# ---- 第 2 层：点「开始游戏」只换页，模式还没定 ----
	var seen: Array = []
	menu.mode_chosen.connect(func(kind: int) -> void: seen.append(kind))
	GameSession.mode = RunRules.Kind.ENDLESS
	(menu.start_button as BaseButton).pressed.emit()
	await process_frame
	_check(not menu.main_page.visible and menu.mode_page.visible, "点「开始游戏」→ 切到匹配邀请")
	_check(GameSession.mode == RunRules.Kind.ENDLESS, "点「开始游戏」不写模式（模式由邀请页决定）")
	_check(seen.is_empty(), "点「开始游戏」不发 mode_chosen")

	# ---- 邀请页：Esc 退回 / 接受 / 婉拒 ----
	menu._unhandled_input(_key(KEY_ESCAPE))
	_check(menu.main_page.visible and not menu.mode_page.visible, "Esc 从邀请页退回主页面")
	(menu.start_button as BaseButton).pressed.emit()
	await process_frame

	(menu.accept_button as BaseButton).pressed.emit()
	_check(GameSession.mode == RunRules.Kind.ENDLESS, "点「接受邀请」→ 记下无尽")
	_check(seen.size() == 1 and int(seen[0]) == RunRules.Kind.ENDLESS, "点「接受邀请」→ 发出 mode_chosen(无尽)")

	(menu.decline_button as BaseButton).pressed.emit()
	_check(GameSession.mode == RunRules.Kind.CLASSIC, "点「婉拒」→ 记下经典")
	_check(seen.size() == 2 and int(seen[1]) == RunRules.Kind.CLASSIC, "点「婉拒」→ 发出 mode_chosen(经典)")
	_check(current_scene == null, "go_to_game 关着时不切场景（测试不污染）")

	# ---- 第 3 层：设置浮层 ----
	menu.show_main_page()
	(menu.settings_button as BaseButton).pressed.emit()
	await process_frame
	_check(menu.settings_window.visible, "点「设置」→ 浮层打开")
	_check(menu.main_page.visible, "浮层是盖在主页上，不是把主页换掉")
	var backdrop := menu.settings_window.get_node_or_null("Backdrop") as ColorRect
	_check(backdrop != null and backdrop.mouse_filter == Control.MOUSE_FILTER_STOP,
		"浮层底下的遮罩吃掉点击（点不到后面的按钮）")

	(menu.close_settings_button as BaseButton).pressed.emit()
	await process_frame
	_check(not menu.settings_window.visible, "点「×」→ 浮层关闭")
	(menu.settings_button as BaseButton).pressed.emit()
	menu._unhandled_input(_key(KEY_ESCAPE))
	_check(not menu.settings_window.visible, "Esc 也能关浮层")

	# ---- 设置项：画面 + 两条音频总线 ----
	(menu.settings_button as BaseButton).pressed.emit()
	(menu.fullscreen_button as BaseButton).pressed.emit()
	_check(Settings.fullscreen, "点「全屏」→ Settings.fullscreen = true")
	_check((menu.fullscreen_button as BaseButton).button_pressed
		and not (menu.windowed_button as BaseButton).button_pressed, "「全屏」那个按钮亮着，「窗口化」灭着")
	(menu.windowed_button as BaseButton).pressed.emit()
	_check(not Settings.fullscreen, "点「窗口化」→ 回到窗口模式")

	# ---- 画面那对按钮必须"永远只有一个亮着"（共用 ButtonGroup） ----
	var win_btn := menu.windowed_button as BaseButton
	var full_btn := menu.fullscreen_button as BaseButton
	_check(win_btn.toggle_mode and full_btn.toggle_mode, "窗口化 / 全屏 都是开关按钮")
	_check(win_btn.button_group != null and win_btn.button_group == full_btn.button_group,
		"窗口化 / 全屏 共用一个 ButtonGroup")
	_check(win_btn.button_group != null and not win_btn.button_group.allow_unpress,
		"ButtonGroup 不允许两个一起灭（总有一个代表当前模式）")
	full_btn.pressed.emit()
	_check(full_btn.button_pressed and not win_btn.button_pressed,
		"点亮「全屏」时「窗口化」自动灭")
	win_btn.pressed.emit()
	_check(win_btn.button_pressed and not full_btn.button_pressed,
		"点亮「窗口化」时「全屏」自动灭")

	# ---- 窗口真的调过（不是只改了个变量就完事） ----
	_check(int(ProjectSettings.get_setting("display/window/size/window_width_override", 0)) == 0
		and int(ProjectSettings.get_setting("display/window/size/window_height_override", 0)) == 0,
		"没再用 window_width_override 把窗口钉死在 1280×720（尺寸交给 Settings.apply_display）")
	_check(Settings.last_mode == Settings.MODE_HEADLESS,
		"headless 下 apply_display() 直接收手（last_mode = headless，不发窗口命令）")
	_check(Settings.display_status_text() == "", "headless 下不显示窗口状态小字")
	_check(menu.display_status is Label, "设置页底部那行窗口状态小字接上了（DisplayStatus）")

	menu.music_slider.value = 40.0
	var music_index := AudioServer.get_bus_index(Settings.BUS_MUSIC)
	var sfx_index := AudioServer.get_bus_index(Settings.BUS_SFX)
	_check(music_index >= 0 and sfx_index >= 0, "Music / SFX 两条总线都在（audio/default_bus_layout.tres）")
	_check(Settings.music == 40, "音乐滑块拉到 40 → Settings.music = 40")
	_check(music_index >= 0 and absf(AudioServer.get_bus_volume_db(music_index) - linear_to_db(0.4)) < 0.05,
		"音乐 40 → Music 总线 %.2f dB" % (AudioServer.get_bus_volume_db(music_index) if music_index >= 0 else 0.0))
	_check(menu.music_value != null and (menu.music_value as Label).text == "40", "滑块右边的数字跟着变成 40")

	menu.sfx_slider.value = 0.0
	_check(Settings.sfx == 0, "音效滑块拉到 0 → Settings.sfx = 0")
	_check(sfx_index >= 0 and AudioServer.is_bus_mute(sfx_index), "音效 0 → SFX 总线静音")
	menu.sfx_slider.value = 100.0
	_check(sfx_index >= 0 and not AudioServer.is_bus_mute(sfx_index), "音效拉回 100 → 解除静音")

	# ---- 设置存取（用临时文件，不碰玩家真实的 settings.cfg） ----
	var tmp := "user://__test_settings.cfg"
	Settings.fullscreen = true
	Settings.music = 35
	Settings.sfx = 5
	Settings.endless_best = 12
	Settings.save_to(tmp)
	Settings.reset()
	Settings.load_from(tmp)
	_check(Settings.fullscreen and Settings.music == 35 and Settings.sfx == 5, "设置能存盘再读回来")
	_check(Settings.endless_best == 12, "无尽最远轮次也能存盘读回来（只涨不落的那一项）")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
	_check(not FileAccess.file_exists(tmp), "临时设置文件已删掉（没污染玩家配置）")

	# ---- 退出：只发信号，go_to_game 关着不真退 ----
	var quits: Array = []
	menu.quit_requested.connect(func() -> void: quits.append(true))
	(menu.quit_button as BaseButton).pressed.emit()
	_check(quits.size() == 1, "点「退出」→ 发出 quit_requested")

	# ---- 换分辨率：Container 布局继续居中 ----
	menu.close_settings()
	menu.show_main_page()
	menu.size = Vector2(1600, 900)
	await process_frame
	await process_frame
	var wide_start := _rect_of(start_btn)
	var wide_center: float = wide_start.position.x + wide_start.size.x * 0.5
	_check(absf(wide_center - 800.0) <= 4.0, "1600×900 下按钮列仍居中（中心 %.1f）" % wide_center)
	_check(Rect2(Vector2.ZERO, Vector2(1600, 900)).encloses(wide_start),
		"1600×900 下按钮仍在画面内")

	# ---- 复原，别把状态带给后面的东西 ----
	Settings.reset()
	Settings.apply()
	GameSession.mode = RunRules.Kind.CLASSIC
	menu.queue_free()
	await process_frame
	_finish()


