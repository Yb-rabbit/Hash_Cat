extends Node3D
## 恶猫转盘 · 可玩场景（P1）：Table3D 表现层 + Battle3D 玩法层 + 2D HUD。
##
## 运行：godot --path . res://scenes/Table3DGame.tscn   （也是 run/main_scene）
## 操作：1~4 用手牌 · 空格 自己吃 · 回车 夹给猫 · R 重开
## 截图：-- --shot=./shots/game.png --demo（demo 先替你打一张辣椒，好看清封条）

const THEME_PATH := "res://theme/cat_theme.tres"
const AI_DELAY := 0.6
const AI_MAX_STEPS := 16

var dio                       ## Table3D 根（弱类型：diorama.gd 不是 class_name 依赖）
var battle: Battle3D
var presenter: Presenter3D
var rng := RandomNumberGenerator.new()

var ai_enabled := true

var hud: CanvasLayer
var label_toast: Label
var label_over: Label
var hand_box: HBoxContainer
var feed_box: HBoxContainer

var _ai_busy := false
var _toast_tween: Tween

func _ready() -> void:
	rng.randomize()
	dio = get_node_or_null("Table3D")
	if dio == null:
		push_error("Table3DGame 缺少 Table3D 子场景")
		return
	dio.debug_input = false          ## 关掉灰盒调试键，避免和游戏按键打架
	battle = Battle3D.new(rng)
	presenter = Presenter3D.new()
	presenter.name = "Presenter"
	add_child(presenter)
	presenter.setup(dio, battle)
	_frame_camera()
	_build_hud()
	restart()
	_apply_demo_args()
	_apply_view_args()

## 截图/验收用：--nohud 关掉整个 2D 层，检查「只看桌子能不能读」。
func _apply_view_args() -> void:
	for raw in OS.get_cmdline_user_args():
		if str(raw) == "--nohud":
			hud.visible = false

## 玩法视角：相机只在这里定一次（diorama 的 CAMERA_* 常量）。
## 灰盒里的两张装饰卡（猫眼窥视 / 纸箱扣）不在牌堆里，收起来免得和真手牌混淆。
func _frame_camera() -> void:
	for prop_name in ["Card_猫眼", "Card_纸箱"]:
		var prop = dio.get_node_or_null(prop_name)
		if prop != null:
			prop.visible = false
	## 灰盒里挂在相机上的那双筷子会正好压在托盘第一格上，玩法视角里收起来。
	for stick_name in ["ChopstickL", "ChopstickR"]:
		var stick = dio.player_cam.get_node_or_null(stick_name)
		if stick != null:
			stick.visible = false

## 截图/调试用：-- --demo 会先打一张辣椒，让封条和私知标记出现在画面里。
## -- --demo2 再多开一罐加菜并点两颗上火，用来看扣碗和上火珠。
func _apply_demo_args() -> void:
	for raw in OS.get_cmdline_user_args():
		var arg := str(raw)
		if arg == "--demo":
			battle.hands[Battle3D.PLAYER] = ["chili", "peek"]
			_refresh_hud()
			_apply_card(0)
			return
		if arg == "--demo2":
			presenter.animate = false
			battle.hands[Battle3D.PLAYER] = ["chili", "extra"]
			_refresh_hud()
			_apply_card(0)
			_apply_card(0)
			battle.heat[Battle3D.PLAYER] = 2
			battle.heat[Battle3D.AI] = 2
			_refresh_hud()
			return

# ---------------------------------------------------------------- HUD

## HUD 只剩「能点的地方」：手牌、两个动作、出错时的一行提示、结束横幅。
## 上火 / 辣 / 水 / 未知 / 该谁动筷 全在桌上（Props3D + Tray3D 的行动灯）。
func _build_hud() -> void:
	hud = CanvasLayer.new()
	hud.name = "HUD"
	hud.layer = 10
	add_child(hud)

	var root := Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var th := load(THEME_PATH) as Theme
	if th != null:
		root.theme = th
	hud.add_child(root)

	var bottom := VBoxContainer.new()
	bottom.name = "Bottom"
	bottom.alignment = BoxContainer.ALIGNMENT_END
	bottom.anchor_left = 0.0
	bottom.anchor_top = 1.0
	bottom.anchor_right = 1.0
	bottom.anchor_bottom = 1.0
	bottom.offset_left = 16.0
	bottom.offset_right = -16.0
	bottom.offset_top = -132.0
	bottom.offset_bottom = -12.0
	root.add_child(bottom)

	label_toast = _make_label("", 19, Color("#FFF0C8"))
	label_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bottom.add_child(label_toast)

	var bar := HBoxContainer.new()
	bar.name = "Bar"
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_theme_constant_override("separation", 10)
	bottom.add_child(bar)

	hand_box = HBoxContainer.new()
	hand_box.name = "Hand"
	hand_box.add_theme_constant_override("separation", 8)
	bar.add_child(hand_box)

	feed_box = HBoxContainer.new()
	feed_box.name = "Feed"
	feed_box.add_theme_constant_override("separation", 8)
	bar.add_child(feed_box)

	var self_btn := _make_button("自己吃 · 空格")
	self_btn.pressed.connect(func() -> void: feed_self())
	feed_box.add_child(self_btn)

	var cat_btn := _make_button("夹给它 · 回车")
	cat_btn.pressed.connect(func() -> void: feed_cat())
	feed_box.add_child(cat_btn)

	label_over = _make_label("", 34, Color("#FF6B5A"))
	label_over.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label_over.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label_over.anchor_left = 0.0
	label_over.anchor_right = 1.0
	label_over.anchor_top = 0.30
	label_over.anchor_bottom = 0.46
	label_over.visible = false
	root.add_child(label_over)

func _make_label(text: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	label.add_theme_constant_override("outline_size", 6)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _make_button(text: String) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 18)
	## 中文字宽随字体回退变化，容器量出来的最小宽会偏窄，这里直接给够：
	## 半角按 0.56 em，全角按 1 em，再留 26 px 内边距。避免文字被按钮裁掉。
	btn.custom_minimum_size = Vector2(_text_width(text, 18), 34.0)
	return btn

func _text_width(text: String, size: int) -> float:
	var w := 0.0
	for ch in text:
		w += float(size) * (1.0 if ch.unicode_at(0) > 0x2E80 else 0.56)
	return w + 26.0


# ---------------------------------------------------------------- 流程

func restart() -> void:
	_ai_busy = false
	battle.start()
	label_over.visible = false
	presenter.clear_queue()
	presenter.refresh()
	dio.set_turn(battle.current)
	dio.set_mood("default", true)
	_refresh_hud()
	if ai_enabled and battle.current == Battle3D.AI:
		_run_ai()

## 用手里第 index 张牌（HUD 按钮 / 数字键都走这里）。
func _apply_card(index: int) -> Dictionary:
	if battle.over:
		_toast("已经结束了，按 R 重开")
		return {"ok": false}
	if battle.current != Battle3D.PLAYER:
		_toast("还没轮到你")
		return {"ok": false}
	var hand: Array = battle.hands[Battle3D.PLAYER]
	if index < 0 or index >= hand.size():
		return {"ok": false}
	var card_id := str(hand[index])
	var spec := CardDB.get_card(card_id)
	if spec == null or spec.targets.is_empty():
		return {"ok": false}
	var res := battle.apply(Battle3D.PLAYER, card_id, str(spec.targets[0]))
	if not res["ok"]:
		_toast(str(res["reason"]))
		return res
	presenter.play(res["events"])
	presenter.refresh()
	_refresh_hud()
	return res

func feed_self() -> Dictionary:
	return _feed(Battle3D.Target.SELF)

func feed_cat() -> Dictionary:
	return _feed(Battle3D.Target.OPPONENT)

func _feed(target: int) -> Dictionary:
	if battle.over:
		_toast("已经结束了，按 R 重开")
		return {"ok": false}
	if battle.current != Battle3D.PLAYER:
		_toast("猫还在动筷")
		return {"ok": false}
	var res := battle.feed(Battle3D.PLAYER, target)
	if not res["ok"]:
		_toast(str(res["reason"]))
		return res
	presenter.play(res["events"])
	presenter.refresh()
	_refresh_hud()
	if battle.over:
		_show_over()
	elif ai_enabled and battle.current == Battle3D.AI:
		_run_ai()
	return res

# ---------------------------------------------------------------- 猫的回合

func _run_ai() -> void:
	if _ai_busy or battle.over:
		return
	_ai_busy = true
	dio.set_turn(Battle3D.AI)
	_ai_loop()

func _ai_loop() -> void:
	var steps := 0
	while not battle.over and battle.current == Battle3D.AI and steps < AI_MAX_STEPS:
		steps += 1
		await get_tree().create_timer(AI_DELAY).timeout
		if battle.over or battle.current != Battle3D.AI:
			break
		var d := Ai3D.next_decision(battle, rng)
		var res: Dictionary
		if str(d["action"]) == "card":
			res = battle.apply(Battle3D.AI, str(d["card"]), str(d["target"]), d.get("options", {}))
		else:
			res = battle.feed(Battle3D.AI, int(d["target"]))
		if not res["ok"]:
			break
		presenter.play(res["events"])
		presenter.refresh()
		_refresh_hud()
	_ai_busy = false
	if battle.over:
		_show_over()
	else:
		dio.set_turn(battle.current)
		_refresh_hud()

func _show_over() -> void:
	var player_wins := battle.winner == Battle3D.PLAYER
	label_over.text = "猫炸了 —— 你赢了\n按 R 再来一局" if player_wins else "你被撑死 —— 猫赢了\n按 R 再来一局"
	label_over.visible = true
	## 赢了猫气疯（疯批绿光），输了猫得意（乖巧暖光）。
	dio.set_mood("debt" if player_wins else "sweet", true)
	_refresh_hud()

# ---------------------------------------------------------------- HUD 刷新

func _refresh_hud() -> void:
	var my_turn := battle.current == Battle3D.PLAYER and not battle.over
	_rebuild_hand(my_turn)
	for child in feed_box.get_children():
		if child is Button:
			(child as Button).disabled = not my_turn
	if dio.props != null:
		dio.props.sync(battle)

func _rebuild_hand(interactive: bool) -> void:
	for child in hand_box.get_children():
		hand_box.remove_child(child)
		child.queue_free()
	var hand: Array = battle.hands[Battle3D.PLAYER]
	if hand.is_empty():
		return
	for i in hand.size():
		var card_id := str(hand[i])
		var spec := CardDB.get_card(card_id)
		var btn := _make_button("%d · %s" % [i + 1, spec.label if spec != null else card_id])
		if spec == null:
			btn.disabled = true
			hand_box.add_child(btn)
			continue
		btn.tooltip_text = spec.note
		var gate := battle.can_apply(Battle3D.PLAYER, card_id, str(spec.targets[0]))
		btn.disabled = not interactive or not bool(gate.get("ok", false))
		if not bool(gate.get("ok", false)):
			btn.tooltip_text = str(gate.get("reason", ""))
		btn.pressed.connect(_apply_card.bind(i))
		hand_box.add_child(btn)

# ---------------------------------------------------------------- 出错提示

func _toast(text: String) -> void:
	if text.is_empty() or label_toast == null:
		return
	label_toast.text = text
	label_toast.modulate.a = 1.0
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.6)
	_toast_tween.tween_property(label_toast, "modulate:a", 0.0, 0.9)


# ---------------------------------------------------------------- 输入

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key := (event as InputEventKey).keycode
	match key:
		KEY_SPACE:
			feed_self()
		KEY_ENTER, KEY_KP_ENTER:
			feed_cat()
		KEY_R:
			restart()
		KEY_1, KEY_2, KEY_3, KEY_4:
			_apply_card(key - KEY_1)
