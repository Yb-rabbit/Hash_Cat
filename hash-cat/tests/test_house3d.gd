extends SceneTree
## HOUSE3D **流程**自检（headless）：godot --headless --path . --script res://tests/test_house3d.gd
## 退出码 0 = 全部通过。
##
## 查的全是「玩家看得到的那几步」，不是画面细节：
##   ① 坐下 → 计分机：中间 "-" → 局号 → 双方 0 → X（血格不许是空的）→ 才装填
##   ② 第 1、2 局输掉 = **被救回来**重打同一局（局号不动、血量归位、不摆结算幕）
##   ③ 第 3 局输掉 = 结算幕（无比分）；点按钮回到第 1 局
##   ④ 弹药盒：子弹**竖立 + 压扁**插在槽位上（盒内只有 0.030 深，弹长 0.052，
##      不压就顶穿盖子），底面贴内衬、顶不出盒口
##   ⑤ 局号只是「初始化工具」：点亮两侧血格之后收走，不做常驻悬浮
##   ⑥ 教学台词（该你了 / 点车）只第一局说一次；整场归零后标记要清掉

var fails := 0
var checks := 0
var _g = null

## 道具 / 卡位那两张数据表（下面「道具朝向」一段直接查它们，不抄数字）。
const HouseItemsRef := preload("res://scripts/scene3d/house_items.gd")
const SlotYawRef := preload("res://scripts/scene3d/house_slot_yaw.gd")


func _initialize() -> void:
	_run()


func _run() -> void:
	Input.use_accumulated_input = false          ## 自检要立刻分发模拟的鼠标事件
	print("== 恶猫转盘 · HOUSE3D 流程自检 ==")
	var packed := load("res://scenes/HOUSE3D.tscn") as PackedScene
	_check(packed != null, "场景可加载")
	if packed == null:
		_finish()
		return

	var g = packed.instantiate()
	# 演出全关、进门跳过：headless 下不能真等 8 秒装填（和 2D 的 anim = false 一个套路）。
	var entry := g.get_node_or_null("Entry")
	if entry != null:
		entry.set("enabled", false)
	var pres := g.get_node_or_null("Presenter")
	if pres != null:
		pres.set("anim", false)
	# 合同要玩家点，自检直接关掉（不然永远等不到第 1 局）
	var con := g.get_node_or_null("Props/Contract")
	if con != null:
		con.set("enabled", false)
	var hud := g.get_node_or_null("Hud")
	if hud != null:
		hud.call("debug_fast")     # 台词瞬出瞬收：只翻这一个开关，别各自改参数
	var rig := g.get_node_or_null("Cameras/CamRig")
	if rig != null:
		rig.set("anim", false)
		rig.set("breathe", false)
	var game_pre: HouseGame = g.get_node_or_null("Game")
	if game_pre != null:
		game_pre.set("entry_quiet", 0.0)     # 落座后那一秒静场也省掉
		game_pre.set("round_pause", 0.0)
	_g = g
	get_root().add_child(g)
	current_scene = g          # HouseAmmo 靠它按名字找桌子上的盒子（运行时挂的节点）
	await process_frame        # _initialize 里 add_child 的时候 _ready 还没跑，等一帧

	var game: HouseGame = g.get_node("Game")
	_check(game != null, "Game（流程驱动）在场景里")
	_g = game
	var flow: MatchFlow = game.match_flow
	_check(flow != null and flow.battle != null, "开局就有 Battle")

	# ---------------- ㉔ 进屋第一帧：坦克闸门就得立着
	# Battle 一建好就是 ACTION_SELECT / current = PLAYER（就是 ㉓ 那段抱怨的漏洞），而 `_busy`
	# 声明为 false、只由 `_begin_round` 置位 —— 第 1 局要走到「合同签完 → _begin_round」才立闸。
	# 于是**进屋 / 运镜 / 读合同这几十秒**点坦克四道闸全过：环亮、炮管抬起，再点环就真开炮，
	# 而那时装填还没演、手里一张道具都没有，这一炮还会自己走完 _after_shot（可能再发一次牌 /
	# 直接 _round_over），跟还在 await 的 _begin_round 抢戏。
	# 玩家原话：「坦克在合同签署之前没有『初始化』禁止使用，玩家在可能运镜过程中就点到坦克」。
	# ㉓ 那对断言只覆盖「_begin_round **之后**」（换局），这一对补的是「_begin_round **之前**」。
	_check(int(game.rounds_started) == 0, "㉔ 前提：这一段还在第 1 局开局之前（rounds_started = 0）")
	_check(game._busy, "㉔ 进屋第一帧就 _busy = true（初始化即禁用，不是等 _begin_round）")
	game._on_tank_pressed()
	_check(not game._armed and not bool(hud.get("_armed")),
		"㉔ 合同签之前点坦克：不亮环、不接这一下")
	if game._armed:
		# 闸门要是破了（这一版就是这么被抓住的）：把环和炮口收干净，别把后面几段带坏。
		# **别调 `_on_target_canceled()`** —— 它走 `_set_idle(true)`，会提前说 aim_hint / your_turn，
		# 把「摆完牌才说教学」那几条断言的时机一起搅乱（实测踩到过：第 87 行那条跟着假红）。
		game.call("_set_idle", false)
	var board: HouseScoreboard = g.get_node("Scoreboard")

	# ---------------- ① 开局：板子初始化 → 装填
	_check(await _wait_started(1), "第一局开完（走到发牌）")
	_check(board.round_text() == "1", "计分机中间翻到 1（坐下时是 -）")
	_check(int(board.hp_of(Rules.PLAYER)) == 2 and int(board.hp_of(Rules.AI)) == 2, "双方血量 0→2")
	_check(board.hp_visible(Rules.PLAYER) and board.hp_visible(Rules.AI), "血量数字真的显示着（0 不是隐藏）")
	var chamber: int = flow.battle.chamber.size()
	_check(board.lit_count() == chamber, "灯 = 本次装填 %d 发" % chamber)
	_check(not board.round_visible(), "局号初始化完就收走（不常驻悬浮）")

	# 教学台词：第一局说过（发牌完 _set_idle 才开口，给它几帧）
	await _wait_until(func() -> bool: return bool(hud.once_said(&"aim_hint")), 240)
	_check(hud.once_said(&"your_turn"), "开局教学：第一局说了「该你了。」")
	_check(hud.once_said(&"aim_hint"), "开局教学：第一局说了「点车。」")

	# 教学第三句：点了车之后猫才答（第一局）
	game._on_tank_pressed()
	_check(game._armed, "摆完牌点坦克：环亮起来（门只在开场演出期间关着）")
	await _wait_until(func() -> bool: return bool(hud.once_said(&"pick_target")), 240)
	_check(hud.once_said(&"pick_target"), "开局教学：点车之后说了「已调整至最蓬松状态……」")
	game._on_target_canceled()

	# ---------------- ㉕ 点选范围 = 车体真实轮廓（不是车底那个小圆）
	# 旧版：圆心 = `TANK_Root` 的原点（**履带底面 = 桌面**），半径 0.09 × 1.3 = 0.117 m；
	# 而车体 ×1.3 之后半宽 0.237 m、中心还比原点高 6.4 cm —— 车两侧 / 炮塔 / 炮管全在圈外，
	# 测试的同学报「坦克点选范围太有限」。可圆又**不能调大**：半径 0.24 m 会往下鼓到牌排上
	# （老 bug「选不到第八个格子」）。所以改成「车体包围盒 → 屏幕矩形」：横宽竖窄，正好绕开。
	var tk_rect: Rect2 = hud.call("tank_rect")
	_check(tk_rect.has_area() and tk_rect.size.x > 60.0,
		"坦克点选：车体矩形算得出来（%.0f×%.0f px）" % [tk_rect.size.x, tk_rect.size.y])
	_check(hud.in_tank(tk_rect.get_center()), "坦克点选：车体中心可点")
	_check(hud.in_tank(tk_rect.position + Vector2(3.0, 3.0)),
		"坦克点选：车体左上角可点（旧圆这里点不着）")
	_check(hud.in_tank(tk_rect.end - Vector2(3.0, 3.0)),
		"坦克点选：车体右下角可点（旧圆这里点不着）")
	_check(not hud.in_tank(tk_rect.get_center() + Vector2(0.0, -(tk_rect.size.y * 0.5 + 80.0))),
		"坦克点选：离开车体 80px 就不接（放宽也有度）")
	# 老 bug 的护栏：任何一个牌位都不能落进车体矩形（否则点牌 = 抬炮塔）
	var tk_cam := g.get_viewport().get_camera_3d()
	var tk_cards := g.get_node_or_null("CardsView")
	var tk_hits := 0
	var tk_near := 1e9
	for k in 8:
		var tk_xf: Transform3D = tk_cards.call("_slot_xf", Rules.PLAYER, k)
		var tk_sp := tk_cam.unproject_position(tk_xf.origin)
		if hud.in_tank(tk_sp):
			tk_hits += 1
		var tk_dx := maxf(maxf(tk_rect.position.x - tk_sp.x, tk_sp.x - tk_rect.end.x), 0.0)
		var tk_dy := maxf(maxf(tk_rect.position.y - tk_sp.y, tk_sp.y - tk_rect.end.y), 0.0)
		tk_near = minf(tk_near, Vector2(tk_dx, tk_dy).length())
	_check(tk_hits == 0,
		"坦克点选：8 个牌位一个都不在车体矩形里（守住「选不到第八格」）")
	_check(tk_near > 40.0, "坦克点选：最近的牌位离车体还有 %.0f px（不是擦边）" % tk_near)

	# ---------------- ④ 弹药盒：子弹竖立在槽位上
	var stage: Dictionary = flow.battle.stage_info()
	var n_fresh := int(stage.get("fresh", 0))
	var n_expired := int(stage.get("expired", 0))
	var ammo = pres.get("_ammo")
	_check(ammo != null and ammo.ok(), "弹药盒 8 发 / 8 槽全部接上")
	if ammo != null and ammo.ok():
		var rounds: Array = ammo.get("_rounds")
		var slots: Array = ammo.get("_slots")
		var floor_y := float(ammo.get("floor_y"))
		var live_mat = ammo.get("_live_mat")
		var shown := 0
		var off := 0.0
		var low := 1.0e9
		var high := -1.0e9
		var n_blank := 0
		var n_live := 0
		for k in rounds.size():
			var r := rounds[k] as MeshInstance3D
			if not r.visible:
				continue
			shown += 1
			var box: AABB = r.mesh.get_aabb()
			var c: Vector3 = r.transform * box.get_center()   # 旋转后的网格中心（盒子局部）
			var half_h: float = box.size.z * 0.5 * r.scale.z   # 长轴走 z（绕 X 立起来后才是高度）
			low = minf(low, c.y - half_h)
			high = maxf(high, c.y + half_h)
			var best := 1.0e9
			for s in slots:
				var sp: Vector3 = (s as Node3D).position
				best = minf(best, Vector2(c.x - sp.x, c.z - sp.z).length())
			off = maxf(off, best)
			if r.material_override != null and r.material_override == live_mat:
				n_live += 1
			else:
				n_blank += 1
		_check(shown == chamber, "盒里插着 %d 发（= 本次装填）" % shown)
		_check(off < 0.001, "每一发都对准某个槽位（最大偏移 %.4f m）" % off)
		_check(absf(low - floor_y) < 0.001, "子弹底面贴内衬（y=%.4f / 应为 %.4f）" % [low, floor_y])
		_check(high < 0.038, "子弹顶不出盒口（顶到 %.4f / 盒口 0.0380）→ 合盖不会切断" % high)
		_check(high - low <= 0.0305, "子弹整根装进盒内（高 %.4f / 内深 0.0300）" % (high - low))
		_check(n_blank == n_fresh and n_live == n_expired,
			"颜色对得上配比（空包 %d / 实弹 %d）" % [n_blank, n_live])

	# ---------------- ④½ 盒子跟着每一发走：灯灭一颗 = 盒子里少一颗
	# 2026-12 实机：打了几枪再开大红叉，盒子里还立着装填时的发数 →「剩余数量对不上」。
	# 根因是开炮从来不动盒子（只有大红叉的 eject_round 会拿）。这里钉住拿取本身：
	# 优先拿同色、没有同色也必须拿、拿空之后再拿要安安静静地返回 false。
	if ammo != null and ammo.ok():
		await ammo.call("present_sealed", 4, 3, 1)
		_check(_rounds_shown(ammo) == 4, "弹药盒：重铺 4 发（3 空包 / 1 实弹）")
		var live0 := _live_shown(ammo)
		_check(bool(ammo.call("consume_round", true)) and _rounds_shown(ammo) == 3,
			"弹药盒跟着开炮：拿走一发实弹（剩 %d 发）" % _rounds_shown(ammo))
		_check(live0 == 1 and _live_shown(ammo) == 0,
			"弹药盒跟着开炮：拿的是**同色**那一颗（实弹 1 → %d）" % _live_shown(ammo))
		_check(bool(ammo.call("consume_round", false)) and _rounds_shown(ammo) == 2,
			"弹药盒跟着开炮：再拿一发空包（剩 %d 发）" % _rounds_shown(ammo))
		# 盒子里已经没有实弹了 → 还说要拿实弹，也必须拿掉一颗（少拿就又和灯对不上）
		ammo.call("consume_round", true)
		_check(_rounds_shown(ammo) == 1,
			"弹药盒跟着开炮：没有同色也照拿（剩 %d 发）" % _rounds_shown(ammo))
		ammo.call("consume_round", false)
		_check(_rounds_shown(ammo) == 0 and not bool(ammo.call("consume_round", false)),
			"弹药盒跟着开炮：拿空之后再拿 → 静默 false（不报错、不刷日志）")
		ammo.call("eject_round", true)      # 空了再弹：跳过，不许崩
		_check(_rounds_shown(ammo) == 0, "弹药盒跟着开炮：空了之后大红叉也弹不出东西（不崩）")
		ammo.call("set_rounds", chamber, n_fresh, n_expired)
		_check(_rounds_shown(ammo) == chamber,
			"弹药盒：set_rounds 静默对齐新弹匣（%d 发）" % _rounds_shown(ammo))

		# ④¾ 大红叉弹完，**盒里剩下的配比**也得对（2026-12-18 玩家报「剩余的薄荷还不对」）：
		# 以前 eject_round 只弹 `_alive[0]`（最靠镜头那颗）再把它改色 —— 那颗要不是这次
		# 公开的真假，剩下配比就错一位（3 空包 + 1 实弹弹掉实弹 → 盒里该剩 3 空包，却成了
		# 2 空包 + 1 实弹）。修法：开缝前先跟同色那颗对调颜色。`_rng` 不固定种子 → 多铺几次防偶发。
		var rc_bad := 0
		var rc_n := 4
		for _k in rc_n:
			await ammo.call("present_sealed", 4, 3, 1)
			await ammo.call("eject_round", true)          # 弹掉唯一那颗实弹
			if not (_rounds_shown(ammo) == 3 and _live_shown(ammo) == 0):
				rc_bad += 1
		_check(rc_bad == 0,
			"大红叉弹的是**同色**那一颗：3 空包 + 1 实弹里弹掉实弹 → 剩 3 空包（%d 次重铺里错 %d 次）" % [rc_n, rc_bad])
		await ammo.call("present_sealed", 4, 2, 2)
		await ammo.call("eject_round", false)             # 弹掉一发空包 → 实弹一颗没少
		_check(_rounds_shown(ammo) == 3 and _live_shown(ammo) == 2,
			"大红叉弹的是**同色**那一颗：2 空包 + 2 实弹里弹掉空包 → 剩 1 空包 + 2 实弹（实得实弹 %d）" % _live_shown(ammo))
		await ammo.call("present_sealed", 3, 3, 0)        # 盒里一颗实弹都没有
		await ammo.call("eject_round", true)
		_check(_rounds_shown(ammo) == 2 and _live_shown(ammo) == 0,
			"大红叉：盒里没有这个色也照弹（剩 %d 发，不崩）" % _rounds_shown(ammo))
		ammo.call("set_rounds", chamber, n_fresh, n_expired)   # 还原给后面的段落

	# ---------------- ② 第 1 局输掉 = 被救回来
	var b0 = flow.battle
	flow.on_round_ended({"winner": Rules.AI, "hp": [0, b0.hp_max], "hp_max": b0.hp_max})
	_check(flow.revived and not flow.over and not flow.failed, "第 1 局输：被救回来，整场不结束")
	_check(int(flow.score[Rules.AI]) == 0, "被救回来的那一局不记局分")
	game._round_over()
	_check(await _wait_started(2), "被救回来后重新开了一局（又发牌了）")
	_check(flow.round_index == 1, "局号不动：还是第 1 局")
	_check(flow.battle != b0, "换了新的 Battle（重打，不是接着打）")
	_check(board.round_text() == "1", "计分机中间还是 1")
	_check(int(board.hp_of(Rules.PLAYER)) == flow.battle.hp_max, "血量归位到本局上限")
	_check(not hud.overlay_visible(), "救回不摆结算幕")

	# ---------------- ③ 换局：板子 1→2→3、血量 2→4→6
	flow.on_round_ended({"winner": Rules.PLAYER, "hp": [2, 0], "hp_max": 2})
	_check(not flow.over and not flow.revived, "赢下第 1 局：进下一局")
	flow.next_round()
	game._begin_round()
	# ---------------- ㉓ 开场那一幕还没演完：点坦克不许亮环
	# 以前 _begin_round 从头到尾没置 _busy，而 Battle 一建好就是 ACTION_SELECT /
	# current = PLAYER ——「弹药盒 → 看板 → 装填灯排」这十几秒里点坦克能直接把环
	# 点亮、在拿到道具之前就开炮（还会和 _begin_round 自己的 _deal 撞成双发牌）。
	# 注意：这里故意**不 await** _begin_round，就是为了抓住它刚起步的那一刻。
	_check(flow.battle.state == Rules.State.ACTION_SELECT,
		"开场时规则层已经「可选行动」（这正是以前漏门的原因）")
	_check(game._busy, "开场演出期间 _busy = true（这一整幕是演出，不是你的回合）")
	game._on_tank_pressed()
	_check(not game._armed and not bool(hud.get("_armed")),
		"开场演出期间点坦克：不亮环、不接这一下")
	_check(await _wait_started(3), "第 2 局开完")
	_check(board.round_text() == "2" and flow.hp_max() == 4, "第 2 局：局号 2 / 上限 4")

	flow.on_round_ended({"winner": Rules.PLAYER, "hp": [4, 0], "hp_max": 4})
	flow.next_round()
	game._begin_round()
	_check(await _wait_started(4), "第 3 局开完")
	_check(board.round_text() == "3" and flow.hp_max() == 6, "第 3 局：局号 3 / 上限 6")

	# ---------------- ③ 第 3 局输掉 = 真死 → 结算幕
	flow.on_round_ended({"winner": Rules.AI, "hp": [0, 6], "hp_max": 6})
	_check(flow.over and flow.failed and not flow.revived, "第 3 局输：真死（不能救）")
	game._round_over()
	_check(await _wait_until(func() -> bool: return hud.overlay_visible(), 900), "结算幕出现")
	# ---- 结算抬升：幕落下来之前，镜头已经抬到全景（那 10 秒）----
	# anim 关着 → 0 过渡，直接坐到 overview：测的是「起没起抬、落到哪台机位」，
	# 不是那条 10 秒的缓动（缓动在本机没法可靠计时，实机靠 --crane 抓图看）。
	_check(bool(pres.get("_crane_run")), "结算抬升：摆幕之前起抬过（幂等旗已置）")
	var cam_over := g.get_node_or_null("Cameras/CamOverview") as Camera3D
	_check(cam_over != null and cam_over.current, "结算抬升：镜头到了 overview 那台机位")
	_check(hud.once_said(&"crane"), "结算抬升：结尾那句说过了（哈希记账完毕 / 谢谢光临）")
	var title: Label = hud.get("_overlay_title")
	var body: Label = hud.get("_overlay_body")
	var btn: Button = hud.get("_overlay_btn")
	_check(title != null and title.text.contains("哈尽了"), "结算幕标题写着「哈尽了」（终端结算）")
	_check(body != null and not body.text.contains(" : "), "结算幕不写比分")
	# 战绩表 2026-12 重排：原来是 6 行「A × B」，玩家原话「很杂，没有特别突出」。
	# 现在是 4 行，一行只讲一件事 —— 这四条把「别再退回流水账」钉住。
	_check(body != null and body.text.contains("坦克"), "结算幕带本场统计（「坦克 N 发」那一行）")
	_check(body != null and body.text.contains("有效的过期"),
		"统计第 1 行写「有效的过期」（这个游戏里过期才是实弹，见 Rules.Suit）")
	_check(body != null and body.text.contains("最大分差"), "统计带「最大分差」（谁一直压着谁）")
	_check(body != null and body.text.contains("本场用时"), "统计带「本场用时」")
	_check(body != null and not body.text.contains("朝自己"),
		"旧那行「朝自己 × 朝对面」已经删掉（玩家说太杂）")
	_check(body != null and body.text.contains("你在终局对决中遗憾被击飞"),
		"结算幕给出「被击飞」这句落点")
	_check(body != null and not body.text.contains("每局血量"),
		"结算幕不重复报血量（板子上一直亮着，玩家自己看得见）")
	_check(btn != null and btn.text == "再来一场", "按钮是「再来一场」")
	## 判负那一幕必须**留住**这颗按钮（玩家输了一定还想再来）；只有通关 / 收手才藏。
	_check(btn != null and btn.visible, "判负那一幕：「再来一场」露着（输了一定还想再来）")
	_check(hud.overlay_note_text() == "", "判负那一幕：底下没有通关小字")
	# 正文是**逐行打字**出来的：抓图工具（--when=over）必须等它打完才按快门，
	# 否则拍到的只有标题 + 头一两行。这里把这条契约钉住 —— 先「还在打」，再「打完了」。
	# 等法用真实时间（Time.get_ticks_msec）而不是帧数：headless 的帧率不可指望。
	_check(not hud.overlay_typing_done(), "结算正文先打一半（不是一瞬间铺满）")
	var type_t0 := Time.get_ticks_msec()
	while not hud.overlay_typing_done() and Time.get_ticks_msec() - type_t0 < 6000:
		await process_frame
	_check(hud.overlay_typing_done(), "结算正文会逐行打完（抓图等这一条）")

	# ---- 结算曲：清零 → 静 1 秒 → result_lose ----
	# `_play_result_music` 不阻塞（用 SceneTree 的定时器），所以这里等它到点。
	# 帧数给足：--fixed-fps 1000 下 1 秒 = 1000 帧，别卡在边角上。
	_check(await _wait_until(func() -> bool: return Music.current() == &"result_lose", 2500),
		"结算 B：真死那一下接上 result_lose（现在 %s）" % Music.current())

	# ---- 第二颗按钮：回主界面（和「再来一场」并列，但视觉上退一档）----
	# 以前结算幕上只有一颗按钮，玩家以为走不掉；「长按 Esc 2 秒」那条路的提示
	# 只在按住时才浮出来，等于没有。这颗按钮走的是**同一个出口**（request_home）。
	var home_btn: Button = hud.get("_overlay_home")
	_check(home_btn != null and home_btn.text == "回主界面", "结算幕第二颗按钮是「回主界面」")
	# 这条最容易回归：加按钮不跟着加高，VBox 里的 Body（EXPAND_FILL）会被压到
	# min size 以下，结算正文直接被裁掉半行。
	_check(hud.overlay_size.y >= 430.0,
		"结算幕面板高度 %.0f ≥ 430（两颗按钮放得下，正文不会被裁）" % hud.overlay_size.y)
	# 真点一下：go_to_menu 关掉 → 只发信号、不真的切场景（切了后面全跑在空场景上）。
	# 测完把两个状态还回去：_leaving 是 request_home 的防重入旗，
	# _awaiting_overlay 是「幕还挂着」，下面那条「再来一场」还要在这块幕上测。
	var home_btn_hits := [0]
	game.home_requested.connect(func() -> void: home_btn_hits[0] += 1)
	game.go_to_menu = false
	hud.overlay_home_pressed.emit()
	_check(home_btn_hits[0] == 1 and game.is_inside_tree(),
		"结算幕「回主界面」：发出 home_requested、场景没切")
	game.go_to_menu = true
	game.set("_leaving", false)
	game.set("_awaiting_overlay", true)

	# 点按钮 → 整场归零，从第 1 局重开
	hud.overlay_pressed.emit()
	_check(await _wait_started(5), "点掉结算幕：第 1 局重新开始")
	_check(flow.round_index == 1 and not flow.over and not flow.failed, "回到第 1 局、整场清零")
	_check(board.round_text() == "1", "板子重新翻到 1")
	_check(not hud.overlay_visible(), "结算幕收掉")
	# ---- 音乐：点掉结算幕 → 第 1 局重开（上限 2）→ **计分板启动就是低分曲** ----
	# 经典第 1 局上限就是 2，所以 MUSIC_LOW_HP = 2 在整局恒真 —— 这是设计的结果
	#（玩家确认过：第一局本来就短、就紧），不是漏判。
	_check(Music.current() == &"house_low",
		"音乐：第 1 局（上限 2）整局放低分曲（现在 %s）" % Music.current())

	# ---------------- 结算文案：赢的那一屏
	# 真实流程只会走到「输」，赢的那条路上没有任何人验过文案 —— 直接喂一份 stats 钉住。
	# 喂完自己收掉，不影响下面的归零检查。
	hud.show_terminal_result({"cleared": true, "serial": 7})
	_check(title.text == "#7 · 恭喜", "通关标题：带报号的「恭喜」")
	_check(body.text.contains("你获得了本场所有鱼干！"), "通关文案：本场所有鱼干")
	_check(body.text.contains("坦克") and body.text.contains("有效的过期"), "通关那屏同样带战绩表")
	# ---- 通关那一幕的形状：只留「回主界面」+ 底下一句小字 ----
	_check(not btn.visible, "通关那一幕：「再来一场」藏起来（只留回主界面）")
	_check(home_btn.has_focus(), "通关那一幕：焦点落在「回主界面」上（不能给藏起来的按钮）")
	_check(hud.overlay_note_text() == "是时候试试鱼干加薄荷了！",
		"通关那一幕：底下写着「是时候试试鱼干加薄荷了！」")
	hud.hide_overlay()
	_check(not hud.overlay_visible(), "喂完文案自己收掉")

	# ---------------- 结算文案：无尽的两种落点（收手 / 被打空）
	# 无尽没有「通关」：出口只有「收手」和「被打空」，两种都带「撑到第 N 轮」。
	# 以前无尽输了黑 0.35s 直接归零、连统计都不落点（玩家原话「无尽模式无法结算」）。
	hud.show_terminal_result({"endless": true, "rounds": 9, "serial": 7})
	_check(title.text == "#7 · 收手", "无尽收手：标题带报号的「收手」")
	_check(body.text.contains("你带着第 9 轮的战绩离席"), "无尽收手：落点句带轮次")
	_check(body.text.contains("坦克"), "无尽收手：同样带战绩表")
	_check(not body.text.contains(" : "), "无尽收手：同样不写比分")
	_check(not btn.visible, "无尽收手：只留「回主界面」（收手 = 主动离席，没有「再打一场」）")
	_check(hud.overlay_note_text() == "", "无尽收手：不挂通关小字（会被读成「你赢了」）")
	hud.hide_overlay()
	hud.show_terminal_result({"endless": true, "rounds": 4, "serial": 7, "failed": true})
	_check(title.text == "#7 · 哈尽了", "无尽被打空：标题还是「哈尽了」")
	_check(body.text.contains("你撑到了第 4 轮，然后被击飞"), "无尽被打空：落点句带轮次")
	_check(btn.visible, "无尽被打空：「再来一场」露着（被击飞的人还想再打）")
	_check(hud.overlay_note_text() == "", "无尽被打空：不挂通关小字")
	hud.hide_overlay()
	_check(not hud.overlay_visible(), "无尽两屏喂完都自己收掉")

	# ---------------- 一场归零：板子回到 "- / 0 / 0"
	game._reset_match()
	_check(not hud.once_said(&"your_turn") and not hud.once_said(&"aim_hint"),
		"归零：教学台词标记也清掉（下一场会重新提示一次）")
	_check(board.round_text() == HouseScoreboard.ROUND_EMPTY, "归零：中间回到「-」")
	_check(int(board.hp_of(Rules.PLAYER)) == 0 and int(board.hp_of(Rules.AI)) == 0, "归零：血量写回 0")
	_check(not board.hp_visible(Rules.PLAYER), "归零：数字收回暗里（下一场抬头看板才上电）")
	_check(board.in_standby(), "归零：整台计分机回到待机（签字之前不许亮）")
	_check(board.lit_count() == 0, "归零：灯全黑")


	# ---------------- ⑦ 合同：点一下 → 可签 → 再点 → 签完
	# 运行时是 HUD 转发（_on_contract_click），这里直接调 click_at 验状态机。
	var tap_hit := [false]
	var signed_mode := [-99]
	con.connect("tapped", func() -> void: tap_hit[0] = true)
	con.connect("signed", func(m: int) -> void: signed_mode[0] = m)
	con.set("enabled", true)
	con.call("appear")
	await process_frame
	_check(bool(con.call("is_showing")), "合同：纸摊在桌上，等玩家点")
	_check(bool(con.get("click_anywhere")), "合同：整块屏幕都能点（不会点空）")
	# 2026-12-08 清掉的那一族：纸上原来还有「[ 先不上桌 ]」和两行模式选项。
	# 「先不上桌」是假按钮 —— 它和 signed 接的是同一个回调，签不签都进第一轮。
	_check(not con.has_signal("declined"), "合同：纸上只有一条路（「先不上桌」/ declined 已删）")
	var props := []
	for p in con.get_property_list():
		props.append(str(p.get("name", "")))
	_check(not props.has("skip_text") and not props.has("mode_pick"),
		"合同：不再兼模式选择器（skip_text / mode_pick 已从属性表删掉）")

	# 合同期间 HUD 让路：点击由它转发给合同，坦克不响应
	hud.call("set_blocked", true)
	var tank_fired := [false]
	hud.tank_pressed.connect(func() -> void: tank_fired[0] = true)
	var ev_t := InputEventMouseButton.new()
	ev_t.button_index = MOUSE_BUTTON_LEFT
	ev_t.pressed = true
	ev_t.position = Vector2(1100.0, 380.0)      ## 坦克那一侧
	hud.call("handle_click", ev_t, hud.get("_root"))
	_check(not tank_fired[0], "合同期间：点坦克不发火（HUD 已让路）")

	# 第一下：进「可签」
	_check(tap_hit[0], "合同：HUD 转发的点击被吃下（发了 tapped）")
	_check(int(con.get("_stage")) == 2, "合同：点一下就进「可签」态（不停在中间态）")

	# 第二下：签名
	_check(bool(con.call("click_at", Vector2(1100.0, 380.0))), "合同：凑近后再点被吃下")
	_check(int(signed_mode[0]) == -1, "合同：第二次点击 = 签名（纸上不再选模式，mode 恒 -1）")
	hud.call("set_blocked", false)
	_check(not bool(hud.get("input_blocked")), "签完之后 HUD 才放行")
	await con.call("dismiss")
	_check(bool(con.call("is_signed")) and not bool(con.call("is_showing")), "合同：签完淡出，不会再来第二次")

	# ---------------- ⑧ 道具：唯一入口 sync_hand（猫和玩家同一条路）
	var cv = g.get_node_or_null("CardsView")
	_check(cv != null, "道具：CardsView 在场景里")
	if cv != null:
		cv.call("clear_all")
		# 猫那排：铺 3 张 → 用掉 1 张 → 剩 2 张（以前是「用了不消失、越堆越多」）
		cv.call("sync_hand", 1, ["tissue", "gum", "butter"], &"hold")
		_check(int(cv.call("hand_count", 1)) == 3, "道具：猫那排铺 3 张")
		var keep_node: Node3D = cv.call("card_at", 1, 0)
		var keep_xf: Transform3D = keep_node.transform
		cv.call("sync_hand", 1, ["tissue", "gum"], &"hold")
		_check(int(cv.call("hand_count", 1)) == 2, "道具：猫用掉一张 → 剩 2 张（不会越堆越多）")
		var after_node: Node3D = cv.call("card_at", 1, 0)
		_check(after_node == keep_node and after_node.transform == keep_xf,
			"道具：没动的那张还是同一个节点、位置一毫米都没挪（不是全量重建）")

		# 玩家中间那堆：散 2 张 → 用掉 1 张 → 剩 1 张
		cv.call("clear_all")
		cv.call("sync_hand", 0, ["sausage", "gloves"], &"fan")
		_check(int(cv.call("pending_count")) == 2, "道具：玩家中间散 2 张")
		cv.call("sync_hand", 0, ["sausage"], &"hold")
		_check(int(cv.call("pending_count")) == 1, "道具：玩家用掉一张 → 中间剩 1 张")

		# **点空白不许「替我摆完」**（玩家原话：拿一个，其他的就都被一起点了）。
		# 以前的 _click 末尾是 finish_placement()，抬着牌点到任何落空的地方
		# （最典型：点到**已经占着牌的那一格**）就会把剩下的牌全部自动入位。
		# 现在只放下手里那张，中间那堆的张数必须一点都不变。
		cv.call("clear_all")
		cv.call("sync_hand", 0, ["sausage", "gloves", "tissue"], &"fan")
		var fan_before := int(cv.call("pending_count"))
		cv.call("pick", 0)
		await process_frame
		cv.call("_click", Vector2(-9999.0, -9999.0))     # 什么都不命中的地方
		_check(int(cv.call("pending_count")) == fan_before and int(cv.call("held_index")) < 0,
			"道具：点空白只放下手里那张，不替你把剩下的摆上（中间仍是 %d 张）" % fan_before)
		cv.call("clear_all")

		# **点哪张就消失哪张**（同 id 两张摆在不连续格子时，以前是「点左边、右边消失」）。
		# 规则层 Battle.items.erase(id) 删的是**数组第一个**，视觉层按计数抵到的是同 id 里
		# **最靠右**那张 —— 玩家点的那一格必须显式传下去（sync_hand 的 eaten_slot）。
		# 场景：两张纸巾故意隔开摆（0 和 2），点左边那张。
		cv.call("sync_hand", 1, ["tissue", "gum", "tissue"], &"hold")
		_check(str(cv.call("_slot_id", 1, 0)) == "tissue" and str(cv.call("_slot_id", 1, 2)) == "tissue",
			"道具：同名两张能摆在不连续的两格（0 和 2 都是纸巾）")
		cv.call("sync_hand", 1, ["tissue", "gum"], &"hold", 0)
		_check(str(cv.call("_slot_id", 1, 0)) == "",
			"道具：点第 0 格那张纸巾 → **第 0 格**空出来（点哪张消失哪张）")
		_check(str(cv.call("_slot_id", 1, 2)) == "tissue",
			"道具：第 2 格那张纸巾还在（不传 slot 时消失的会是它）")
		cv.call("clear_all")

		# 猫用 butter：走和玩家同一份「使用态」代码（先换脸 → 停留 → 缩没）
		cv.call("clear_all")
		cv.call("sync_hand", 1, ["butter", "gum"], &"hold")
		cv.call("sync_hand", 1, ["gum"], &"hold")
		await process_frame
		var used_nodes := g.get_node("Cards").find_children("*_USED", "", true, false)
		_check(used_nodes.size() >= 1, "道具：猫用 butter 也走使用态模型（和玩家同一份代码）")
		cv.call("clear_all")
		_check(int(cv.call("visible_card_count")) == 0, "道具：clear_all 之后桌上干净")

	# ---------------- ⑧b 黑幕 / 复活：两条声音各归各位
	# ① 黑幕（受击后、**回到座位前**那一下）= `receive_player2` 5.691 s：
	#    **黑幕第一帧起播、放完不截断**，跨出黑幕约 3.3s（盖住看板运镜 —— 明知的取舍）。
	#    黑屏 2.40s 全静默会被读成「卡住了」—— 掉一格血也必须响；
	#    只有「响了却没人来救」那一下不能响（会骗人）。
	# ② 血格 0→满（`present_revive`）= 旧的 `receive_player` 1.33 s，截 `sfx_receive_len`。
	#    它和 ① 隔约 11 秒（中间是台词 + round_pause），两条不会叠。
	var pres_probe := HousePresenter.new()
	_check(is_equal_approx(pres_probe.blackout_sound_at, 0.0),
		"黑幕声：起点必须贴 0（5.69s 音频 > 2.40s 黑幕，抬起来只会溢出更多）")
	_check(pres_probe.sfx_receive_len <= 1.329,
		"复活声：sfx_receive_len 不许超过 receive_player 的 1.329s（否则糊进下一局装填）")
	# **落地**：defib 支路必须真的把音频送进播放器。上面那几条只测 wants_*() 的判断，
	# 「判断对了但没播」正是「打中玩家却听不到」的第一嫌疑 —— 所以让 _blackout_beat
	# 真跑一遍（anim 关掉 = 只走代码，不等 2.40s 真实时长）。
	pres_probe.anim = false
	root.add_child(pres_probe)
	await process_frame
	var sfx_probe_n := Sfx.played_count()
	await pres_probe.call("_blackout_beat", true)
	_check(Sfx.played_count() > sfx_probe_n,
		"黑幕声：defib 支路真的把 receive_player2 送进播放器（不是只有判断对）")
	# 血格 0→满 那一拍是**另一条**（receive_player，旧的那声）—— 两条各归各位：
	# 黑幕说「你被电了」，这里说「数字回来了」。正式复活路径传 skip_blackout = true，
	# 黑幕整段被跳过（见 present_revive 开头），所以这一声必须自己在 present_revive
	# 里放 —— 否则就是「复活那一刻连放都不放」。
	var sfx_probe_n2 := Sfx.played_count()
	await pres_probe.present_revive(3, true)
	_check(Sfx.played_count() > sfx_probe_n2,
		"复活声：present_revive（血格 0→满）真的把 receive_player 送进播放器")
	# ---- 音乐压低：拉回点是 `Sfx.length()` **算出来的**，不是写死 5.691 ----
	# 换一版 receive_player2（剪短 / 加长）时，BGM 拉回点会自己跟上，不用改 house_presenter。
	_check(Sfx.length(&"receive_player2") > 5.0,
		"音乐压低：拉回点用的 Sfx.length(receive_player2) = %.2fs"
			% Sfx.length(&"receive_player2"))
	pres_probe.queue_free()

	# ---- 过期弹灯光冲击：开炮那一瞬提亮 → 睁眼那一拍落回 ----
	# 用**场景里那台真 presenter**（`pres`）：它才连得上 MainSpot / FillSpot / Environment。
	# anim 关掉 → 两条都瞬完，不指望 tween（headless 的时间不可靠）。
	if pres != null:
		var spot: SpotLight3D = pres.get("_spot")
		var fill: SpotLight3D = pres.get("_fill")
		if spot != null and fill != null:
			var hit_anim_was: bool = pres.anim
			pres.anim = false
			var s0 := spot.light_energy
			var f0 := fill.light_energy
			pres.call("_hit_flash_up")
			_check(spot.light_energy > s0 + 0.01,
				"灯光冲击：开炮那一下顶灯提亮（%.2f → %.2f）" % [s0, spot.light_energy])
			# 比的是**倍率**不是增量：补光是 6.0、顶灯是 1.8~3.2，
			# 增量一比补光永远更大，那条断言会在夜间底色下无故变红。
			_check(fill.light_energy > f0 + 0.01
					and fill.light_energy / f0 < spot.light_energy / s0,
				"灯光冲击：补光也提亮，但倍率比顶灯小（墙角不许先爆：%.2f× vs %.2f×）"
					% [fill.light_energy / f0, spot.light_energy / s0])
			_check(bool(pres.get("_hit_flash_armed")), "灯光冲击：打亮之后挂着「等睁眼」的旗")
			pres.call("_hit_flash_down")
			_check(absf(spot.light_energy - s0) < 0.01 and absf(fill.light_energy - f0) < 0.01,
				"灯光冲击：睁眼那一拍落回原值（%.3f / %.3f）" % [spot.light_energy, fill.light_energy])
			_check(not bool(pres.get("_hit_flash_armed")), "灯光冲击：回落之后旗子放下")
			pres.anim = hit_anim_was

	_check(HousePresenter.wants_blackout_sound(true, Rules.PLAYER, 0, true),
		"黑幕声：被打倒 + 第 1/2 局（能救）→ 响")
	_check(HousePresenter.wants_blackout_sound(true, Rules.PLAYER, 1, true),
		"黑幕声：只掉一格血（没倒下）→ 也响（不然黑幕一片死寂）")
	_check(not HousePresenter.wants_blackout_sound(true, Rules.PLAYER, 0, false),
		"黑幕声：第 3 局真死（缆线已断）→ 不响，别骗人")
	_check(HousePresenter.wants_blackout_sound(true, Rules.PLAYER, 1, false),
		"黑幕声：第 3 局只掉一格血 → 照样响（还没死）")
	_check(not HousePresenter.wants_blackout_sound(false, Rules.PLAYER, 0, true),
		"黑幕声：空包（没打中）→ 不响")
	_check(not HousePresenter.wants_blackout_sound(true, Rules.AI, 0, true),
		"黑幕声：猫被打倒 → 不响（它自己爬起来哈气，不是被电回来的）")

	# ---------------- ⑧c 开炮音：实弹「砰」、空包「咔哒」
	# 空包以前是**完全静音**的（扣扳机整段没反馈，玩家以为按键没生效）。
	_check(HousePresenter.fire_sound(true) == &"bang",
		"开炮音：实弹 → bang（270ms 瞬时爆炸）")
	_check(HousePresenter.fire_sound(false) == &"click",
		"开炮音：空包 → click（120ms 机件咔哒，不是「砰」）")

	# ---------------- ⑧d 换血的 7 条音效必须**真的导入过**
	# 文件躺在 assets/audio/fx/ 里但没 .import 时，ResourceLoader.exists 是 false、
	# Sfx._stream() 会静音返回 —— 这一组就是「--import 跑没跑」的哨兵。
	var wanted := [&"bang", &"click", &"bang_sky", &"load", &"land", &"dial", &"bell"]
	for nm in wanted:
		_check(Sfx.has_sound(nm), "音效 %s 已导入、能播" % str(nm))

	# ---------------- ⑨ 血量：血板永远等于 Battle.hp（口香糖回血就是那个漏网的口子）
	var b3 := flow.battle
	b3.hp[Rules.PLAYER] = 1
	b3.hp[Rules.AI] = 2
	game.call("_sync_hp")
	_check(board.hp_of(Rules.PLAYER) == 1 and board.hp_of(Rules.AI) == 2,
		"血量：_sync_hp 把 Battle.hp 整个投影到板子")
	game.call("_sync_hp")
	_check(board.hp_of(Rules.PLAYER) == 1, "血量：再调一次也不动（幂等，不闪）")

	# 口香糖：规则层真回血 → 投影之后板子跟上（这就是那个 bug 的修复点）
	b3.items[Rules.PLAYER] = ["gum"]
	b3.state = Rules.State.ACTION_SELECT
	b3.current = Rules.PLAYER
	var gum_res: Dictionary = b3.use_item(Rules.GUM)
	_check(bool(gum_res.get("ok", false)), "血量：掉过一格 → 口香糖可以用")
	_check(int(b3.hp[Rules.PLAYER]) == 2, "血量：规则层回血 1→2")
	game.call("_sync_hp", true)
	_check(board.hp_of(Rules.PLAYER) == 2, "血量：板子也跟上 1→2（原来卡在 1）")

	# 不改血的道具：走完一轮板子一个数字都不许动
	b3.items[Rules.PLAYER] = ["tissue"]
	b3.hp[Rules.PLAYER] = 2
	b3.state = Rules.State.ACTION_SELECT
	b3.current = Rules.PLAYER
	b3.use_item(Rules.TISSUE)
	game.call("_sync_hp")
	_check(board.hp_of(Rules.PLAYER) == 2 and board.hp_of(Rules.AI) == 2,
		"血量：纸巾这种不改血的道具，板子一帧都没动过")

	# ---------------- ⑩ Target / Side 不许串 + 手套看完必须还原灯
	# 「打对面 → 自己亮」「自己挨打 → 对面亮」就是这两个枚举撞车：
	# Target { ENEMY=0, SELF=1 } vs Side { PLAYER=0, AI=1 } —— 都 0/1，含义正好相反。
	_check(Rules.ring_of(Rules.PLAYER) == Rules.Target.SELF, "命中环：你挨打 → 白环锚在自己环")
	_check(Rules.ring_of(Rules.AI) == Rules.Target.ENEMY, "命中环：猫挨打 → 白环锚在对面环")

	# 手套：点亮「当前这一发」之后必须回到待打档（NEUTRAL），**不是 OFF**。
	# first_lit() 靠"最左边还亮着的那颗"定位下一发 —— 熄成 OFF 会让它跳过一发，
	# 后面开炮就会点亮错误的灯。
	board.clear_lamps()
	board.lamp_on(0, Rules.Suit.FRESH)
	board.lamp_neutral(0)
	board.lamp_on(1, Rules.Suit.EXPIRED)
	board.lamp_neutral(1)
	var gl := board.first_lit()
	_check(gl == 0, "手套：装填之后第一发就是可点的那一颗")
	var idle_state := board.lamp_state(gl)
	board.lamp_on(gl, Rules.Suit.EXPIRED)
	_check(board.lamp_state(gl) != idle_state, "手套：点亮之后那一颗的档位变了（不再是待打）")
	board.lamp_neutral(gl)
	_check(board.lamp_state(gl) == idle_state and board.first_lit() == gl,
		"手套：看完必须回到待打档 —— 别把一发吃掉")

	# 演出本身跑一遍：headless 下 anim=false，每拍只等一帧，但整条链路
	# （Director 切镜头 → lamp_on → lamp_neutral → 回位）都真的走一遍。
	# 复用 _run 开头那个 pres（L37），别再声明一个同名的。
	if pres != null:
		await pres.present_gloves(Rules.PLAYER, Rules.Suit.EXPIRED)
		_check(board.lamp_state(gl) == idle_state and board.first_lit() == gl,
			"手套：演出跑完那颗灯回到待打档（没有把 first_lit 弄丢）")

	# ---------------- ⑪ 私知灯语言：**只改亮度和颜色**，绝不改尺寸、不动状态
	# 「私知」和「装填」是两种语言：装填 = 从左到右逐颗亮起的顺序，
	# 私知 = 一颗**更亮的**灯（静止）。
	# 教训：上一版用「放大 → 回基准」做脉动，玩家反馈"灯一直在动、看不懂"。
	# 所以这里把**尺寸不许变**写成断言 —— 谁再想给灯加缩放，这条会直接拦住。
	board.clear_lamps()
	board.lamp_on(0, Rules.Suit.FRESH)
	board.lamp_neutral(0)
	board.lamp_on(1, Rules.Suit.EXPIRED)
	board.lamp_neutral(1)
	var st0 := board.lamp_state(0)
	var lit0 := board.lit_count()
	var first0 := board.first_lit()
	var lamps: Array = board.get("_lamps")
	var scales_before: Array[Vector3] = []
	for mi in lamps:
		scales_before.append((mi as MeshInstance3D).scale)
	board.lamp_private(0, Rules.Suit.EXPIRED, 1.9)
	_check(board.lamp_state(0) == st0 and board.lit_count() == lit0 and board.first_lit() == first0,
		"私知灯：高亮一颗之后档位 / 亮灯数 / first_lit 一个都没变（纯视觉）")
	var size_same := true
	for i in lamps.size():
		if i < scales_before.size() and (lamps[i] as MeshInstance3D).scale != scales_before[i]:
			size_same = false
	_check(size_same, "私知灯：高亮**不改灯珠尺寸**（灯只许用亮度和颜色说话）")

	# 香肠「原本不知道」→ 只给中性白，一个颜色都不给（否则反推原色 = 白送一次手套）
	board.lamp_private(0, -1, 1.9)
	var mats: Array = board.get("_lamp_mats")
	if mats.size() > 0:
		var m0 := mats[0] as StandardMaterial3D
		_check(m0.emission.is_equal_approx(board.neutral_color),
			"私知灯：suit < 0 时是中性白（香肠不知道结果 → 不显示蓝/红）")
	# 虚弹（新鲜）私知：走 fresh_private_color，**不是** fresh_color ——
	# fresh_color 的 G/B 一乘私知能量（≈1.525）双双越过 1.0，被 ACES 压白，
	# 亮度和待打灯一样 → 玩家看不出是哪一发（2026-12-18，见 争议.md）。
	board.lamp_private(0, Rules.Suit.FRESH, 1.9)
	var fresh_priv_c := board.get("fresh_private_color") as Color
	var fresh_pub_c := board.get("fresh_color") as Color
	if mats.size() > 0:
		var mf := mats[0] as StandardMaterial3D
		_check(mf.emission.is_equal_approx(fresh_priv_c),
			"私知灯：新鲜（虚弹）高亮用 fresh_private_color（不是装填的 fresh_color）")
		_check(not fresh_priv_c.is_equal_approx(fresh_pub_c),
			"私知灯：fresh_private_color 与 fresh_color 必须是两个色（防悄悄改回同一个）")
		_check(mf.emission_energy_multiplier > float(board.get("energy_lit")),
			"私知灯：新鲜高亮的能量仍高于装填档（亮度口径不变，改的只是颜色）")
	board.lamps_rest()

	# 对面用私知：整排灯**故障**（亮度乱跳），状态 / 亮灯数 / 尺寸一个都不许变
	var lit_before := board.lit_count()
	var st_a := board.lamp_state(0)
	var st_b := board.lamp_state(1)
	var s0_before := (lamps[0] as MeshInstance3D).scale
	board.lamps_glitch(1.3, 4, 0.09)
	_check(board.lit_count() == lit_before and board.lamp_state(0) == st_a
		and board.lamp_state(1) == st_b,
		"对面私知：整排故障但不改状态、不透露哪一颗（只给「它动了手脚」）")
	_check(lamps.size() > 0 and (lamps[0] as MeshInstance3D).scale == s0_before,
		"对面私知：故障**不改灯珠尺寸**（只许改亮度）")
	board.lamps_rest()
	_check(board.first_lit() == 0, "对面私知：复原之后 first_lit 还是原来那一颗")
	board.clear_lamps()

	# 对面用私知：**镜头一动不动** —— 不转头、不换机位、不位移。
	# 上一版用 _face 把玩家视线硬掰到计分板上（低头 30°），玩家原话：
	# 「我要低头干嘛？要玩家晕 3D 是不是？」
	if pres != null and rig != null:
		var rig3 := rig as Node3D
		var rig_pos := rig3.global_position
		var rig_basis := rig3.global_basis
		await pres.present_seen_private(Rules.AI)
		_check(rig3.global_position.is_equal_approx(rig_pos)
			and rig3.global_basis.is_equal_approx(rig_basis),
			"对面私知：镜头一动不动（不转头、不位移、不换机位）")

	# 耳机「戴上」：贴镜的模型**必须自己消失**。
	# 这里走一次真实动画路径（anim=true 才有 tween）—— headless 的快速分支
	# 只设位置不跑 tween，测不到"跑完 free"这一步。留在镜头前会永久挡住画面。
	if pres != null and rig != null:
		var anim_was = pres.get("anim")
		pres.set("anim", true)
		await pres.call("_phones_closeup")
		await process_frame
		await process_frame            ## queue_free 是帧末执行，等两帧才真的走
		var leftover := (rig as Node3D).find_children("PhonesCloseup", "", true, false).size()
		_check(leftover == 0, "耳机贴镜：拍完模型自己 free（不会永久挡住镜头）")
		pres.set("anim", anim_was)

	# ---------------- ⑫ 换局：_dealing 必须复位（否则新一局的牌永久点不动）
	# _deal 里有 4 处 `gen != _gen` 提前 return，全都跳过 _after_placement 的复位。
	game.set("_dealing", true)
	var gen_before := int(game.get("_gen"))
	game.call("_advance_round")
	_check(not bool(game.get("_dealing")), "换局：_dealing 被复位（不然牌永久点不动）")
	_check(int(game.get("_gen")) == gen_before + 1, "换局：代际号 +1（旧协程自己退出）")

	# ---------------- ⑬ 猫的回合：你的牌留在桌上（看得见），但拖不动
	if cv != null:
		cv.call("clear_all")
		cv.call("sync_hand", 0, ["gum", "tissue"], &"hold")
		cv.set("interactive", true)
		_check(bool(cv.get("interactive")), "猫回合前：你的牌本来可拖")
		cv.set("interactive", false)     # _after_placement 的猫分支干的就是这一句
		_check(not bool(cv.get("interactive")) and int(cv.call("hand_count", 0)) == 2,
			"猫回合：牌还在桌上（2 张），但拖不动")

	# ---------------- ⑭ 使用态：**所有牌**都停一拍，不再只有黄油
	# 以前 _consume_node 有 `has_used_model(id)` 门槛，而 USED_MODELS 只有 butter，
	# 于是其余六张用掉时"啪"一下就没了 —— 猫那边更是一点痕迹都不留。
	if cv != null:
		cv.call("clear_all")
		var hold_was = cv.get("used_hold")
		var cons_was = cv.get("consume_time")
		cv.set("used_hold", 0.6)
		cv.set("consume_time", 0.10)
		var all_ids := ["tissue", "gum", "butter", "gloves", "red_cross", "sausage", "headphones"]
		var stayed: Array[String] = []
		for one in all_ids:
			cv.call("clear_all")
			await process_frame
			cv.call("sync_hand", 1, [one], &"hold")
			await process_frame
			cv.call("sync_hand", 1, [], &"hold")     # → _consume_node → 使用态
			await create_timer(0.25).timeout          # used_hold=0.6，这一刻必须还在
			var left := g.get_node("Cards").find_children("Card_*", "", true, false).size()
			if left <= 0:
				stayed.append(one)
			cv.call("clear_all")
			await process_frame
		cv.set("used_hold", hold_was)
		cv.set("consume_time", cons_was)
		_check(stayed.is_empty(),
			"使用态：7 张牌用掉后都停一拍才收走（没停住的：%s）" % [", ".join(stayed)])
		cv.call("clear_all")

	# ---------------- ⑮ 「桌上那张」该怎么收：耳机 / 黄油 安静退场
	# 这两件在演出里会**再出现一次同一个物体**（耳机贴镜 / 黄油糊分数）。
	# 桌上那张再冲大 1.45× 就成了同一个东西「一小一大」（玩家原话），所以走 &"quiet"；
	# 其余五张照旧 &"hold"（上面 ⑭ 刚验过它们都停一拍）。
	var quiet_ids := [Rules.HEADPHONES, Rules.BUTTER]
	var layout_bad: Array[String] = []
	for one in ["tissue", "gum", "butter", "gloves", "red_cross", "sausage", "headphones"]:
		var want := &"quiet" if quiet_ids.has(one) else &"hold"
		if str(game.call("_consume_layout", one)) != str(want):
			layout_bad.append("%s→%s(应 %s)" % [one, game.call("_consume_layout", one), want])
	_check(layout_bad.is_empty(),
		"用牌收场：耳机 / 黄油走 quiet（不冲大），其余五张照旧 hold（不对的：%s）"
			% [", ".join(layout_bad)])

	# ---------------- ⑯ 进屋「醒来」这一拍：开始页问过模式就整段不演
	# 玩家原话："进屋那段眩晕提醒当前模式可以清理掉了，我看着都要晕3D了"。
	# 老样子：黑幕压到 0.86 →「醒了？」→「这一桌：经典 · 三局」→ 趴下抬头的 8 次横摇。
	# 模式已经在开始页（TerminalBoot 三个按钮）选过，这段唯一的职责"黑里问模式"不存在了。
	var wake_was: bool = bool(game.get("wake_pick"))
	game.set("wake_pick", true)
	game.set("_mode_from_boot", false)
	_check(bool(game.call("wants_wake")),
		"没人问过模式时：进屋仍演「醒来」（直接开 3D 的保底入口还在）")
	game.set("_mode_from_boot", true)
	_check(not bool(game.call("wants_wake")),
		"开始页定过模式：进屋整段「醒来」不演（不压黑 / 不提醒模式 / 不横摇）")
	game.set("wake_pick", false)
	_check(not bool(game.call("wants_wake")),
		"wake_pick 关掉：任何时候都不演（自检 / 抓图那条路）")
	game.set("wake_pick", wake_was)
	game.set("_mode_from_boot", false)

	# ---------------- ⑰ 计分机：签字之前必须是暗的（待机 / 上电）
	# 玩家原话：「还没签合同，比分就先亮着了」。归零那几句现在只**记真相**，
	# 真正上台是 present_round_start 把镜头探到板子前面那一下（wake）。
	board.standby()
	board.set_round("2", false)             ## 待机时写入：只记真相
	board.set_hp(Rules.PLAYER, 3)
	board.set_hp(Rules.AI, 1)
	_check(board.in_standby(), "计分机：归零后回到待机（没上电）")
	_check(not board.hp_visible(Rules.PLAYER) and not board.hp_visible(Rules.AI),
		"计分机待机：写入血量也不显形（签字之前看不到比分）")
	_check(not board.round_visible(), "计分机待机：局号也不显形")
	_check(board.round_text() == "2" and int(board.hp_of(Rules.PLAYER)) == 3,
		"计分机待机：真相照记（局号 2 / 血 3）—— 上台时一次放出来")
	board.wake()
	_check(board.hp_visible(Rules.PLAYER) and board.hp_visible(Rules.AI),
		"计分机上电：记下的血量一次显形")
	_check(board.round_visible() and board.round_text() == "2", "计分机上电：局号一起显形")
	board.fade_round(0.0)
	board.standby()

	# ---------------- ⑱ 原地重播不许「白等一次运镜」
	# count → count（受击掉血之后紧接着装填）、座位 → 座位：以前 ShotDirector 永远
	# 走一次 0.7 秒的连续移动 —— 画面一动不动，还把「一局切了几次镜头」灌水。
	var director = g.get_node_or_null("Director")
	if director != null:
		var moves0 := int(director.get("moves"))
		director.call("play", &"count")
		await _wait_until(func() -> bool: return str(director.call("current_id")) == "", 240)
		var moves1 := int(director.get("moves"))
		director.call("play", &"count")
		await _wait_until(func() -> bool: return str(director.call("current_id")) == "", 240)
		var moves2 := int(director.get("moves"))
		_check(moves1 == moves0 + 1, "镜头：第一次探身到计分机 → 记一次移动")
		_check(moves2 == moves1, "镜头：已经在计分机上再播 count → 不移动、不计次（以前白等 0.7s）")
		director.call("play", &"player")
		await _wait_until(func() -> bool: return str(director.call("current_id")) == "", 240)

	# ---------------- ⑲ 用牌：桌上的牌演完，镜头才准动
	if cv != null:
		cv.call("clear_all")
		cv.call("sync_hand", 1, ["gum"], &"hold")
		await process_frame
		cv.call("sync_hand", 1, [], &"hold")       # 用掉 → 使用态
		_check(bool(cv.call("used_busy")), "用牌：桌上一演就置 used_busy（镜头要等它）")
		var t_used := Time.get_ticks_msec()
		while bool(cv.call("used_busy")) and Time.get_ticks_msec() - t_used < 3000:
			await process_frame
		_check(not bool(cv.call("used_busy")), "用牌：演完 used_busy 归零（等它不会卡死）")
		cv.call("clear_all")

	# ---------------- ⑳ 局内换弹：旧牌原地不动，新牌散到中间
	if cv != null:
		cv.call("clear_all")
		cv.call("set_hand", 0, ["gum", "tissue"])
		await process_frame
		var n0 = cv.call("card_at", 0, 0)
		var n1 = cv.call("card_at", 0, 1)
		cv.call("sync_hand", 0, ["gum", "tissue", "gloves"], &"refill")
		await process_frame
		_check(int(cv.call("hand_count", 0)) == 2, "换弹：已经摆好的两张还在格子里（没被收走重摆）")
		_check(cv.call("card_at", 0, 0) == n0 and cv.call("card_at", 0, 1) == n1,
			"换弹：格子里还是原来那两个节点（不重建、不闪）")
		_check(int(cv.call("pending_count")) == 1 and str(cv.call("fan_id_at", 0)) == "gloves",
			"换弹：新拿到的那张散到中间（等你自己搬）")

		# ---------------- ⑳½ 补牌还在飞：arriving_busy() + 后发 tween 顶掉先发的
		# 玩家原话：「补道具跟用道具黏到一起」。根因：猫在 _ai_turn 里换完弹直接 continue，
		# 下一拍立刻 card_at() 取到半空里那张（位置还是桌子中间的起点），紧接着用牌又在
		# 同一条节点上开使用态 —— 两条 tween 抢同一张牌。3D 层给出 arriving_busy()，
		# house_game 用 _wait_cards_settled() 拦到落位（见 争议.md 十七）。
		cv.call("clear_all")
		var fly_was = cv.get("fly_time")
		cv.set("fly_time", 0.06)
		cv.call("sync_hand", 1, ["gloves"], &"refill")
		await process_frame
		_check(bool(cv.call("arriving_busy")), "补牌：猫的新牌还在飞进来 → arriving_busy() 是 true")
		var t_fly := Time.get_ticks_msec()
		while bool(cv.call("arriving_busy")) and Time.get_ticks_msec() - t_fly < 3000:
			await process_frame
		_check(not bool(cv.call("arriving_busy")),
			"补牌：飞完落位 → arriving_busy() 自己归零（不会卡住 _wait_cards_settled）")
		cv.call("clear_all")
		cv.call("sync_hand", 0, ["tissue"], &"refill")
		await process_frame
		_check(bool(cv.call("arriving_busy")), "补牌：你自己散到中间的新牌也算「还在飞」")
		t_fly = Time.get_ticks_msec()
		while bool(cv.call("arriving_busy")) and Time.get_ticks_msec() - t_fly < 3000:
			await process_frame
		# 半空中被用掉：使用态必须先顶掉还在飞的搬运 tween（否则两条抢 transform / scale）
		cv.call("clear_all")
		cv.set("fly_time", 0.5)
		cv.call("sync_hand", 1, ["gloves"], &"refill")
		await process_frame
		_check(bool(cv.call("arriving_busy")) and cv.call("card_at", 1, 0) != null,
			"抢占用例：新牌刚补上来，还在半空")
		cv.call("sync_hand", 1, [], &"hold", 0)
		await process_frame
		_check(not bool(cv.call("arriving_busy")),
			"抢占：半空被用掉 → 还在飞的搬运 tween 被顶掉（arriving_busy 当场归零，不留死账）")
		# 同一条节点：后发的 _tween_to 必须顶掉先发的（先发那条不许再写 transform）
		cv.call("clear_all")
		cv.call("set_hand", 1, ["gloves"])
		await process_frame
		var nd: Node3D = cv.call("card_at", 1, 0)
		if nd != null:
			var home := nd.position
			var far := Transform3D(Basis.IDENTITY, home + Vector3(0.4, 0.0, 0.0))
			var back := Transform3D(Basis.IDENTITY, home)
			cv.call("_tween_to", nd, far, 0.40)
			await process_frame
			cv.call("_tween_to", nd, back, 0.06)
			var t_tw := Time.get_ticks_msec()
			while Time.get_ticks_msec() - t_tw < 300:
				await process_frame
			_check(is_instance_valid(nd) and nd.position.distance_to(home) < 0.01,
				"抢占：同一节点后发的 _tween_to 顶掉先发的（不再两条 tween 抢 transform）")
		cv.call("clear_all")
		cv.set("fly_time", fly_was)

		# ---------------- ㉑ 道具格满：多出来的牌演完就没，且不进道具计算
		cv.call("clear_all")
		var hold_was = cv.get("overflow_hold")
		cv.set("overflow_hold", 0.20)
		cv.call("show_overflow", ["butter", "sausage"])
		await process_frame
		await process_frame
		_check(int(cv.call("overflow_count")) == 2, "满格丢弃：多出来的两张摆出来了")
		_check(bool(cv.call("overflow_busy")), "满格丢弃：这一拍在演（指上去推近看牌就靠它）")
		_check(int(cv.call("pending_count")) == 0 and int(cv.call("hand_count", 0)) == 0,
			"满格丢弃：不进道具计算（要摆的张数 / 手里张数都不动 → 不会卡死 _wait_placed）")
		var t_ov := Time.get_ticks_msec()
		while bool(cv.call("overflow_busy")) and Time.get_ticks_msec() - t_ov < 3000:
			await process_frame
		_check(int(cv.call("overflow_count")) == 0, "满格丢弃：停一会儿之后自己收走")
		cv.set("overflow_hold", hold_was)
		cv.call("clear_all")

	# ---------------- ㉑½ 散牌没搬完：车点了不许进选目标
	#
	# 玩家原话：「道具没被拿完就允许坦克选目标」（无尽里常见，经典也会）。
	# 根因是猫的回合里换弹只调 _sync_hands(false) 补牌（house_game._ai_turn），
	# 补来的牌散在中间等你搬，可它一回合结束就 _busy = false + _set_idle(true)：
	# 车亮着、牌还躺着，点车直接进了选目标。
	#
	# 这里把前两道闸（_busy / _dealing）**强行放开**、状态摆成「轮到你选目标」，
	# 只留「桌上还有 pending」这一条在挡 —— 修复前这条断言必红。
	if cv != null:
		var b22: Battle = game.match_flow.battle
		var st_was: int = b22.state
		var cur_was: int = b22.current
		var busy_was: bool = bool(game.get("_busy"))
		var dealing_was: bool = bool(game.get("_dealing"))
		game.call("_set_idle", false)            # 先把环收掉，别带着上一段的状态
		cv.call("clear_all")
		cv.call("sync_hand", 0, ["gum"], &"fan")
		_check(int(cv.call("pending_count")) == 1, "散牌：中间有一张还没搬进格子")
		b22.state = Rules.State.ACTION_SELECT
		b22.current = Rules.PLAYER
		game.set("_busy", false)
		game.set("_dealing", false)
		game.call("_on_tank_pressed")
		_check(not bool(hud.is_armed()), "散牌没搬完：点车不亮环（不许提前选目标）")
		# 搬完之后同一条路必须放行 —— 不然修成「点了没反应」就是另一个 bug
		cv.call("clear_all")
		game.call("_on_tank_pressed")
		_check(bool(hud.is_armed()), "散牌搬完了：点车正常亮环（没把路焊死）")
		game.call("_set_idle", true)
		cv.call("clear_all")
		b22.state = st_was
		b22.current = cur_was
		game.set("_busy", busy_was)
		game.set("_dealing", dealing_was)

	# ---------------- ㉑¾ 补摆：牌一交到你手上，灯就已经在你这一侧
	# 玩家原话：「轮次切换与道具领取期间有冲突、容易误会」—— 猫把弹匣打空（或它用
	# 大红叉弹空）之后灯还亮在它那侧，你已经能拖新牌了，摆完才「叮」一下切过来。
	# 三条领牌入口（开局 `_deal` / 换弹 `_deal_refill` / 补给 `_await_hand_placed`）
	# 必须是同一套说法：**先交接（镜头 + 灯 + 铃）→ 再让你搬**。
	if cv != null and pres != null:
		var b23: Battle = game.match_flow.battle
		var st23: int = b23.state
		var cur23: int = b23.current
		var busy23: bool = bool(game.get("_busy"))
		var deal23: bool = bool(game.get("_dealing"))
		var turn23 = game.get("_turn_side")
		b23.state = Rules.State.ACTION_SELECT
		b23.current = Rules.PLAYER
		game.set("_busy", true)
		game.set("_dealing", true)
		board.set_turn(Rules.AI)              # 装成「灯 / 交接都在猫那侧」
		game.set("_turn_side", Rules.AI)
		cv.call("clear_all")
		cv.call("sync_hand", 0, ["gum"], &"fan")
		game.call("_await_hand_placed")       # 不 await：等它把灯切过来
		_check(await _wait_until(func() -> bool: return int(board.get("_turn")) == Rules.PLAYER, 240),
			"补摆：牌交到你手上之前，灯已经切到你这一侧（不是摆完才切）")
		_check(bool(cv.get("interactive")), "补摆：灯切过来的同一拍，牌是可以拖的")
		cv.call("finish_placement")           # 测试里没人点：替玩家搬完
		await _wait_until(func() -> bool: return not bool(game.get("_dealing")), 240)
		cv.call("clear_all")
		b23.state = st23
		b23.current = cur23
		game.set("_busy", busy23)
		game.set("_dealing", deal23)
		game.set("_turn_side", turn23)
		board.set_turn(int(turn23) if int(turn23) >= 0 else -1)
		game.call("_set_idle", false)

	# ---------------- ㉑⅞ 大红叉弹空弹匣：新道具散在中间等你搬（不许自己飞进格子）
	# 玩家原话：「道具在装填后刷新出来，然后立刻补充进了前面的格子，而玩家在那时候
	# 没有任何操作」。根因：`_on_card_clicked` 拿 `b.use_item()` **之后**的 b.items
	# 去 sync_hand —— 大红叉弹出最后一发时规则层当场 `_load()` 重装，新道具已经
	# 进了 b.items，那次 sync 走 to_fan=false → `_spawn_in_slot` 把新牌直接补进
	# 格子（日志「换弹发牌：中间新增 0 张」），补摆那一步整个被跳过；这条路还漏了
	# `await _play_load(true)`（灯排 / 盒子停在旧弹匣上）。修之前这一段必红。
	if cv != null and pres != null:
		var bR: Battle = game.match_flow.battle
		var sv_state: int = bR.state
		var sv_cur: int = bR.current
		var sv_items: Array = [bR.items[0].duplicate(), bR.items[1].duplicate()]
		var sv_chamber: Array = bR.chamber.duplicate()
		var sv_idx: int = bR.chamber_index
		var sv_hp: Array = bR.hp.duplicate()
		var sv_rules = bR.rules
		var sv_busy: bool = bool(game.get("_busy"))
		var sv_deal: bool = bool(game.get("_dealing"))
		var sv_turn = game.get("_turn_side")
		game.call("_set_idle", false)
		cv.call("clear_all")
		await process_frame                   # 等 queue_free 真的收走旧牌（同帧重建会同名 → 被 Godot 加后缀）
		board.clear_lamps()
		bR.rules = null                        # 默认道具池（当前那一局的池子可能是空的）
		bR.state = Rules.State.ACTION_SELECT
		bR.current = Rules.PLAYER
		bR.chamber = [Rules.Suit.FRESH]        # 只剩最后一发
		bR.chamber_index = 0
		bR.items[Rules.PLAYER] = ["gum", "red_cross"]
		bR.items[Rules.AI] = []
		bR.last_discarded = [[], []]
		game.set("_busy", false)
		game.set("_dealing", false)
		cv.call("sync_hand", 0, ["gum", "red_cross"], &"hold")   # 两张已经摆好（第 0 / 1 格）
		await process_frame
		_check(int(cv.call("hand_count", 0)) == 2 and int(cv.call("pending_count")) == 0,
			"大红叉前提：两张已经摆好，中间没有待搬的牌")
		game.call("_on_card_clicked", 1, "red_cross")
		var t_rc := Time.get_ticks_msec()
		var got_refill := false
		while Time.get_ticks_msec() - t_rc < 8000:
			if int(cv.call("pending_count")) > 0:
				got_refill = true
				break
			await process_frame
		_check(got_refill, "大红叉弹空 → 换弹后的新道具散到中间（pending_count > 0，没直接补进格子）")
		var rc_hc: int = int(cv.call("hand_count", 0))
		var rc_s0: String = str(cv.call("card_id_at", 0))
		var rc_s1: String = str(cv.call("card_id_at", 1))
		var rc_ids: Array = bR.items[Rules.PLAYER].duplicate()
		_check(rc_hc == 1 and rc_s0 == "gum",
			"大红叉弹空 → 格子里只剩原来那张（新牌没自己飞进去）[hand=%d s0=%s s1=%s 持有=%s]" % [
				rc_hc, rc_s0, rc_s1, str(rc_ids)])
		_check(board.lit_count() == bR.chamber.size(),
			"大红叉弹空 → 装填演了：灯排换成新弹匣的 %d 发（修之前停在旧弹匣上）" % bR.chamber.size())
		_check(bool(game.get("_dealing")),
			"大红叉弹空 → 换弹发牌在等你搬（_dealing = true，没直接「轮到你」）")
		cv.call("finish_placement")
		await _wait_until(func() -> bool: return not bool(game.get("_dealing")), 600)
		_check(not bool(game.get("_dealing")), "大红叉弹空 → 搬完之后才轮到你的手")
		cv.call("clear_all")
		bR.state = sv_state
		bR.current = sv_cur
		bR.items = sv_items
		bR.chamber = sv_chamber
		bR.chamber_index = sv_idx
		bR.hp = sv_hp
		bR.rules = sv_rules
		game.set("_busy", sv_busy)
		game.set("_dealing", sv_deal)
		game.set("_turn_side", sv_turn)
		game.call("_set_idle", false)

	# ---------------- ㉒ 口香糖：谁嚼谁点头
	# 玩家原话：「对面嚼口香糖，怎么我也跟着嚼」。镜头点头 = 你在嚼；它嚼的时候
	# 只有它自己的头动，我们这边最多轻轻前探一点。
	if pres != null and rig != null and director != null:
		pres.call("present_gum", Rules.AI, Callable(), true)
		for _i in 4:
			await process_frame
		_check(not bool(rig.call("nodding")), "口香糖：对面嚼 —— 我们的镜头不点头")
		await _wait_until(func() -> bool: return str(director.call("current_id")) == "", 240)
		pres.call("present_gum", Rules.PLAYER, Callable(), true)
		for _i in 4:
			await process_frame
		_check(bool(rig.call("nodding")), "口香糖：你嚼 —— 镜头点头（只有这一侧点）")

	# ---------------- ㉔ 台词：洗牌袋轮转（不是恒取第一条）
	# 2026-12-05 有人把 random_lines 改成 false 求稳定，结果每句永远只有第一句 ——
	# 玩家原话「怎么现在都是默认第一条」。这里钉住「会轮、且不连着重复」。
	var pool3 := ["甲", "乙", "丙"]
	hud.set("_bag", {})
	hud.set("_last_pick", {})
	hud.set("random_lines", true)
	var seen := {}
	var prev := ""
	var dup := 0
	for i in 6:
		var picked: String = str(hud.call("_pick_line", &"__自检__", pool3))
		if picked == prev:
			dup += 1
		seen[picked] = true
		prev = picked
	_check(seen.size() == 3, "台词：洗牌袋连抽 6 次，三条都说过（不是只有第一条）")
	_check(dup == 0, "台词：不连着说同一句（换袋那一刻也不重复）")
	hud.set("random_lines", false)
	_check(str(hud.call("_pick_line", &"__自检__", pool3)) == "甲",
		"台词：random_lines=false 时恒取第一条（抓图 / 复现用）")
	# 真池子（your_turn 三条）走一遍 say()：屏幕上那句真的会变
	hud.set("_bag", {})
	hud.set("_last_pick", {})
	hud.set("random_lines", true)
	var said := {}
	for i in 3:
		hud.call("say", &"your_turn")
		said[str(hud.get("_line_full"))] = true
	_check(said.size() == 3, "台词：真台词表（your_turn）也轮着来")

	# ---------------- ㉕ 长按 Esc 回主界面（屋里 2 秒档，比 2D 的 0.9 秒慢）
	# 屋里没有暂停菜单，长按 Esc 是**唯一**的出口 —— 这条链断了玩家就只能关窗口。
	# 只发信号、不真切场景（go_to_menu = false），否则后面的断言全跑在空场景上。
	game.go_to_menu = false
	var home_hits := [0]
	game.home_requested.connect(func() -> void: home_hits[0] += 1)
	var esc_label = hud.get("_esc_label")
	var esc_fill = hud.get("_esc_fill")
	_check(is_equal_approx(game.esc_hold_sec, HouseGame.ESC_HOLD) and HouseGame.ESC_HOLD >= 2.0,
		"Esc 阈值默认 %.1f 秒（屋里比 2D 慢，别照抄 0.9）" % HouseGame.ESC_HOLD)
	_check(esc_label != null and not esc_label.visible, "Esc 提示默认不画（平时屏幕上零文字）")
	game._update_esc_hold(true, 0.6)
	_check(home_hits[0] == 0, "按住 0.6 秒：还不回主界面（2 秒档，防误触）")
	_check(esc_label.visible, "按住 Esc 浮出「回主界面」提示")
	_check(esc_fill.visible and esc_fill.size.x > 1.0, "按住 Esc 光条开始填充")
	var fill1: float = esc_fill.size.x
	game._update_esc_hold(true, 0.6)
	_check(esc_fill.size.x > fill1, "按住越久光条越长（%.0f → %.0f）" % [fill1, esc_fill.size.x])
	game._update_esc_hold(false, 0.0)
	_check(not esc_label.visible and not esc_fill.visible, "松开 Esc 提示与光条一起消失")
	_check(is_zero_approx(float(game.get("_esc_held"))), "松开 Esc 计时清零")
	game._update_esc_hold(true, 1.0)
	_check(home_hits[0] == 0, "按住 1.0 秒：仍不走（比 2D 的 0.9 秒稳得多）")
	game._update_esc_hold(true, 1.1)
	_check(home_hits[0] == 1, "按住满 2 秒：请求回主界面（只发一次）")
	game._update_esc_hold(true, 0.5)
	_check(home_hits[0] == 1, "触发过之后不会连发")
	_check(not esc_label.visible, "走人那一刻提示先收掉（不留残影）")

	# ---------------- ㉖ 二次进屋：猫头还在脖子上
	#
	# 玩家原话：「经典模式 ESC 退出重进，再进来的时候它就以无头状态出现在进场动画了」。
	# 根因：_install_head_pivot 把头的位移轨道改写成 CAT_ROOT/HeadPivot/CAT_HEAD 并归零，
	# 而这份 Animation 是 PackedScene 里的**共享资源**。第二次实例化时新节点树里还没有
	# HeadPivot，seek(0) 解析不到那条路径（Godot 静默跳过）→ head.position 停在 glb 的
	# 静态值 (0,0,0) → 枢轴跟着沉到脚底：头没了，顺带 _fit_size 量出的身高也被带偏。
	# 修法：脖子锚点跨实例记在 cat_actor._neck_anchors 里。
	# 这里在同一棵树下再挂一只猫 —— 走的就是「第二次进屋」那条路径。
	var cat1: Node = _g.get_node_or_null("../Cat")   ## _g 是 Game 节点，Cat 是它的兄弟
	if cat1 != null:
		var piv1: Node3D = cat1.get("_head_pivot")
		_check(piv1 != null and not piv1.position.is_zero_approx(),
			"猫头①脖子锚点不是零（%s）" % [piv1.position if piv1 != null else "没装枢轴"])
		var s1: float = (cat1.get("_model") as Node3D).scale.x
		var cat2: Node3D = (load("res://scripts/scene3d/cat_actor.gd") as Script).new()
		_g.add_child(cat2)              # _ready → _spawn，和第二次进屋完全同一条路
		await process_frame
		var piv2: Node3D = cat2.get("_head_pivot")
		_check(piv2 != null and piv1 != null and piv2.position.is_equal_approx(piv1.position),
			"猫头②第二只猫的锚点和第一只一致（%s vs %s，修之前这里是 0,0,0）" % [
				piv1.position if piv1 != null else "-", piv2.position if piv2 != null else "-"])
		var s2: float = (cat2.get("_model") as Node3D).scale.x
		_check(absf(s1 - s2) < 0.005,
			"猫头③两只猫的缩放一致（%.3f vs %.3f；量矮了会变成 0.764）" % [s1, s2])
		cat2.queue_free()
		await process_frame

	# ---------------- 道具朝向：每格各自歪一点
	# 玩家原话「所有道具朝向全部统一，太死板」。以前 _slot_xf() 给 8 格返回同一个
	# 单位基（CARD_YAW_DEG = 0），所以东西一搬进格子就全部立正 —— 而中间散牌
	# 早就有 PILE_YAW_DEG 的随手角度，一进格就没了。现在按**格子**给角度
	# （house_slot_yaw.gd），发光框和牌用同一张表，永远不会错开。
	var cards_view: Node = g.get_node_or_null("CardsView")
	if cards_view != null:
		var yaws: Array = []
		var ymax := 0.0
		for i in 8:
			var xf: Transform3D = cards_view.call("_slot_xf", 0, i)
			var y := rad_to_deg(atan2(-xf.basis.x.z, xf.basis.x.x))
			yaws.append(y)
			ymax = maxf(ymax, absf(y))
		var distinct := 0
		for i in yaws.size():
			var seen_dup := false
			for j in range(i + 1, yaws.size()):
				if absf(float(yaws[i]) - float(yaws[j])) < 0.5:
					seen_dup = true
			if not seen_dup:
				distinct += 1
		_check(distinct >= 7, "道具格朝向各不相同（8 格里 %d 个互不重复）" % distinct)
		_check(ymax <= 20.0, "朝向幅度温和（最大 %.1f° ≤ 20°，不至于压到邻格）" % ymax)
		var xf_far: Transform3D = cards_view.call("_slot_xf", 1, 3)
		var yf := rad_to_deg(atan2(-xf_far.basis.x.z, xf_far.basis.x.x))
		# 对面那排 = 随手角 + 3°（手是反的）+ **180°（转过来朝它自己）**。
		# 180° 是这一轮加的：模型正面是 +Z（assets/items/README），
		# 两侧用同一个基 = 猫一直看着**自己道具的背面** —— 那不是「它的东西」。
		var want_far: float = float(yaws[3]) + 3.0 + float(SlotYawRef.FAR_FACE_DEG)
		var d_far := fposmod(yf - want_far + 180.0, 360.0) - 180.0
		_check(absf(d_far) < 0.01,
			"对手那侧偏 3° 且转 %.0f° 朝它自己（%.1f° vs 玩家侧 %.1f°）"
				% [float(SlotYawRef.FAR_FACE_DEG), yf, float(yaws[3])])
		# 正面到底朝哪：直接看基的 +Z（模型正面）在世界里指向哪一边。
		var near_card: Transform3D = cards_view.call("_card_xf", 0, 0, "gum")
		var far_card: Transform3D = cards_view.call("_card_xf", 1, 0, "gum")
		_check(near_card.basis.z.z > 0.9,
			"你这排的正面朝你（+Z：%.2f）" % near_card.basis.z.z)
		_check(far_card.basis.z.z < -0.9,
			"对面那排的正面朝它（−Z：%.2f），它低头就能认、伸手就能拿" % far_card.basis.z.z)
		# 逐件夹角：长件不能被「随手摆」甩到邻格上（玩家原话「主要是拒绝牌很怪异」）。
		# 判据是一条不等式 —— 转完之后的 x 投影宽 w·cosθ + d·sinθ ≤ 槽距 0.135 m。
		# 尺寸从 glb 里量（HouseItems.footprint_of），不在这里抄数字。
		var worst_w := 0.0
		var worst_id := ""
		var over := 0
		for raw_id in Rules.ITEM_POOL:
			var id := str(raw_id)
			var probe: Node3D = HouseItemsRef.make_visual(id, Vector3(0.064, 0.002, 0.089))
			if probe == null:
				continue
			var fp := HouseItemsRef.footprint_of(probe)
			for side in 2:
				for slot in 8:
					var xf_c: Transform3D = cards_view.call("_card_xf", side, slot, id)
					var th := deg_to_rad(rad_to_deg(atan2(-xf_c.basis.x.z, xf_c.basis.x.x)))
					var w: float = absf(fp.x * cos(th)) + absf(fp.y * sin(th))
					worst_w = maxf(worst_w, w)
					if w > 0.137:
						over += 1
					if w >= worst_w - 0.0001:
						worst_id = id
			probe.free()
		_check(over == 0,
			"长件夹角：7 件 × 2 侧 × 8 格没有一件伸出槽距（最宽 %.3f m = %s，槽距 0.135）"
				% [worst_w, worst_id])
		# 夹角的代价说清楚：大红叉被夹到 0°，它就该是**摆正的**（它躺平有 0.267 长）。
		var rc_cap: float = float(SlotYawRef.YAW_CAP_DEG.get("red_cross", -1.0))
		_check(rc_cap >= 0.0 and rc_cap <= 3.0,
			"大红叉的随手角上限 = %.0f°（它一块 0.131×0.267 的板，转不动）" % rc_cap)
		# 而且它是**把手朝主人**摆的（基准 180°）：伸手就能提起来，不用越过牌面去捞。
		var rc_base: float = float(SlotYawRef.YAW_BASE_DEG.get("red_cross", 0.0))
		_check(absf(rc_base) > 90.0,
			"大红叉的把手朝主人（基准 %.0f°）：那块牌子是「拿着的」不是「贴着的」" % rc_base)

	# ---------------- 猫那盏追光：猫头终于落在光里
	# 顶灯在 (0,2.355,0) 半角 37°，猫头顶 y≈1.27 时锥半径只剩 0.825 m，
	# 而猫在 z=-1.12（离灯轴 1.15 m）→ 整颗头在锥外，只剩 ambient。
	# 这盏专属的窄角灯就为它而加（见 house_presenter.cat_spot 的注释）。
	var pres_light: Node = g.get_node_or_null("Presenter")
	if pres_light != null:
		var cs: SpotLight3D = pres_light.get("_cat_spot")
		_check(cs != null, "场景里有 Lights/CatSpot（专门照对面那只）")
		if cs != null:
			var fwd := -cs.global_transform.basis.z
			# 只要求「朝下、并且朝猫那一侧（-z）」—— 阈值不放太死：仰角是可以调的
			# （2026-12-10 从 42.7° 收到 25.7°，为的是把锥底那圈收小，别压到桌面）。
			_check(fwd.y < -0.5 and fwd.z < -0.25,
				"追光朝下、朝猫（方向 %s）" % fwd)
			# 亮度是玩家自己在编辑器里调的（场景里现在是 1.6 / 0.4），只要求「灯真的开着」。
			_check(cs.light_energy > 0.01, "追光能量非零（%.2f）" % cs.light_energy)
			_check(cs.spot_range < 3.0,
				"追光射程收着（%.2f m），不会把后面的墙一起打亮" % cs.spot_range)
			# ---- 响应层：开炮频闪 / 命中亮到 5 / 击飞压暗 / 起身闪回来 ----
			# anim 关掉 → 每条都瞬完，不指望 tween（headless 的时间不可靠），和上面
			# 「过期弹灯光冲击」那一段同一个套路。
			var light_anim_was: bool = pres_light.anim
			pres_light.anim = false
			pres_light.call("cat_restore_now")
			var base_now := float(pres_light.call("cat_energy_now"))
			_check(absf(cs.light_energy - base_now) < 0.001,
				"追光归位：灯值 == 三层合成出来的 %.2f" % base_now)
			pres_light.call("_cat_pulse", 2.2, 0.02, 0.14)
			_check(cs.light_energy > base_now + 0.01,
				"开炮频闪：炮一响这盏灯也亮（%.2f → %.2f）" % [base_now, cs.light_energy])
			pres_light.call("cat_restore_now")
			_check(absf(cs.light_energy - base_now) < 0.001,
				"开炮频闪：收干净回到 %.2f" % base_now)
			var hit_e := float(pres_light.get("cat_hit_energy"))
			pres_light.call("_cat_hit_flash", true)
			_check(absf(cs.light_energy - hit_e) < 0.001,
				"被命中：亮到 %.1f（玩家实测「亮到 5 就够用」）" % hit_e)
			_check(bool(pres_light.get("_cat_armed")),
				"被命中：亮着挂着 —— 黑幕里看不见，攒到睁眼那一拍才落")
			pres_light.call("_cat_flash_release")
			_check(not bool(pres_light.get("_cat_armed")) and absf(cs.light_energy - base_now) < 0.001,
				"被命中：睁眼那一拍线性落回 %.2f" % base_now)
			pres_light.call("_cat_down")
			var dim_want: float = base_now * float(pres_light.get("cat_down_dim"))
			_check(absf(cs.light_energy - dim_want) < 0.001,
				"被击飞：灯压到 %.2f（基准的 %.0f%% = 暗一倍）"
					% [dim_want, float(pres_light.get("cat_down_dim")) * 100.0])
			pres_light.call("_cat_strobe", -1.0)
			_check(absf(cs.light_energy - base_now) < 0.001,
				"起身频闪：闪完必然回到 %.2f（不是停在亮或暗上）" % base_now)
			# 「坐稳之前必然亮回来」= 频闪总时长 < getup_time 的一半。
			# 用**场景里那只猫**的 getup_time 算，别信脚本默认值。
			var cat_node: Node = g.get_node_or_null("Cat")
			var up_t := 1.75
			if cat_node != null and cat_node.get("getup_time") != null:
				up_t = float(cat_node.get("getup_time"))
			var strobe_t := float(pres_light.call("cat_strobe_time"))
			_check(strobe_t < up_t * 0.5,
				"起身频闪只占 %.2fs，远短于起身 %.2fs（坐稳前一定亮回来）" % [strobe_t, up_t])
			# 基准变了，响应层跟着走：夜灯 preset 下压暗应该作用在 1.8 上，不是写死的 2.0。
			pres_light.call("set_light_blend", 1.0)
			var base_night := float(pres_light.call("cat_energy_now"))
			pres_light.call("_cat_down")
			_check(absf(cs.light_energy - base_night * float(pres_light.get("cat_down_dim"))) < 0.001,
				"夜灯基准下压暗作用在 %.2f 上（响应层吃的是比例，不是写死的数）" % base_night)
			pres_light.call("set_light_blend", 0.0)
			pres_light.call("cat_restore_now")
			pres_light.anim = light_anim_was

	# ---------------- ㉗ 无尽：三连胜 → 「继续 / 收手」（程序推，不用手打三轮）
	#
	# 无尽这条路平时没人验证（要连赢三轮才弹一次卡，手动测一次得打十几分钟），但它有一条
	# **别的路径没有**的分支：收手时 `match_flow.over` 还是 false —— 结算抬升不能靠
	# `_round_over` 里那句 `if match_flow.over` 起，必须由 `_endless_overlay` 自己起
	# （见 house_game._rise_to_overview 的注释）。这一段就是钉这个。
	game.call("_apply_mode", 1)                  ## → RunRules.endless()（rounds < 0）
	var flow_end := game.match_flow as MatchFlow
	_check(flow_end != null and flow_end.rules.rounds < 0, "无尽：模式切到无尽（rounds < 0）")
	game.call("_reset_match")
	game.call("_begin_round")                    ## _reset_match 只归零，第一轮要自己开
	_check(await _wait_started(int(game.rounds_started) + 1), "无尽：第 1 轮开完")

	# 连喂三轮胜利。**必须把 Battle.hp 真的写到 0** —— on_round_ended 不碰 hp，
	# 而 `_round_over` 判「你赢」看的是 b.hp[Rules.AI]（只喂 result 会被判成它赢）。
	for i in 3:
		var bt: Battle = game.match_flow.battle
		bt.hp[Rules.PLAYER] = 2
		bt.hp[Rules.AI] = 0
		game.match_flow.on_round_ended({"winner": Rules.PLAYER, "hp": [2, 0], "hp_max": 2})
		var started_before := int(game.rounds_started)
		game._round_over()
		if i < 2:
			_check(await _wait_started(started_before + 1), "无尽：第 %d 轮开完（连胜记上）" % (i + 2))
	_check(await _wait_until(func() -> bool: return bool(hud.get("_choice_on")), 900),
		"无尽：三连胜 → 弹「继续 / 收手」卡")
	# 那颗按钮只说「要什么」，不承诺数字（以前写「继续 · 上限 +1」，
	# 封顶之后它还在承诺 +1 —— 那是白纸上的谎）。
	var cb: Node = hud.get("_choice_buttons")
	var first_btn: Button = null
	if cb != null and cb.get_child_count() > 0:
		first_btn = cb.get_child(0) as Button
	_check(first_btn != null and first_btn.text == "要更多鱼干",
		"无尽：卡片第一行是「要更多鱼干」（不报数字）")

	# ---- 收手：结算幕 → 抬升（over == false 也要抬）----
	hud.choice_picked.emit(1)
	_check(await _wait_until(func() -> bool: return hud.overlay_visible(), 1200),
		"无尽收手：摆出结算幕")
	_check(title.text.ends_with("收手"), "无尽收手：标题落到「收手」（%s）" % title.text)
	_check(not btn.visible, "无尽收手：只留「回主界面」")
	_check(bool(pres.get("_crane_run")), "无尽收手：镜头也抬到全景（没经过 _round_over 的 over 分支）")
	hud.hide_overlay()

	# ---- 再走一遍，点「要更多鱼干」：加码 + 连胜清零 + 下一轮接着开 ----
	hud.overlay_pressed.emit()                   ## 收手之后整场归零（信号这条路，--auto3d 也是它）
	_check(await _wait_started(int(game.rounds_started) + 1), "无尽：收手之后整场归零、回第 1 轮")
	for i in 3:
		var bt2: Battle = game.match_flow.battle
		bt2.hp[Rules.PLAYER] = 2
		bt2.hp[Rules.AI] = 0
		game.match_flow.on_round_ended({"winner": Rules.PLAYER, "hp": [2, 0], "hp_max": 2})
		var started2 := int(game.rounds_started)
		game._round_over()
		if i < 2:
			await _wait_started(started2 + 1)
	_check(await _wait_until(func() -> bool: return bool(hud.get("_choice_on")), 900),
		"无尽：第二次三连胜也弹卡")
	var started3 := int(game.rounds_started)
	hud.choice_picked.emit(0)                    ## 「要更多鱼干」
	_check(await _wait_started(started3 + 1), "无尽继续：下一轮接着开")
	_check(int(game.match_flow.rules.hp_bonus) == 1,
		"无尽继续：血量上限 +1（hp_bonus = %d）" % int(game.match_flow.rules.hp_bonus))
	_check(int(game.get("_endless_streak")) == 0, "无尽继续：问过就清零（下次要再赢三轮才会问）")

	_finish()


## 弹药盒此刻**露着**的发数（`_rounds` 里 visible 的那几发）。
func _rounds_shown(ammo) -> int:
	var rounds: Array = ammo.get("_rounds")
	var n := 0
	for r in rounds:
		var mi := r as MeshInstance3D
		if mi != null and mi.visible:
			n += 1
	return n


## 弹药盒里**露着**的实弹（红）发数 —— 验「优先拿同色」那一条。
func _live_shown(ammo) -> int:
	var rounds: Array = ammo.get("_rounds")
	var live = ammo.get("_live_mat")
	var n := 0
	for r in rounds:
		var mi := r as MeshInstance3D
		if mi != null and mi.visible and mi.material_override == live:
			n += 1
	return n


## 等「第 n 局开完」（house_game.rounds_started）。
func _wait_started(n: int, frames := 1200) -> bool:
	return await _wait_until(func() -> bool: return int(_g.rounds_started) >= n, frames)


func _wait_until(cond: Callable, frames := 900) -> bool:
	for i in frames:
		if not is_instance_valid(_g):
			return false
		if bool(cond.call()):
			return true
		await process_frame
	return false


func _check(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("  PASS  " + label)
	else:
		fails += 1
		printerr("  FAIL  " + label)


func _finish() -> void:
	# ⑧d 那组会 Sfx._ensure() 建实例。不收尾的话引擎退出会报
	# 「1 resources still in use at exit」—— 那行日志看着像我们漏了东西。
	Sfx.teardown()
	# 音乐层同理（两个 AudioStreamPlayer，挂着在播的曲目）。
	Music.teardown()
	# playback 由混音线程按真实时间回收，等引擎帧没用（--fixed-fps 下引擎时间是快进的）。
	OS.delay_msec(250)
	print("--------------------------------")
	print("检查 %d 项，失败 %d 项" % [checks, fails])
	quit(0 if fails == 0 else 1)
