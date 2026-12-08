extends Control
## 开场终端开始页（独立场景 scenes/menu/TerminalBoot.tscn）。
##
## 分工和旧的 start_menu.gd 一样：**视觉全在 tscn + theme/terminal_boot.tres 里**，
## 这里只负责两件事：
##   1. 逐行打字 → 菜单淡入 → 光标闪烁（时长/速度全是 @export，Inspector 里直接调）
##   2. 「开始 / 设置 / 退出」三条行为（信号全在代码里连，不依赖编辑器手动连线）
##
## 刻意**不迁移**旧界面的「画面：窗口化 / 全屏」那套：它会调 Settings.apply_display()
## 改窗口尺寸 / 位置，本页一次都不调；设置里只剩两条音量（Settings.apply_audio()）。
##
## 模式怎么来的：3D 场景自己用 MatchFlow.new(rng, null)（= 经典），模式在屋里的
## 「免责书终端」house_contract.gd 里选，所以这里不写 GameSession.mode。
##
## 键位：↑↓ / Tab 切菜单行，Enter / Space 按下（Godot 自带焦点导航，焦点框被主题隐藏）；
##      演出中按任意键或点一下就跳过；Esc 关设置。

const Settings = preload("res://scripts/settings.gd")

signal boot_finished          ## 演出播完、菜单可点（测试 / 截图据此断言）
signal quit_requested         ## 点了退出：先发信号再真退（go_to_game=false 时不真退）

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

# ---- 开场演出：想改节奏只动这几个数 ----
@export_group("演出参数")
@export var type_speed := 30.0        ## 每秒打多少个字（BBCode 标签不算）
@export var line_pause := 0.25        ## 行间停顿（秒）
@export var menu_delay := 0.4         ## 日志播完 → 菜单淡入前再等多久
@export var menu_fade := 0.35         ## 菜单淡入时长
@export var cursor_period := 0.5      ## 「▌」闪烁周期（一个亮灭循环）
@export var skip_on_input := true     ## 演出中按任意键 / 点一下 = 立刻跳过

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
}

var _boot_text := ""           ## tscn 里 Log 节点上写的完整文案（含 BBCode）
var _boot_playing := true      ## 还在打字：此时任何输入都只当「跳过」
var _menu_shown := false       ## 菜单已经淡入过（别重复淡入 / 重复发信号）
var _leaving := false
var _typing_tween: Tween
var _cursor_tween: Tween

func _ready() -> void:
	_resolve_refs()
	Settings.ensure_loaded()
	Settings.apply_audio()          # 只应用音量；窗口尺寸 / 全屏本页不碰（不调 apply_display）

	_fit_frame()                    # 先把窗体框摆成贴满屏幕：免得第一帧闪一下小窗
	resized.connect(_fit_frame)     # 拖窗口 / 换分辨率时重算

	_refresh_settings()             # 先回写控件再连信号：免得初始化就触发一次存盘
	_connect_signals()
	_prepare_show()
	_start_boot()

## 连信号：全在代码里，编辑器里换节点不用重新拉线。
func _connect_signals() -> void:
	if start_button != null:
		start_button.pressed.connect(start_game)
	if settings_button != null:
		settings_button.pressed.connect(open_settings)
	if quit_button != null:
		quit_button.pressed.connect(request_quit)
	if close_settings_button != null:
		close_settings_button.pressed.connect(close_settings)
	if music_slider != null:
		music_slider.value_changed.connect(set_music)
	if sfx_slider != null:
		sfx_slider.value_changed.connect(set_sfx)

func _resolve_refs() -> void:
	for key in FALLBACK_PATHS:
		if get(key) == null:
			set(key, get_node_or_null(FALLBACK_PATHS[key]))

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
		menu.modulate.a = 0.0
	if cursor != null:
		cursor.modulate.a = 0.0
	if log_label != null:
		_boot_text = log_label.text
		log_label.text = ""
		log_label.visible_characters = 0
	_set_menu_locked(true)
	_boot_playing = true
	_menu_shown = false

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
	log_label.text += line + "\n"
	var total := log_label.get_parsed_text().length()
	var from := maxi(log_label.visible_characters, 0)
	if total <= from:
		return
	var dur := maxf(float(total - from) / maxf(type_speed, 1.0), 0.01)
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
		_start_cursor_blink()
		if start_button != null:
			start_button.grab_focus()
		boot_finished.emit()
		return
	await _wait(menu_delay)
	var fade := maxf(menu_fade, 0.01)
	var t := create_tween()
	t.set_parallel(true)
	if menu != null:
		t.tween_property(menu, "modulate:a", 1.0, fade)
	if cursor != null:
		t.tween_property(cursor, "modulate:a", 1.0, fade)
	await t.finished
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

# ---------------------------------------------------------------- 三个菜单行的行为

## 「开始游戏」：第一次先走开场教程（看过了 / --no-tutorial 就直接进屋）。
## 注意：模式（经典 / 无尽）不在这里定 —— 进屋落座后"醒来"那一刻才选。
func start_game() -> void:
	if _leaving:
		return
	if not go_to_game:
		return                            # 测试 / 截图：只走到这里
	var scene := _target_scene()
	if scene == null:
		return
	_leaving = true
	get_tree().change_scene_to_packed(scene)


## 该进哪个场景：教程（第一次）还是游戏。
func _target_scene() -> PackedScene:
	if show_tutorial and not Settings.tutorial_seen and not _has_arg("--no-tutorial"):
		var tut: PackedScene = tutorial_scene
		if tut == null:
			tut = load(TUTORIAL_FALLBACK) as PackedScene
		if tut != null:
			return tut
		push_warning("[boot] 找不到教程场景，直接进屋：" + TUTORIAL_FALLBACK)
	var scene: PackedScene = game_scene
	if scene == null:
		scene = load(FALLBACK_SCENE) as PackedScene
	if scene == null:
		push_error("开始页找不到目标场景：" + FALLBACK_SCENE)
	return scene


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

func set_sfx(value: float) -> void:
	Settings.sfx = clampi(int(roundf(value)), 0, 100)
	_commit()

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


