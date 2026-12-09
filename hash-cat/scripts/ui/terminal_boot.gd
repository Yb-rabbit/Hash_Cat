extends Control
## 开场终端开始页（独立场景 scenes/menu/TerminalBoot.tscn）。
##
## 分工和旧的 start_menu.gd 一样：**视觉全在 tscn + theme/terminal_boot.tres 里**，
## 这里只负责三件事：
##   1. 逐行打字 → 菜单淡入 → 光标闪烁（时长/速度全是 @export，Inspector 里直接调）
##   2. 「开始 / 设置 / 退出」三条行为（信号全在代码里连，不依赖编辑器手动连线）
##   3. 点「开始游戏」之后追问**校验方式**（经典模式 / 无尽校验 / 返回）：
##      **原地把这三行按钮换文案**（不另开一排），选完「打乱」整页再换场景
##
## 刻意**不迁移**旧界面的「画面：窗口化 / 全屏」那套：它会调 Settings.apply_display()
## 改窗口尺寸 / 位置，本页一次都不调；设置里只剩两条音量（Settings.apply_audio()）。
##
## 模式怎么来的：就在这一页问（以前要等进屋「醒来」那一拍，无尽还被锁着 —— 玩家原话
## 「我没找到入口」）。选完记到 GameSession.mode + mode_picked，屋子进门直接采用，
## 醒来那一拍不再问第二遍。命令行 --mode= 依旧优先（截图 / 冒烟 / 自检用）。
##
## 键位：↑↓ / Tab 切菜单行，Enter / Space 按下（Godot 自带焦点导航，焦点框被主题隐藏）；
##      演出中按任意键或点一下就跳过；Esc 只关设置 —— 询问「校验方式」时 Esc 不做事
##      （没有"取消"这条路，想退就点第 3 行「返回」）。

const Settings = preload("res://scripts/settings.gd")
const GameSession = preload("res://scripts/game_session.gd")

signal boot_finished          ## 演出播完、菜单可点（测试 / 截图据此断言）
signal quit_requested         ## 点了退出：先发信号再真退（go_to_game=false 时不真退）
signal mode_chosen(kind: int) ## 选了校验方式（RunRules.Kind：经典模式 / 无尽校验）

# ---- 接线（Inspector 拖引用；空了会按 FALLBACK_PATHS 兜底找一次）----
@export_group("接线")
@export var log_label: RichTextLabel
@export var menu: Control
@export var cursor: Label
@export var start_button: BaseButton
@export var settings_button: BaseButton
@export var quit_button: BaseButton
@export var settings_layer: Control
@export var settings_card: Control
@export var close_settings_button: BaseButton
@export var music_slider: HSlider
@export var sfx_slider: HSlider
@export var music_value: Label
@export var sfx_value: Label
@export var frame: MarginContainer    ## 「窗体框」= Center：四周留白由 _fit_frame() 算

@export_group("菜单猫")
## 角落那只猫（scenes/menu/CatWatch.tscn）。没接也不会报错：所有调用都过 has_method。
## 它只管看鼠标 / 歪头，一个输入都不吃（CatWatch 自己设了 MOUSE_FILTER_IGNORE）。
@export var cat: Control

# ---- 开场演出：想改节奏只动这几个数 ----
@export_group("演出参数")
@export var type_speed := 30.0        ## 每秒打多少个字（BBCode 标签不算）
@export var line_pause := 0.25        ## 行间停顿（秒）
@export var menu_delay := 0.4         ## 日志播完 → 菜单淡入前再等多久
@export var menu_fade := 0.35         ## 菜单淡入时长
@export var cursor_period := 0.5      ## 「▌」闪烁周期（一个亮灭循环）
@export var skip_on_input := true     ## 演出中按任意键 / 点一下 = 立刻跳过

# ---- 校验方式 + 「打乱」转场 ----
@export_group("校验方式")
## 点「开始游戏」之后要不要先问一句「经典模式 / 无尽校验」。
## 关掉 = 老行为：直接进教程 / 屋子，模式留给屋里的「醒来」那一拍问。
@export var ask_mode := true
## 选完到切场景之间，把整页日志「打乱」成乱码再淡出用多久（秒）；0 = 不打乱，直接切。
@export var scramble_time := 0.5
## 乱码每步刷新间隔（秒）：越小越花，越大越像逐格刷新。
@export var scramble_step := 0.04
## 摊开「校验方式」之后这么久之内不认选择：同一只手双击 / Enter 连发
## 会把「开始游戏」顺手按成「经典模式」。
@export var ask_grace := 0.25

# ---- 窗口尺寸：贴满屏幕 + 最大宽度上限（脚本按画面算，不必手改 tscn）----
@export_group("窗口尺寸")
@export var frame_margin := 40        ## 窗体四周留白（px）；想更贴边就调小
@export var max_window_width := 1600.0  ## 窗体最宽到这里；更宽的屏幕左右留黑、窗体居中

# ---- 目标 ----
@export_group("目标")
@export var game_scene: PackedScene    ## 拖 scenes/HOUSE3D.tscn 进来
@export var tutorial_scene: PackedScene  ## 拖 scenes/TutorialShow.tscn 进来（开场教程）
@export var show_tutorial := true      ## 第一次进屋之前先演教程；看过了就不再演
@export var go_to_game := true         ## 测试 / 截图时关掉，免得真的切场景或退出
@export var persist_settings := true   ## 测试 / 截图时关掉，免得写玩家真实的 settings.cfg

const FALLBACK_SCENE := "res://scenes/HOUSE3D.tscn"
const TUTORIAL_FALLBACK := "res://scenes/TutorialShow.tscn"

## 「校验方式」的三行：**复用主菜单那三个按钮**，只换文案 —— 位置 / 尺寸 / 风格
## 一个字都不动，屏幕上永远只有那三行（玩家原话："直接更新按钮跟它们对应的属性，
## 这样也保持位置风格统一"）。
const MODE_LABELS := ["经典模式", "无尽校验", "返回"]

## Inspector 引用丢了（节点改名 / 手改 .tscn）时按这些约定路径兜底。
const FALLBACK_PATHS := {
	"log_label": "Center/Window/Body/Log",
	"menu": "Center/Window/Body/Menu",
	"cursor": "Center/Window/Body/PromptRow/Cursor",
	"start_button": "Center/Window/Body/Menu/StartButton",
	"settings_button": "Center/Window/Body/Menu/SettingsButton",
	"quit_button": "Center/Window/Body/Menu/QuitButton",
	"settings_layer": "SettingsLayer",
	"settings_card": "SettingsLayer/Center/Card",
	"close_settings_button": "SettingsLayer/Center/Card/Body/TitleBar/CloseButton",
	"music_slider": "SettingsLayer/Center/Card/Body/MusicRow/MusicSlider",
	"sfx_slider": "SettingsLayer/Center/Card/Body/SfxRow/SfxSlider",
	"music_value": "SettingsLayer/Center/Card/Body/MusicRow/MusicValue",
	"sfx_value": "SettingsLayer/Center/Card/Body/SfxRow/SfxValue",
	"frame": "Center",
	"cat": "Center/Window/CatWatch",
}

var _boot_text := ""           ## tscn 里 Log 节点上写的完整文案（含 BBCode）
var _boot_playing := true      ## 还在打字：此时任何输入都只当「跳过」
var _menu_shown := false       ## 菜单已经淡入过（别重复淡入 / 重复发信号）
var _asking_mode := false      ## 正在等玩家选校验方式（三行菜单**原地**变成 经典/无尽/返回）
var _ask_logged := false       ## 「--verify + 待选」这两行已经打进日志了（再进来**不重复打**）
var _menu_labels := PackedStringArray()   ## 三行按钮的本来文案（从 tscn 现状抓一次）
var _ask_at := 0                          ## 摊开询问的时刻（msec），用来挡双击误选
var _leaving := false
var _typing_tween: Tween
var _cursor_tween: Tween

func _ready() -> void:
	_resolve_refs()
	Settings.ensure_loaded()
	Settings.apply_audio()          # 只应用音量；窗口尺寸 / 全屏本页不碰（不调 apply_display）
	# 菜单曲从这一页就起，一路延到开始页 / 设置页。
	# Music 是常驻单例（挂在 root 下，不进 current_scene），换场景不会断；
	# 后面的页面再调一次同名 play 是空操作（见 music.gd 的幂等）。
	Music.play(&"menu")

	_fit_frame()                    # 先把窗体框摆成贴满屏幕：免得第一帧闪一下小窗
	resized.connect(_fit_frame)     # 拖窗口 / 换分辨率时重算

	_refresh_settings()             # 先回写控件再连信号：免得初始化就触发一次存盘
	_connect_signals()
	_prepare_show()
	_start_boot()

## 连信号：全在代码里，编辑器里换节点不用重新拉线。
func _connect_signals() -> void:
	# 三行按钮**各管两件事**：平时是 开始 / 设置 / 退出，摊开「校验方式」之后
	# 原地变成 经典 / 无尽 / 返回（见 _on_menu_row）—— 屏幕上永远只有这三行。
	if start_button != null:
		start_button.pressed.connect(_on_menu_row.bind(0))
	if settings_button != null:
		settings_button.pressed.connect(_on_menu_row.bind(1))
	if quit_button != null:
		quit_button.pressed.connect(_on_menu_row.bind(2))
	if close_settings_button != null:
		close_settings_button.pressed.connect(close_settings)
	if music_slider != null:
		music_slider.value_changed.connect(set_music)
	if sfx_slider != null:
		sfx_slider.value_changed.connect(set_sfx)
	# 菜单猫：鼠标 / 焦点压在第几行，它自己决定歪不歪头（-1 = 没压任何一行）
	var rows: Array = [start_button, settings_button, quit_button]
	for i in rows.size():
		var b: BaseButton = rows[i]
		if b == null:
			continue
		b.mouse_entered.connect(_cat_hover.bind(i))
		b.focus_entered.connect(_cat_hover.bind(i))
		b.mouse_exited.connect(_cat_hover.bind(-1))

func _resolve_refs() -> void:
	for key in FALLBACK_PATHS:
		if get(key) == null:
			set(key, get_node_or_null(FALLBACK_PATHS[key]))


## 菜单猫：露面 / 收起来。没接猫的场景（旧版本 / 只跑逻辑的自检）静默跳过。
## instant = true：忽略淡入时长立刻到位（跳过演出时用：那时菜单已经能点了）。
func _cat_visible(show_it: bool, instant: bool = false) -> void:
	if cat != null and cat.has_method("set_cat_visible"):
		cat.call("set_cat_visible", show_it, instant)


## 菜单猫：鼠标 / 焦点压在第几行（-1 = 没有）。歪头角度由猫自己按 tilt_by_row 定。
func _cat_hover(row: int) -> void:
	if cat != null and cat.has_method("set_hover_row"):
		cat.call("set_hover_row", row)

## 贴满屏幕：算出「窗体框」MarginContainer 的四边留白。
## 上下固定 frame_margin；左右让窗体吃掉整块可用宽度，但最多 max_window_width
## （再宽的屏幕就左右留黑、窗体依旧居中）。画面一变小 / 拖窗口，resized 会再叫一次。
## 用根 Control 自己的 size 算（不用 get_viewport_rect()）：测试把画面钉成 1280×720 时结果可预期。
func _fit_frame() -> void:
	if frame == null:
		return
	var view := size
	if view.x <= 0.0 or view.y <= 0.0:
		return                                  # 还没布局好：等 resized 再来
	var span := minf(view.x - frame_margin * 2.0, max_window_width)
	span = clampf(span, minf(320.0, view.x), view.x)
	var side := int(round((view.x - span) * 0.5))
	var edge := int(round(frame_margin))
	frame.add_theme_constant_override("margin_left", side)
	frame.add_theme_constant_override("margin_right", side)
	frame.add_theme_constant_override("margin_top", edge)
	frame.add_theme_constant_override("margin_bottom", edge)

# ---------------------------------------------------------------- 开场演出

## 场景文件里所有节点都保持「可见 + 文案完整」，方便在编辑器里改；
## 演出的起点在这里摆：菜单 / 光标透明、日志清空、设置层收起、按钮先锁住。
func _prepare_show() -> void:
	if settings_layer != null:
		settings_layer.visible = false
	if menu != null:
		menu.visible = true
		menu.modulate.a = 0.0
	_remember_menu_labels()          # 抓一次「开始游戏 / 设置 / 退出」，以后负责还原
	_set_menu_labels(_menu_labels)
	_asking_mode = false
	_ask_logged = false
	_ask_at = 0
	if cursor != null:
		cursor.modulate.a = 0.0
	if log_label != null:
		_boot_text = log_label.text
		log_label.text = ""
		log_label.visible_characters = 0
	_set_menu_locked(true)
	_boot_playing = true
	_menu_shown = false
	_cat_visible(false)            # 开场打字时猫收着，菜单淡入时才出来（别抢戏）

## 逐行打字。Log 节点上的文案按 "\n" 切行 —— 想加减行、改字、改配色，
## 直接在编辑器里改 Log 的 Text 就行，不用碰这个文件。
func _start_boot() -> void:
	if log_label == null:
		await _wait(maxf(menu_delay, 0.01))
		_reveal_menu()
		return
	var lines := _boot_text.split("\n")
	# 末尾空行（文案以换行结尾）不算一行，别为它白停一个 line_pause
	while lines.size() > 0 and lines[lines.size() - 1].strip_edges().is_empty():
		lines.remove_at(lines.size() - 1)
	for line in lines:
		if not _boot_playing:
			return                       # 被跳过了：后面的行由 _skip_boot 一次铺满
		await _type_line(line)
		if not _boot_playing:
			return
		await _wait(line_pause)
	_reveal_menu()

## 打一行：追加 → 按「已解析文本」的长度补 visible_characters。
## BBCode 标签不占可见字符，所以用 get_parsed_text().length() 而不是 String.length()
##（等价于文档里说的「正则剥标签再统计」，只是 Godot 4 自带了这个接口）。
func _type_line(line: String) -> void:
	if log_label == null:
		return
	# ⚠️ `visible_characters = -1` 表示"全部可见"。这时**绝不能**当成 0：
	# 否则新加一行会让**整页**从第一个字重新打一遍（玩家报的"点开始游戏时那 7 行一起被重放"
	# 就是 `maxi(-1, 0)` 的锅）。所以先记旧长度，起手就把光标放到旧内容的末尾，只打新行。
	var full := log_label.visible_characters < 0
	var shown := log_label.get_parsed_text().length() if full \
		else maxi(log_label.visible_characters, 0)
	# 日志节点上的文案可能不以换行结尾（tscn 里最后一行通常没有）：
	# 先补齐换行，不然新打的这一行会贴到上一行尾巴上（"WAITING...$ ./hash-cat"）。
	if not log_label.text.is_empty() and not log_label.text.ends_with("\n"):
		log_label.text += "\n"
		if full:
			shown += 1
	log_label.text += line + "\n"
	var total := log_label.get_parsed_text().length()
	if total <= shown:
		return
	var dur := maxf(float(total - shown) / maxf(type_speed, 1.0), 0.01)
	if full:
		log_label.visible_characters = shown   # 起手先认下"前面这些已经看过了"
	_typing_tween = create_tween()
	_typing_tween.tween_property(log_label, "visible_characters", total, dur)
	await _typing_tween.finished

## 日志播完：先把全文铺满，等 menu_delay 后把菜单 / 光标淡进来，然后起光标闪烁。
func _reveal_menu(instant := false) -> void:
	if _menu_shown:
		return
	_menu_shown = true
	_boot_playing = false
	if log_label != null:
		log_label.visible_characters = -1
	_set_menu_locked(false)
	if instant:
		if menu != null:
			menu.modulate.a = 1.0
		if cursor != null:
			cursor.modulate.a = 1.0
		_cat_visible(true, true)
		_start_cursor_blink()
		if start_button != null:
			start_button.grab_focus()
		boot_finished.emit()
		return
	await _wait(menu_delay)
	# 猫的淡入跟菜单**同一个时长**：两条线同时起、同时到，不会一个先亮一个后亮
	if cat != null and "fade_in_time" in cat:
		cat.set("fade_in_time", maxf(menu_fade, 0.01))
	_cat_visible(true)             # 跟菜单走同一条时间线：菜单淡入时猫才露面
	var fade := maxf(menu_fade, 0.01)
	var t := create_tween()
	t.set_parallel(true)
	if menu != null:
		t.tween_property(menu, "modulate:a", 1.0, fade)
	if cursor != null:
		t.tween_property(cursor, "modulate:a", 1.0, fade)
	await t.finished
	Sfx.play(&"load", 6.0)          ## 菜单「就绪」那一声；跳过演出（instant）那条路不出声，免得打断干脆感
	_start_cursor_blink()
	if start_button != null:
		start_button.grab_focus()
	boot_finished.emit()

## 跳过演出：全文一次铺满 + 菜单立刻可点（不再等 menu_delay）。
func _skip_boot() -> void:
	if _menu_shown or not _boot_playing:
		return
	if _typing_tween != null and _typing_tween.is_valid():
		_typing_tween.kill()             # 掐掉正在打的字，不然它会用旧长度覆盖全文
	if log_label != null:
		log_label.text = _boot_text
		log_label.visible_characters = -1
	_reveal_menu(true)

## 「▌」闪烁：一个 Tween 循环，亮 ↔ 灭各半个周期。
func _start_cursor_blink() -> void:
	if cursor == null:
		return
	if _cursor_tween != null and _cursor_tween.is_valid():
		_cursor_tween.kill()
	cursor.modulate.a = 1.0
	var half := maxf(cursor_period, 0.1) * 0.5
	_cursor_tween = create_tween().set_loops()
	_cursor_tween.tween_property(cursor, "modulate:a", 0.0, half)
	_cursor_tween.tween_property(cursor, "modulate:a", 1.0, half)

## 演出期间按钮先锁住：此时它们还是全透明，但**点击仍然会被判定**，
## 不锁的话「点一下跳过」会顺手把「开始游戏」按掉。
func _set_menu_locked(locked: bool) -> void:
	for button in [start_button, settings_button, quit_button]:
		if button != null:
			button.disabled = locked

## 用 Tween 代替 SceneTreeTimer：场景被释放时 Tween 会跟着销毁，await 静默中断，
## 不会像 Timer 那样在恢复时报 "instance is gone"（测试里会 queue_free）。
func _wait(seconds: float) -> void:
	await create_tween().tween_interval(maxf(seconds, 0.01)).finished

# ---------------------------------------------------------------- 三个菜单行 / 两副面孔

## 三行按钮按下去：询问态 = 经典 / 无尽 / 返回，平时 = 开始 / 设置 / 退出。
## **同一组按钮换文案**（不是另开一排小按钮）：位置 / 尺寸 / 风格一个字都不动。
func _on_menu_row(row: int) -> void:
	# 菜单行不配音效：按下已经有按钮自己的动画反馈，再加一声「咔」是多余的。
	# （D 档精简：同一时刻只让「正在发生的那件事」出声。）
	# 但「打乱转场 / 拖滑条 / 菜单淡入」这三处屏幕上没有别的反馈 —— 那几处是响的。
	if _asking_mode:
		if row < 2 and Time.get_ticks_msec() - _ask_at < int(ask_grace * 1000.0):
			return                            # 摊开那一下的余波（双击 / Enter 连发）：不算选择
		if row == 0:
			choose_mode(RunRules.Kind.CLASSIC)
		elif row == 1:
			choose_mode(RunRules.Kind.ENDLESS)
		else:
			_cancel_ask()
		return
	if row == 0:
		start_game()
	elif row == 1:
		open_settings()
	else:
		request_quit()


## 「开始游戏」：先问这一场怎么算（经典模式 / 无尽校验），选完才动身。
## ask_mode 关掉 = 老行为：直接进（教程优先，见 _target_scene）。
func start_game() -> void:
	if _leaving or _asking_mode:
		return
	if not ask_mode:
		_leave()
		return
	_ask_mode()


## 把三行按钮的本来文案记下来（之后要还原；编辑器里改 tscn 文案照样生效）。
func _remember_menu_labels() -> void:
	if not _menu_labels.is_empty():
		return
	for button in [start_button, settings_button, quit_button]:
		_menu_labels.append(str(button.get("text")) if button != null else "")


## 换掉 / 换回三行按钮的文案。尺寸、对齐、主题变体一律不碰。
func _set_menu_labels(labels: PackedStringArray) -> void:
	var rows := [start_button, settings_button, quit_button]
	for i in mini(rows.size(), labels.size()):
		var button = rows[i]
		if button != null and str(button.get("text")) != labels[i]:
			button.set("text", labels[i])


## 摊开「校验方式」：三行**原地**换文案 → 顶上原样留着 → 下面多一条「待选」。
## 玩家原话："点开始游戏之后增加终端部分输出，改成两个选项：经典模式；无尽校验" +
## "两个模式跟一个返回，刚好三个按钮"。
##
## ⚠️ 顶上那 7 行（`mount / 载入薄荷数据… OK / READY / WAITING...`）**是标题 / 背景，一律不动**：
## 玩家原话："保留上面那些文本不动，变的是下面三个按钮跟对应那条待选"。清屏是我自作主张，
## 已经改回去 —— 没了那几行，玩家连自己在哪个界面都不知道。
func _ask_mode() -> void:
	_asking_mode = true
	_remember_menu_labels()
	_set_menu_labels(PackedStringArray(MODE_LABELS))
	if menu != null:
		menu.visible = true
		menu.modulate.a = 1.0
	_ask_at = Time.get_ticks_msec()          # 从现在起 ask_grace 之内不认「选择」
	# 这两行**只打一次**：点「返回」再点「开始游戏」不许把同样的东西再刷一遍
	# （玩家原话："选开始游戏的时候还是会被重新输出?"）。
	if not _ask_logged:
		_ask_logged = true
		await _type_line("[color=#3fb950]$[/color] ./hash-cat --verify")
		await _type_line("  [color=#8b949e]校验方式…[/color]        [color=#d29922]待选[/color]")
	if not _asking_mode or not is_inside_tree():
		return
	if start_button != null:
		start_button.grab_focus()


## 「返回」（第 3 行）：文案换回 开始 / 设置 / 退出。
## Esc 在这里**没有退路** —— 想退只能点这一行（玩家原话："很容易就被 ESC 打断进程"）。
func _cancel_ask() -> void:
	if not _asking_mode:
		return
	_asking_mode = false
	_set_menu_labels(_menu_labels)
	if start_button != null:
		start_button.grab_focus()


## 选了校验方式：记账 → 文案换回来 → 直接「打乱」转场离开。
## **不再往日志里追加「已选 …」**：那条「待选」就保持原样，选中的是高亮哪个按钮自己说
## （玩家原话："待选不加其他的，保持现在高亮按钮就好了"）。
## kind 用 RunRules.Kind（0 = 经典模式 / 1 = 无尽校验）。
func choose_mode(kind: int) -> void:
	if _leaving or not _asking_mode:
		return
	_asking_mode = false
	_set_menu_labels(_menu_labels)
	GameSession.mode = kind
	GameSession.mode_picked = true        ## 屋子进门读到就清：醒来那一拍不再问第二遍
	mode_chosen.emit(kind)
	_leave()


## 动身：打乱整页 → 换场景（**除了退出，change_scene 只在这里发生**）。
func _leave() -> void:
	if not go_to_game:
		_set_menu_locked(false)           # 测试 / 截图：不切场景，记账就到此为止，三行还回去
		return
	if _leaving:
		return
	_leaving = true
	var scene := _target_scene()
	if scene == null:
		_leaving = false
		return
	await _scramble_out()
	if not is_inside_tree():
		return
	get_tree().change_scene_to_packed(scene)


## 「打乱」转场：日志上的字逐步被乱码吃掉，整页同时淡出 —— 这头塌成近黑，
## 下一页（教程机箱 / 屋子）从黑里亮起来，接缝两侧都有东西。
## 逐帧重写纯文本（不走 visible_characters）：每步只有一次 text 赋值，开销可忽略。
func _scramble_out() -> void:
	if log_label == null or scramble_time <= 0.0:
		_cat_visible(false)
		return
	# 打乱开始的这一声「系统崩了」。一次就够：逐格响会撞上 Sfx.MIN_GAP（0.04s，
	# 和 scramble_step 的默认值正好相等）—— 那时会变成一半响一半不响，比完全不响更难受。
	Sfx.play(&"ban", 6.0, 0.85)
	var src := log_label.get_parsed_text()
	var glyphs := "▓▒░#$%&/\\|<>_+*~"
	var step := maxf(scramble_step, 0.01)
	var steps := maxi(int(ceil(scramble_time / step)), 1)
	# 整页的淡出交给一条 Tween（引擎逐帧插值）= 真的连续变暗，不再是 "13 级台阶"；
	# 乱码照旧按 scramble_step 重写（那才是省性能的地方），两件事分头跑、同时结束。
	var fade_tween: Tween = null
	if frame != null:
		fade_tween = create_tween()
		fade_tween.tween_property(frame, "modulate:a", 0.0, maxf(float(steps) * step, 0.01))
	# 猫自己先淡出去（比整页快一点：像先溜走，不是跟着页面一起被拖暗）
	_cat_visible(false)
	for i in steps + 1:
		if not is_inside_tree():
			return
		var k := clampf(float(i) / float(steps), 0.0, 1.0)
		# 逐字："这一格已经乱了没有"按 k 概率决定 —— 一开始只花掉几个字，
		# 越到后面越整片乱，最后整页都被吃掉（换行一律保留，版面不跳）。
		var out := ""
		for idx in src.length():
			var ch := src[idx]
			if ch == "\n" or randf() >= k:
				out += ch
			else:
				out += glyphs[randi() % glyphs.length()]
		log_label.visible_characters = -1
		log_label.text = out
		if i < steps:
			await _wait(step)
	if fade_tween != null and fade_tween.is_valid():
		fade_tween.kill()
	if frame != null:
		frame.modulate.a = 0.0
	if log_label != null:
		log_label.text = ""


## 该进哪个场景：**无尽校验不进教程**（教程演的是经典三局那一套），
## 终端机错乱一下直接进屋；经典**每次都先演 2D 教程**。
##
## 注意这里**不看 Settings.tutorial_seen**：那个标记只表示"演过"，不表示"以后不许再演"。
## 经典模式的定义就是"带 2D 教学的三局"（玩家原话："我经典模式的附带 2D 教学呢?"——
## 他机器上 tutorial_seen 早就是 true，被这道门当成"看过了"直接跳过了教程）。
func _target_scene() -> PackedScene:
	if GameSession.mode == RunRules.Kind.ENDLESS:
		return _game_scene()
	if show_tutorial and not _has_arg("--no-tutorial"):
		var tut: PackedScene = tutorial_scene
		if tut == null:
			tut = load(TUTORIAL_FALLBACK) as PackedScene
		if tut != null:
			return tut
		push_warning("[boot] 找不到教程场景，直接进屋：" + TUTORIAL_FALLBACK)
	return _game_scene()


func _game_scene() -> PackedScene:
	var scene: PackedScene = game_scene
	if scene == null:
		scene = load(FALLBACK_SCENE) as PackedScene
	if scene == null:
		push_error("开始页找不到目标场景：" + FALLBACK_SCENE)
	return scene


## 这一下会进哪个场景（测试 / 冒烟用）：返回 res:// 路径，找不到就空串。
func next_scene_path() -> String:
	var scene := _target_scene()
	return scene.resource_path if scene != null else ""


## 命令行参数（和别的工具一个路子）：--no-tutorial 直接进屋。
func _has_arg(name: String) -> bool:
	for a in OS.get_cmdline_args():
		if str(a) == name:
			return true
	for a in OS.get_cmdline_user_args():
		if str(a) == name:
			return true
	return false

func request_quit() -> void:
	quit_requested.emit()
	if not go_to_game:
		return
	get_tree().quit()

func open_settings() -> void:
	_refresh_settings()
	if settings_layer != null:
		settings_layer.visible = true
	# 焦点落在第一条滑块上：方向键 / 手柄进来就能直接调音量
	if music_slider != null:
		music_slider.grab_focus()
	elif close_settings_button != null:
		close_settings_button.grab_focus()

func close_settings() -> void:
	if settings_layer != null:
		settings_layer.visible = false
	if settings_button != null:
		settings_button.grab_focus()

# ---------------------------------------------------------------- 设置：只有音量

func set_music(value: float) -> void:
	Settings.music = clampi(int(roundf(value)), 0, 100)
	_commit()
	Sfx.play(&"dial", 14.0)      ## 拖滑条：嗒嗒的刻度声（同名音 40ms 内自动并掉，不会连成噪音）

func set_sfx(value: float) -> void:
	Settings.sfx = clampi(int(roundf(value)), 0, 100)
	_commit()
	Sfx.play(&"dial", 14.0)      ## 同上；拖到 0 之后这条也听不见了 —— 那正是「现在没声音」的反馈

## 只应用音量并记盘 —— 这里刻意不调 Settings.apply_display()：
## 那一步会改窗口尺寸 / 全屏，本页不做（旧界面的「画面」两块没有迁移过来）。
func _commit() -> void:
	Settings.apply_audio()
	if persist_settings:
		Settings.save_to_disk()
	_refresh_settings()

## 把 Settings 里的值写回两条滑块与右侧数字（不碰任何窗口相关的东西）。
func _refresh_settings() -> void:
	if music_slider != null and not is_equal_approx(music_slider.value, float(Settings.music)):
		music_slider.value = Settings.music
	if sfx_slider != null and not is_equal_approx(sfx_slider.value, float(Settings.sfx)):
		sfx_slider.value = Settings.sfx
	if music_value != null:
		music_value.text = str(Settings.music)
	if sfx_value != null:
		sfx_value.text = str(Settings.sfx)

# ---------------------------------------------------------------- 输入：跳过 / Esc

func _unhandled_input(event: InputEvent) -> void:
	# 演出中：任意键 / 鼠标按下 = 跳过，并把这个事件吃掉（别让它落到按钮上）
	if skip_on_input and _boot_playing and _is_skip_input(event):
		_skip_boot()
		get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo or key.keycode != KEY_ESCAPE:
		return
	if _asking_mode:
		# 询问态没有"取消"这条路：想退只能点第 3 行「返回」。
		# 事件照旧吃掉，免得落到别的节点上 —— 但**绝不打断**（玩家原话："很容易就被 ESC
		# 打断进程"）。
		get_viewport().set_input_as_handled()
		return
	if settings_layer != null and settings_layer.visible:
		close_settings()
	else:
		return
	get_viewport().set_input_as_handled()

func _is_skip_input(event: InputEvent) -> bool:
	if event is InputEventKey:
		var key := event as InputEventKey
		return key.pressed and not key.echo
	if event is InputEventMouseButton:
		return (event as InputEventMouseButton).pressed
	return false


