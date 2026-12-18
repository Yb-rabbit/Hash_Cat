extends RefCounted
## 玩家设置：画面模式 + 两条音频总线的音量（音乐 / 音效）。
## 存在 user://settings.cfg，下次启动沿用；删掉这个文件即恢复默认。
##
## 用法（和 GameSession 一样走 preload，不写 class_name —— 那要靠编辑器的全局类缓存，
## headless / 新克隆上可能还没生成）：
##     const Settings = preload("res://scripts/settings.gd")
##     Settings.ensure_loaded()
##     Settings.music = 60
##     Settings.apply()
##
## 只放"值 + 存取 + 生效"三件事，界面在 scenes/StartMenu.tscn 的设置浮层里。

const PATH := "user://settings.cfg"

## 默认值：想改出厂设置就改这里（也是"恢复默认"的目标）。
const DEFAULT_FULLSCREEN := false
const DEFAULT_MUSIC := 80
const DEFAULT_SFX := 80
## 进度（[progress] 段）：教程看过了吗 / 经典三局通关了吗。
const DEFAULT_TUTORIAL_SEEN := false
const DEFAULT_CLASSIC_CLEARED := false
## 无尽「最远撑到第几轮」（收手 / 被打空时写一次，只涨不落）。
const DEFAULT_ENDLESS_BEST := 0

const BUS_MUSIC := "Music"
const BUS_SFX := "SFX"

## 回到窗口模式时的尺寸（也是首次启动的尺寸）。
const WINDOW_SIZE := Vector2i(1280, 720)

## apply_display() 落到哪一步了 —— 设置页底部那行小字就念这个，排查窗口问题时也只看它。
const MODE_HEADLESS := "headless"      ## 没有窗口（--headless / 纯测试）
const MODE_EMBEDDED := "embedded"      ## 编辑器把游戏嵌在自己面板里，切不动
const MODE_WINDOWED := "windowed"
const MODE_FULLSCREEN := "fullscreen"  ## 引擎接受了全屏
const MODE_BORDERLESS := "borderless"  ## 兜底：无边框铺满（引擎不收全屏时）

static var last_mode: String = ""

static var fullscreen: bool = DEFAULT_FULLSCREEN
static var music: int = DEFAULT_MUSIC      ## 0~100，0 = 静音
static var sfx: int = DEFAULT_SFX          ## 0~100，0 = 静音

## 进度：只在"这一份存档"里有意义，和画面/音量分开一段存（[progress]）。
static var tutorial_seen: bool = DEFAULT_TUTORIAL_SEEN
static var classic_cleared: bool = DEFAULT_CLASSIC_CLEARED
static var endless_best: int = DEFAULT_ENDLESS_BEST

static var _loaded := false

## 只读一次盘；开始页每次进来调都不会重复读。
static func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	load_from(PATH)

## 读不到（第一次跑）就保留默认值，不报错。
static func load_from(path: String = PATH) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
	fullscreen = bool(cfg.get_value("display", "fullscreen", DEFAULT_FULLSCREEN))
	music = clampi(int(cfg.get_value("audio", "music", DEFAULT_MUSIC)), 0, 100)
	sfx = clampi(int(cfg.get_value("audio", "sfx", DEFAULT_SFX)), 0, 100)
	tutorial_seen = bool(cfg.get_value("progress", "tutorial_seen", DEFAULT_TUTORIAL_SEEN))
	classic_cleared = bool(cfg.get_value("progress", "classic_cleared", DEFAULT_CLASSIC_CLEARED))
	endless_best = maxi(0, int(cfg.get_value("progress", "endless_best", DEFAULT_ENDLESS_BEST)))

## ⚠️ 这里必须把**所有**段都写回去：ConfigFile 是新建的，少写一段就等于把那段抹掉
##（曾经差点出现"改一次音量就把通关进度清了"）。
static func save_to(path: String = PATH) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("display", "fullscreen", fullscreen)
	cfg.set_value("audio", "music", music)
	cfg.set_value("audio", "sfx", sfx)
	cfg.set_value("progress", "tutorial_seen", tutorial_seen)
	cfg.set_value("progress", "classic_cleared", classic_cleared)
	cfg.set_value("progress", "endless_best", endless_best)
	cfg.save(path)

## 记到 user://settings.cfg（设置页改一项就存一次，不搞"确定 / 取消"）。
static func save_to_disk() -> void:
	save_to(PATH)

## 让设置真正生效：窗口模式 + 两条总线的音量。
static func apply() -> void:
	apply_display()
	apply_audio()

## 只动窗口，不碰音量。
##
## 为什么不能喊一句 window_set_mode 就完事：
##  1. 编辑器把游戏嵌在自己面板里时，引擎会把非窗口模式**直接丢掉**（日志里那句
##     "Embedded window only supports Windowed mode."），不报错、也不生效；
##  2. 某些显卡 / 驱动组合下全屏同样会静默失败；
##  3. 从全屏回窗口时不显式给尺寸，窗口会赖在左上角，看着就像"按了没反应"。
## 所以每步都读回来确认，失败就降级成"无边框铺满"，结果记在 last_mode 里给界面念。
static func apply_display() -> void:
	if DisplayServer.get_name() == "headless":
		last_mode = MODE_HEADLESS
		return
	if Engine.is_embedded_in_editor():
		last_mode = MODE_EMBEDDED
		return
	if fullscreen:
		_enter_fullscreen()
	else:
		_enter_windowed()
	print("[画面] 想要 %s → 实际 %s（%s）" % [
		"全屏" if fullscreen else "窗口", last_mode, _size_text()])

static func apply_audio() -> void:
	_apply_bus(BUS_MUSIC, music)
	_apply_bus(BUS_SFX, sfx)

static func _enter_fullscreen() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	var mode := DisplayServer.window_get_mode()
	if mode == DisplayServer.WINDOW_MODE_FULLSCREEN \
			or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
		last_mode = MODE_FULLSCREEN
		return
	# 引擎不收全屏：无边框 + 铺满整块屏幕。观感一样，但一定生效。
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
	var screen := DisplayServer.window_get_current_screen()
	DisplayServer.window_set_position(DisplayServer.screen_get_position(screen))
	DisplayServer.window_set_size(DisplayServer.screen_get_size(screen))
	last_mode = MODE_BORDERLESS

static func _enter_windowed() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
	var usable := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	var want := _window_size_for(usable.size)
	DisplayServer.window_set_size(want)
	# 居中：用 Vector2 浮点算再落回 Vector2i，免得整数除法丢掉小数（差半像素看不出来）。
	var offset := Vector2(usable.size - want) / 2.0
	DisplayServer.window_set_position(usable.position + Vector2i(offset))
	last_mode = MODE_WINDOWED

## 想要 1280×720，但小屏（1366×768、任务栏占地方）上不能超出可用区。
static func _window_size_for(available: Vector2i) -> Vector2i:
	var want := WINDOW_SIZE
	if available.x > 0:
		want.x = mini(want.x, available.x)
	if available.y > 0:
		want.y = mini(want.y, available.y)
	return want

static func _size_text() -> String:
	var size := DisplayServer.window_get_size()
	return "%d×%d" % [size.x, size.y]

## 设置页底部那行小字：一句话说清"现在到底是什么状态"。
## 内嵌在编辑器里时直接说明白，免得下次又对着日志猜。
static func display_status_text() -> String:
	if last_mode == MODE_EMBEDDED:
		return "编辑器内嵌窗口切不了画面模式：请独立运行（命令行 / 导出）后再设"
	if DisplayServer.get_name() == "headless" or last_mode == MODE_HEADLESS:
		return ""
	var what := "全屏" if fullscreen else "窗口"
	if last_mode == MODE_BORDERLESS:
		what = "全屏（无边框）"
	return "当前：%s %s" % [what, _size_text()]

static func reset() -> void:
	fullscreen = DEFAULT_FULLSCREEN
	music = DEFAULT_MUSIC
	sfx = DEFAULT_SFX
	tutorial_seen = DEFAULT_TUTORIAL_SEEN
	classic_cleared = DEFAULT_CLASSIC_CLEARED
	endless_best = DEFAULT_ENDLESS_BEST

## 通关经典三局：记下来（无尽模式要它才解锁）。
static func mark_classic_cleared() -> void:
	classic_cleared = true
	save_to_disk()

## 无尽收手 / 被打空：记下这一场撑到第几轮（只涨不落，读档也不回退）。
static func mark_endless_best(rounds: int) -> void:
	if rounds <= endless_best:
		return
	endless_best = rounds
	save_to_disk()

## 教程看过了：下次直接进屋。
static func mark_tutorial_seen() -> void:
	tutorial_seen = true
	save_to_disk()

## 0 = 静音，1~100 映射到 dB。总线被改名 / 删了就安静跳过，不要炸。
static func _apply_bus(bus_name: String, value: int) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index < 0:
		return
	AudioServer.set_bus_mute(index, value <= 0)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(float(value) / 100.0, 0.0001)))
