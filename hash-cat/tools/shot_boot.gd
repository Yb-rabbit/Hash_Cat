extends SceneTree
## 开场终端页截图（工具，不属于游戏逻辑）：拍「打字中」和「菜单出来」两张。
## 用法：& $env:GODOT_PATH --path . --script res://tools/shot_boot.gd
## 产物：shots/boot_typing.png、shots/boot_menu.png

const SCENE := "res://scenes/menu/TerminalBoot.tscn"

func _initialize() -> void:
	_run()

func _run() -> void:
	var packed := load(SCENE) as PackedScene
	if packed == null:
		printerr("加载不了 " + SCENE)
		quit(1)
		return
	var page = packed.instantiate()
	page.go_to_game = false            ## 别真切场景
	page.persist_settings = false      ## 别真写 settings.cfg
	get_root().add_child(page)
	await process_frame
	page.size = Vector2(get_root().size)

	# 1) 打字进行中（默认 30 字/秒，0.9s 正好打了开头两行）
	await create_timer(0.9).timeout
	await _shot("shots/boot_typing.png")

	# 2) 跳过演出 → 菜单 / 光标都出来了
	page._skip_boot()
	await create_timer(0.2).timeout
	await _shot("shots/boot_menu.png")

	# 2b) 猫**淡入**的中间帧：先收掉（瞬时），再按 0.8s 慢慢淡进来，拍 0.35s 那一刻。
	if page.cat != null:
		page.cat.set("fade_in_time", 0.8)
		page._cat_visible(false, true)
		page._cat_visible(true)
		await create_timer(0.35).timeout
		await _shot("shots/boot_cat_fadein.png")
		page.cat.set("fade_in_time", 0.35)
		page._cat_visible(true, true)
		await create_timer(0.1).timeout

	# 3) 设置卡（只有音频两条：画面那块没有迁移过来）
	page.open_settings()
	await create_timer(0.2).timeout
	await _shot("shots/boot_settings.png")
	page.close_settings()

	# 4) 点「开始游戏」→ **顶上那 7 行不许重放**，只在下面打这次的两行。
	#    故意把打字速度调到很慢，抓一张"正在打新行"的中间帧（旧内容必须完整挂着）。
	page.type_speed = 12.0
	page.start_game()
	await create_timer(0.8).timeout
	await _shot("shots/boot_ask_typing.png")
	page.type_speed = 2000.0            ## 剩下几张只关心版面，不等打字
	page.menu_fade = 0.05
	await create_timer(0.6).timeout
	await _shot("shots/boot_mode.png")

	# 5) 猫淡出的**中间帧**：验证「淡」是连续的，不是一帧就没了。
	#    故意把淡出拉长到 0.8s，拍 0.35s 那一刻 —— 应该正好半透明。
	if page.cat != null:
		page.cat.set("fade_out_time", 0.8)
		page._cat_visible(false)
		await create_timer(0.35).timeout
		await _shot("shots/boot_cat_fade.png")
		page._cat_visible(true, true)    # 立刻放回来，后面的图里它还在
		page.cat.set("fade_out_time", 0.18)   # 还原：下面 "打乱" 那张要用真实时长
		await create_timer(0.2).timeout

	# 6) 「打乱」转场中间那一帧（直接演一遍，不真切场景）
	page._scramble_out()
	await create_timer(0.25).timeout
	await _shot("shots/boot_scramble.png")

	quit(0)

func _shot(path: String) -> void:
	await process_frame
	var img: Image = get_root().get_texture().get_image()
	img.save_png(path)
	print("[shot] " + path)
