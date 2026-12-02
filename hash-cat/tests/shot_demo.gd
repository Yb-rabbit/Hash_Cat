extends SceneTree
## 2D 演出截图辅助（不属于游戏逻辑）：揭晓 / 弹出 / 装填分堆 / 落位各拍一张。
## 用法：& $env:GODOT_PATH --path . --script res://tests/shot_demo.gd -- --noanim

func _initialize() -> void:
	_run()

func _run() -> void:
	var packed := load("res://scenes/Main.tscn") as PackedScene
	var g = packed.instantiate()
	get_root().add_child(g)
	await process_frame
	await process_frame
	var ui = g.ui
	ui.anim = true
	ui.hold_sec = 0.0      # 工具自己的图不等 3 秒停留

	# 揭晓：亮满后「停住」的那三秒（拍到停留中间那一下，然后再按掉）
	ui.hold_sec = 3.0
	_probe_reveal(ui, 0, Rules.Suit.EXPIRED)
	await create_timer(0.9).timeout
	await _shot("shots/2d_reveal.png")
	var key := InputEventKey.new()
	key.pressed = true
	ui._input(key)                      # 相当于玩家点了一下：立刻继续
	await create_timer(0.25).timeout
	ui.hold_sec = 0.0

	# 大红叉弹出
	ui.play_eject(0, Rules.Suit.FRESH)
	await create_timer(0.20).timeout
	await _shot("shots/2d_eject.png")
	await create_timer(0.60).timeout

	# 装填：洗牌后圆点落位（分堆那张由 --shotslow 命令拍，见 README）
	g.ui.set_busy(true, "装填中")
	g._refresh()
	ui.play_load(8, 4, 4)
	await create_timer(0.72).timeout
	await _shot("shots/2d_load_drop.png")
	g.ui.set_busy(false)
	g._refresh()

	# 用牌标识全家福：四种记号同时贴在两只猫身上（给 3D 版当参考）
	ui.clear_item_marks()
	var family: Array = []
	for pair in [[Rules.TISSUE, Rules.PLAYER], [Rules.GUM, Rules.PLAYER],
			[Rules.GLOVES, Rules.PLAYER], [Rules.BUTTER, Rules.AI]]:
		var mark = ui._spawn_mark(str(pair[0]), int(pair[1]))
		if mark != null:
			mark.modulate.a = 1.0
			mark.scale = Vector2.ONE
			family.append(mark)
	await create_timer(0.2).timeout
	await _shot("shots/2d_marks.png")
	for m in family:
		(m as Node).queue_free()

	# 黄油：飞过去的那一帧 + 贴在对方耳朵上的结果
	ui.clear_item_marks()
	_probe_item(ui, Rules.BUTTER)
	await create_timer(0.20).timeout
	await _shot("shots/2d_butter_fly.png")
	await create_timer(0.35).timeout
	await _shot("shots/2d_butter_stick.png")

	quit(0)

## 后台跑一次用牌演出（不 await），好在飞行途中截帧。
func _probe_item(ui, id: String) -> void:
	await ui.play_item(id, Rules.PLAYER)

func _shot(path: String) -> void:
	await process_frame
	var img: Image = get_root().get_texture().get_image()
	img.save_png(path)
	print("[shot] " + path)

## 后台跑一次 reveal（不 await），好让它停在「停住」那一拍上被拍到。
func _probe_reveal(ui, index: int, suit: int) -> void:
	await ui.reveal_dot(index, suit)
