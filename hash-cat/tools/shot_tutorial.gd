extends SceneTree
## 教程取证截图（工具，不属于游戏逻辑）。
##   & $env:GODOT_PATH --path . --script res://tools/shot_tutorial.gd
## 产物 shots/tutorial_*.png：铭牌 / 报号 / 押一条 / 打自己 / 做局 / 最后一发 / 黑底独白 / 收黑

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
	# 前段冲刺：打字/停顿都当一帧（不然整段要演一分多钟，取证工具会被等得不耐烦）
	_page.fast = true
	_page.type_speed = 600.0
	_page.line_hold = 0.02
	get_root().add_child(_page)
	await process_frame
	_page.size = Vector2(get_root().size)
	await create_timer(0.6).timeout
	await _shot("shots/tutorial_01_plate.png")

	# 前 5 次点击：报号 / 押一条 / 打自己 / 打对面 / 摸摸把手
	var guard := 0
	while guard < 3000 and _picks < 5 and not _page.is_done():
		await process_frame
		guard += 1
		if not _page.is_picking() or _page.choice_count() <= 0:
			continue
		await create_timer(0.2).timeout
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

	# 最后一发 = 第 6 次点击（前 5 次是报号 / 押一条 / 打自己 / 打对面 / 摸摸把手）。
	# ⚠️ 不能按"只剩 1 个按钮"判断：`aim only=self` 那一拍也只有 1 个按钮（「给自己」）。
	var guard2 := 0
	while guard2 < 200 and _page.is_picking():
		await process_frame                      # 先离开上一次等待
		guard2 += 1
	while guard2 < 3000 and not _page.is_picking():
		await process_frame                      # 再等第 6 次等待出现
		guard2 += 1
	_page.fast = false
	_page.type_speed = 600.0        ## 台词一瞬间打完，只留停顿给人看
	_page.line_hold = 1.2
	_page.click_choice(0)           ## 「给自己」
	await create_timer(0.5).timeout
	await _shot("shots/tutorial_07_last.png")        ## 只剩一条命：红闪 + 那格血变红
	await create_timer(0.7).timeout
	await _shot("shots/tutorial_08_dissolve.png")    ## 世界在塌：机箱淡出、红漫上来
	await create_timer(1.4).timeout
	await _shot("shots/tutorial_09_solo.png")        ## 黑底：我什么时候说过实话？
	await create_timer(2.0).timeout
	await _shot("shots/tutorial_10_end.png")         ## 字退场，停在纯黑（接着 3D 淡入）
	quit(0)


func _shot(path: String) -> void:
	await process_frame
	var img: Image = get_root().get_texture().get_image()
	img.save_png(path)
	print("[shot] " + path)
