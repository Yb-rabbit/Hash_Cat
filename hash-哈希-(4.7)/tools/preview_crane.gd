extends SceneTree

## 结算抬升**排练台**：只演「终局那 10 秒运镜」，不真打一场。
##
## 和另外两个工具的分工：
##   `tests/stage_lab.gd -- --stage=crane`  = 自检（断言「起没起抬 / 幂等 / 落到哪台机位」）
##   `tools/_shot_over_fake.gd -- --crane`  = 抓一张「抬完之后」的静帧
##   **本文件**                            = 人看：重播、慢放、暂停、切时长、幕落下来还剩多少
##
## 用法（**不要加 `--headless`**：假渲染是黑图，而且 headless 下 anim 会被关掉 → 镜头硬切）：
##   godot --path . --script res://tools/preview_crane.gd
##   godot --path . --script res://tools/preview_crane.gd -- --time=3
##   godot --path . --script res://tools/preview_crane.gd -- --overlay --lose
##   godot --headless --path . --script res://tools/preview_crane.gd -- --once   ## 冒烟：打印完就退
##
## 窗口里的键：
##   R       重播（归位 → 抬升 → 结尾那句台词，走的是实机同一个入口 `_rise_to_overview`）
##   空格    暂停 / 继续（`Engine.time_scale`，运镜和 HUD 打字一起停）
##   1 / 2 / 3   抬升时长 3 / 5 / 10 秒（下一遍 R 生效）
##   H       摆 / 收结算幕（通关形态：没有「再来一场」，底下是那句小字）
##   M       幕的形态循环：通关 ↔ 判负
##   L       只说一遍结尾台词（不抬镜头 —— 单独核对台词位置 / 字号）
##   P       打印状态（在哪台机位 / 呼吸倍数 / 抬升旗 / 幕 / 台词）
##   Esc     退出
##
## 为什么不复用 `_shot_over_fake.gd`：那个是「抓图」，拍完就 `quit()`；这里要停在窗口里
## 等人按键，两套生命周期混在一个文件里只会互相绊脚。
##
## ⚠️ 这个工具**冒充「开始页已经选过经典」**（`GameSession.mode_picked`）：不然窗口里
## `house_game._wake_up()` 会先弹「经典 · 三局 / 无尽 · 不限局」那张卡挡在桌上
## （headless 里 `_skip_wake()` 会自动跳过，所以 headless 冒烟看不出来）。

## 起始抬升时长（秒）；`--time=` 可改，3/5/10 键也在运行时改。
## 跨场景状态（`scripts/game_session.gd` 故意没有 `class_name`，用 preload 拿）：
## 这里要用它冒充「开始页已经选过经典」，不然窗口里会弹「经典 / 无尽」那张卡。
const GameSession = preload("res://scripts/game_session.gd")

## 起始抬升时长（秒）；`--time=` 可改，3/5/10 键也在运行时改。
var _time := 10.0
## 演一遍就退（冒烟 / headless 用：headless 永远等不到键盘，不能进按键循环）。
var _once := false
## headless / `--fast`：动画全关（镜头 0 过渡），只为验接线，不为看画面。
var _fast := false
## 一进来就把结算幕摆上（看「幕落下来之后全景还剩多少」）。
var _want_overlay := false
## 幕的形态：false = 通关（无「再来一场」+ 小字），true = 判负（有「再来一场」）。
var _lose := false
## `--keys=r,h,p`：自动把这几下按一遍再退（冒烟用 —— 省得一双手去按）。
var _seq: Array[StringName] = []

var _root: Node = null
var _pres = null
var _hud = null
var _rig = null
var _dir = null
var _game = null

var _paused := false

## 键 → 动作。用字典而不是一长串 `if`：每帧都要把**所有**键读一遍（边沿检测），
## 写成 elif 链的话只有第一个键会被读到。
const KEYS := {
	KEY_R: &"replay",
	KEY_SPACE: &"pause",
	KEY_1: &"t3",
	KEY_2: &"t5",
	KEY_3: &"t10",
	KEY_H: &"overlay",
	KEY_M: &"form",
	KEY_L: &"line",
	KEY_P: &"state",
	KEY_ESCAPE: &"quit",
}

## `--keys=` 的名字 → 动作（和 `KEYS` 是同一套动作，只是给命令行用）。
const NAMES := {
	"r": &"replay",
	"space": &"pause",
	"1": &"t3",
	"2": &"t5",
	"3": &"t10",
	"h": &"overlay",
	"m": &"form",
	"l": &"line",
	"p": &"state",
	"esc": &"quit",
}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s := str(a)
		if s.begins_with("--time="):
			_time = maxf(float(s.substr(7)), 0.0)
		elif s == "--once":
			_once = true
		elif s == "--fast":
			_fast = true
		elif s == "--overlay":
			_want_overlay = true
		elif s == "--lose":
			_lose = true
		elif s.begins_with("--keys="):
			for part in s.substr(7).split(",", false):
				var nm := str(part).strip_edges().to_lower()
				if NAMES.has(nm):
					_seq.append(NAMES[nm])
				else:
					push_warning("[preview] --keys 不认识：%s（可用：%s）" % [nm, str(NAMES.keys())])
	_fast = _fast or DisplayServer.get_name() == "headless"
	## **别让屋里弹「经典 · 三局 / 无尽 · 不限局」那张卡**：那是 `house_game._wake_up()`
	## 在「没人问过模式」时问的（窗口里才问，headless 里 `_skip_wake()` 自动跳过）。
	## 这里冒充「开始页已经选过经典」→ `_mode_from_boot = true` → `wants_wake()` false
	## → 走 `_await_entry` 那条「从纯黑渐亮」，一步都不问。
	GameSession.mode_picked = true
	GameSession.mode = 0
	var ps := load("res://scenes/HOUSE3D.tscn") as PackedScene
	if ps == null:
		push_error("[preview] HOUSE3D.tscn 打不开")
		quit(1)
		return
	var node := ps.instantiate()
	root.add_child(node)
	current_scene = node
	_run(node)


func _run(node: Node) -> void:
	await process_frame                         ## 等 _ready 全部跑完
	_root = node
	# 进场不演、直接坐正（同 `_shot_over_fake.gd` / `shot_house3d.gd --when=entry`）。
	var en := node.get_node_or_null("Entry")
	if en != null:
		en.set("enabled", false)
	# 合同**留着不签**：不签就永远不开局，底下不会有人偷偷抢镜头。
	# 但那张纸本身要藏 —— 结算全景里桌上不该有一张待签的合同。
	var con := node.get_node_or_null("Props/Contract")
	if con != null:
		con.set("enabled", false)
	node.set("auto_restart", false)
	_pres = node.get_node_or_null("Presenter")
	_hud = node.get_node_or_null("Hud")
	_rig = node.get_node_or_null("Cameras/CamRig")
	_dir = node.get_node_or_null("Director")
	_game = node.get_node_or_null("Game")
	if _pres == null or _hud == null or _rig == null or _dir == null or _game == null:
		push_error("[preview] 接线不全：Presenter / Hud / CamRig / Director / Game 缺一")
		quit(1)
		return
	# anim 全开 = 真播 10 秒（headless 全关 = 0 过渡，只为冒烟）。
	_pres.set("anim", not _fast)
	_rig.set("anim", not _fast)
	_rig.set("breathe", not _fast)               ## 呼吸是观感，不是被测的东西
	_pres.set("crane_time", _time)
	await process_frame
	await process_frame
	_reset_seat()
	_keymap()

	if _once:
		await _once_run()
		return

	if _want_overlay:
		_toggle_overlay()
	print("[preview] 窗口留着：按 R 抬升（%.1f 秒）· 空格暂停 · H 幕 · Esc 退出" % _time)
	await _keys()


# ---------------------------------------------------------------- 一次 / 按键循环

## 冒烟：抬一遍、打印状态、退出。headless 下 `_fast` 会把镜头直接切到全景。
func _once_run() -> void:
	_start()
	## ⚠️ `extends SceneTree` 不是 Node —— 没有 `get_process_delta_time()`，只能自己数时间。
	var t0 := Time.get_ticks_msec()
	var want_ms := int((0.35 if _fast else _time + 0.8) * 1000.0)
	while Time.get_ticks_msec() - t0 < want_ms and is_instance_valid(_root):
		await process_frame
	if _want_overlay:
		_toggle_overlay()
	## `--keys=r,h,p`：把「按键 → 动作」这条路也走一遍（人不坐在旁边也能验到）。
	for act in _seq:
		print("[preview] 模拟按键 → %s" % act)
		_on_key(act)
		var k0 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - k0 < (80 if _fast else 900) and is_instance_valid(_root):
			await process_frame
		_print_state()
	if _seq.is_empty():
		_print_state()
	print("[preview] --once 结束")
	Engine.time_scale = 1.0
	quit(0)


## 按键循环：**所有**键每帧都读（边沿检测），所以不会出现「按 A 之后 B 失灵」。
func _keys() -> void:
	var last := {}
	while is_instance_valid(_root):
		await process_frame
		for k in KEYS:
			var down := Input.is_physical_key_pressed(k)
			if down and not bool(last.get(k, false)):
				_on_key(KEYS[k])
			last[k] = down


func _on_key(act: StringName) -> void:
	match act:
		&"replay":
			_replay()
		&"pause":
			_toggle_pause()
		&"t3":
			_set_time(3.0)
		&"t5":
			_set_time(5.0)
		&"t10":
			_set_time(10.0)
		&"overlay":
			_toggle_overlay()
		&"form":
			_lose = not _lose
			print("[preview] 幕的形态 → %s" % (
				"判负（有「再来一场」）" if _lose else "通关（只有回主界面 + 小字）"))
			if bool(_hud.call("overlay_visible")):
				_toggle_overlay()           ## 收掉再摆一遍：换形态
				_toggle_overlay()
		&"line":
			_say_line()
		&"state":
			_print_state()
		&"quit":
			Engine.time_scale = 1.0
			quit(0)


# ---------------------------------------------------------------- 抬升

## 重播 = 先归位再抬。**顺序不能换**：`_dir.stop()` / `goto_seat()` 都要在起抬之前，
## 否则旧镜头协程会在新的 `play()` 里接着跑（`shot_director._token` 就是干这个的）。
func _replay() -> void:
	_reset_seat()
	_start()


## 归位到座位，并把「抬过一次 / 说过那句 / 幕」全部清掉（不清第二次什么都不发生）。
func _reset_seat() -> void:
	_paused = false
	Engine.time_scale = 1.0
	_dir.call("stop")
	_pres.set("_crane_run", false)
	_hud.call("hide_overlay")
	_hud.call("hide_choice")                    ## 万一还是弹了「经典 / 无尽」，收掉
	_hud.call("set_blackout", 0.0, 0.0)         ## 「从黑里睁眼」那一下别把排练台拍成黑屏
	_hud.call("clear")
	_hud.call("reset_once")
	_rig.call("breathe_to", 1.0)
	_rig.call("goto_seat", 0.0)                 ## 0 = 瞬间（顺带 kill 掉在跑的那条 tween）
	if _rig is Camera3D:
		(_rig as Camera3D).make_current()


## 起抬 + 结尾那句台词：**和实机同一个入口**，所以时序是真复刻的
## （`_say_once` 里先 `settle()`，最多等 2 秒 → 台词浮在抬升前段，不是抬完才说）。
func _start() -> void:
	_pres.set("crane_time", _time)
	print("[preview] 抬升 %.1f 秒（crane_breathe=%.2f，anim=%s）" % [
		_time, float(_pres.get("crane_breathe")), "关" if _fast else "开"])
	_game.call("_rise_to_overview")


func _set_time(t: float) -> void:
	_time = t
	_pres.set("crane_time", t)
	print("[preview] 抬升时长 → %.1f 秒（按 R 生效）" % t)


func _toggle_pause() -> void:
	_paused = not _paused
	Engine.time_scale = 0.0 if _paused else 1.0
	print("[preview] %s" % ("暂停（再按空格继续）" if _paused else "继续"))


func _say_line() -> void:
	_hud.call("reset_once")
	_game.call("_say_once", &"crane")


# ---------------------------------------------------------------- 幕

func _toggle_overlay() -> void:
	if bool(_hud.call("overlay_visible")):
		_hud.call("hide_overlay")
		print("[preview] 幕收走")
		return
	_hud.call("show_terminal_result", _stats(_lose))
	print("[preview] 幕落下（%s）→ 现在能看到压暗之后的全景还剩多少" % (
		"判负：有「再来一场」" if _lose else "通关：只有回主界面 + 小字"))


## 结算终端的假数据（形状同 `_shot_over_fake.gd`：这一屏的排版只跟这些字段走）。
func _stats(failed: bool) -> Dictionary:
	return {
		"cleared": not failed,
		"failed": failed,
		"serial": 12,
		"shots": 9,
		"expired": 4,
		"fresh": 5,
		"at_self": 2,
		"at_enemy": 7,
		"taken_player": 1,
		"taken_cat": 4,
		"items_player": "纸巾 2 × 手套 1",
		"items_cat": "—",
		"time": "1:23" if failed else "3:41",
		"hp": [0, 6] if failed else [2, 0],
	}


# ---------------------------------------------------------------- 打印

func _keymap() -> void:
	print("[preview] 结算抬升排练台 · 抬升 %.1f 秒%s" % [
		_time, "（headless 快跑：镜头是硬切）" if _fast else ""])
	print("  R 重播   空格 暂停   1/2/3 = 3/5/10 秒   H 幕   M 通关↔判负   L 台词   P 状态   Esc 退出")


func _print_state() -> void:
	## 眼线相机**自己**是 current（真正渲染的是它，不是那几台机位），
	## 所以「在哪台机位」按**距离**认：最近的赢。
	var cam := "—"
	var dist := -1.0
	var cams := _root.get_node_or_null("Cameras")
	if cams != null and _rig != null:
		for c in cams.get_children():
			if not (c is Camera3D):
				continue
			var d: float = (_rig as Node3D).global_transform.origin.distance_to(
				(c as Camera3D).global_transform.origin)
			if dist < 0.0 or d < dist:
				dist = d
				cam = str(c.name)
	print("[preview] 机位=%s(%.2fm)  director=%s  呼吸=%.2f×  抬升旗=%s  幕=%s（主按钮=%s）  台词=%s  选模式卡=%s  time_scale=%.2f" % [
		cam,
		dist,
		String(_dir.call("current_id")),
		float(_rig.get("_breathe_scale")),
		"是" if bool(_pres.get("_crane_run")) else "否",
		"可见" if bool(_hud.call("overlay_visible")) else "收着",
		("有" if bool(_hud.call("overlay_primary_visible")) else "无")
			if bool(_hud.call("overlay_visible")) else "—",
		"在说" if bool(_hud.call("is_showing")) else "没说",
		"**弹了**" if bool(_hud.call("choice_visible")) else "没弹",
		Engine.time_scale,
	])
