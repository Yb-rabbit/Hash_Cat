extends SceneTree
## 「进屋那一帧的点击」自检：猫的入场信号必须在 _ready 里就挂上。
## godot --headless --path . --script res://tests/test_house_entry.gd
## 退出码 0 = 全部通过。
##
## 背景（玩家实机反馈）：经典模式要先一路点着过 2D 教程，手没停就切进 HOUSE3D →
## 猫的模型没能准确入场（站在东墙柜子边，没跑进桌子、没钻出来坐稳）。
##
## 原因：HouseEntry 在 `_input()` 里认左键（house_entry.gd），而 HouseGame 原来要等
## `_await_entry()` 头顶那句 `await get_tree().process_frame` 之后才
## `connect("intro_started", _on_entry_intro_started)` —— 那一帧里（输入先分发、idle 后跑）
## 落进来的点击会把 `intro_started` 发给空气：镜头照飞、流程照走，可
## `cat_actor.play_entrance()` 永不调用 → 猫一直停在 `prepare_entrance()` 摆的柜子边。
##
## 这一份只守两条：
##   ① 走过 `_ready` 之后（**不 await** 就查）`intro_started` 已经挂上
##   ② 「进屋同一帧」来的那一下左键真的把猫的入场叫起来（`_enter_tw` 非空）

const SCENE_PATH := "res://scenes/HOUSE3D.tscn"

var fails := 0
var checks := 0


func _initialize() -> void:
	_run()


func _check(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("  PASS  " + label)
	else:
		fails += 1
		printerr("  FAIL  " + label)


func _finish() -> void:
	# 和 test_house3d 同一套收尾：Sfx / Music 的 playback 由混音线程按真实时间回收。
	Sfx.teardown()
	Music.teardown()
	OS.delay_msec(250)
	print("--------------------------------")
	print("检查 %d 项，失败 %d 项" % [checks, fails])
	quit(0 if fails == 0 else 1)


func _run() -> void:
	Input.use_accumulated_input = false          ## 模拟的鼠标事件要立刻分发
	print("== 恶猫转盘 · 进屋那一帧的点击（猫的入场）==")
	# 先让一帧：`_initialize()` 里树还没起、`add_child` 不会当场跑 `_ready`
	#（和 test_house3d 里那句 `await process_frame` 同一个原因）。
	# 等这一帧过去，下面 `add_child` 就是**同步**跑完 `_ready` —— 和正式切场景一模一样。
	await process_frame
	var packed := load(SCENE_PATH) as PackedScene
	_check(packed != null, "场景可加载")
	if packed == null:
		_finish()
		return
	var g = packed.instantiate()
	# 只关演出（进场立刻跑完）；**Entry 留着** —— 要测的就是它
	var pres := g.get_node_or_null("Presenter")
	if pres != null:
		pres.set("anim", false)
	var con := g.get_node_or_null("Props/Contract")
	if con != null:
		con.set("enabled", false)
	var hud := g.get_node_or_null("Hud")
	if hud != null:
		hud.call("debug_fast")
	var rig := g.get_node_or_null("Cameras/CamRig")
	if rig != null:
		rig.set("anim", false)
		rig.set("breathe", false)
	var game := g.get_node_or_null("Game")
	var entry := g.get_node_or_null("Entry")
	var cat := g.get_node_or_null("Cat")
	if game != null:
		game.set("entry_quiet", 0.0)
		game.set("round_pause", 0.0)
	_check(entry != null and cat != null and game != null, "接线：Entry / Cat / Game 都在")
	if entry == null or cat == null or game == null:
		g.free()
		_finish()
		return

	get_root().add_child(g)
	current_scene = g
	# ⚠ 这里**故意不 await**：这是「点着点着穿过场景切换」那一下落在屋里第一帧的同一时刻。
	_check(entry.is_connected("intro_started", Callable(game, "_on_entry_intro_started")),
		"进屋第一帧就查：intro_started 已在 _ready 里挂上（不是等下一帧）")
	_check(not bool(cat.call("is_seated")), "进屋：猫先站在柜子边（prepare_entrance 已把它摆好）")

	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = Vector2(640.0, 360.0)
	get_root().push_input(ev)
	_check(bool(entry.call("is_done")), "进屋同一帧的左键：进场开播了（entry.is_done）")
	_check(cat.get("_enter_tw") != null,
		"进屋同一帧的左键：猫的入场被叫起来了（play_entrance → _enter_tw 非空）")
	_check(not bool(cat.call("is_seated")), "猫的入场正在跑（还没坐稳）")

	# 收尾：把屋子放掉，别让进场的协程 / tween 留在树上
	g.queue_free()
	await process_frame
	await process_frame
	_finish()
