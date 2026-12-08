extends SceneTree
## 教程取证截图（工具，不属于游戏逻辑）。
##   & $env:GODOT_PATH --path . --script res://tools/shot_tutorial.gd
## 产物 shots/tutorial_*.png：铭牌 / 报号 / 押一条 / 打自己 / 做局 / 收尾

const SCENE := "res://scenes/TutorialShow.tscn"

var _page = null
var _picks := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	var packed := load(SCENE) as PackedScene
	if packed == null:
		printerr("加载不了 " + SCENE)
		quit(1)
		return
	_page = packed.instantiate()
	_page.go_to_game = false
	_page.persist_progress = false
	# 取证用：打字和停顿调快（不然整段要演 1 分钟），闪屏/抖屏照旧
	_page.type_speed = 600.0
	_page.line_hold = 0.02
	get_root().add_child(_page)
	await process_frame
	_page.size = Vector2(get_root().size)
	await create_timer(1.0).timeout
	await _shot("shots/tutorial_01_plate.png")

	var guard := 0
	while guard < 1500 and not _page.is_done():
		guard += 1
		await process_frame
		if not _page.is_picking() or _page.choice_count() <= 0:
			continue
		await create_timer(0.25).timeout
		match _picks:
			0:
				await _shot("shots/tutorial_02_roll.png")
			1:
				await _shot("shots/tutorial_03_peek.png")
			2:
				await _shot("shots/tutorial_04_self.png")
			3:
				await _shot("shots/tutorial_05_enemy.png")
			4:
				await _shot("shots/tutorial_06_lure.png")
		_picks += 1
		_page.click_choice(0)
	await create_timer(0.25).timeout
	await _shot("shots/tutorial_07_end.png")
	quit(0)


func _shot(path: String) -> void:
	await process_frame
	var img: Image = get_root().get_texture().get_image()
	img.save_png(path)
	print("[shot] " + path)
