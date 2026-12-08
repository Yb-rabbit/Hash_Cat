extends SceneTree
## 一次性冒烟（不属于游戏逻辑）：开始页 → 教程 → 屋子，这条新链路真的接得上吗。
##   & $env:GODOT_PATH --headless --path . --script res://tools/check_boot_flow.gd
## 退出码 0 = 三段都通。

const Settings = preload("res://scripts/settings.gd")
const BOOT := "res://scenes/menu/TerminalBoot.tscn"


func _initialize() -> void:
	_run()


func _run() -> void:
	var seen_before := Settings.tutorial_seen
	Settings.tutorial_seen = false            ## 假装第一次来

	# ① 开始页：点「开始游戏」→ 应该先进教程
	var boot = (load(BOOT) as PackedScene).instantiate()
	boot.persist_settings = false
	get_root().add_child(boot)
	await process_frame
	boot.start_game()
	var ok1 := await _wait_scene("TutorialShow", 12.0)
	print("[flow] ① 开始页 → %s" % _scene_name())

	# ② 教程：跳过 → 应该进屋子
	var page = current_scene
	if page != null and page.has_method("skip"):
		page.skip()
	var ok2 := await _wait_scene("HOUSE3D", 60.0)
	print("[flow] ② 教程 → %s" % _scene_name())

	# ③ 屋子里：Game 在、Battle 有、模式是经典
	var house := current_scene
	var game = house.get_node_or_null("Game") if house != null else null
	var ok3 := game != null and game.get("match_flow") != null
	print("[flow] ③ 屋子：Game=%s · 模式=%s" % [
		str(game != null),
		"经典" if ok3 and int(game.get("match_flow").rules.rounds) > 0 else "无尽/未知"])

	Settings.tutorial_seen = seen_before
	print("[flow] %s" % ("三段全通" if (ok1 and ok2 and ok3) else "有断点"))
	quit(0 if (ok1 and ok2 and ok3) else 1)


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
