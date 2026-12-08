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

	# 3) 设置卡（只有音频两条：画面那块没有迁移过来）
	page.open_settings()
	await create_timer(0.2).timeout
	await _shot("shots/boot_settings.png")

	quit(0)

func _shot(path: String) -> void:
	await process_frame
	var img: Image = get_root().get_texture().get_image()
	img.save_png(path)
	print("[shot] " + path)
