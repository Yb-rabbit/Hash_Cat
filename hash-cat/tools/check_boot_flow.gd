extends SceneTree
## 一次性冒烟（不属于游戏逻辑）：开始页 → 教程（真的演完）→ 屋子，这条链路接得上吗。
##   & $env:GODOT_PATH --headless --path . --script res://tools/check_boot_flow.gd
## 退出码 0 = 全通。
##
## 重点两件事：
##   ① 开始页点「开始游戏」第一次进的是教程（不是屋子）
##   ② 教程结尾停在纯黑 → 屋子从黑里淡入（GameSession.from_tutorial 一次性标记，读完就清）

const Settings = preload("res://scripts/settings.gd")
const GameSession = preload("res://scripts/game_session.gd")
const BOOT := "res://scenes/menu/TerminalBoot.tscn"
## 结论同时写进这个文件：重定向到管道时 stdout 是带缓冲的，被中途杀掉就什么也看不到。
const REPORT := "res://shots/flow_report.txt"

var _lines: PackedStringArray = PackedStringArray()


func _initialize() -> void:
	_log("BEGIN check_boot_flow")
	_run()
	# 看门狗：任何一步卡住都不许让进程赖着（headless 冒烟最怕这个）
	_watchdog()


func _watchdog() -> void:
	await create_timer(240.0).timeout
	_log("看门狗：240s 还没结束，强制退出")
	_report(false)
	quit(2)


## 既打印又立刻落盘（每步都写一次）：stdio 重定向是带缓冲的，进程被中途杀掉就什么都不剩。
func _log(line: String) -> void:
	_lines.append(line)
	print(line)
	var f := FileAccess.open(REPORT, FileAccess.WRITE)
	if f == null:
		return
	f.store_string("\n".join(_lines) + "\n")
	f.close()


func _report(ok: bool) -> void:
	var f := FileAccess.open(REPORT, FileAccess.WRITE)
	if f == null:
		return
	f.store_string("\n".join(_lines) + "\n" + ("OK" if ok else "FAIL") + "\n")
	f.close()


func _run() -> void:
	# ⚠️ 必须先 ensure_loaded 再改：ensure_loaded 会拿磁盘上的值覆盖静态变量
	#（玩家已经看过教程时 tutorial_seen = true，先设 false 会被它冲掉 → 开始页直接进屋）。
	Settings.ensure_loaded()
	var seen_before := Settings.tutorial_seen
	# 经典模式现在**每次都先演 2D 教程**（_target_scene 不看 tutorial_seen），
	# 这里照样置 false 只是为了模拟"第一次来"，不再是必要条件。
	Settings.tutorial_seen = false
	_log("② 开始页之前：tutorial_seen 已置 false（经典必演教程，这个标记不再拦路）")

	# ① 开始页：点「开始游戏」→ 应该先进教程
	var boot = (load(BOOT) as PackedScene).instantiate()
	boot.persist_settings = false
	boot.type_speed = 2000.0
	boot.menu_fade = 0.01
	boot.scramble_time = 0.0          ## 冒烟不等转场（乱码留给实机 / 截图）
	get_root().add_child(boot)
	await process_frame
	boot.start_game()
	await process_frame
	boot.choose_mode(RunRules.Kind.CLASSIC)   ## 开始页先问「校验方式」：选经典
	_log("① 已经选了「经典模式」，等场景…")
	var ok1 := await _wait_scene("TutorialShow", 12.0)
	_log("① 开始页 → %s" % _scene_name())

	# ② 教程：加速演完（替玩家点按钮），看它自己切进屋
	var page = current_scene
	if page != null and page.has_method("is_picking"):
		page.fast = true                 ## 所有等待只等一帧
		page.type_speed = 600.0
		page.persist_progress = false    ## 别把 tutorial_seen 写进玩家真实的 settings.cfg
	else:
		page = null
		_log("② 教程页没拿到（current_scene = %s）" % _scene_name())
	var guard := 0
	while guard < 4000 and page != null and not page.is_done():
		await process_frame
		guard += 1
		if page.is_picking() and page.choice_count() > 0:
			page.click_choice(0)
	_log("②a 教程演完=%s（点了 %d 帧）" % [str(page != null and page.is_done()), guard])
	var ok2 := await _wait_scene("HOUSE3D", 90.0)
	_log("② 教程（演完）→ %s" % _scene_name())

	# ③ 屋子：黑里睁眼 = 黑幕还压着（从 1.0 往 0 淡入 2.5s）
	var house := current_scene
	var hud = null
	var game = null
	if house != null:
		hud = house.get_node_or_null("Hud")
		game = house.get_node_or_null("Game")
	var alpha := -1.0
	if hud != null and hud.has_method("blackout_alpha"):
		alpha = float(hud.call("blackout_alpha"))
	var ok3 := alpha > 0.25
	_log("③ 进屋黑幕 = %.2f（>0.25 = 真的从纯黑淡入）" % alpha)

	## ③b 进屋那一段「醒来」不许演：开始页已经问过模式（_mode_from_boot）
	##     → wants_wake() 必须是 false。演了就是又压黑一次、再说一遍「这一桌：经典 · 三局」、
	##     再横摇八下 —— 玩家原话："进屋那段眩晕提醒当前模式可以清理掉了，我看着都要晕3D了"。
	var ok3b: bool = game != null and bool(game.get("_mode_from_boot")) \
			and not bool(game.call("wants_wake"))
	_log("③b 进屋不演「醒来」（模式已在开始页定过）= %s" % str(ok3b))

	var ok4 := not GameSession.from_tutorial
	_log("④ from_tutorial 已被屋子读掉 = %s" % str(ok4))

	var flow = game.get("match_flow") if game != null else null
	var ok5: bool = flow != null
	_log("⑤ 屋子：Game=%s · 模式=%s" % [
		str(game != null),
		"经典" if ok5 and int(flow.rules.rounds) > 0 else "无尽/未知"])

	# ⑥ 「无尽校验」那条入口（这次改动的正题）：开始页选无尽 → 不演教程、直接进屋子，且按无尽开
	var ok6 := await _check_endless()
	_log("⑥ 无尽校验入口 = %s" % str(ok6))
	Settings.tutorial_seen = seen_before
	var all_ok := ok1 and ok2 and ok3 and ok3b and ok4 and ok5 and ok6
	_log("结论：%s" % ("全通" if all_ok else "有断点"))
	_report(all_ok)
	quit(0 if all_ok else 1)


## ⑥ 从开始页真的走一遍「无尽校验」：教程一次都不许演，直接进屋子，并且按无尽的规则开。
func _check_endless() -> bool:
	Settings.tutorial_seen = false        ## 故意"没看过教程"：无尽也不该演
	var old := current_scene
	var boot = (load(BOOT) as PackedScene).instantiate()
	boot.persist_settings = false
	boot.type_speed = 2000.0
	boot.menu_fade = 0.01
	boot.scramble_time = 0.0
	get_root().add_child(boot)
	await process_frame
	boot._skip_boot()
	boot.start_game()
	await process_frame
	boot.choose_mode(RunRules.Kind.ENDLESS)
	var left := 40.0
	while left > 0.0 and (current_scene == null or current_scene == old):
		await create_timer(0.1).timeout
		left -= 0.1
	var house := current_scene
	_log("⑥ 选了无尽之后进入：%s" % _scene_name())
	var ok_scene: bool = house != null and str(house.name) == "HOUSE3D"
	var game = house.get_node_or_null("Game") if house != null else null
	var flow = game.get("match_flow") if game != null else null
	var ok_mode: bool = flow != null and int(flow.rules.rounds) < 0
	_log("⑥ 直接进屋=%s ／ 屋里 rounds = %s（-1 = 无尽）" % [
		str(ok_scene), str(int(flow.rules.rounds)) if flow != null else "?"])
	if boot != null and is_instance_valid(boot):
		boot.queue_free()
	return ok_scene and ok_mode


func _scene_name() -> String:
	return str(current_scene.name) if current_scene != null else "null"


func _wait_scene(name: String, seconds: float) -> bool:
	var left := seconds
	while left > 0.0:
		await create_timer(0.1).timeout
		left -= 0.1
		if current_scene != null and str(current_scene.name) == name:
			return true
	return false
