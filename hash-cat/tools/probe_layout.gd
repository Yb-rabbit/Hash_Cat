extends SceneTree
## 一次性探测：开场终端页在 1280×720 下各节点的真实矩形 / 最小尺寸（查布局用，不属于游戏逻辑）。
## godot --headless --path . --script res://tools/probe_layout.gd

func _initialize() -> void:
	_run()

func _run() -> void:
	var page = (load("res://scenes/menu/TerminalBoot.tscn") as PackedScene).instantiate()
	page.go_to_game = false
	page.persist_settings = false
	get_root().add_child(page)
	await process_frame
	page.size = Vector2(1280, 720)
	await process_frame
	await process_frame

	var win: Control = page.get_node("Center/Window")
	var body: Control = page.get_node("Center/Window/Body")
	page._skip_boot()          ## 演出跳过：日志铺满、菜单出来（这就是测试量布局的那一刻）
	for i in 4:
		await process_frame
		print("--- frame %d  Body %s" % [i, body.get_global_rect()])
		for c in body.get_children():
			var ctl := c as Control
			print("  %-10s %s  min %s" % [c.name, ctl.get_global_rect(), ctl.get_combined_minimum_size()])
	print("Window  ", win.get_global_rect(), "  min ", win.get_combined_minimum_size())
	quit(0)
