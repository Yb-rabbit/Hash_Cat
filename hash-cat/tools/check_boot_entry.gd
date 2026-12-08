extends SceneTree
## 一次性冒烟（不属于游戏逻辑）：开场终端页点「开始游戏」是不是真的进了 HOUSE3D。
## 用法：& $env:GODOT_PATH --headless --path . --script res://tools/check_boot_entry.gd

const SCENE := "res://scenes/menu/TerminalBoot.tscn"

func _initialize() -> void:
	_run()

func _run() -> void:
	var page = (load(SCENE) as PackedScene).instantiate()
	page.persist_settings = false
	page.show_tutorial = false         ## 这条冒烟只验"开始游戏 → 屋子"，教程另有自检
	get_root().add_child(page)
	await process_frame
	page._skip_boot()
	page.type_speed = 2000.0
	page.menu_fade = 0.01
	page.start_game()
	await process_frame
	page.choose_mode(RunRules.Kind.CLASSIC)   ## 开始页先问「校验方式」，选完才动身

	var waited := 0.0
	while current_scene == null and waited < 40.0:
		await create_timer(0.1).timeout
		waited += 0.1
	var name_now := str(current_scene.name) if current_scene != null else "null"
	print("[smoke] 等了 %.1fs，current_scene = %s" % [waited, name_now])

	# 顺手确认 3D 场景里的 UI 也吃上了项目统一中文字体
	var probe := _first_label(current_scene)
	if probe != null:
		var ts := TextServerManager.get_primary_interface()
		var names := PackedStringArray()
		var f: Font = probe.get_theme_font("font")
		if f != null:
			for rid in f.get_rids():
				names.append(ts.font_get_name(rid))
		print("[smoke] %s 的字体链：%s" % [probe.name, " + ".join(names)])

	quit(0 if name_now == "HOUSE3D" else 1)

## 在树里随便找一个带字体的 Label / RichTextLabel（血量、回合、日志…都行）。
func _first_label(root: Node) -> Control:
	if root == null:
		return null
	if root is Label or root is RichTextLabel:
		return root as Control
	for child in root.get_children():
		var hit := _first_label(child)
		if hit != null:
			return hit
	return null
