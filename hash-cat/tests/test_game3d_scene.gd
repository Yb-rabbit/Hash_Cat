extends SceneTree
## headless 场景自检（P1：可玩场景）：
## godot --headless --path . --script res://tests/test_game3d_scene.gd
## 退出码 0 = 全部通过。

var fails := 0
var checks := 0

func _initialize() -> void:
	_run()

func _run() -> void:
	print("== 恶猫转盘 · 可玩场景自检（P1）==")
	var packed := load("res://scenes/Table3DGame.tscn") as PackedScene
	_check(packed != null, "可玩场景可加载")
	if packed == null:
		_finish()
		return

	var g = packed.instantiate()
	get_root().add_child(g)
	await process_frame
	await process_frame

	_check(g.battle != null, "战斗对象已创建")
	_check(g.presenter != null, "presenter 已挂载")
	_check(g.dio != null and g.dio.debug_input == false, "灰盒调试键已让位给玩法")
	_check(g.battle.plates_left() == 6, "开局 6 盘")
	_check(_lit(g.dio.props.spicy_sticks) == g.battle.spicy_left, "桌面辣签数 = 公开辣数")
	_check(_lit(g.dio.props.water_sticks) == g.battle.water_left, "桌面水签数 = 公开水数")
	_check(g.presenter.seals.size() == g.dio.plates.size(), "每个槽位都有封条占位")
	_check(g.hand_box.get_child_count() == g.battle.hands[0].size(), "HUD 手牌按钮数 = 手牌数")
	_check(_hud_texts(g).is_empty(), "HUD 上没有任何机制文字（只剩按钮与出错提示）")

	# ---------------- 调味：加辣 → 封条 + 私知
	g.battle.hands[0] = ["chili"]
	g._refresh_hud()
	var applied: Dictionary = g._apply_card(0)
	await process_frame
	_check(applied["ok"], "加辣可用")
	_check(g.presenter.seals[0].visible, "封条出现在当前盘")
	# 封条必须压在盘心上：位置一偏，暗场里就会被读成"桌上躺着一根筷子"。
	var seal: Node3D = g.presenter.seals[0]
	var plate: Node3D = g.dio.plate_root(0)
	var seal_off := seal.global_position - plate.global_position
	_check(Vector2(seal_off.x, seal_off.z).length() < 0.012, "封条落在盘心正上方")
	_check(seal_off.y > 0.05 and seal_off.y < 0.11, "封条压在菜上（不高不低）")
	_check(g.presenter.know_tokens[0].visible and g.presenter.know_tokens[0].get_node("Chili").visible, "私知筹码：盘沿立着一根小辣椒")
	_check(g.battle.current_seasoned(), "规则层也认这条封条")

	# ---------------- 投喂：吃辣 → 上火 2、盘子进空盘叠
	g.ai_enabled = false
	var fed: Dictionary = g.feed_self()
	await process_frame
	_check(fed["ok"], "自己吃可用")
	_check(g.battle.heat[0] == 2, "吃辣 +2 上火")
	_check(g.battle.eaten.size() == 1, "吃掉的盘子进 eaten（空盘叠）")
	_check(_lit(g.dio.props.heat_beads[0]) == 2, "你的上火碟里多两颗辣珠")
	await create_timer(Presenter3D.BEAT_STACK + 0.4).timeout
	_check(g.dio.stacks[0].count == 1, "空盘落地：桌边那叠数得出 1 只")
	g.battle.hands[0] = ["water"]
	g._refresh_hud()
	var hand_btn := g.hand_box.get_child(0) as Button
	_check(hand_btn != null and hand_btn.text.contains("冰水"), "手牌按钮跟手牌同步")

	# ---------------- 出局：再吃一盘辣 → 结束
	g.battle.current = Battle3D.PLAYER
	g.battle.phase = Battle3D.Phase.SEASON
	g.battle.used = {0: {}, 1: {}}
	g.battle.heat[0] = 2
	if not g.battle.deck.is_empty():
		g.battle.deck[0]["content"] = Effects.SPICY
	g.feed_self()
	await process_frame
	_check(g.battle.over, "上火满 4 结束")
	_check(g.label_over.visible, "结束提示出现")

	# ---------------- 重开
	g.restart()
	await process_frame
	_check(not g.battle.over and g.battle.plates_left() == 6, "重开后回到 6 盘")
	_check(g.battle.heat[0] == 0 and g.battle.heat[1] == 0, "重开清空上火")
	_check(not g.label_over.visible, "重开收掉结束提示")
	_check(g.dio.stacks[0].count == 0, "重开清空空盘叠")

	# ---------------- 猫的回合：已知辣 → 直接夹给对方
	g.battle.current = Battle3D.AI
	g.battle.phase = Battle3D.Phase.SEASON
	g.battle.hands[1] = ["chili"]
	var peeked: Dictionary = g.battle.deck[0]
	if int(peeked["content"]) != Effects.SPICY:      ## 只改私知会留下一张「猫以为是辣的水盘」的假阳性
		g.battle.water_left -= 1
		g.battle.spicy_left += 1
		peeked["content"] = Effects.SPICY
	peeked["know"][Battle3D.AI] = Effects.SPICY
	g._run_ai()
	await create_timer(1.6).timeout
	_check(g.battle.heat[0] >= 2, "猫会自动夹辣过来")
	_check(g.battle.current == Battle3D.PLAYER or g.battle.over, "猫走完把行动权还回来")

	# ---------------- 一整局打到底（含自动重装），presenter 全程跟着演
	g.restart()
	g.ai_enabled = false
	g.presenter.animate = false        ## 批量跑不排队播动画，按最终状态断言
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261127
	var guard := 0
	while not g.battle.over and guard < 400:
		guard += 1
		var d := Ai3D.next_decision(g.battle, rng)
		var res: Dictionary
		if str(d["action"]) == "card":
			res = g.battle.apply(g.battle.current, str(d["card"]), str(d["target"]), d.get("options", {}))
		else:
			res = g.battle.feed(g.battle.current, int(d["target"]))
		if not res.get("ok", false):
			res = g.battle.feed(g.battle.current, rng.randi() % 2)
		g.presenter.play(res.get("events", []))
		g.presenter.refresh()
	_check(g.battle.over, "一整局能打完（%d 步内）" % guard)
	_check(g.battle.eaten.size() > 0, "打完时确实吃过盘子")
	_check(g.dio.stacks[0].count + g.dio.stacks[1].count == g.battle.eaten.size(), "两叠空盘合计 = 这一弹匣吃掉的盘数")
	_check(g.dio.stacks[0].count == g.battle.eaten_by(Battle3D.PLAYER), "你那叠只算你吃的")
	_check(g.dio.stacks[1].count == g.battle.eaten_by(Battle3D.AI), "猫那叠只算猫吃的")
	_check(g.battle.invariant_ok(), "打完时账本仍然守恒（盘 + 空盘 + 撤盘 + 罐 = 8）")

	g.queue_free()
	await process_frame
	_finish()
## 数一数组件里有几个是显示着的。
func _lit(nodes: Array) -> int:
	var n := 0
	for node in nodes:
		if node != null and node.visible:
			n += 1
	return n

## HUD 里还剩下的纯文字（按钮不算、空的/隐藏的不算）。理想情况是空数组。
func _hud_texts(g) -> Array:
	var out: Array = []
	for node in g.hud.find_children("*", "Label", true, false):
		var label := node as Label
		if label != null and label.visible and not label.text.strip_edges().is_empty():
			out.append(label.text)
	return out

func _check(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("  PASS  " + label)
	else:
		fails += 1
		printerr("  FAIL  " + label)

func _finish() -> void:
	print("--------------------------------")
	print("检查 %d 项，失败 %d 项" % [checks, fails])
	quit(0 if fails == 0 else 1)
