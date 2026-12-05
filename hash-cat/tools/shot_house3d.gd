extends SceneTree
## HOUSE3D 抓图：把真实流程跑起来，**等到某一拍**自动抓一张 —— 用来核对「镜头 / 灯 /
## 数字 / 子弹位置」这些只能在画面里看出来的东西。
##
##   & $env:GODOT_PATH --path . --script res://tools/shot_house3d.gd -- --shot=<绝对路径> --when=board --auto3d --seed=7
##
## --when=board  计分机中间翻出局号的那一刻（看 "-"→"1"、血量、灯）
## --when=ammo   弹药盒里第一发子弹落进槽位的那一刻（看有没有穿模）
## --fast=<n>    时间加速（默认 6）：实机抓图不用真等十几秒
## --auto3d      让 HouseGame 自己往下演（不点鼠标也能到装填 / 开炮）
##
## ⚠️ 不要加 --headless：headless 是假渲染，抓出来是黑图。

var _out := "res://shots/house3d.png"
var _when := "board"
var _fast := 6.0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s := str(a)
		if s.begins_with("--shot="):
			_out = s.substr(7)
		elif s.begins_with("--when="):
			_when = s.substr(7)
		elif s.begins_with("--fast="):
			_fast = float(s.substr(7))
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
	var con := node.get_node_or_null("Props/Contract")
	if con != null and _when != "contract" and _when != "contract_zoom":
		con.set("enabled", false)        # 截图不等玩家签字
	Engine.time_scale = maxf(_fast, 1.0)    # 抓图不用真等十几秒
	var board := node.get_node_or_null("Scoreboard")
	var ok := await _wait_until(func() -> bool: return _moment(node, board), 6000)
	Engine.time_scale = 1.0
	if not ok:
		push_error("[shot] 等到 %s 都没出现" % _when)
		quit(1)
		return
	for i in 3:                             # 让这一拍真的画出来
		await process_frame
	await RenderingServer.frame_post_draw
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


## 「那一拍」到了吗。
func _moment(node: Node, board) -> bool:
	if board == null or not is_instance_valid(board):
		return false
	match _when:
		"board":
			return str(board.call("round_text")) != "-"
		"ammo":
			var pres := node.get_node_or_null("Presenter")
			if pres == null:
				return false
			var ammo = pres.get("_ammo")
			if ammo == null:
				return false
			# 等**盖子翻开**（不是「子弹可见」）：现在是先摆好 → 再开盖，
			# 子弹一变可见就抓，拍到的还是合着的盒子。
			var lid = ammo.get("_lid")
			if lid == null:
				return false
			return absf((lid as Node3D).rotation.x) > 1.2
		"contract":
			var cn := node.get_node_or_null("Props/Contract")
			return cn != null and bool(cn.call("is_showing")) and not bool(cn.call("is_near"))      ## 远处：纸摊在桌上
		"contract_zoom":
			var cz := node.get_node_or_null("Props/Contract")
			return cz != null and bool(cz.call("is_near"))
	return false


func _wait_until(cond: Callable, frames: int) -> bool:
	for i in frames:
		if bool(cond.call()):
			return true
		await process_frame
	return false
