extends Control
## 开始页（三层：主页面 → 匹配邀请 → 设置浮层）。纯连接层，**不含任何视觉代码**。
## 布局 / 文案 / 配色全在 scenes/StartMenu.tscn 与 theme/start_menu.tres 里，改外观不用碰这个文件。
## 这里只负责：按钮按下 → 切层 / 记模式 / 改设置 / 退出；Esc 退回上一层。
##
## 换节点（比如把 Button 换成 TextureButton）时到 Inspector 把对应引用重指一下即可；
## 引用空了会按约定路径兜底找一次（见 FALLBACK_PATHS），所以节点挪位置也不会立刻炸。
##
## 键位只用 Esc（关设置 / 从邀请页退回主页）。其余靠 Godot 自带焦点导航：
## ↑↓ / Tab 切按钮，Enter / Space 按下 —— 焦点顺序就是容器里的节点顺序，不用写代码。

const GameSession = preload("res://scripts/game_session.gd")
const Settings = preload("res://scripts/settings.gd")

signal mode_chosen(kind: int)
signal quit_requested

# ---- 三层容器 ----
@export var main_page: Control
@export var mode_page: Control
@export var settings_window: Control
# ---- 主页面：三个竖排按钮 ----
@export var start_button: BaseButton
@export var settings_button: BaseButton
@export var quit_button: BaseButton
# ---- 匹配邀请：接受 = 无尽，婉拒 = 经典 ----
@export var accept_button: BaseButton
@export var decline_button: BaseButton
# ---- 设置浮层 ----
@export var close_settings_button: BaseButton
@export var windowed_button: BaseButton
@export var fullscreen_button: BaseButton
@export var music_slider: HSlider
@export var sfx_slider: HSlider
# ---- 对局 ----
@export var game_scene: PackedScene
@export var go_to_game := true          ## 测试 / 截图时关掉，免得真的切场景或退出
@export var persist_settings := true    ## 测试 / 截图时关掉，免得写玩家的 user://settings.cfg

const FALLBACK_SCENE := "res://scenes/Main.tscn"

## Inspector 引用丢了（节点改名 / 手改 .tscn）时按这些约定路径兜底。
const FALLBACK_PATHS := {
	"main_page": "Layout/MainPage",
	"mode_page": "Layout/ModePage",
	"settings_window": "SettingsWindow",
	"start_button": "Layout/MainPage/StartButton",
	"settings_button": "Layout/MainPage/SettingsButton",
	"quit_button": "Layout/MainPage/QuitButton",
	"accept_button": "Layout/ModePage/ModeRow/AcceptCard",
	"decline_button": "Layout/ModePage/ModeRow/DeclineCard",
	"close_settings_button": "SettingsWindow/Center/Panel/Body/TitleBar/CloseButton",
	"windowed_button": "SettingsWindow/Center/Panel/Body/DisplayRow/WindowedButton",
	"fullscreen_button": "SettingsWindow/Center/Panel/Body/DisplayRow/FullscreenButton",
	"music_slider": "SettingsWindow/Center/Panel/Body/MusicRow/MusicSlider",
	"sfx_slider": "SettingsWindow/Center/Panel/Body/SfxRow/SfxSlider",
	"music_value": "SettingsWindow/Center/Panel/Body/MusicRow/MusicValue",
	"sfx_value": "SettingsWindow/Center/Panel/Body/SfxRow/SfxValue",
	"display_status": "SettingsWindow/Center/Panel/Body/DisplayStatus",
}

var music_value: Label                    ## 只回显数字，纯状态显示，不是视觉逻辑
var sfx_value: Label
var display_status: Label                 ## 「当前：窗口 1280×720」那行小字（也是窗口问题的唯一线索）
var _leaving := false

func _ready() -> void:
	_resolve_refs()
	Settings.ensure_loaded()
	Settings.apply()
	# 从开场终端进来时这首已经在放了（幂等 → 空操作，不会从头切）；
	# 直接跑 StartMenu.tscn 调试时靠这一行起。
	Music.play(&"menu")

	if start_button != null:
		start_button.pressed.connect(show_mode_page)
	if settings_button != null:
		settings_button.pressed.connect(open_settings)
	if quit_button != null:
		quit_button.pressed.connect(request_quit)
	if accept_button != null:
		accept_button.pressed.connect(choose.bind(RunRules.Kind.ENDLESS))
	if decline_button != null:
		decline_button.pressed.connect(choose.bind(RunRules.Kind.CLASSIC))
	if close_settings_button != null:
		close_settings_button.pressed.connect(close_settings)
	if windowed_button != null:
		windowed_button.pressed.connect(set_fullscreen.bind(false))
	if fullscreen_button != null:
		fullscreen_button.pressed.connect(set_fullscreen.bind(true))
	if music_slider != null:
		music_slider.value_changed.connect(set_music)
	if sfx_slider != null:
		sfx_slider.value_changed.connect(set_sfx)

	show_main_page()
	_refresh_settings()
	# 窗口真的变大 / 变小了，底部那行状态跟着改 —— 全屏到底有没有生效，一眼能看出来
	var window := get_window()
	if window != null and not window.size_changed.is_connected(_refresh_display_status):
		window.size_changed.connect(_refresh_display_status)

func _resolve_refs() -> void:
	for key in FALLBACK_PATHS:
		if get(key) == null:
			set(key, get_node_or_null(FALLBACK_PATHS[key]))

# ---------------------------------------------------------------- 三层之间切换

func show_main_page() -> void:
	_set_page(main_page)
	if start_button != null:
		start_button.grab_focus()

## 点「开始游戏」：只换页，模式还没定 —— 玩家要在邀请页选接受 / 婉拒才算数。
func show_mode_page() -> void:
	_set_page(mode_page)
	if accept_button != null:
		accept_button.grab_focus()

func open_settings() -> void:
	_refresh_settings()
	if settings_window != null:
		settings_window.visible = true
		# 焦点落在**当前模式**那个按钮上：画面这块只有「选中的」该亮，
		# 焦点框落在另一个上会让人以为两个都开着。
		var current := fullscreen_button if Settings.fullscreen else windowed_button
		if current != null:
			current.grab_focus()

func close_settings() -> void:
	if settings_window != null:
		settings_window.visible = false
	if settings_button != null:
		settings_button.grab_focus()

func _set_page(page: Control) -> void:
	if main_page != null:
		main_page.visible = main_page == page
	if mode_page != null:
		mode_page.visible = mode_page == page

# ---------------------------------------------------------------- 模式与退出

## 邀请有结果了：记账 → 发信号 → 进对局。kind 用 RunRules.Kind。
func choose(kind: int) -> void:
	if _leaving:
		return
	GameSession.mode = kind
	mode_chosen.emit(kind)
	if not go_to_game:
		return
	var scene: PackedScene = game_scene
	if scene == null:
		scene = load(FALLBACK_SCENE) as PackedScene
	if scene == null:
		push_error("开始页找不到对局场景：" + FALLBACK_SCENE)
		return
	_leaving = true
	get_tree().change_scene_to_packed(scene)

func request_quit() -> void:
	quit_requested.emit()
	if not go_to_game:
		return
	get_tree().quit()

# ---------------------------------------------------------------- 设置

func set_fullscreen(on: bool) -> void:
	Settings.fullscreen = on
	_commit()

func set_music(value: float) -> void:
	Settings.music = clampi(int(roundf(value)), 0, 100)
	_commit()

func set_sfx(value: float) -> void:
	Settings.sfx = clampi(int(roundf(value)), 0, 100)
	_commit()

## 改一项就立刻生效并记盘（不搞「确定 / 取消」）。
func _commit() -> void:
	Settings.apply()
	if persist_settings:
		Settings.save_to_disk()
	_refresh_settings()

## 把 Settings 里的值写回控件（滑块位置、右侧数字、哪个画面按钮是点亮的）。
func _refresh_settings() -> void:
	if music_slider != null and not is_equal_approx(music_slider.value, float(Settings.music)):
		music_slider.value = Settings.music
	if sfx_slider != null and not is_equal_approx(sfx_slider.value, float(Settings.sfx)):
		sfx_slider.value = Settings.sfx
	if music_value != null:
		music_value.text = str(Settings.music)
	if sfx_value != null:
		sfx_value.text = str(Settings.sfx)
	if windowed_button != null:
		windowed_button.button_pressed = not Settings.fullscreen
	if fullscreen_button != null:
		fullscreen_button.button_pressed = Settings.fullscreen
	_refresh_display_status()

## 设置页底部那行小字：现在是窗口还是全屏、多大；编辑器内嵌时直接说明白。
func _refresh_display_status() -> void:
	if display_status == null:
		return
	display_status.text = Settings.display_status_text()
	display_status.visible = not display_status.text.is_empty()

# ---------------------------------------------------------------- 输入：只有 Esc

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo or key.keycode != KEY_ESCAPE:
		return
	if settings_window != null and settings_window.visible:
		close_settings()
	elif mode_page != null and mode_page.visible:
		show_main_page()
	else:
		return
	get_viewport().set_input_as_handled()

