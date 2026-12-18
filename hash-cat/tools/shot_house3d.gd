extends SceneTree
## HOUSE3D 抓图：把真实流程跑起来，**等到某一拍**自动抓一张 —— 用来核对「镜头 / 灯 /
## 数字 / 子弹位置」这些只能在画面里看出来的东西。
##
##   .\tools\godot.ps1 --script res://tools/shot_house3d.gd -- --shot=shots/over.png --when=board --auto3d --seed=7
##
## --when=board  计分机中间翻出局号的那一刻（看 "-"→"1"、血量、灯）
## --when=ammo   弹药盒里第一发子弹落进槽位的那一刻（看有没有穿模）
## --when=load   灯排第一颗亮起（看灯珠尺寸 / 颜色）
## --when=box_off 装填末尾：**回到座位**、盒子在视野右下角开着盖（默认那条路，不聚焦）
## --when=red_cross 大红叉：那一发已退出盒子、灯排正亮出真色（看「少了一发」和「灯上是哪个色」对不对得上）
## --when=foe_board 你把猫打死那一拍：镜头正停在计分机前、它那一格已经是 0（受击→看板跟更新）
## --when=refill   局内换弹之后：新牌散在中间、旧牌还在自己那一排（没被打回中间重摆）
## --when=overflow 道具格满了：多出来、马上就没的那几张摆在桌上（指上去会推近一点点）
## --when=items  道具那两排：自己架一台临时机位俯看（配 --debug-items 或单独用都行）。
##               两侧各摆 7 件 → 看「正面朝谁、长件有没有压到邻格」。
##               **不等游戏流程**：等镜头坐到位时牌已经被真的发牌洗过一遍了。
## --when=entry  刚进屋、黑幕还在渐亮（看屏幕上有没有「醒了？」/「这一桌：经典 · 三局」那一段）
## --when=over   **整场结束那一屏**：结算终端（标题 + 实弹空包 / 谁挨多少 / 道具 / 用时）。
##               配 --auto3d 自动打到终局；这一条会顺手把 `auto_restart` 关掉
##               （不然它 0.6 秒就自己点掉「再来一场」），并**等正文逐行打完**才拍。
##               一整场要跑好几分钟，把 --fast 加大（例如 --fast=12）。
## --from=boot   模拟"从开始页进来"（GameSession.mode_picked = true · 经典）—— --when=entry 要配它
## --fast=<n>    时间加速（默认 6）：实机抓图不用真等十几秒
## --auto3d      让 HouseGame 自己往下演（不点鼠标也能到装填 / 开炮）
## --lines=first 台词恒取每个池子的第一条（**抓图建议加**：不然每次跑出来的字幕都不一样）
## --esc=<0~1>   把「长按 Esc 回主界面」那条提示点亮到这个进度再拍（平时它是不画的）
## --twice       按「Esc 回主界面再进屋」的方式重建一次猫（抓「第二次进屋猫有没有头」）
##
## ⚠️ 不要加 --headless：headless 是假渲染，抓出来是黑图。

const GameSession = preload("res://scripts/game_session.gd")

var _out := "res://shots/house3d.png"
var _when := "board"
var _view := "near"     ## --view=near / far：--when=items 从谁那一侧拍（far = 猫的视角）
var _fast := 6.0
var _from_boot := false
var _esc := -1.0        ## --esc=<0~1>：把「长按 Esc」的提示点亮到这个进度再拍（核对提示位置用）
var _twice := false     ## --twice：按「Esc 回主界面再进屋」的方式重建一次猫（二次实例化回归眼）


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s := str(a)
		if s.begins_with("--shot="):
			_out = s.substr(7)
		elif s.begins_with("--when="):
			_when = s.substr(7)
		elif s.begins_with("--fast="):
			_fast = float(s.substr(7))
		elif s == "--from=boot":
			_from_boot = true
		elif s.begins_with("--esc="):
			_esc = float(s.substr(6))
		elif s.begins_with("--view="):
			_view = s.substr(7)
		elif s == "--twice":
			_twice = true
	# 从开始页进来：模式是玩家在 TerminalBoot 那三个按钮上选的 → 屋里「醒来」整段不演。
	# 必须在 add_child（_ready 读这两个标记）之前置好。
	if _from_boot:
		GameSession.mode_picked = true
		GameSession.mode = RunRules.Kind.CLASSIC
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
	# --twice：把猫按「Esc 回主界面再进屋」的方式重建一遍（释放 + 重新实例化）。
	# 那个 bug 的表现正是第二次进屋时猫以「无头」状态出现 —— 头部枢轴的锚点从
	# 已经被改写过的共享 Animation 里读不到，沉到脚底（包围盒也会跟着量矮）。
	if _twice:
		var game := node.get_node_or_null("Game")
		var old := node.get_node_or_null("Cat")
		if game != null and old != null:
			node.remove_child(old)
			old.free()
			var cat2: Node3D = (load("res://scripts/scene3d/cat_actor.gd") as Script).new()
			cat2.name = "Cat"
			node.add_child(cat2)
			game.set("_cat", cat2)
			cat2.call("prepare_entrance")   # 和第一次进屋一样：先站到柜子边
	var con := node.get_node_or_null("Props/Contract")
	if con != null and _when != "contract" and _when != "contract_zoom":
		con.set("enabled", false)        # 截图不等玩家签字
	# --when=items：不看流程，直接摆两排 + 自己架机位拍。
	if _when == "items":
		await _shoot_items(node)
		return
	# --when=entry：关掉进场（不等玩家点门），直接坐到位上 —— 要拍的就是"落座那一刻屏上有没有字"。
	if _when == "entry":
		var en := node.get_node_or_null("Entry")
		if en != null:
			en.set("enabled", false)
		var rig0 := node.get_node_or_null("Cameras/CamRig")
		if rig0 is Camera3D:
			(rig0 as Camera3D).make_current()
			if rig0.has_method("goto_seat"):
				rig0.call("goto_seat", 0.0)      ## 0 秒 = 立刻坐正，不拍运镜
	# --when=over：整场要打到结算终端。**必须先把「自动点再来一场」关掉** ——
	# 默认那一下只停 0.6 秒，等我们按快门的时候幕已经没了。
	# （关的是 HouseGame 的 auto_restart：--auto3d 还在，它照旧自己打牌。）
	if _when == "over":
		node.set("auto_restart", false)
	# 「刚进屋」那一拍本身只有 2.5 秒（eye_open）：跟着加速就抓不稳，固定 1×。
	Engine.time_scale = 1.0 if _when == "entry" else maxf(_fast, 1.0)    # 抓图不用真等十几秒
	var board := node.get_node_or_null("Scoreboard")
	# 帧预算：一整场（over）要跑好几分钟，单独放宽；别的一拍都是几秒内的事。
	var budget := 60000 if _when == "over" else 6000
	var ok := await _wait_until(func() -> bool: return _moment(node, board), budget)
	Engine.time_scale = 1.0
	if not ok:
		push_error("[shot] 等到 %s 都没出现" % _when)
		quit(1)
		return
	# --esc=<0~1>：把「长按 Esc 回主界面」的提示点亮再拍。
	# 这条提示平时是不画的（屏幕上零文字），不注入就什么都拍不到。
	# 光条长度 = 进度，所以 0.6 正好是「按住一半多」的样子。
	if _esc >= 0.0:
		var hud_esc := node.get_node_or_null("Hud")
		if hud_esc != null:
			hud_esc.call("set_esc_hint", true, clampf(_esc, 0.0, 1.0))
	for i in 3:                             # 让这一拍真的画出来
		await process_frame
	await RenderingServer.frame_post_draw
	await _save()


## 拍完存盘 + 退出（`--when=items` 那条支路也用它）。
func _save() -> void:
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


## `--when=items`：两侧各摆 7 件，自己架一台俯视机位拍。
##
## 为什么不走游戏流程：镜头要等入场运镜（约 5.9s）才坐到位，那时 HouseGame 已经
## 真的发过牌、把桌子洗过一遍了 —— 拍到的是「发牌」不是「摆好的两排」。
## 这里直接把两排摆满（set_hand 是瞬时的，不走 tween），再压住时间，免得流程插进来。
func _shoot_items(node: Node) -> void:
	var cv := node.get_node_or_null("CardsView")
	if cv == null:
		push_error("[shot] 没有 CardsView 节点")
		quit(1)
		return
	Engine.time_scale = 0.01         ## 冻住演出：set_hand 是瞬时的，不需要时间走
	var ids := ["tissue", "gum", "butter", "gloves", "red_cross", "sausage", "headphones"]
	cv.call("set_hand", 0, ids)
	cv.call("set_hand", 1, ids)
	var cam := Camera3D.new()
	cam.name = "ShotCam"
	cam.fov = 46.0
	node.add_child(cam)
	# 近侧 = 你自己低头看那两排；远侧 = 模拟猫探身看它自己那排（--view=far）。
	# 远侧机位不能真放到椅背上：猫就坐在 z=-1.12，放到那儿会穿进它身体里，
	# 所以用「探身到桌沿」的高度，正好是它伸手能拿到的距离。
	if _view == "far":
		cam.global_position = Vector3(0.0, 1.30, -0.80)
		cam.look_at(Vector3(0.0, 0.751, -0.30), Vector3.UP)
	else:
		cam.global_position = Vector3(0.0, 1.62, 1.10)
		cam.look_at(Vector3(0.0, 0.751, 0.0), Vector3.UP)
	cam.make_current()
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	Engine.time_scale = 1.0
	await _save()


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
		## 合同凑近：**镜头要真的到纸正上方**才拍。
		## `is_near()` 在第一下点击的瞬间就 true（"直接进可签，不等镜头"），
		## 那时运镜才刚开始 —— 拍到的是半路视角，纸上的字还看不清。
		"contract_zoom":
			var cz := node.get_node_or_null("Props/Contract")
			if cz == null or not bool(cz.call("is_near")):
				return false
			var prz := node.get_node_or_null("Presenter")
			var camz := node.get_viewport().get_camera_3d()
			if prz == null or camz == null:
				return false
			var want := float(prz.get("contract_height"))
			return camz.global_position.distance_to((cz as Node3D).global_position) < want + 0.06
		## 计分机灯排已经点亮（装填开始后第一颗亮起）—— 看"灯珠尺寸 / 颜色"够不够清楚。
		"load":
			return int(board.call("lit_count")) > 0
		## 装填末尾：**已经回到座位**、盒子在视野右下角开着盖 ——
		## 看它在画里够不够显眼（默认那条路：盒子不聚焦，不切 CamAmmo）。
		## `HouseGame.ammo_box_in_load = false` 时这条永远等不到（盒子演在开局），正常。
		"box_off":
			var pbox := node.get_node_or_null("Presenter")
			if pbox == null:
				return false
			var abox = pbox.get("_ammo")
			if abox == null:
				return false
			var lbox = abox.get("_lid")
			if lbox == null or absf((lbox as Node3D).rotation.x) < 1.2:
				return false
			var rig := node.get_node_or_null("Cameras/CamRig")
			if rig == null:
				return false
			var seat_t: Transform3D = rig.get("_seat")
			return (rig as Node3D).global_position.distance_to(seat_t.origin) < 0.3
		## 私知高亮那一拍（手套 / 耳机 / 火腿肠）—— 看"那颗更亮的"能不能一眼指出来。
		"gloves":
			return int(board.get("private_lit")) >= 0
		## 大红叉：那一发已经弹出盒子（盒子里比装填时少了）、灯排正亮出**真色**。
		## 这一刻能同时看到「盒子里少了一发」和「灯上是哪个颜色」——
		## 这一拍的全部信息就是这两件事能不能一眼对上。
		##
		## 不再看「第 0 颗灯」：开炮也会从盒子里拿走一发、也会熄灭最左边那颗灯
		##（2026-12：灯灭一颗 = 盒子里少一颗），所以正在揭晓的是 `first_lit()` 那一颗。
		"red_cross":
			var prc := node.get_node_or_null("Presenter")
			if prc == null:
				return false
			var arc = prc.get("_ammo")
			if arc == null:
				return false
			var alive_rc: Array = arc.get("_alive")
			if alive_rc == null or int(arc.get("_loaded")) <= 0 \
					or alive_rc.size() >= int(arc.get("_loaded")):
				return false
			var lit_rc := int(board.call("first_lit"))
			return lit_rc >= 0 and int(board.call("lamp_state", lit_rc)) != 0
		## 刚进屋、黑幕还在渐亮（配 --from=boot 才有意义）。
		## 有「醒来」那一拍时，这里看到的是纯黑压着「醒了？/这一桌：经典 · 三局」；
		## 清掉之后只剩均匀渐亮，屏上没有任何字 —— 这就是"不晕"的证据。
		"entry":
			var hud_e := node.get_node_or_null("Hud")
			if hud_e == null:
				return false
			if str(hud_e.call("current_key")) != "":
				return false             ## 已经开口了就不是"刚进屋"那一拍
			var a := float(hud_e.call("blackout_alpha"))
			return a > 0.15 and a < 0.9
		## 整场结束那一屏 = 结算终端。**要等正文打完**：`show_terminal_result()` 是逐行打字，
		## 刚摆出来那一刻屏上只有标题和第一行，拍早了等于拍了个空屏。
		## 遮罩上的字 / 按钮全在，标题是「恭喜 / 哈尽了 / 终局」（有报号时带 "#N ·"）。
		"over":
			var hud_o := node.get_node_or_null("Hud")
			if hud_o == null or not bool(hud_o.call("overlay_visible")):
				return false
			return bool(hud_o.call("overlay_typing_done"))
		## 猫被打死那一拍：猫那一格已经是 0、而镜头正停在计分机前面。
		## 此刻能同时看到「受击之后数字跟着更新」和「我还站在板子前」——
		## 这一拍以前根本不存在（数字是在炮口机位上偷偷改的）。
		"foe_board":
			if int(board.call("hp_of", 1)) > 0:
				return false
			var dirf = node.get_node_or_null("Director")
			if dirf == null:
				return false
			var shotf = dirf.call("find_shot", &"count")
			var camc: Camera3D = dirf.call("camera_for", shotf) if shotf != null else null
			var camn := node.get_viewport().get_camera_3d()
			if camc == null or camn == null:
				return false
			return camn.global_position.distance_to(camc.global_position) < 0.08
		## 局内换弹之后：**新牌散在中间、旧牌还在自己那一排**（没被打回中间重摆）。
		"refill":
			var cvr = node.get_node_or_null("CardsView")
			if cvr == null:
				return false
			return int(cvr.call("pending_count")) > 0 and int(cvr.call("hand_count", 0)) > 0
		## 道具格满了：多出来、留不住的那几张摆在桌上（马上就没）。
		"overflow":
			var cvo = node.get_node_or_null("CardsView")
			return cvo != null and int(cvo.call("overflow_count")) > 0
	return false


func _wait_until(cond: Callable, frames: int) -> bool:
	for i in frames:
		if bool(cond.call()):
			return true
		await process_frame
	return false
