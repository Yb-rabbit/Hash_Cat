extends SceneTree

## 排版自检用：**不真打一整场**，直接把结算终端摆出来拍照。
## 真打一场要几分钟（`shot_house3d.gd --when=over`），而这一屏的排版只跟 body 行数 /
## `house_hud.overlay_size` 有关 —— 改文案、改字号、改面板高度时用这个几秒就能看图。
## 用法：
##   godot --path . --script res://tools/_shot_over_fake.gd -- --shot=./shots/over_lose.png
##   godot --path . --script res://tools/_shot_over_fake.gd -- --shot=./shots/over_win.png --win
##   godot --path . --script res://tools/_shot_over_fake.gd -- --shot=./shots/over_win.png --win --crane
##   godot --path . --script res://tools/_shot_over_fake.gd -- --shot=./shots/ask.png --ask
##
## ⚠️ 不要加 --headless：headless 是假渲染，抓出来是黑图。

var _out := "res://shots/over_end.png"
## 跨场景状态（`scripts/game_session.gd` 故意没有 `class_name`，用 preload 拿）。
const GameSession = preload("res://scripts/game_session.gd")
var _win := false
## 结算抬升之后的构图：把眼线相机直接摆到 CamOverview（几秒出图，不用等那 10 秒）。
var _crane := false
## 「继续 / 收手」那张卡（无尽三连胜那一屏），不是结算终端。
var _ask := false
## 只抬到全景、**不摆幕**：那才是玩家抬头那 10 秒真正看到的画面
##（幕落下来之后有 74% 压暗，全景就只剩轮廓了 —— 两张图要分开看）。
var _bare := false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s := str(a)
		if s.begins_with("--shot="):
			_out = s.substr(7)
		elif s == "--win":
			_win = true
		elif s == "--crane":
			_crane = true
		elif s == "--ask":
			_ask = true
		elif s == "--bare":
			_bare = true
	## 冒充「开始页已经选过经典」：不然窗口里 `house_game._wake_up()` 会弹
	## 「经典 · 三局 / 无尽 · 不限局」那张卡（headless 本来就会跳过，窗口里会拍进去）。
	GameSession.mode_picked = true
	GameSession.mode = 0
	var ps := load("res://scenes/HOUSE3D.tscn") as PackedScene
	if ps == null:
		push_error("[shot] HOUSE3D.tscn 打不开")
		quit(1)
		return
	var node := ps.instantiate()
	root.add_child(node)
	current_scene = node
	_run(node)


func _run(node: Node) -> void:
	await process_frame                     # 等 _ready 全部跑完
	# 进场不演、直接坐正：结算幕要的是正面视角（同 --when=entry 那套）。
	var en := node.get_node_or_null("Entry")
	if en != null:
		en.set("enabled", false)
	var rig := node.get_node_or_null("Cameras/CamRig")
	if rig is Camera3D:
		(rig as Camera3D).make_current()
		if rig.has_method("goto_seat") and not _crane:
			rig.call("goto_seat", 0.0)
		# --crane：直接坐到 overview 那台机位（= 那 10 秒抬完之后的样子）。
		# 摆幕之前就位，所以图和实机「抬到位 → 幕落下」完全一致。
		if _crane:
			var cam := node.get_node_or_null("Cameras/CamOverview") as Camera3D
			if cam != null and rig.has_method("adopt"):
				rig.call("adopt", cam)
				rig.call("breathe_to", 2.2)
	node.set("auto_restart", false)
	# 合同**留着**（不签）：不签就永远不开局，底下不会有人偷偷把幕收掉。
	await process_frame
	await process_frame
	var hud = node.get_node_or_null("Hud")
	if hud == null:
		push_error("[shot] 找不到 Hud")
		quit(1)
		return
	## 「从黑里睁眼」那一下（`_mode_from_boot` 会压黑 1.0 再渐亮）别把图拍成黑屏。
	hud.call("set_blackout", 0.0, 0.0)
	hud.call("hide_choice")
	if _ask:
		## 「继续 / 收手」那张卡（无尽三连胜那一屏）：没有打字动画，摆出来就能拍。
		hud.call("show_choice", "三连胜", "撑到第 8 轮。还要更多鱼干，还是收手？",
			PackedStringArray(["要更多鱼干", "收手 · 结算"]))
		for i in 4:
			await process_frame
	elif _bare:
		pass                                ## 幕不摆：只有抬到全景的那个画面
	else:
		hud.call("show_terminal_result", _stats())
		var t0 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < 8000:
			if bool(hud.call("overlay_typing_done")):
				break
			await process_frame
	for i in 3:                             # 让这一拍真的画出来
		await process_frame
	await RenderingServer.frame_post_draw
	if bool(hud.has_method("overlay_rects")):
		print("[shot] rects=", hud.call("overlay_rects"))
	# 排版数字：内容有没有被挤出面板（Label 不裁剪，溢出就画到框外）。
	# 通关那一幕主按钮是**藏起来的**、底下多一行小字 —— 所以量的是看得见的那几块，
	# 底边取「按钮 / 小字」里更靠下的那个。
	var body: Label = hud.get("_overlay_body")
	var title: Label = hud.get("_overlay_title")
	var btn: Button = hud.get("_overlay_btn")
	var note: Label = hud.get("_overlay_note")
	if body != null and title != null and btn != null and not _ask and not _bare:
		var panel: Control = title.get_parent().get_parent() as Control
		var bottom := btn.get_global_rect().end.y
		print("[shot] viewport=", root.size, " panel_size=", hud.get("overlay_size"))
		print("[shot] panel r=", panel.get_global_rect() if panel != null else Rect2())
		print("[shot] title r=", title.get_global_rect(), " min=", title.get_minimum_size())
		print("[shot] body  r=", body.get_global_rect(), " min=", body.get_minimum_size())
		print("[shot] btn   visible=", btn.visible, " r=", btn.get_global_rect(),
			" min=", btn.get_minimum_size())
		if note != null and note.visible:
			print("[shot] note  r=", note.get_global_rect(), " text=", note.text)
			bottom = maxf(bottom, note.get_global_rect().end.y)
		if panel != null:
			var need := (bottom - title.get_global_rect().position.y)
			print("[shot] 内容高=%.1f / 面板内高=%.1f → %s" % [
				need, panel.get_global_rect().size.y,
				"放得下" if need <= panel.get_global_rect().size.y else "溢出"])
	var img := root.get_texture().get_image()
	if img == null or img.is_empty():
		push_error("[shot] 抓不到画面（是不是带了 --headless？）")
		quit(1)
		return
	var abs_path := _out
	if abs_path.begins_with("res://"):
		abs_path = ProjectSettings.globalize_path(abs_path)
	DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
	var err := img.save_png(abs_path)
	print("[shot] %s → %s" % [abs_path, "ok" if err == OK else str(err)])
	quit(0 if err == OK else 1)


func _stats() -> Dictionary:
	var hp := [2, 0] if _win else [0, 6]
	return {
		"cleared": _win,
		"failed": not _win,
		"serial": 12,
		"shots": 9,
		"expired": 4,
		"fresh": 5,
		"at_self": 2,
		"at_enemy": 7,
		"taken_player": 1,
		"taken_cat": 4,
		"items_player": "纸巾 2 × 手套 1",
		"items_cat": "—",
		"time": "3:41" if _win else "1:23",
		"hp": hp,
	}
