extends Node
class_name HouseGame
## HOUSE3D 的流程驱动：把 MatchFlow / Battle 的「规则层事实」翻译成 3D 演出 + 鼠标意图。
##
## 这里一步规则都不判：谁先手、几条新鲜、扣多少血全是 Battle 说了算；
## 本文件只做三件事：
##   1. 按顺序把演出叫起来（进门 → 装填 → 发牌 → 行动 → 结算）
##   2. 把鼠标变成一次意图（点坦克 → 点环 = 开炮；点牌 → 点格 = 用牌）
##   3. 用 _gen 代际号挡住「上一局还没演完的协程」（换局时 +1，旧的自己退出）
##
## 幕（对应恶魔轮盘的节奏）：
##   ENTRY（进门）→ LOAD（装填）→ DEAL（发牌 / 摆放）→ ACTION（点坦克 → 点环）
##   → FIRE（开炮演出）→ 回到 ACTION 或 ROUND（结算）
##
## 2D 那边的正本是 scripts/main.gd；这里只是把 ui.play_* 换成 presenter.present_*。

## 长按 Esc 要回主界面：先发信号，再切场景（测试 / 抓图据此断言，不必真切场景）。
signal home_requested

## 长按 Esc 回主界面：**屋里要按住 2 秒**（2D 对局是 0.9 秒）。
## 为什么不照抄 2D：这屋里同一个 Esc 还会被演出层当「跳过这一停」吃掉一次，
## 正低头点牌的时候也更容易带一下 —— 门槛拉高，手一抖不至于把人踢出对局。
const ESC_HOLD := 2.0
## 按住多久才浮出提示（0.30 秒：点一下不会闪一行字，真按住就立刻有反馈）。
const ESC_HINT := 0.30
## 「主界面」= 开场终端页 —— 和 project.godot 的 run/main_scene 是同一个场景。
const MENU_SCENE := "res://scenes/menu/TerminalBoot.tscn"

## 结算曲之前**至少**静多久（秒）。玩家定的：「分数清零与结算之间停 1 秒才接上」。
## stop() 发生在分数清零那一瞬（见 _round_over），这里只负责补齐剩余静默。
const MUSIC_RESULT_GAP := 1.0
## 任一方血量 ≤ 这么多 = 「低分时刻」，换 house_low。
## 经典第 1 局上限就是 2 → **整局都是低分曲**（这是设计的有意结果，不是 bug：
## 第一局本来就短、就紧）；第 2/3 局上限 4/6，掉到这里才切；
## 无尽首轮 3 → 掉到 2 才切。加回去（口香糖）会自己切回主曲。
const MUSIC_LOW_HP := 2

@export_group("接线")
@export var entry: NodePath = ^"../Entry"
@export var presenter: NodePath = ^"../Presenter"
@export var cards: NodePath = ^"../CardsView"
@export var hud: NodePath = ^"../Hud"
@export var turret: NodePath = ^"../Turret"
@export var scoreboard: NodePath = ^"../Scoreboard"
## 桌上那台「免责书」终端（Props/Contract）。找不到 = 合同环节跳过。
@export var contract: NodePath = ^"../Props/Contract"

@export_group("节拍")
## 进门落座后先静多久再开口（秒）—— 先让人看清这间屋子，别一进门就开打。
@export var entry_quiet := 1.0
## 进屋第一拍要不要演「断片 → 黑里选模式 → 颤抖醒来」。
## **只在没人问过模式时才有意义**：从开始页（TerminalBoot）进来时 `_mode_from_boot` = true，
## 一律不演（不黑、不问、不抖）—— 见 `wants_wake()`。
## 关掉 = 直接按经典开打（自检 / 截图 / 调试用）。
@export var wake_pick := true
## 局末停多久再开下一局（秒）。台词自己已经停 ~2.6s，这里只补一个收尾。
@export var round_pause := 1.2
## 刚看完开场教程进来时，画面从纯黑淡入要多久（秒）—— 2D 那头停在纯黑，这里是"睁眼"。
## 只在 GameSession.from_tutorial 为真时生效，其它入口（自检 / --auto3d / 再来一场）完全不受影响。
@export var eye_open := 2.5
## 「断片醒来」那一拍：黑幕从 0.86 升到 0 用多少秒。
## 屏幕上那句「醒了？」和模式面板**跟着黑幕一起淡出**（不是字先没了）——
## 想改「醒来怎么接 3D」的手感就动这两个数。
@export var wake_open := 1.0
## 醒来时那屏字（模式面板 + 台词）淡出用多少秒；默认和 wake_open 一样，两头一起归零。
@export var wake_text_fade := 1.0
## 一局打完就停在那儿（截图 / 调试）。
@export var stop_after_round := false

@export_group("弹药盒（实体）")
## 盒子这一拍演在**哪里**（默认 = 老行为，装填里）：
##   true  → 装填里演：分堆 → 洗黄 → 落位 → **回座位** → 盒子在视野右下角开盖 / 合盖。
##           不切镜头、不横移（present_load 的 show_box = ammo_box_in_load）。
##   false → 搬到开局、装填**之前**单独演（present_reload，切 CamAmmo，演完不回座位），
##           演第几局由下面的 ammo_box_rounds 决定。
## 2026-12-07 玩家试过 false：落位逐颗成了这一幕的最后一拍，看起来像
## 「洗完牌还是原来的顺序、一一对应」，要求改回 true。
@export var ammo_box_in_load := true
## **只在 `ammo_box_in_load = false` 时生效**：单独演第几局。
##   1 = 只第 1 局（默认），0 = 每局都演，-1 = 从不演。
## 重打同一局（被救回来）永远不重演；局内换弹匣永远不演（那条路走 _play_load）。
@export var ammo_box_rounds := 1

@export_group("结算幕（看 / 抓图）")
## `--auto3d` 打完整场、结算终端摆出来之后，要不要**自动点一次「再来一场」**
## （原来那 0.6 秒一下的主要用途是验证按钮那条路还通）。
## 关掉 = 结算幕就一直挂着：想盯着看多久都行、自己点按钮；
## `tools/shot_house3d.gd --when=over` 也是先把它关掉才拍得到完整正文。
## 命令行 `--no-auto-restart` 同样能关（不用改场景、不用动这个变量）。
@export var auto_restart := true

var match_flow: MatchFlow = null
## 模式是不是已经在开始页（TerminalBoot）问过了。
## 是 → 进屋整个「醒来」演出跳过（`wants_wake()`）：不压黑、不提醒「这一桌：…」、不横摇。
var _mode_from_boot := false

## 演出层会**再演一遍"这件东西本身"**的道具 —— 牌桌上那张就别再冲大一次。
## 耳机：镜头前会贴一只（present_headphones → _phones_closeup）
## 黄油：计分板上会糊一片（present_butter → place_butter）
## 不这么分开的话，同一个物体会在同一时刻出现两个尺度 —— 玩家原话："耳机一小一大"。
const QUIET_CONSUME := [Rules.HEADPHONES, Rules.BUTTER]

var _entry: Node = null
var _pres: HousePresenter = null
var _cards: Node = null
var _hud: HouseHud = null
var _turret: HouseTurret = null
var _board: HouseScoreboard = null
const ContractScript := preload("res://scripts/scene3d/house_contract.gd")
const CatActor: Script = preload("res://scripts/scene3d/cat_actor.gd")
const Settings = preload("res://scripts/settings.gd")
const GameSession = preload("res://scripts/game_session.gd")
const RunStats = preload("res://scripts/run_stats.gd")
var _cat: Node3D = null               ## 对面椅子上那只猫（Idle / Hiss，见 cat_actor.gd）
var _intro_handled := false           ## 猫的入场已经叫过了（intro_started 只认一次，兜底也不许重叫）
var _contract = null                  ## HouseContract（走 preload：class_name 缓存没刷新时也不会编不过）
var _contract_done := false           ## 签过了（一次性：「再来一场」不再要）
## 本场统计（一场 = 一次 start_match；结算终端用它画那一屏）。
var _stats = RunStats.new()

var _busy := false              ## 正在演 / 正在等玩家（true 时不吃新的开枪请求）
var _armed := false             ## 目标环亮着（点了坦克、还没点环）
var _dealing := false           ## 正在发牌 / 摆放：这期间禁开炮（DEALING 门）
var _gen := 0                   ## 代际号：换局时 +1，旧协程看到不一致就直接 return
var _deal_serial := 0           ## 发牌代际号：每次 _deal / 换局都 +1
                                ## 为什么要它（_gen 不够）：_wait_placed 是**轮询桌面状态**的，
                                ## 下一局 _begin_round 的 clear_all() 会把中间那堆清空 ——
                                ## 上一局卡在 _wait_placed 的协程于是被"假放行"，
                                ## 接着把 _dealing/_busy 复位、往新一局的演出里插一次
                                ## present_turn（日志实录：第 2 局的「幕=发牌」「轮到你」
                                ## 打在第 3 局的「第 3 局开始」之后）。_gen 恰好还没变，
                                ## 所以只靠它拦不住。
var _auto := false              ## --auto3d：玩家回合也自动打（headless 冒烟用）
var _clock := 0.0               ## 演出时钟（秒，跟着 delta 走；打印「幕用时」用）
var _ring_logged := false       ## 目标环屏幕坐标只打印一次（冒烟日志别刷屏）
var _turn_side := -99           ## 上一次「换手」是谁的回合：换手才演 handoff
var _focus_side := -1           ## 炮口现在锁在哪个环上（-1 = 没锁：等于 HouseHud.TARGET_NONE）
var _awaiting_overlay := false  ## 结算幕摆着、等玩家点按钮（这时不吃别的输入）
var _auto_restarts := 0         ## --auto3d：结算幕自动点过一次就够了（别无限循环）
var rounds_started := 0         ## 已经开过几局（自检 / 冒烟靠它等「这一局开完了」）
var _empty_table_seen := false  ## 「这局桌上什么都没有」的运镜：整场只演一次（见 _deal）
## 无尽：连续赢了几轮。每 ENDLESS_STREAK_ASK 轮问一次「继续 / 收手」；
## 输了清零（match_flow 也会 over，直接走结算幕）。经典永远用不到。
var _endless_streak := 0
const ENDLESS_STREAK_ASK := 3   ## 三连胜问一次（玩家的口径；一次存活里最多弹「连胜 ÷ 3」次）
var _ammo_rounds_done := 0      ## 这场已经给几局演过弹药盒（ammo_box_rounds 的账本，换场归零）
var _lmb_prev := false           ## 上一帧左键按着吗（合同点击靠边沿检测）
var _focus_item := ""             ## 鼠标现在指着哪个道具（底部那行用）
var _peek_on := false             ## 鼠标正指着「多出来、留不住」的那张牌吗（推近状态）
var _tick_logged := false        ## 合同轮询第一次跑到时打一行日志
var esc_hold_sec := ESC_HOLD      ## 长按 Esc 的阈值（测试可以调小，不必真按 2 秒）
var go_to_menu := true            ## 关掉就只发信号、不切场景（测试 / 抓图用）
var _esc_held := 0.0              ## 这一轮已经按住多久（松开即清零）
var _leaving := false             ## 已经决定回主界面：别来第二次（切场景失败也不重复发）



func _process(delta: float) -> void:
	_clock += delta
	_tick_focus()
	_tick_contract(delta)   ## 合同：每帧轮询鼠标（不靠合同自己那套钩子）
	_tick_item_focus()      ## 底部「名称——用法」：指到道具才显示
	_update_esc_hold(Input.is_key_pressed(KEY_ESCAPE), delta)   ## 长按 Esc 回主界面


# ---------------------------------------------------------------- 长按 Esc 回主界面

## 轮询按键状态，而不是等「按下 / 松开」成对到达：echo、窗口失焦、演出层把按键
## 当「跳过这一停」吃掉，都不会让它卡在「按住」上。松开那一刻清零，短按等于什么都没发生。
func _update_esc_hold(held: bool, delta: float) -> void:
	if _hud == null or _leaving:
		return
	if not held:
		if _esc_held > 0.0:
			_esc_held = 0.0
			_hud.set_esc_hint(false)
		return
	_esc_held += delta
	_hud.set_esc_hint(_esc_held >= ESC_HINT, _esc_held / maxf(esc_hold_sec, 0.01))
	if _esc_held < esc_hold_sec:
		return
	_esc_held = 0.0
	_hud.set_esc_hint(false)
	request_home()

## 回主界面：先发信号，再切场景。go_to_menu 关掉时只发信号（测试 / 抓图不切场景）。
func request_home() -> void:
	if _leaving:
		return              ## 已经发过：切场景失败也只会发这一次
	_leaving = true
	home_requested.emit()
	if not go_to_menu:
		return
	_auto = false
	_gen += 1            ## 正在跑的协程恢复后自己退场，别跟新场景抢 UI
	Music.play(&"menu")  ## 回菜单曲：切场景前起，接缝两侧都有声（TerminalBoot 那边再调一次是空操作）
	get_tree().change_scene_to_file(MENU_SCENE)


func _ready() -> void:
	_entry = get_node_or_null(entry)
	_hook_intro_started()          # 见 _hook_intro_started：必须在任何 await 之前
	_pres = get_node_or_null(presenter) as HousePresenter
	_cards = get_node_or_null(cards)
	_hud = get_node_or_null(hud) as HouseHud
	_turret = get_node_or_null(turret) as HouseTurret
	_board = get_node_or_null(scoreboard) as HouseScoreboard
	_contract = get_node_or_null(contract)
	if _contract == null:
		push_warning("[3d] 找不到 Props/Contract：合同环节跳过")

	_auto = _has_arg("--auto3d")

	if _hud != null:
		_hud.tank_pressed.connect(_on_tank_pressed)
		_hud.target_pressed.connect(_on_target_pressed)
		_hud.targeting_canceled.connect(_on_target_canceled)
		_hud.overlay_pressed.connect(_on_overlay_pressed)
		_hud.overlay_home_pressed.connect(_on_overlay_home)    ## 结算幕最底下那颗「回主界面」
		_hud.contract_click.connect(_on_contract_click)      ## 合同期间的点击由 HUD 转发（GUI 一定收得到）
		# 抓图 / 复现某一句：台词恒取每个池子的第一条（见 HouseHud._pick_line）。
		if _has_arg("--lines=first"):
			_hud.random_lines = false
	if _cards != null:
		if _cards.has_signal("card_placed"):
			_cards.connect("card_placed", _on_card_placed)
		if _cards.has_signal("card_clicked"):
			_cards.connect("card_clicked", _on_card_clicked)
		if _cards.has_signal("cat_annoyed"):
			_cards.connect("cat_annoyed", _on_cat_annoyed)
		_cards.set("interactive", false)     # 发牌之前一张都不许点

	match_flow = MatchFlow.new(Rules.make_rng(_int_arg("--seed=")), null)
	match_flow.start_match()
	_bind()
	# 模式从哪来（优先级从高到低）：命令行 --mode= → 开始页选的（GameSession.mode_picked）
	# → 都没有，才在「醒来」那一拍的黑里问玩家（见 _wake_up）。
	#   但那只发生在"没人问过模式"时（wants_wake()）：从开始页进来永远走不到。
	var forced := _mode_arg()
	if forced >= 0:
		GameSession.mode_picked = false      ## 命令行说了算，开始页那次选择作废
		_apply_mode(forced)
		_reset_match()
	elif GameSession.mode_picked:
		## 开始页已经问过「经典模式 / 无尽校验」：直接用，别再在黑里问第二遍。
		GameSession.mode_picked = false      ## 一次性标记，读完就清（再来一场不重复生效）
		_mode_from_boot = true
		_apply_mode(GameSession.mode)
		_reset_match()
	if _hud != null:
		_hud.call("set_mode", match_flow.rules.rounds < 0)
	_hide_model_garbage()
	_spawn_cat()
	# 刚看完开场教程 / 刚在开始页选完校验方式：那一头都停在近黑，
	# 先把黑幕按满，别让这间屋子"啪"地亮起来。
	# 真正的淡入在 _await_entry 开头（读完就把标记清掉，一次性）。
	if (GameSession.from_tutorial or _mode_from_boot) and _hud != null:
		_hud.set_blackout(1.0, 0.0)
	# **初始化即禁用坦克**（不是等 `_begin_round` 才立闸）。
	#
	# Battle 一建好就是 ACTION_SELECT / current = PLAYER（见 `_begin_round` 顶上那段注释），
	# 而 `_busy` 声明时是 false、**只在 `_begin_round` 里那一句才置 true** —— 于是第 1 局从
	# 进屋、运镜、醒来一直走到合同签完这一段，`_on_tank_pressed()` 四道闸全过：环亮、炮管抬到
	# 待发，再点环就**真开炮**。而那时装填还没演、手里一张道具都没有，这一炮还会自己走完
	# `_after_shot`（可能再发一次牌 / 直接 `_round_over`），跟还在 await 的 `_begin_round` 抢戏。
	# 玩家原话：「坦克在合同签署之前没有『初始化』禁止使用，玩家在可能运镜过程中就点到坦克」。
	#
	# 合同期间另有 `_hud.set_blocked(true)` 吃点击，但那只从「纸摆上桌」开始；**纸摆出来之前**
	# 和「没有合同」两条路上没有别的东西挡着，所以闸门必须在这儿就立。
	# 释放点是现成的：`_begin_round` 每局都跑，它在开头接着 `_busy = true`，
	# 到 `_after_placement()` 才把 `_busy` / `_dealing` 一起复位 —— 换局、救回重打都不会焊死。
	_busy = true
	_await_entry()


func _bind() -> void:
	var b := _battle()
	if b == null:
		return
	# 每局 MatchFlow 都会 new 一个 Battle —— 所以这里必须幂等，并且每局都要重挂一次，
	# 不然「第 2 局之后比分不涨、整场永不结束」（刚踩过：一路跑到第 5 局）。
	if not b.round_ended.is_connected(_on_round_ended):
		b.round_ended.connect(_on_round_ended)
	if not b.logged.is_connected(_on_logged):
		b.logged.connect(_on_logged)
	if b.has_signal("fired") and not b.fired.is_connected(_on_fired):
		b.fired.connect(_on_fired)
	if b.has_signal("item_used") and not b.item_used.is_connected(_on_item_used):
		b.item_used.connect(_on_item_used)


func _on_fired(info: Dictionary) -> void:
	_stats.note_shot(info)


func _on_item_used(side: int, id: String) -> void:
	_stats.note_item(side, id)


func _on_round_ended(result: Dictionary) -> void:
	match_flow.on_round_ended(result)


func _on_logged(text: String) -> void:
	print("[3d] " + text)


func _battle() -> Battle:
	return match_flow.battle if match_flow != null else null


## 美工模型里残留了四个没命名的「球体」（Blender 默认中文名，挂在桌子底下那一小簇），
## 全项目零引用 —— 直接藏掉，别让它们露头。
## **只动 `球体`，别碰 `立方体` / `柱体`**：那两批里可能有正常的结构件。
## 要彻底铲掉请在建模软件里删源文件（在 tscn 里删会被重新导入冲掉）。
func _hide_model_garbage() -> void:
	# 注意：本脚本挂在 Game 上，Room 是 **兄弟** 节点（Game 的父节点 HOUSE3D 下），
	# 所以必须走 ../Room —— 写成 "Room" 会静默拿到 null，然后什么都不藏。
	var room := get_node_or_null("../Room")
	if room == null:
		return
	var hidden := 0
	for n in room.find_children("球体*", "", true, false):
		if n is Node3D:
			(n as Node3D).visible = false
			hidden += 1
	if hidden > 0:
		print("[3d] 藏掉 %d 个模型残留球" % hidden)


# ---------------------------------------------------------------- 幕 0 / 1：进门 → 第一幕装填

## 等进门演完（门口桌上必须是空的，发牌一律在这之后）。
func _await_entry() -> void:
	var gen := _gen
	# 先让一帧再动手：这一帧 root 还在 set up children（我们正处在 _ready 里），
	# 那时任何**懒建**（Music / Sfx 的 root.add_child）都会被引擎拒绝
	#（"Parent node is busy setting up children"）。等一帧之后一切就绪，
	# 从睁眼到合同再到计分板整段都正常。
	await get_tree().process_frame
	if gen != _gen:
		return
	# 进门曲：把「睁眼 → entry 台词 → 读合同」这一段垫住。
	# **合同是玩家手点的，读一分钟也可能** —— 这段必须有能循环的东西，
	# 否则长静默会被读成「卡住了」。
	# 没有 house_intro 就降级：把还在响的教程 B 压到很轻继续垫着
	#（不新增文件也能跑，只是听感差一档；计分板一到就被 house_main 顶掉）。
	# 主曲**不从这里起** —— 玩家定的：「计分板启动时才开始」（见 _begin_round）。
	if Music.has(&"house_intro"):
		Music.play(&"house_intro")
	else:
		Music.duck(-12.0, 0.0)
	# 刚看完教程 / 刚从开始页的黑里进来：从纯黑慢慢睁眼（黑接黑，不闪白）。
	# 标记一次性，读完就清。
	if GameSession.from_tutorial or _mode_from_boot:
		GameSession.from_tutorial = false
		if _hud != null:
			_hud.set_blackout(0.0, eye_open)
	if _entry_will_play():
		_hook_intro_started()          # 已在 _ready 挂过：这里只是幂等兜底
		# 兜底：进场要是在我们挂上之前就开播了（别的入口抢跑），补一次猫的入场 ——
		# 晚一点总比一直站在柜子边强。
		if not _intro_handled and bool(_entry.call("is_done")):
			_on_entry_intro_started()
		if _auto and _entry.has_method("play_intro"):
			_entry.call("play_intro")      # 冒烟不等点击
		await _entry.entered
	if gen != _gen:
		return
	# ① 一坐下就断片（**只有没人问过模式时才演**，见 wants_wake()）：
	#    黑幕压下去 → 黑里选模式 → 颤抖屏幕醒来 → 字和黑一起淡出
	if not _skip_wake():
		await _wake_up(gen)
		if gen != _gen:
			return
	# 落座后先静一秒：看清这间屋子再开口（一进门就开打，看着像秒切）。
	await _wait(entry_quiet)
	if gen != _gen:
		return
	await _say_wait(&"entry")
	if gen != _gen:
		return
	# 合同：摆出来给人读（这是屋里唯一讲"怎么点"的地方），但**不卡流程** ——
	# 签完就进第一轮。模式已经在开始页定过了。
	if _contract != null and not _contract_done and not _has_arg("--skip-contract"):
		var con_on = _contract.get("enabled")
		if con_on == null or bool(con_on):
			print("[3d] 合同：纸摊在桌上（点它凑近，再点一下就是签）")
			_contract.call("appear")
			if _hud != null:
				_hud.set_blocked(true)      ## 合同摆着时：坦克 / 目标环全部待机
			if _auto:
				_auto_sign_contract()
			await _wait_contract(gen)
			if gen != _gen:
				return
			_contract_done = true
			if _pres != null:
				await _pres.present_contract_look(false)     ## 抬回来
			await _contract.call("dismiss")                 ## 纸淡出 1 秒
			if _hud != null:
				_hud.set_blocked(false)
	_begin_round()


## 逻辑层：进屋这一拍「断片 → 黑里选模式 → 颤抖醒来」**该不该演**。
##
## 只有"没人问过模式"时才该演（直接开 HOUSE3D.tscn 调试、或命令行没给 --mode）。
## 从开始页（TerminalBoot）进来时 `_mode_from_boot` = true —— 模式已经选过了，
## 再压黑一次、再说一遍「这一桌：经典 · 三局」、再横摇八下，只有晕、没有信息。
## 玩家原话："进屋那段眩晕提醒当前模式可以清理掉了……我看着都要晕3D了"。
##
## 拆成两层是为了**测得动**：`_skip_wake()` 在 headless 下恒为 true，行为根本观察不到；
## 自检只问这一层（不看有没有人在看）。
func wants_wake() -> bool:
	return wake_pick and not _mode_from_boot


## 实际要不要演：在 `wants_wake()` 之上再叠「没人看 / 自检 / 抓图」这些外部条件。
## 无头也一律跳过 —— 那里没人点选项，摆了就把流程卡死。
func _skip_wake() -> bool:
	if not wants_wake():
		return true
	if DisplayServer.get_name() == "headless":
		return true
	return _auto or _has_arg("--skip-wake") or _has_arg("--mode=endless") \
		or _has_arg("--mode=classic")


## 断片：黑幕压到 0.86 → 黑里说「醒了？」→ 黑里选模式 → 颤抖着醒来
## → **字和黑幕一起淡出**（睁眼那一刻屏幕上什么都不留）。
##
## **只有"没人问过模式"时才走得到这里**（见 `wants_wake()`）：从开始页进来的玩家
## 走的是 `_await_entry` 开头那条"从纯黑渐亮"的路（`set_blackout(0, eye_open)`，不抖）。
func _wake_up(gen: int) -> void:
	if _hud == null:
		return
	_hud.set_blocked(true)
	_hud.set_blackout(0.86, 1.0)
	await _wait(1.0)
	if gen != _gen:
		return
	var hello := "醒了？"
	if GameSession.serial > 0:
		hello = "#%d，醒了？" % GameSession.serial
	_hud.call("say_text", hello)
	if _hud.has_method("pin_line"):
		_hud.call("pin_line")             ## 钉住：等会儿和黑幕一起淡出，别自己先没了
	await _wait(0.6)
	if gen != _gen:
		return
	var locked: Array = []
	if not _classic_cleared():
		locked.append(1)          ## 无尽先锁着：通关经典三局才开（开始页那条路不上锁）
	_hud.call("show_choice", "这一桌，怎么算。",
		"经典三局：生命 2 / 4 / 6，三局全胜。\n无尽：一条命打到底，输了就什么都没有。",
		PackedStringArray(["经典 · 三局", "无尽 · 不限局"]), locked)
	var idx: int = await _hud.choice_picked
	if gen != _gen:
		return
	_apply_mode(idx)
	_reset_match()
	# _reset_match 会顺手清掉教学台词：重新钉一句，让它在睁眼时和黑幕一起淡出。
	var picked: bool = match_flow != null and match_flow.rules.rounds < 0
	_hud.call("say_text", "这一桌：%s" % ("无尽 · 不限局" if picked else "经典 · 三局"))
	if _hud.has_method("pin_line"):
		_hud.call("pin_line")
	if _pres != null:
		await _pres.present_wake()
	if gen != _gen:
		return
	# 睁眼：黑幕升起来的同时，那屏字（面板 + 台词）跟着一起淡掉。
	# 玩家原话："醒来应该是字跟黑幕一起淡出，而不是字先没了。" 时长见 wake_open / wake_text_fade。
	_hud.set_blackout(0.0, maxf(wake_open, 0.0))
	if _hud.has_method("fade_choice"):
		_hud.call("fade_choice", wake_text_fade)
	if _hud.has_method("fade_line"):
		_hud.call("fade_line", wake_text_fade)
	await _wait(maxf(maxf(wake_open, wake_text_fade), 0.0) + 0.05)
	if gen != _gen:
		return
	_hud.call("hide_choice")
	_hud.call("say_text", "")
	_hud.set_blocked(false)


## 合同这一段：纸摊在桌上 → 玩家点一下（镜头凑近）→ 再点一下签完 → 往下走。
## **纸上只有一条路**（签）：模式在开始页定过，「先不上桌」那条假路 2026-12-08 已删
## （它和签署接的是同一个 on_done，签不签都进第一轮）。见 争议.md 十六。
func _wait_contract(gen: int) -> void:
	if _contract == null:
		return
	var done := [false]
	var on_done := func(_x = null) -> void: done[0] = true
	if _contract.has_signal("signed"):
		_contract.connect("signed", on_done, CONNECT_ONE_SHOT)
	await _contract.tapped
	if gen != _gen:
		return
	if _pres != null:
		_pres.present_contract_look(true)     ## 低头凑近（不 await：别让镜头卡住签名）
	_contract.call("set_near", true)
	while not done[0] and gen == _gen:
		await get_tree().process_frame


## 命令行模式：--mode=endless / --mode=classic（也认 --endless / --classic）。
func _mode_arg() -> int:
	if _has_arg("--mode=endless") or _has_arg("--endless"):
		return 1
	if _has_arg("--mode=classic") or _has_arg("--classic"):
		return 0
	return -1


func _classic_cleared() -> bool:
	return bool(Settings.classic_cleared)


## 一幕的开局。replay = 这一局是被救回来、重打同一局（局号不动、血量已经归位）。
##
## 顺序（就是玩家看到的顺序）：
##   板子归 "-" / 上局数字 → 猫一句 → **探身看计分机**（"-" → 局号 → 血量 0→X）
##   → 一句台词 → 装填（灯 + 弹药盒）→ 发牌
## 这一局装填之前要不要**先单独演盒子**（present_reload，切 CamAmmo 那条路）。
##   ammo_box_in_load = true → **永不**：盒子已经在 present_load 里（回座位之后）演了，
##                             这里必须返回 false，否则一场会演两遍。
##   ammo_box_rounds > 0 → 整场前 N 局各演一次（默认 1 = 只第 1 局）
##   ammo_box_rounds = 0 → 每局都演
##   ammo_box_rounds < 0 → 从不演
## 重打同一局（被救回来）永远不重演 —— 上一遍刚演过，再演就是重复。
## 局内换弹匣永远不演：那条路走 _play_load，根本不经过这里。
##
## 账本用 `_ammo_rounds_done`，**不用 rounds_started**：后者是自检/冒烟拿来等
## 「这一局开完了」的单调计数，换场归零会让 test_house3d 的 _wait_started(5) 永远等不到。
func _want_ammo_box(replay: bool) -> bool:
	if ammo_box_in_load:
		return false            ## 装填里已经演了，不许再单独演一遍
	if _pres == null or replay or ammo_box_rounds < 0:
		return false
	if ammo_box_rounds == 0:
		return true
	return _ammo_rounds_done < ammo_box_rounds


func _begin_round(replay := false) -> void:
	# 这一整幕是**演出**，不是你的回合：从进场到牌摆完，点坦克一律不接。
	# 以前这里没有任何门 —— 而 Battle 一建好就是 ACTION_SELECT / current = PLAYER
	#（见 battle.gd:_begin_turn），于是「弹药盒 → 探身看计分板 → 装填灯排」这十几秒里
	# 点坦克能直接把目标环点亮、在你拿到道具之前就开炮；更糟的是那一炮自己会走完
	# _after_shot（可能再 _deal 一次 / 直接 _round_over），而 _begin_round 这个协程
	# 还在 await 自己的演出，回来又 _deal() 一次 → 双发牌 / 幕次错位。
	# 释放点是现成的：_after_placement() 把 _dealing 与 _busy 一起复位；
	# 换局 _advance_round() / 结算按钮也会复位，不会把人焊在"忙"里。
	_busy = true
	# 换局兜底：上一局的演出可能被代际号掐断（`if gen != _gen: return` 那些出口
	# 一律不做声音收尾），留下的压低层会跟着新一局跑 —— 一次换局就能让主曲闷一整局。
	# 顺带修掉 _await_entry 的老账：house_intro 缺席时它压 -12dB 兜底，压完没人收，
	# 现在每局开场都会清干净（有 house_intro 时这行是空操作）。
	Music.clear_duck()
	_set_idle(false)          ## 环收掉 + 炮口归位 + 牌不可点（也顺手 set_tank_hint(false)）
	# 被救回来的重打同一局不算新的一局（统计里只记一次）
	if not replay and match_flow != null:
		_stats.note_round(match_flow.hp_max())
	var b := _battle()
	if b == null:
		return
	_bind()                     # 新的一局 = 新的 Battle，信号必须重挂
	# 猫爬起来 = 站起来 + 哈一口气（重整旗鼓，见 cat_actor.stand_up 的 hiss_after）。
	# **这一处不配音效**：receive_foe 是「对你哈气」的配套声（2.66s，和 Hiss 2.63s 对齐），
	# 而这里镜头多半还停在上一局的计分板上、紧接着就是装填的 8 颗 load_pip —— 放上去只会糊。
	# 它只在「你挨实弹坐回来」和「你点它的牌」这两处出声（见 house_presenter.present_fire
	# 收尾 / 本文件 _on_cat_annoyed）。
	if _cat != null and _cat.has_method("stand_up"):
		_cat.call("stand_up", true)
	if _cards != null:
		_cards.call("clear_all")
	if _board != null:
		_board.clear_lamps()
	if _hud != null:
		# 保险：换局绝不能带着黑屏 / 提示环进来（上一局的协程被代际号掐断了，
		# 但屏幕状态不会自己复原）。
		_hud.set_blackout(0.0, 0.0)
		_hud.set_tank_hint(false)
		_hud.call("reset_round_once")
		_hud.call("clear_fx")          ## 换局：白环 / 悬停全部清掉      ## 换局：每局一次的台词重新可用
	if not replay and _board != null and match_flow.round_index <= 1:
		# 一场的第一局：板子从 "-" 起（换到第 2/3 局时留着上一个数字，直接翻成本局）
		_board.set_round(HouseScoreboard.ROUND_EMPTY)
	print("[3d] 第 %d %s%s · 血量上限 %d" % [
		match_flow.round_index, match_flow.round_word(),
		"（被救回来，重打）" if replay else "开始", match_flow.hp_max(),
	])
	# 先看盒子，再抬头看计分板（玩家定的顺序）：一条从左扫到右的动线，中间不回头。
	# present_reload 演完**停在 CamAmmo**，下面 present_round_start 自己接 `count` 机位。
	var box := _want_ammo_box(replay)
	if box:
		_ammo_rounds_done += 1
		var info := b.stage_info()      # chamber_index = 0 → 本局的完整配比
		await _pres.present_reload(int(info.get("total", 0)),
			int(info.get("fresh", 0)), int(info.get("expired", 0)))
	if replay:
		await _say_wait(&"revived")
		# 被救回来：present_revive 演完**镜头就停在计分机上**（刚演过血量 0→X），
		# 装填接着在同一个机位上演。这里不用传 from_board —— ShotDirector 认出
		# 「已经站在这台机位上」就不会再挪一次（以前恒为 false：板子前白站 0.7 秒）。
		await _play_load()
		rounds_started += 1
		_deal()
		return
	# 最后一局（cable_cut_at() > 0 = 经典第 3 局）先交代两句再发牌：
	#   ① 「最后两分，你最好别那么倒霉」—— 局号 / 血量演完、镜头正对着板子时说；
	#   ② 「这么多道具，不使用的话，栈堆可是会溢出的」—— 装填演完、灯排落位后再说。
	# 必须**一前一后**：字幕条只有一条，两句同时进就互相顶掉。
	# 用 cable_cut_at() 而不是 round_index == 3：换模式 / 被救回来重打都不会误触，
	# 而 say_once 保证整场只说一次。
	var final_round := b.cable_cut_at() > 0
	# 计分板启动的那一刻 = 这一局的开场：主曲 / 低分曲**从这里起**（进场和合同段不占，
	# 那段由 house_intro 垫着）。每局都会调，但 Music.play 同名不重放，
	# 所以第 2/3 局不会把还在放的音乐从头切一遍。
	_sync_music()
	if _pres != null:
		await _pres.present_round_start(match_flow.round_index, match_flow.hp_max())
	# 局号**不念**：计分机中间那个数字就是局号，再念一遍纯噪音。
	# （present_round_start 已经把「-」→ 局号 → 血量 → 收回 演完了，画面自己说清楚。）
	if final_round:
		await _say_once_wait(&"last_two")
	await _play_load(false, true)
	if final_round:
		await _say_once_wait(&"stack")
	rounds_started += 1
	_deal()


## 装填演出：数量 → 新鲜/过期 → 洗牌黄 → 落位。数字（发数）由 Battle 给。
## short = 换弹匣（一局中间那几次），停得短一点。
## from_board = 上一拍已经把镜头挪到计分机了（开局初始化），别再播一次 count。
##   （ShotDirector 现在也会自己认出「已经站在这台机位上」，所以这条只是明说意图，
##    传不传都不会为了同一个姿势多挪 0.7 秒 —— 见 cam_rig.near_pose / 争议.md 十七）
##
## 台词的顺序是**先起镜头、再等它到位才开口**：
## 以前是先 say 再 present_load，于是「装填。N 发。」整句都是在镜头往计分机滑的路上
## 打出来的 —— 字钉在屏幕上、背景在动，读起来像字粘在画面上一起飘。
func _play_load(short := false, from_board := false) -> void:
	var gen := _gen
	var b := _battle()
	if b == null or _pres == null:
		await get_tree().process_frame
		return
	var info := b.stage_info()
	# 重装即解围：Battle._load() 里 skip_next 已经清零了，画面上的黄油要跟着化掉 ——
	# 否则"其实已经没被围"和"分数上还糊着一片"两件事同时成立。
	_pres.sync_butter(b)
	var t0 := _clock
	var total := int(info.get("total", 0))
	var fresh := int(info.get("fresh", 0))
	var expired := int(info.get("expired", 0))
	print("[3d] 装填%s：%d 发（新鲜 %d / 过期 %d）" % [
		"（换弹）" if short else "", total, fresh, expired,
	])
	await _cut_line(0.8)      # 上一句结果字先让玩家看清再切
	t0 = _clock               # 计时从运镜真的开始算（不含"等字看完"）
	await _pres.present_load(total, fresh, expired, short,
		# 整场只说一次：每局开局都念「看清楚。N 发 —— X 新鲜、Y 过期。」会变成噪音，
		# 而且计分板那排灯本身就把发数说清楚了。弹匣打空的重装同理（_say_once 一起管了）。
		func() -> void: _say_once(&"reload", [total, fresh, expired]),   ## 镜头到位、灯亮之前：报数
		from_board,
		ammo_box_in_load)     ## 盒子这一拍：默认在装填末尾、回座位之后演（不聚焦）
	if gen != _gen:
		return
	print("[3d] 幕=装填 用时=%.2fs" % (_clock - t0))


## 左上角信息卡：局号 + 本局上限 / 本次配比 / 掉血规则（规则层给数，这里只排版）。
## **已停用**：3D 有计分板，常驻三行文字只会挡视线（HouseHud 那边也默认关）。
func _update_info() -> void:
	pass


# ---------------------------------------------------------------- 幕 3：发牌 / 摆放

## 把两侧「桌上有什么」对齐 Battle.items —— 3D 只投影，不发明。
##
##   fresh = true  → 一局的开场：清空重发（猫那排飞进去，你的散在中间等你自己搬）。
##   fresh = false → 局内换弹：**已经摆好的原地不动**，只把新拿到的补上来
##                   （你的散到中间让你拿，猫的飞进它那排的空位）。
##
## 以前换弹走的是 _deal()（里面先 clear_all()）：你已经摆好的牌会被整批抓回中间
## 重摆一遍，读起来就是「用过的东西又冒出来了」；而猫那侧的新牌压根没人投影，
## 要等你下一次点牌才凭空长出来（见 争议.md 十七）。
func _sync_hands(fresh := true) -> void:
	var b := _battle()
	if b == null or _cards == null:
		return
	if fresh:
		_cards.call("clear_all")
		_cards.call("sync_hand", 1, b.items[Rules.AI], &"deal")
		_cards.call("sync_hand", 0, b.items[Rules.PLAYER], &"fan")
		return
	_cards.call("sync_hand", 1, b.items[Rules.AI], &"refill")
	_cards.call("sync_hand", 0, b.items[Rules.PLAYER], &"refill")


## 一串道具 id → 「手套、耳机」（播报用）。
func _item_names(ids: Array) -> String:
	var names := PackedStringArray()
	for id in ids:
		names.append(Rules.item_name(str(id)))
	return "、".join(names)


## 猫那排先飞进去（公开信息），中间散你自己的牌，等玩家一张张搬空。
func _deal() -> void:
	_deal_serial += 1                 ## 作废上一次还在跑的 _deal（连发牌只认最后一次）
	var serial := _deal_serial
	var gen := _gen
	var b := _battle()
	if b == null or _cards == null:
		return
	var t0 := _clock
	_sync_hands(true)
	var n := int(_cards.call("pending_count"))
	_dealing = true
	print("[3d] 发牌：中间 %d 张（你的）/ 猫那排 %d 张" % [n, b.items[Rules.AI].size()])
	if n <= 0:
		# 规则如此：经典第 1 局是空桌（RunRules.items_for_round(1) = []）。
		# **必须把「空」演出来** —— 以前这里只打一行日志就跳过（present_empty_table 写好了
		# 却从没被调用过），玩家第一局看到桌上空的、猫那边也空，只会以为「道具没发出来」。
		#
		# 但**整场只演一次**：第 1 局里 _deal() 会被叫好几次（开局 / 弹匣打空换弹后
		# 的 reloaded / 被救回来重打），以前每一遍都低头看一次空桌 —— 玩家原话
		# 「道具第一回合重载时依然是空的」就是这么来的。台词 no_items 早就靠
		# HUD._once_said 挡成整场一次了，运镜却没跟着挡，这里补上。
		print("[3d] 这局没有道具（规则：第 1 局空桌）")
		if gen != _gen or serial != _deal_serial:
			return
		if _pres != null and not _empty_table_seen:
			_empty_table_seen = true
			await _pres.present_empty_table()      ## 低头看一眼空桌 → 回座位（整场一次）
		elif _pres != null:
			print("[3d] 空桌运镜已演过（整场一次）：这一拍不再低头")
		if gen != _gen or serial != _deal_serial:
			return
		await _say_once_wait(&"no_items")          ## 整场只说一次（和 reload 一个待遇）
		if gen != _gen or serial != _deal_serial:
			return
		print("[3d] 幕=空桌 用时=%.2fs" % (_clock - t0))
		_after_placement()
		return
	# 发牌这一拍**固定回你的座位**，不按 b.current 走：
	# _load() 已经把 current 设成了下一手（可能就是猫），可你手上的牌还没摆完 ——
	# 镜头这一转头就等于提前替你宣布"轮到猫了"，而桌上还散着你的牌。
	if _pres != null:
		await _pres.present_handoff(Rules.PLAYER)
		_pres.present_turn(Rules.PLAYER)
	_turn_side = Rules.PLAYER
	if gen != _gen or serial != _deal_serial:
		return
	_cards.set("interactive", true)
	if _auto:
		# 冒烟：没人点牌，直接替你摆完（真跑的时候这里等你的手）。
		await _wait(0.12)
		if gen != _gen or serial != _deal_serial:
			return
		_cards.call("finish_placement")
	await _wait_placed(gen, serial)
	if gen != _gen or serial != _deal_serial:
		return
	print("[3d] 幕=发牌 用时=%.2fs" % (_clock - t0))
	_after_placement()


## 局内换弹之后的发牌：旧牌不动，新牌补上来，然后**等你把新的摆完**。
##
## 和 _deal() 的区别（见 争议.md 十七）：
##   · 不 clear_all —— 你已经摆好的牌原地不动（不再「用过的东西又冒出来」）
##   · 不演「空桌」那一拍（那是开局的教学，整场一次）
##   · 满格被丢弃的牌（b.last_discarded）单独演一拍：摆出来 → 指上去能看清 → 当场没了
func _deal_refill() -> void:
	_deal_serial += 1
	var serial := _deal_serial
	var gen := _gen
	var b := _battle()
	if b == null or _cards == null:
		return
	var t0 := _clock
	_sync_hands(false)
	var n := int(_cards.call("pending_count"))
	var dropped: Array = []
	if b.last_discarded.size() > Rules.PLAYER:
		dropped = b.last_discarded[Rules.PLAYER]
	_dealing = true
	print("[3d] 换弹发牌：中间新增 %d 张 · 满格丢弃 %d 张" % [n, dropped.size()])
	# 发牌这一拍固定回你的座位（同 _deal：牌还没摆完，镜头不许先跑去宣布轮到谁）。
	if _pres != null:
		await _pres.present_handoff(Rules.PLAYER)
		_pres.present_turn(Rules.PLAYER)
	_turn_side = Rules.PLAYER
	if gen != _gen or serial != _deal_serial:
		return
	if not dropped.is_empty():
		# 抽到也留不住的牌：摆出来停一会儿（鼠标指上去镜头推近一点点），然后收走。
		_cards.call("show_overflow", dropped)
		if _hud != null:
			_hud.say_text("道具格满了 —— %s 留不住。" % _item_names(dropped))
		# 轮询状态等这一拍演完（玩家提前动手摆牌会让它提前收）。
		while bool(_cards.call("overflow_busy")) and gen == _gen and serial == _deal_serial:
			await get_tree().process_frame
		if gen != _gen or serial != _deal_serial:
			return
	_cards.set("interactive", true)
	if _auto:
		await _wait(0.12)
		if gen != _gen or serial != _deal_serial:
			return
		_cards.call("finish_placement")
	await _wait_placed(gen, serial)
	if gen != _gen or serial != _deal_serial:
		return
	print("[3d] 幕=换弹发牌 用时=%.2fs" % (_clock - t0))
	_after_placement()


## 等「桌上那张牌」把使用态演完（`HouseCards.used_busy`）。
##
## 规矩：**桌上的牌演完，镜头才准动**。以前 sync_hand 之后紧接着就 present_gloves /
## present_headphones / …（第一句就是 `_dir.play("count")`），于是牌还在冲大的时候
## 镜头已经转头去看计分机了 —— 玩家根本看不清是哪张被用掉（见 争议.md 十七）。
func _wait_used() -> void:
	while _cards != null and is_inside_tree() and bool(_cards.call("used_busy")):
		await get_tree().process_frame


## 等「还在飞进来的牌」落位（`HouseCards.arriving_busy`）。
##
## **规矩和 _wait_used() 同一条：牌演完，下一拍才准动。**
## 猫在 `_ai_turn` 里换完弹 `_sync_hands(false)` 之后是直接 continue 的（以前没人等）：
## 下一拍立刻用 `card_at()` 取到的是**半空里那张**（`global_position` 还是「玩家桌子
## 中间那堆」的起点），`use_beat` 让猫朝桌子中间去够牌；紧接着 `use_item` 又在同一条
## 节点上开使用态 tween —— 「补道具」和「用道具」演成一段（玩家原话，见 争议.md 十七）。
##
## gen 只认当下的：等待期间换局就作废（和 _wait_placed 同一套代际规则）。
func _wait_cards_settled(gen: int) -> void:
	if _cards == null:
		return
	var t0 := _clock
	var waited := false
	while gen == _gen and is_inside_tree() and bool(_cards.call("arriving_busy")):
		waited = true
		await get_tree().process_frame
	if waited and gen == _gen:
		print("[3d] 等补牌落位 用时=%.2fs" % (_clock - t0))


## 等手牌全上桌。查状态、不信一次性信号 ——
## placement_done 是在 finish_placement() 里**同步**发出的，等我们挂上监听时早发过了，
## 那样 await 永远等不到（第 2 局就是这么卡死的：日志停在「发牌：中间 2 张」再无下文）。
##
## serial 是发牌代际号：下一局的 clear_all() 会把中间那堆清空、让这个循环"假放行"，
## 所以除了 gen 还要认 serial —— 两个都对得上才算真搬完。
func _wait_placed(gen: int, serial: int) -> void:
	while gen == _gen and serial == _deal_serial and is_inside_tree():
		if int(_cards.call("pending_count")) <= 0 and int(_cards.call("held_index")) < 0:
			return
		await get_tree().process_frame


## 换弹补到你桌上的牌还散在中间：**搬完才轮到你的手**。
##
## 和 `_deal_refill()` 的尾巴是同一道门（那边是玩家自己回合换弹，一直就有）；
## 猫的回合换弹只调 `_sync_hands(false)` 补牌、**没人等** —— 它一回合结束就
## `_busy = false` + `_set_idle(true)`，于是车亮着、桌上还散着你的新牌，
## 点车就直接进了选目标（玩家原话：「道具没被拿完就允许坦克选目标」）。
## 实测：无尽里 11 次换弹只有 4 次走 `_deal_refill`，另外 7 次是猫打空弹匣。
##
## 这里**不重发牌**（牌已经在 `_fan` 里了），只把 `_dealing` 立起来等玩家搬完，
## 再交给 `_after_placement()` 接下一拍（它复位 `_dealing` / `_busy` 并 present_turn）。
## gen / serial 只认当下的：搬牌期间换局就作废，和 `_wait_placed()` 同一套代际规则。
##
## **领牌这一拍的说法和 `_deal()` / `_deal_refill()` 是同一套**：先把镜头交回你、
## 铃 / 灯切到你这一侧（present_handoff → present_turn → `_turn_side`），**再**让你搬。
## 以前这里少了这三句：猫把弹匣打空（或它用大红叉弹空）之后，灯还亮在它那侧、
## 你却能拖自己的新牌，摆完才「叮」一下切过来 —— 玩家实测报「轮次切换和领道具期间
## 有冲突、容易误会」。三条领牌入口必须同一套说法，别只对齐其中两条。
func _await_hand_placed() -> void:
	var gen := _gen
	var serial := _deal_serial
	_dealing = true
	if _hud != null:
		_hud.set_tank_hint(false)      # 搬牌这几秒别给「可以点车」的呼吸环
	if _cards == null:
		return
	print("[3d] 补摆：中间 %d 张（换弹补来的）—— 搬完才轮到你" % int(_cards.call("pending_count")))
	if _pres != null:
		await _pres.present_handoff(Rules.PLAYER)
		_pres.present_turn(Rules.PLAYER)
	_turn_side = Rules.PLAYER
	if gen != _gen or serial != _deal_serial:
		return
	_cards.set("interactive", true)
	if _auto:
		# 冒烟：没人搬，直接替你摆完（真跑的时候这里等你的手）。
		await _wait(0.12)
		if gen != _gen or serial != _deal_serial:
			return
		_cards.call("finish_placement")
	await _wait_placed(gen, serial)
	if gen != _gen or serial != _deal_serial:
		return
	_after_placement()


## 摆完了：该谁行动。
func _after_placement() -> void:
	_dealing = false
	_busy = false
	var b := _battle()
	if b == null:
		return
	if b.state == Rules.State.ROUND_OVER:
		_round_over()
		return
	print("[3d] 轮到%s" % ("你" if b.current == Rules.PLAYER else "猫"))
	if b.current == Rules.PLAYER:
		await _present_turn()
		_set_idle(true)
		if _auto:
			_auto_player_turn()
	else:
		# 猫的回合：你的牌还留在桌上（看得见），但拖不动 ——
		# 以前这里没关 interactive，于是猫"思考"的那几秒里你还能把自己的牌拖来拖去。
		if _cards != null:
			_cards.set("interactive", false)
		await _present_turn()
		_ai_turn()


# ---------------------------------------------------------------- 幕 4：轮到你（点坦克 → 点环）

func _on_tank_pressed() -> void:
	if _busy or _dealing:
		return
	# 桌上还散着没搬进格子的牌：先把它们收好（兜底）。
	# 猫的回合里换弹补来的牌走不到 _deal_refill() 那道门（见 _ai_turn 末尾），
	# 以前这道闸一放行，车亮着、牌还散在中间 —— 玩家原话「道具没被拿完就允许坦克选目标」。
	if _cards != null and int(_cards.call("pending_count")) > 0:
		return
	var b := _battle()
	if b == null:
		return
	if b.state != Rules.State.ACTION_SELECT or b.current != Rules.PLAYER:
		return
	_armed = true
	_focus_side = -1
	if _hud != null:
		_hud.arm(true)
		_hud.set_tank_hint(false)      # 已经点过车了，可点提示收掉
		_say_once(&"pick_target")
	if _turret != null:
		_turret.hold_ready()               # 准备攻击：抬到待发角，然后**停住不动**
	if _cards != null:
		_cards.set("interactive", false)   # 选目标的这几秒别误点牌
	if _auto and _hud != null and not _ring_logged:
		_ring_logged = true
		print("[3d] 目标环屏幕位置：对面 %s / 自己 %s（视口 %s）" % [
			str(_hud.ring_screen(0)), str(_hud.ring_screen(1)),
			str(get_viewport().get_visible_rect().size),
		])


func _on_target_pressed(target: int) -> void:
	if _busy or not _armed:
		return
	_armed = false
	_player_fire(target)


func _on_target_canceled() -> void:
	_armed = false
	_set_idle(true)


## 回到「手刹」状态：环收掉、炮口归位、牌重新可点（如果这一拍允许点牌）。
##
## do_rest = false：**开炮那一下别归零**。炮口已经锁在目标上了，一旦 rest 它，
## present_fire 的 aim_to 就得从零位再转一次 —— 锁定的成果被抹掉，还多一次甩头。
func _set_idle(cards_clickable: bool, do_rest := true) -> void:
	_armed = false
	_focus_side = -1
	if _hud != null:
		_hud.arm(false)
		# 现在能点车 → 车身上出现呼吸环（零文字的可点提示）；不能点 → 收掉。
		_hud.set_tank_hint(cards_clickable)
	if _turret != null and do_rest:
		_turret.rest()         # 按角度慢慢回零位（瞬移 / 0.3 秒硬拉都是一次「诡异跳动」）
	if _cards != null:
		_cards.set("interactive", cards_clickable)
	if cards_clickable:
		_hint_aim()            # 开局教学：第一局才真说，之后内部直接 return（零耗时）


## 开局教学：**只在第一局、第一次轮到玩家时**说「该你了。」+「点车。」。
##
## 为什么要分两句：挤在同一帧会互相顶掉（后一句直接替换前一句）；更要紧的是
## **提示必须在玩家动手之前出现** —— 以前那句「点车，再点环。」是点了车才说的，
## 等于在事成之后才给说明书。
##
## 为什么只第一局：每回合都提醒 = 噪音。第二局起玩家已经会了，车身上还有可点的
## 呼吸提示（那是零文字的，永远在）。走 say_once，标记在 HouseHud 里，
## 整场重开时 _reset_match() 会清掉。
##
## **先查再说**：说过之后这里零耗时 —— 不给每回合白加一个 await。
func _hint_aim() -> void:
	if _hud == null or _hud.once_said(&"aim_hint"):
		return
	var gen := _gen
	await _say_once_wait(&"your_turn")     # 先「该你了。」并让它读完
	if gen != _gen:
		return
	await _say_once_wait(&"aim_hint")      # 再「点车。」


## 焦点锁定：**只有一件事驱动炮口 —— 鼠标指到哪个环上**。
##
## 以前是 _process 里每帧把鼠标投到桌面追过去，炮管满桌乱甩（"坦克太多动"），
## 而且没有"检测到目标"这一拍。现在：没指到环 = 待发姿势静止；指到环 = 立刻硬转过去
## 并点一下头，这就是"检测到目标、立刻激活"。
func _tick_focus() -> void:
	if _turret == null or _hud == null or not _armed:
		return
	var h := _hud.hovered()
	if h == _focus_side:
		return
	_focus_side = h
	if h == HouseHud.TARGET_NONE:
		_turret.hold_ready()          # 指空了：回待发角，静止
		return
	_turret.lock_to(_hud.aim_point(h))
	_turret.nod()                     # "上膛"那一下


## 「该谁了」这一拍。**换手**才算一出戏：演 handoff（抬头看对面 / 回座位 + 铃 + 炮塔慢转）。
## 同一个人连续几发不算 —— 不然每发都要摇一次镜头，那就又碎了。
func _present_turn() -> void:
	var b := _battle()
	if b == null or _pres == null:
		return
	var gen := _gen
	_sync_hp(false)     # 兜底：换手前血板一定对齐（diff 过的，没变就什么都不做）
	if _turn_side != b.current:
		_turn_side = b.current
		_busy = true
		await _cut_line(0.5)             # 运镜一开始就收字（字和运动画面不共存）
		var t0 := _clock                  # 计时从运镜真的开始算（不含"等字看完"）
		await _pres.present_handoff(b.current)
		if gen != _gen:
			# 换局了：这一拍作废，但 _busy 必须放开 —— 不放开，新一局的牌再也点不动
			_busy = false
			return
		print("[3d] 幕=交接 用时=%.2fs（%s）" % [
			_clock - t0, "你" if b.current == Rules.PLAYER else "猫",
		])
		_busy = false
	_pres.present_turn(b.current)


# ---------------------------------------------------------------- 幕 5：开炮

func _player_fire(target: int) -> void:
	var b := _battle()
	if b == null:
		return
	if b.state != Rules.State.ACTION_SELECT or b.current != Rules.PLAYER:
		return
	_busy = true
	_set_idle(false, false)          # 收环，但**别把炮口归零**（它已经锁在这个目标上了）
	var gen := _gen
	var res := await _shoot(Rules.PLAYER, target, gen)
	if gen != _gen:
		return
	_after_shot(res)


## 演一枪：request_shoot → 炮口转 → 那一条灯亮出真假 → 开炮 → 熄灯掉血。
## 只演不判：suit / hp 全从 Battle 拿。
func _shoot(actor: int, target: int, gen: int) -> Dictionary:
	var b := _battle()
	if b == null:
		return {}
	var suit := b.current_suit()
	var victim := actor if target == Rules.Target.SELF else 1 - actor
	var aimed_at_me := actor == Rules.AI and target != Rules.Target.SELF
	var res := b.request_shoot(target)
	print("[3d] 开炮：%s → %s · %s · damage=%d · 血 你=%d 猫=%d · 下一手=%d" % [
		"你" if actor == Rules.PLAYER else "猫",
		"自己" if target == Rules.Target.SELF else "对面",
		"过期" if suit == Rules.Suit.EXPIRED else "新鲜",
		int(res.get("damage", 0)), int(b.hp[0]), int(b.hp[1]), int(b.current),
	])
	# 它把炮口转过来 —— 这一句是「对手回合没有动作」的一半解释，得说出口。
	# 但要说在**炮口已经指着你**的那一拍之后（先在就喊，字会打在推近的画面上）。
	await _cut_line(0.6)
	# 这一枪把弹匣打空了（res.reloaded）：装填紧接着在**同一块计分板**上演，
	# 所以先别回座位 —— stay_at_board 让「受击 → 掉血 → 装填」读成一个镜头。
	var reloading := bool(res.get("reloaded", false)) and b.state != Rules.State.ROUND_OVER
	if _pres != null:
		await _pres.present_fire(actor, victim, suit, int(b.hp[victim]),
			func() -> void:
				if aimed_at_me:
					_say(&"ai_aim"),
		func() -> void:
			# 揭晓完、炮响前：只留「玩家自射空包」（那时没有黑幕，这句说得完）
			pass,                            ## 空包不说了：炮声和灯已经说明
		reloading,
			match_flow.can_revive())        ## 第 3 局 = 缆线已断：黑幕里不放除颤器
	if gen != _gen:
		return res
	# 猫的余味：玩家刚睁眼、血格少了一格，这时候才开口（黑幕挡不着了）
	if aimed_at_me and suit == Rules.Suit.EXPIRED and int(b.hp[victim]) <= 0:
		_say(&"hit")               ## 只在致命那一发
	if reloading:
		# 镜头要是已经停在计分机上（你挨实弹 / 它被打死那两支），
		# `ShotDirector` 会认出「已经在这儿」，那一次 count 变成零成本；
		# 空包 / 它掉血没死时镜头还在炮口，这里就真的走过去。
		await _play_load(true)
	return res


## 这一枪之后：局结束 / 弹匣空了 / 该谁。
func _after_shot(res: Dictionary) -> void:
	var b := _battle()
	if b == null:
		return
	var gen := _gen
	# 黄油把谁的回合整个抹掉：规则层在 _begin_turn 里就把 skip_next 消费掉了，可那时还在
	# request_shoot() 内部 —— 紧跟其后的是开枪结果和 AI 的 tell，玩家一帧都看不到
	# （2D 那边黄油原先就是这么被静音的）。所以「抖两下化掉 + 补一句话」的播报权收到这里，
	# 而且必须抢在下面任何一次 _sync_hp / _present_turn 之前：那两条会调 sync_butter
	# 静默收走，抢在前面才演得到"化掉"那一下。
	for raw in res.get("skipped", []):
		var side := int(raw)
		if _pres != null:
			await _pres.present_butter_melt(side)
		if gen != _gen:
			return
		if _hud != null:
			_hud.say(&"butter_skip")
	if b.state == Rules.State.ROUND_OVER:
		_round_over()
		return
	if bool(res.get("reloaded", false)):
		_deal_refill()              # 新弹匣 = 新道具：旧牌不动、新牌补上来（自己会接下一幕）
		return
	_busy = false
	if b.current == Rules.PLAYER:
		await _present_turn()      # 换手：回座位 + 铃
		_set_idle(true)
		if _auto:
			_auto_player_turn()
	else:
		await _present_turn()      # 换手：抬头看对面 + 铃 + 炮塔慢转过去
		_ai_turn()


# ---------------------------------------------------------------- 用牌

## 血量也只投影：板子永远等于 Battle.hp。
##
## 以前血板只在四处被写（开局 0→X / 被救回来 / 开枪掉血 / 一场归零），
## 口香糖在规则层把 hp +1 之后**没人接** —— 于是「牌收走了、血还是 1」。
## 现在统一成投影，和 sync_hand 同一个道理：**diff 过了才写**。
## 所以它可以被随便调（兜底、演出回调、每回合一次都行），
## 没变化时一个字节都不写，也不会把正在跑的 pop_hp 打断。
##   pop = true  → 涨了要「被砸一下」（冲大 + 闪白），和扣血同一个动作语言
##   pop = false → 平滑滚过去（兜底用；值没变就完全不动）
func _sync_hp(pop := false) -> void:
	var b := _battle()
	if b == null or _board == null:
		return
	for side in [Rules.PLAYER, Rules.AI]:
		var want := int(b.hp[side])
		if _board.hp_of(side) == want:
			continue
		var who := "你" if side == Rules.PLAYER else "猫"
		print("[血] 同步 %s → %d" % [who, want])
		if pop:
			_board.set_hp(side, want)
			_board.pop_hp(side)
		else:
			_board.roll_hp(side, want, 0.25)
	# 黄油的存亡也顺手对齐一次（规则说了算：skip_next 为假 = 围困已消费 / 重装解围）。
	# 这里只做静默收走；"看见它化掉"那一下走 present_butter_melt（_after_shot 里）。
	if _pres != null:
		_pres.sync_butter(b)
	# 血量变了 = 「有没有人快死了」可能变了 → 顺手对一次音乐（幂等，没变就空操作）。
	_sync_music()


## BGM 跟着「有没有人快死了」走：任一方 ≤ MUSIC_LOW_HP 就切低分曲，否则主曲。
## **幂等**：`Music.play` 同名不重放 —— 所以每回合 / 每次掉血 / 每次加血都能随便调。
func _sync_music() -> void:
	Music.play(&"house_low" if _low_hp_now() else &"house_main")

## 任一方血量 ≤ MUSIC_LOW_HP。
## 经典第 1 局上限就是 2 → 整局 true（设计如此：第一局本来就短、就紧）；
## 第 2/3 局上限 4/6，掉到 2 才 true；加回上去（口香糖）会自己切回主曲。
func _low_hp_now() -> bool:
	var b := _battle()
	if b == null:
		return false
	for side in [Rules.PLAYER, Rules.AI]:
		if int(b.hp[side]) <= MUSIC_LOW_HP:
			return true
	return false

## 结算曲。**先让场子静满 MUSIC_RESULT_GAP 秒再接** ——
## 玩家定的：「分数清零与结算之间背景音乐停 1 秒后才接上」。
##
## stop() 在 _round_over 里就发生了（清零那一瞬），这里只负责补齐剩余静默。
## 中间那几句台词（~3.5s）本来就在静默里说完，所以多数时候这里一秒都不用等。
##
## **不阻塞**（不 await）：音乐不该挡住结算幕和「再来一场」那颗按钮。
## 定时器挂在 SceneTree 上，这一局结束也不影响它到点。
func _play_result_music(won: bool) -> void:
	var gap := MUSIC_RESULT_GAP - Music.seconds_since_stop()
	if gap <= 0.0:
		Music.play(&"result_win" if won else &"result_lose")
		return
	print("[音乐] 结算前补静 %.2fs" % gap)
	var want: StringName = &"result_win" if won else &"result_lose"
	var tree := get_tree()
	if tree == null:
		Music.play(want)
		return
	tree.create_timer(gap).timeout.connect(func() -> void: Music.play(want))


## 这张牌用掉时，桌上那张该怎么收：&"quiet" = 不演使用态（见 QUIET_CONSUME），
## 其余一律 &"hold"（原地冲大一次再缩没 —— 所有牌的默认动作语言）。
func _consume_layout(id: String) -> StringName:
	return &"quiet" if QUIET_CONSUME.has(id) else &"hold"


## 你把一张牌摆上了桌 —— **不是**用掉它（摆牌只是把它从中间搬到自己的格子里）。
## 真正的使用是再点它一下 → _on_card_clicked。
func _on_card_placed(slot: int, id: String) -> void:
	if _auto:
		print("[3d] 上桌：%02d %s" % [slot, id])


## 你点了桌上已经摆好的那张牌 = 要用它（和 2D 点道具按钮同一件事）。
## 用不了就抖一下留在原地；用掉了才收走 —— 这样「满血抽到纸巾」也不会把牌卡死在格子里、
## 更不会白丢一个回合。
func _on_card_clicked(slot: int, id: String) -> void:
	var b := _battle()
	if b == null or _cards == null:
		return
	if _dealing or _busy:
		print("[3d] 用牌被挡：正在演（dealing=%s busy=%s）" % [str(_dealing), str(_busy)])
		_cards.call("shake", slot)
		return
	if b.state != Rules.State.ACTION_SELECT or b.current != Rules.PLAYER:
		print("[3d] 用牌被挡：state=%d current=%d（不是你的选择阶段）" % [b.state, b.current])
		_cards.call("shake", slot)
		return
	var gen := _gen
	# 私知牌要在 use_item **之前**取证：它会清空 knows_current / known_suit，
	# 并把被翻掉的那条从 known_pos 里删掉 —— 事后再问什么都问不到了。
	var knew := int(b.known_suit[Rules.PLAYER])
	var seen_keys: Array = b.known_pos[Rules.PLAYER].keys()
	# 桌上该有哪些牌，要在 use_item **之前**拍快照：大红叉弹出最后一发时规则层当场
	# `_load()` 重装，新道具直接进 b.items —— 拿「之后」的 b.items 去 sync 会走
	# to_fan=false → `_spawn_in_slot`，新牌自己飞进格子（玩家原话「没让我搬就自己
	# 进格子了」），`_deal_refill` 再 sync 时 `中间新增 0 张`、补摆那一步整个被跳过。
	var items_before: Array = b.items[Rules.PLAYER].duplicate()
	var res := b.use_item(id)
	if not bool(res.get("ok", false)):
		print("[3d] 这张现在用不了：%s" % str(res.get("reason", "")))
		_cards.call("shake", slot)
		return
	print("[3d] 用牌：%s" % id)
	_hud.call("flash_item", id)   ## 底部亮 1.8 秒：告诉你它生效了
	# 从这一刻到这一整拍演完，牌都不许再点 —— 以前只有口香糖那几支会置 _busy，
	# 于是「牌正在冲大 / 镜头已经在路上」的那一秒里还能再点一张。
	_busy = true
	# ★ 专注压低：用道具这一整段把 BGM 让开 5dB（「轮到我了」）。
	#   收尾在下面的两处真出口（换弹转发牌 / 这一拍末尾）；中途那些
	#   `if gen != _gen: return` 全是换局，交给 _begin_round 的 clear_duck() 收 ——
	#   逐点补 unduck 迟早漏一个。
	Music.duck_layer(&"focus", Music.FOCUS_DB, Music.FOCUS_IN)
	# 把**点的那一格**传下去：同 id 多张时，规则层 erase() 删数组第一个、视觉层按计数
	# 抵到最右那张 —— 不传 slot 就是「点左边、右边消失」（见 _sync_diff 第 0 步）。
	# 弹空 = 换弹：新到手的那几张**不在这里补**（它们要等装填演完、由下面 _deal_refill()
	# 的 `_sync_hands(false)` 散到桌子中间等你自己搬）—— 这一拍只收走你点的这张。
	var shown: Array = b.items[Rules.PLAYER]
	if bool(res.get("reloaded", false)):
		shown = items_before.duplicate()
		shown.erase(id)
	_cards.call("sync_hand", 0, shown, _consume_layout(id), slot)
	# **桌上那张先演完，镜头才准动**：使用态 = 冲大 used_scale + 停 used_hold + 缩没。
	# 不等它的话，下面 present_* 的第一件事就是 `_dir.play("count")` —— 牌还在冲大，
	# 镜头已经转头去看计分机了，玩家根本看不清是哪张被用掉（见 争议.md 十七）。
	await _wait_used()
	if gen != _gen:
		return
	# 演什么由「这张牌给了你什么」决定，不是由「它改不改血」决定：
	#   口香糖 → 改血，数字必须在你看得见的时候涨（present_gum）；
	#            第 3 局断缆后回不上血，数字改成跳一个「?」再落回原数
	#   手套   → 私知：当前这一发（present_gloves，灯排上聚焦闪一颗）
	#   耳机   → 私知：任意一发（present_headphones，同一套语言，灯用规则层挑的那颗）
	#   香肠   → 翻牌：原本知道过才给新色，不知道只给中性闪（present_sausage）
	#   大红叉 → 弹掉这一发：**公开动作**（盒子退出 + 灯排亮真色再灭，present_red_cross）
	#   黄油   → 糊在**对方**的分数上，一直留到它那一回合真被跳过（present_butter）
	#   纸巾   → 只加下一枪的伤害，没有"此刻"可演 —— 唯一走纯兜底的那张
	#            **对面**擦枪有演出（present_tissue 借那盏灯闪一下）；
	#            你这边有底部的 flash_item，已经够了
	if id == Rules.GUM and _pres != null:
		_busy = true                     # 演出这两三秒不许再点牌
		await _pres.present_gum(Rules.PLAYER, func() -> void: _sync_hp(true),
			bool(res.get("healed", true)))
		_busy = false                    # 演完立刻放开（gen 变了也要放，不然牌再也点不动）
		if gen != _gen:
			return
	elif id == Rules.GLOVES and _pres != null:
		# 手套：探身看计分机，把「当前这一发」那颗灯点亮。
		# 用规则层**已经授权给你**的那一份（known_suit），不是现查 current_suit() ——
		# 演出层不许自己偷看规则层的底牌（AI 的手套就绝不演）。
		var known := int(b.known_suit[Rules.PLAYER])
		if known >= 0:
			_busy = true
			await _pres.present_gloves(Rules.PLAYER, known)
			_busy = false
			if gen != _gen:
				return
	elif id == Rules.HEADPHONES and _pres != null:
		# 耳机揭示的是 known_pos 里**这一次新增**的那一条：
		# _unknown_indices() 已经排除了看过的，所以新 key 只会有一个，diff 不会挑错。
		var new_idx := -1
		for k in b.known_pos[Rules.PLAYER].keys():
			if not seen_keys.has(k):
				new_idx = int(k)
		var heard := int(b.known_pos[Rules.PLAYER].get(new_idx, -1))
		if new_idx >= 0 and heard >= 0:
			_busy = true
			await _pres.present_headphones(Rules.PLAYER, new_idx, heard)
			_busy = false
			if gen != _gen:
				return
		else:
			# 没有可揭示的（全看过了）→ 规则层已经把牌吃掉，什么都不用演
			_sync_hp(false)
	elif id == Rules.SAUSAGE and _pres != null:
		# knew >= 0 → 你原本就知道原色，翻完给你新色（不泄题）
		# knew < 0  → 原本不知道，只演中性闪动：
		#             翻转是双射，亮出任何一端都等于把另一端白送出去
		#             （规则层已经不给，演出层也不许替它给）
		_busy = true
		await _pres.present_sausage(Rules.PLAYER, knew, int(b.known_suit[Rules.PLAYER]))
		_busy = false
		if gen != _gen:
			return
	elif id == Rules.RED_CROSS and _pres != null:
		# 大红叉是**公开动作**：规则层 use_item 直接返回 {"ejected": true, "suit": ...}。
		# 以前不读这个字段 → 牌被吃掉、弹出一发，画面上什么都没发生
		# （这就是它一直「没演过」的原因）。
		if bool(res.get("ejected", false)):
			_busy = true
			await _pres.present_red_cross(Rules.PLAYER, int(res.get("suit", -1)))
			_busy = false
			if gen != _gen:
				return
		else:
			_sync_hp(false)
	elif id == Rules.BUTTER and _pres != null:
		# 规则层已经把 skip_next[对面] 挂上了；演出只负责让你**看见它糊在哪儿**。
		# 什么时候收掉不在这里判断：_sync_hp → sync_butter 按规则同步
		#（重装解围 / 真的跳过它那一回合 / 换局，都会自己化掉）。
		_busy = true
		await _pres.present_butter(Rules.AI)
		_busy = false
		if gen != _gen:
			return
		_sync_hp(false)
	else:
		_sync_hp(false)
		if gen != _gen:
			return
	# 大红叉把最后一发弹掉了 = 弹匣空了：规则层已经重装（res.reloaded），
	# 但这一支以前**根本没人接** —— 灯排和手牌全停在旧弹匣上（猫那边是接了的）。
	# 走同一条路：先演装填，再把两侧的新道具投影上来，然后自己接下一幕。
	if bool(res.get("reloaded", false)):
		# 换弹 = 用牌这一拍已经演完了，压低到此为止（后面是装填，不是「用道具」）。
		Music.unduck_layer(&"focus", 0.0, Music.FOCUS_OUT)
		# 先演装填（和猫那条 `_ai_turn` 里的 `await _play_load(true)` 是同一套）：
		# 以前这里直接跳去发牌 —— 灯排 / 弹药盒还停在旧弹匣上，新道具就凭空冒出来了。
		await _play_load(true)
		if gen != _gen:
			return
		_deal_refill()          ## 起协程、不 await：_busy 一直是 true，直到 _after_placement
		return
	Music.unduck_layer(&"focus", 0.0, Music.FOCUS_OUT)
	_busy = false
	if b.state == Rules.State.ROUND_OVER:
		_round_over()


## 点了猫那一排的牌：它该生气了 —— 真会哈气（猫自己的 Hiss 片段，播完自己回 Idle）。
## 声音另外挂：receive_foe 2.658s ≈ Hiss 2.63s，两条一起收尾。
##
## **查重分两层**（见 争议.md 三十）：
##   · 演员层 `cat_actor.hiss()`：正在哈 → 返回 false，**不重播**。重播 = `anim.play()`
##     把片段拽回第 0 帧，连点时就永远停在开头那一下（看着像动画坏了）。
##   · 这一层：① 正在演（_busy / 发牌）时整条吃掉 —— Hiss 会把开炮 / 倒地 / 换弹那几支
##     动画顶掉；② **只在真开演（hiss() 返回 true）时才放声音**，否则连点会把
##     同一句 2.66 秒的音效叠五六条（`Sfx.MIN_GAP` 只有 0.04 s，挡不住它）。
func _on_cat_annoyed(_slot: int) -> void:
	if _cat == null:
		return
	if _busy or _dealing:
		return
	if bool(_cat.call("hiss")):
		Sfx.play(&"receive_foe", 0.0, 1.0)


func _spawn_cat() -> void:
	# 正式场景里猫是个**真节点**（HOUSE3D/Cat，参数在 Inspector 里就能调）。
	# 没有的话（老场景 / 被删掉了）就现造一只，行为完全一样。
	_cat = get_node_or_null("../Cat") as Node3D
	var from_scene := _cat != null
	if _cat == null:
		_cat = CatActor.new()
		_cat.name = "Cat"
		# 挂在自己身上：这里不能往父节点 add_child（父节点还在 setup children），
		# 猫自己会从 current_scene 里找房间的坐垫，挂在哪一层都行。
		add_child(_cat)
	print("[3d] 猫已就位%s（Idle 循环，点它的牌会哈气）" % [
		"（场景节点）" if from_scene else "（运行时创建）"])
	# 和玩家入场同时：先把猫藏到桌子下面，等 Entry 报「开播」了再钻出来。
	if _entry_will_play() and _cat.has_method("prepare_entrance"):
		_cat.call("prepare_entrance")


## 进场这一段会不会播？关掉了（截图 / 自检 / enabled=false）就别让猫蹲在桌子底下等。
func _entry_will_play() -> bool:
	if _entry == null or not _entry.has_signal("entered"):
		return false
	var on = _entry.get("enabled")
	return on == null or bool(on)


## 猫的入场靠 `Entry.intro_started`（`HouseEntry._run_intro()` 发的，只发一次）。
##
## **必须在 `_ready()` 里就挂上，不能等 `_await_entry` 头顶那句 `await process_frame` 之后**：
## 一帧里输入先分发、idle 后跑 —— 玩家「点着点着穿过场景切换」（经典模式要先一路点完
## 2D 教程，手停不下来）那一下，正好会在这段空档里落进 `HouseEntry._input()` 把进场开播掉。
## 那时 signal 发给空气：镜头照飞、流程照走，可 `play_entrance()` 永远不被调，
## 猫就一直站在 `prepare_entrance()` 摆的东墙柜子边（2026-12-18 实机反馈，见 test_house_entry.gd）。
func _hook_intro_started() -> void:
	if _entry == null or not _entry.has_signal("intro_started"):
		return
	if not _entry.is_connected("intro_started", _on_entry_intro_started):
		_entry.connect("intro_started", _on_entry_intro_started)


## 玩家入场开播的那一刻（Entry.intro_started）：算好延时，让猫在**镜头落定那一帧**正好坐稳。
## 整段入场 = cam_blend（门外机位追上运镜）+ 运镜长度；减掉猫自己的「升 + 落定」就是它该等的。
func _on_entry_intro_started() -> void:
	if _intro_handled:
		return
	if _cat == null or not _cat.has_method("play_entrance"):
		return
	_intro_handled = true
	var total := 0.0
	if _pres != null and _pres.has_method("intro_total_time"):
		total = float(_pres.call("intro_total_time"))
	var span := float(_cat.get("entrance_rise")) + float(_cat.get("entrance_settle"))
	var early := float(_cat.get("entrance_early"))
	_cat.call("play_entrance", maxf(0.0, total - span - early))


# ---------------------------------------------------------------- 猫的回合

func _ai_turn() -> void:
	var b := _battle()
	if b == null:
		return
	_busy = true
	var gen := _gen
	var guard := 0
	while b.state == Rules.State.ACTION_SELECT and b.current == Rules.AI:
		guard += 1
		if guard > 80:
			push_error("[3d] AI 回合循环超过 80 次，已强制中断")
			break
		var d: Dictionary = Ai.next_decision(b, match_flow.rng)
		if str(d.get("action", "")) == "item":
			var item_id := str(d.get("item", ""))
			# 兜底：拿牌位之前先等还在飞的牌落位（**必须在 card_at() 之前**，见下面
			# _wait_cards_settled 的注释）。主路径在两处 _sync_hands(false) 之后已经等过，
			# 这里再等一次是为了以后新加的补牌入口也不会漏。
			await _wait_cards_settled(gen)
			if gen != _gen:
				return
			# 猫的身体演出：先"找 → 定 → 探"到它自己要用的那张。
			# **必须在 use_item 之前取证**：用掉之后这张就从 b.items 和桌上一起没了。
			# 演出比规则慢，所以先取证再 await，规则调用原地不动。
			var target := Vector3.ZERO
			var has_target := false
			var card_slot := -1          # 它要走过去的那一格（同 id 多张 = 最右那张，见 slot_of）
			var scan: Array = []
			if _cat != null and _cards != null:
				card_slot = int(_cards.call("slot_of", 1, item_id))
				var node: Node3D = _cards.call("card_at", 1, card_slot)
				if node != null:
					target = node.global_position
					has_target = true
					# 只扫两眼：它自己那排的最左 / 最右（8 张全扫要 2.7 秒，太长）
					var row: Array = []
					for i in 8:
						var n: Node3D = _cards.call("card_at", 1, i)
						if n != null:
							row.append(n.global_position)
					if row.size() > 1:
						scan = [row[0], row[row.size() - 1]]
			if has_target:
				var beat: Tween = _cat.call("use_beat", scan, target)
				if beat != null:
					await beat.finished
			# 同玩家那侧：use_item **之前**的快照。大红叉弹出最后一发时规则层当场
			# `_load()` 重装、新道具已经在 b.items 里 —— 拿它去 sync 会让新牌在装填
			# 演完之前就飞进猫那排（下面装填后的 `_sync_hands(false)` 才是它该出现的地方）。
			var ai_before: Array = b.items[Rules.AI].duplicate()
			var used := b.use_item(item_id)
			if bool(used.get("ok", true)):
				# ★ 专注压低：猫用道具这一整段让开 3dB（比玩家浅一档 —— 它没有镜头推进，
				#   压深了只会像音乐无故变小）。收尾在下面 break / continue 前；
				#   中途 `if gen != _gen: return` 是换局，交给 _begin_round 的 clear_duck()。
				Music.duck_layer(&"focus", Music.FOCUS_DB_FOE, Music.FOCUS_IN)
				# 猫用掉一张：走和玩家**同一条路**（收走那一张 + 使用态动画），
				# 不再 set_hand 全量重建（那样会闪、会双份、还没有 used 过渡）。
				if _cards != null:
					var ai_shown: Array = b.items[Rules.AI]
					if bool(used.get("reloaded", false)):
						ai_shown = ai_before.duplicate()
						ai_shown.erase(item_id)
					_cards.call("sync_hand", 1, ai_shown, _consume_layout(item_id), card_slot)
					# **桌上那张先演完，镜头才准动**（和玩家那一侧同一条规矩）：
					# 否则它嚼口香糖 / 弹大红叉的时候，那张牌还在冲大。
					await _wait_used()
					if gen != _gen:
						return
				if _cat != null:
					_cat.call("recoil")          # 咬完缩回（不等它播完）
				# 回血和玩家同一个演法：低头嚼 → 看计分板 → 数字涨。
				if item_id == Rules.GUM and _pres != null:
					await _pres.present_gum(Rules.AI, func() -> void: _sync_hp(true),
						bool(used.get("healed", true)))
					if gen != _gen:
						return
				elif item_id == Rules.RED_CROSS and _pres != null \
						and bool(used.get("ejected", false)):
					# 它弹掉一发 —— 和你**同一套演法**（盒子退出 + 灯排亮真色再灭）。
					# 不额外给你任何东西：弹出去的是什么色，规则层本来就公开。
					await _pres.present_red_cross(Rules.AI, int(used.get("suit", -1)))
					if gen != _gen:
						return
				elif item_id == Rules.BUTTER and _pres != null:
					# 它把黄油抹在**你的**分数上：同一个机位、同一片模型，只是换了贴谁。
					# 别人糊你一脸 —— 你得看见它糊在哪儿，不然只知道自己"少了一个回合"。
					await _pres.present_butter(Rules.PLAYER)
					if gen != _gen:
						return
					_sync_hp(false)
				else:
					if b.is_private_item(item_id) and _pres != null:
						# 对面用私知：**镜头一动不动**，只让那排灯整排"故障"一下
						# （亮度乱跳，不给颜色、不给位置、不碰尺寸）。
						# 零音频场景里，这是玩家唯一能察觉"它看了牌"的通道。
						await _pres.present_seen_private(Rules.AI)
						if gen != _gen:
							return
					elif item_id == Rules.TISSUE and _pres != null:
						# 它擦了枪（下一枪 +1 伤害）：当场什么都没变 —— 借对面那盏灯闪一下，
						# 提醒「接下来这一枪更疼」。玩家自己擦枪不走这条（那张牌底部已经亮过）。
						await _pres.present_tissue(Rules.AI)
						if gen != _gen:
							return
					_sync_hp(false)
				if bool(used.get("reloaded", false)):
					await _play_load(true)
					if gen != _gen:
						return
					# 换弹 = 新道具：**两侧一起**投影，旧牌不动。
					# 你的新牌散在中间（等你有空再摆），猫的飞进它那排的空位；
					# 以前只同步猫那侧 → 你的新牌要等下次点牌才凭空长出来。
					_sync_hands(false)
					# **等新牌落位再进下一拍**：它这一拍可能马上又用一张（用道具不结束行动），
					# 不等的话就是「补道具 + 用道具」演成一段（见 _wait_cards_settled）。
					await _wait_cards_settled(gen)
					if gen != _gen:
						return
				if b.state == Rules.State.ROUND_OVER:
					Music.unduck_layer(&"focus", 0.0, Music.FOCUS_OUT)
					break
				Music.unduck_layer(&"focus", 0.0, Music.FOCUS_OUT)
				continue
			# 用不出来就往下当它选择开枪（别在循环里卡死）
		var res := await _shoot(Rules.AI, int(d.get("target", Rules.Target.ENEMY)), gen)
		if gen != _gen:
			return
		# 它把弹匣打空了（装填已经在 _shoot 里演完）：新拿到的那几张要投影上来。
		# 以前这条路**完全没人管** —— 你的新牌要等下次点牌才凭空长出来（见 争议.md 十七）。
		if bool(res.get("reloaded", false)):
			_sync_hands(false)
			# 同上：补上来的牌先落位，它才能接着动（下一步可能就用刚补到的牌）或者交棒。
			await _wait_cards_settled(gen)
			if gen != _gen:
				return
		if b.state != Rules.State.ACTION_SELECT or b.current != Rules.AI:
			break
	if b.state == Rules.State.ROUND_OVER:
		_round_over()
		return
	# 猫这一回合里换过弹（打空弹匣 / 大红叉弹出最后一发），补到你桌上的牌还散在
	# 中间（上面两处 _sync_hands(false)）—— 轮到你了，但**先把牌搬进格子**：
	# 玩家自己回合换弹走 _deal_refill()，那边一直有这道门；猫这条以前直接放行，
	# 于是车亮着、你一选目标就开炮，中间那几张还躺着。
	# _busy 保持 true（_ai_turn 开头立的），搬完由 _after_placement() 接手。
	if _cards != null and int(_cards.call("pending_count")) > 0:
		_await_hand_placed()
		return
	_busy = false
	await _present_turn()
	_set_idle(true)
	if _auto:
		_auto_player_turn()


# ---------------------------------------------------------------- 结算

## 一局结束 —— 三支，别混：
##   ① 被救回来（经典第 1、2 局输）：黑屏 → 醒来 → 板子血量归位 → **重打这一局**
##   ② 整场结束 → 结算幕（无尽不摆幕，直接回起点）
##   ③ 还有下一局 → 换局
func _round_over() -> void:
	var b := _battle()
	if b == null:
		return
	_busy = true
	_set_idle(false)
	# 这一局收摊：黄油痕迹不许带进下一幕（结算 / 换局 / 被救回来都一样）
	if _pres != null:
		_pres.sync_butter(b, true)
	if _hud != null:
		_hud.set_tank_hint(false)
	var player_won: bool = int(b.hp[Rules.AI]) <= 0
	# 分数清零那一瞬就把 BGM 收掉（玩家定的：「清零与结算之间要停 1 秒才接上」）。
	# **放在台词之前**：这样「这一局结束了」那几句是在静默里说完的；
	# 结算曲由 _play_result_music 在结算幕摆出来时接上（它会补齐剩余静默）。
	Music.stop()
	## 整场结束：镜头**从这一刻起**就开始往全景抬（和「你赢了 / 它赢了」那句并行）。
	## 10 秒正好盖住台词 + round_pause；结算幕要等抬到位才落（见 _end_overlay）。
	if match_flow.over:
		_rise_to_overview()
	print("[3d] 第 %d %s结束：%s" % [
		match_flow.round_index, match_flow.round_word(), "你赢" if player_won else "它赢",
	])
	await _say_wait(&"win" if player_won else &"lose")
	# 这一局收摊时猫的反应：它活着 → 在桌上扒拉着「挑下一张」（牌还要继续打）；
	# 它被打死 → 躺在那儿什么都不做（哈气在别处：你挨实弹坐回来那一刻）。
	_cat_search_items()
	if stop_after_round:
		return
	await _wait(round_pause)
	# 无尽：赢一轮记一次连胜，凑满三连胜就停下来问「继续 / 收手」。
	# 输的那一轮 match_flow 已经 over（match.gd on_round_ended → failed / over），
	# 不记连胜、直接走下面的 _end_overlay（摆结算幕）。
	if match_flow.rules.rounds < 0:
		if player_won and not match_flow.over:
			_endless_streak += 1
			if _endless_streak >= ENDLESS_STREAK_ASK:
				await _ask_continue()
				return
		else:
			_endless_streak = 0
	if match_flow.revived:
		print("[3d] 被救回来：重打第 %d %s" % [
			match_flow.round_index, match_flow.round_word(),
		])
		if _pres != null:
			await _pres.present_revive(match_flow.hp_max(), true)   ## true = 跳过黑屏（刚才被打黑过了）
		if not match_flow.next_round():
			return
		_advance_round()
		_begin_round(true)
		return
	if match_flow.over:
		await _end_overlay()
		return
	if not match_flow.next_round():
		return
	_advance_round()
	_begin_round()


## 回合收摊、猫还活着：不哈气，改成在桌上「找道具」——
## 用和它真正挑道具时完全一样的那套（扫两眼 → 定 → 探身），
## 只是不 await：让它在「你赢了 / 它赢了」那句台词底下自己扒拉。
## 它躺着（刚被实弹打死）就什么都不做 —— 尸体不挑牌。
func _cat_search_items() -> void:
	if _cat == null or not _cat.has_method("use_beat"):
		return
	if _cat.has_method("is_down") and bool(_cat.call("is_down")):
		print("[cat] 躺在地上：这一局收摊不动作")
		return
	if _cat.has_method("reset_look"):
		_cat.call("reset_look")
	# 扫描点 = 它那排**还在桌上**的牌的两端（一张都没有就扫自己那三个卡位）
	var row: Array = []
	if _cards != null:
		for i in 8:
			var n: Node3D = _cards.call("card_at", 1, i)
			if n != null:
				row.append(n.global_position)
	var scan: Array = []
	if row.size() > 1:
		scan = [row[0], row[row.size() - 1]]
	elif _cat.has_method("debug_points"):
		var pts: Array = _cat.call("debug_points")
		scan = [pts[0], pts[2]]
	# 目标：桌子中间偏它那一侧（没牌也要有个「它盯着的那一点」，探身才成立）
	var target := Vector3(0.0, 0.751, -0.35)
	if not row.is_empty():
		# 取中点：`>> 1` 而不是 `/ 2` —— 整数相除会被 GDScript 分析器报 INTEGER_DIVISION。
		target = row[row.size() >> 1]
	print("[cat] 找道具（回合收摊：扫 %d 个点 → 盯 %s）" % [scan.size(), target])
	var beat: Tween = _cat.call("use_beat", scan, target)
	if beat != null:
		await beat.finished
	if _cat.has_method("recoil"):
		_cat.call("recoil")             ## 盯完缩回去（被下一局的 stand_up 打断也没关系）


## 代际号 +1、清屏、放行 —— 旧协程看到 gen 不一致就自己退出了。
func _advance_round() -> void:
	_deal_serial += 1        ## 先作废上一局还卡在 _wait_placed 的 _deal（见 _deal_serial 注释）
	_gen += 1
	_busy = false
	# _deal 里有 4 处 `gen != _gen` 提前 return，每一处都会跳过 _after_placement 的复位；
	# 不复位这个标志，新一局的所有牌就永久点不动（第 2 局沙过一次）。
	_dealing = false
	_armed = false
	_focus_side = -1
	if _hud != null:
		_hud.clear()
		_hud.clear_fx()      # 上一局残留的白环 / 黑幕不许带进这一局
	if _board != null:
		_board.lamps_rest()  # 灯的提亮 / 抖动也是「演出状态」，一起收回去


# ---------------------------------------------------------------- 无尽：继续 / 收手

## 摆一张选项卡、等玩家点一行；返回下标（没 HUD / 中途换局 → -1）。
## **--auto3d 下自动选第一行**：冒烟没人点，不自己走就会把整条流程卡在这儿。
## 用 CONNECT_ONE_SHOT + 轮询「拿到没」，和 _wait_contract() 同一套写法
##（placement_done 那种「同步发信号」的坑在这里不存在：点击一定是下一帧之后的事）。
func _ask_pick(title: String, body: String, options: PackedStringArray) -> int:
	if _hud == null:
		return -1
	var got := [-1]
	var on_pick := func(i: int) -> void: got[0] = i
	_hud.choice_picked.connect(on_pick, CONNECT_ONE_SHOT)
	_hud.show_choice(title, body, options)
	var gen := _gen
	if _auto:
		await _wait(0.4)
		if got[0] < 0:
			got[0] = 0                    ## 冒烟：自动「继续」（顺便验证加码那条路）
	while got[0] < 0 and gen == _gen and is_inside_tree():
		await get_tree().process_frame
	if _hud.choice_picked.is_connected(on_pick):
		_hud.choice_picked.disconnect(on_pick)
	_hud.hide_choice()
	return got[0]


## 三连胜：问「继续 / 收手」。**只在无尽、只在局间**（_round_over 里调）。
##   继续 → 血量上限 +1（封顶 +2），连胜清零，接着下一轮；
##   收手 → 结算幕（「#N · 收手」+ 撑到第几轮），点按钮整场归零回第 1 轮。
## 频率：每三连胜一次（第 3 / 6 / 9 轮）；输了直接归零、不问 ——
## 所以一次存活里最多弹「连胜 ÷ 3」次，不会打断节奏。
func _ask_continue() -> void:
	var rounds_done: int = match_flow.round_index
	## 按钮只说「要什么」，不说「会怎样」：以前那颗写「继续 · 上限 +1」——
	## 上限到了封顶之后它还在承诺 +1，等于在白纸上撒谎（玩家原话：别报数字）。
	var pick := await _ask_pick("三连胜",
		"撑到第 %d 轮。还要更多鱼干，还是收手？" % rounds_done,
		PackedStringArray(["要更多鱼干", "收手 · 结算"]))
	_endless_streak = 0          ## 问过就清零：下一次要再赢三轮才问
	if pick == 1:
		await _endless_overlay(false)     ## 收手 = 带着战绩离席
		return
	match_flow.rules.bump_hp()
	print("[3d] 继续：hp_bonus=%d（下一轮上限 %d）" % [
		match_flow.rules.hp_bonus, match_flow.rules.hp_for_round(match_flow.round_index + 1),
	])
	if not match_flow.next_round():
		return
	_advance_round()
	_begin_round()


## 无尽头（收手 / 被打空）：统计封账 → 结算终端 → 等「再来一场」。
##
## 以前这一步是「黑 0.35s → 归零 → 回第 1 轮」，**屏幕上什么都不留**：
## 打了二十轮，角色一黑就回到原点，战绩一个落点都没有（玩家原话
## 「无尽模式无法结算」）。现在两种出口都摆同一块幕，只是落点句不同：
##   failed = false → 「收手」（你带着第 N 轮的战绩离席）
##   failed = true  → 「哈尽了」（你撑到了第 N 轮，然后被击飞）
func _endless_overlay(failed: bool) -> void:
	var b := _battle()
	_stats.note_end(false, failed, b.hp if b != null else [], b.hp_max if b != null else 0)
	Settings.mark_endless_best(_stats.rounds)     ## 只涨不落：读档也不回退
	print("[3d] 无尽结束（%s）：撑到第 %d 轮，摆结算幕" % [
		"被打空" if failed else "收手", _stats.rounds,
	])
	if _hud == null:
		return
	## 抬升 + 结尾那句（幕要等镜头停住才落：抬着幕出来，字是钉在屏幕上的，
	## 背景在动、字不动 —— 读起来就是「台词粘在画面上飘」）。
	_rise_to_overview()
	if _pres != null:
		await _pres.await_result_crane()
	_hud.call("show_terminal_result", _stats_snapshot())
	_awaiting_overlay = true
	# 结算曲：收手 = 赢（result_win），被打空 = 输（result_lose）。
	# 玩家定的「清零与结算之间停 1 秒」：stop() 在 _round_over 里已发生，
	# 这里补齐剩余静默再接 —— 幕已经摆好了，所以那 1 秒是"看着幕听静"。
	# 不阻塞（_play_result_music 自己排定时器）。
	_play_result_music(not failed)
	if (_auto and not auto_restart) or _has_arg("--no-auto-restart"):
		# 留着不点：结算幕挂在屏幕上等人看 / 等抓图（--when=over）。
		print("[3d] 结算幕挂着不自动点（auto_restart=false / --no-auto-restart）")
		return
	if _auto and _auto_restarts < 1:
		await _auto_click_overlay()


## 结算抬升：起抬 + 那句结尾台词。
##
## 起抬是**幂等**的（presenter 里短路），所以一条路上会调两次：
##   ① `_round_over`（`match_flow.over` 那一刻）—— 抢那 10 秒，和台词并行；
##   ② 摆幕之前 —— 确认。**无尽收手那条路没经过 ①**（它 over == false），靠的就是这次。
##
## 台词走 `_say_once`（先 settle 后判 once）：镜头正在抬，settle 最多等 2 秒，
## 于是这句浮在抬升开头，而不是 10 秒抬完才说（那时结算幕已经压上来了）。
func _rise_to_overview() -> void:
	if _pres != null:
		_pres.start_result_crane()
	_say_once(&"crane")


## `--auto3d`：自动点一次结算幕。
## 通关 / 收手那两幕的「再来一场」是藏起来的 —— 点一颗看不见的按钮等于没验证，
## 那一幕就点「回主界面」（同一个出口 request_home）。
func _auto_click_overlay() -> void:
	_auto_restarts += 1
	await _wait(0.6)
	if _hud != null and not _hud.overlay_primary_visible():
		print("[3d] --auto3d：自动点「回主界面」（这一幕只留了它）")
		request_home()
		return
	print("[3d] --auto3d：自动点一次「再来一场」（验证按钮那条路）")
	_on_overlay_pressed()


## 整场结算。**一个比分都不写，也不提「几局几胜」** —— 原版没有那一套：
##   通关（经典三局全胜）→ 「终局：你赢了」+ 再来一场
##   真死（经典第 3 局输）→ 「哈尽了」+ 再来一场
##   无尽头（收手 / 被打空）→ 同一块幕：「收手」或「哈尽了」+ 撑到第 N 轮
##                        （以前是黑一下直接归零、什么都不留，见 _endless_overlay）
func _end_overlay() -> void:
	if _pres != null:
		print("[3d] 相机：%s" % _pres.camera_stats())
	if match_flow.rules.rounds < 0:
		# 无尽输了 = 这一场的终点（原版 restart completely）。以前这里黑 0.35s 就归零，
		# **屏幕上什么都不留**，连统计都不落点 —— 玩家原话「无尽模式无法结算」。
		# 现在摆同一块结算幕（_endless_overlay），点「再来一场」再整场归零回第 1 轮。
		await _wait(0.8)
		await _endless_overlay(true)
		return
	print("[3d] 整场结束：%s" % ("通关" if match_flow.cleared else "判负"))
	# 本场统计先封账（此时 Battle 还在，血量是最后一刻的值）
	var b := _battle()
	_stats.note_end(match_flow.cleared, not match_flow.cleared,
		b.hp if b != null else [], b.hp_max if b != null else 0)
	if match_flow.cleared:
		Settings.mark_classic_cleared()      ## 通关经典三局 → 无尽从此解锁
	else:
		await _play_defeat_scene()           ## ★ 失败场景接在这里（空实现 = 直接进结算）
	## 抬升 + 结尾那句：三局打完（不管通关还是判负）都是同一段收尾。
	_rise_to_overview()
	if _pres != null:
		await _pres.await_result_crane()
	if _hud != null:
		_hud.call("show_terminal_result", _stats_snapshot())
		_awaiting_overlay = true
	# 结算曲 A / B：**幕摆出来之后**才接（玩家定的「清零与结算之间停 1 秒」）。
	# 不阻塞：音乐不该挡住「再来一场」那颗按钮（_play_result_music 自己排定时器）。
	_play_result_music(match_flow.cleared)
	if (_auto and not auto_restart) or _has_arg("--no-auto-restart"):
		# 留着不点：结算幕挂在屏幕上等人看 / 等抓图（--when=over）。
		# 这时候只有那颗「再来一场」吃点击（_awaiting_overlay 期间别的输入一概不接）。
		print("[3d] 结算幕挂着不自动点（auto_restart=false / --no-auto-restart）")
	elif _auto and _auto_restarts < 1:
		await _auto_click_overlay()


## 失败场景（★ 这一块留给作者自己写：镜头 / 台词 / 黑幕都行）。
## 现在是空实现 = 不做额外演出，直接进结算终端。
## 写的时候注意：演完一定要 return，结算终端会紧接着摆出来。
func _play_defeat_scene() -> void:
	pass


## 结算终端要的全部数字（本场）。入局编号来自开场教程的"报号"。
func _stats_snapshot() -> Dictionary:
	var d: Dictionary = _stats.to_dict()
	d["serial"] = GameSession.serial
	## 结算幕要靠它分辨「无尽」那两种落点（收手 / 被打空）；经典用不到。
	d["endless"] = match_flow != null and match_flow.rules.rounds < 0
	return d


## 结算幕的「回主界面」：**不走整场归零**，直接走那条早就在的退场路
## （信号 → 菜单曲 → 切 TerminalBoot）。request_home() 自带 _leaving 防重入，
## 也会 _gen += 1 让正在跑的协程自己退场，所以这里只要把「等幕」的状态放开。
func _on_overlay_home() -> void:
	if not _awaiting_overlay:
		return
	_awaiting_overlay = false
	request_home()


## 结算幕的按钮：整场归零，从第 1 局重开。**没按钮就不往下走**（不吃乱点）。
func _on_overlay_pressed() -> void:
	if not _awaiting_overlay:
		return
	_awaiting_overlay = false
	if _hud != null:
		_hud.hide_overlay()
	_deal_serial += 1
	_gen += 1
	_reset_match()
	_busy = false
	_armed = false
	_focus_side = -1
	_turn_side = -99
	if _hud != null:
		_hud.clear()
		_hud.set_tank_hint(false)
	await _wait(0.2)
	_begin_round()

## 合同里选了模式就换掉 rules；没选（-1）或和现在一样就什么都不做。
## **只换 MatchFlow 对象** —— start_match 由紧接着的 _reset_match() 负责。
func _apply_mode(mode: int) -> void:
	if mode < 0 or match_flow == null:
		return
	var want_endless := mode == 1
	var is_endless: bool = match_flow.rules.rounds < 0
	if want_endless == is_endless:
		return
	match_flow = MatchFlow.new(Rules.make_rng(_int_arg("--seed=")),
		RunRules.endless() if want_endless else RunRules.classic())
	_bind()
	if _hud != null:
		_hud.call("set_mode", match_flow.rules.rounds < 0)
	print("[3d] 模式：%s" % ("无尽" if want_endless else "经典"))



## 一场归零：MatchFlow 重开 + 计分机回到「- / 0 / 0」（灯全黑、铃都不亮）。
func _reset_match() -> void:
	_stats.reset()             ## 新的一场：统计从头开始（本场生灭）
	match_flow.start_match()
	_bind()
	# 新的一场：盒子 / 空桌这些「整场一次」的教学演出要重新可用，
	# 否则第二场进门后什么都没有（玩家只会觉得少了一段）。
	# ⚠️ **别动 rounds_started**：它是自检/冒烟等「这一局开完了」的单调计数，
	# 归零会让 test_house3d 的 _wait_started(5) 永远等不到（刚踩过）。
	_ammo_rounds_done = 0
	_empty_table_seen = false
	_endless_streak = 0        ## 新的一场：连胜从头数（无尽三连胜才会问「继续 / 收手」）
	_leaving = false           ## 新的一场：长按 Esc 的出口重新可用
	if _hud != null:
		_hud.call("set_mode", match_flow.rules.rounds < 0)
	# 教学台词也跟着归零：新的一场，第一局该重新提示一次。
	if _hud != null:
		_hud.reset_once()
	if _board != null:
		_board.clear_lamps()
		_board.set_turn(-1)
		_board.set_round(HouseScoreboard.ROUND_EMPTY)
		_board.set_hp(Rules.PLAYER, 0)
		_board.set_hp(Rules.AI, 0)
		# **最后一步收电**：上面四句只「记真相」，把板子重新收回暗里 ——
		# 新的一场要等玩家再签字、抬头看它时才上电（present_round_start → wake）。
		_board.standby()


# ---------------------------------------------------------------- 自动（headless 冒烟）

## --auto3d：玩家回合也自动打 —— 先把道具用掉，再按 AutoPilot 说的目标开炮。
## 这不是 AI，只为了没人在键盘前时也能把整条流程跑完；决策全在 AutoPilot（可整体换掉）。
func _auto_player_turn() -> void:
	var b := _battle()
	if b == null:
		return
	await get_tree().create_timer(0.05).timeout
	if b.state != Rules.State.ACTION_SELECT or b.current != Rules.PLAYER:
		return
	await _auto_use_items()
	# 道具可能把局面改了（大红叉弹出这一发 / 断缆 / 回合推进）→ 开炮前重新确认一次
	if b.state != Rules.State.ACTION_SELECT or b.current != Rules.PLAYER:
		return
	var target := AutoPilot.pick_target(b)
	# 走真路：先「点坦克」把环亮起来，再「点环」开炮（和手点同一套代码）。
	_on_tank_pressed()
	await get_tree().create_timer(0.1).timeout
	if _hud != null and _hud.is_armed():
		_on_target_pressed(target)


## 按 AutoPilot 的计划把手里的道具用掉。
## **走玩家同一条真路**（_on_card_clicked）：演出 / 日志 / 道具格的变化和手点一模一样，
## 所以抓图 / 冒烟看到的画面跟真人操作没有区别。
func _auto_use_items() -> void:
	var b := _battle()
	if b == null or _cards == null:
		return
	if _dealing or _busy:
		return      ## 还在演（发牌 / 上一拍没落定）：这一回合先不动道具，别和演出抢
	for id in AutoPilot.plan_items(b, Rules.PLAYER):
		if b.state != Rules.State.ACTION_SELECT or b.current != Rules.PLAYER:
			return
		var slot := int(_cards.call("slot_of", Rules.PLAYER, id))
		if slot < 0:
			continue
		print("[3d] 代理用道具：%s" % id)
		await _on_card_clicked(slot, id)


# ---------------------------------------------------------------- 小工具

## 等一小段（<= 0 就只让一帧过去）。
func _wait(t: float) -> void:
	if t <= 0.0:
		await get_tree().process_frame
		return
	await get_tree().create_timer(t).timeout


## 等镜头落定（没在移动）。台词必须先过这一关。
func _settle() -> void:
	if _pres == null:
		return
	await _pres.settle()


## 出一句台词：**等镜头停稳才开口**。
##
## 字是钉在屏幕底部的，镜头一滑、背景在动、字不动 —— 读起来就是"台词粘在画面上
## 跟着一起飘"。所以台词一律从这里走，谁也别在运镜途中直接 _hud.say。
## 不 await 的调用点（说完就走）也安全：协程自己在后台等。
func _say(key: StringName, args := []) -> void:
	if _hud == null:
		return
	await _settle()
	_hud.say(key, args)


## 运镜要开始了：把屏幕上的字收掉（字和运动画面不共存）。
##
## min_read：**刚出来的字不要立刻切** —— 至少让玩家看清这么多秒。
## 不然「过期。掉一格。」这种结果字会被紧接着的换弹运镜瞬间抹掉，等于没说。
func _cut_line(min_read := 0.0) -> void:
	if _hud == null or not _hud.is_showing():
		return
	var left := min_read - _hud.line_age()
	if left > 0.0:
		await _wait(left)
	_hud.clear()


## 说一句并**等它读完**再往下走（判定在 hud 里；没有 hud 就只让一帧）。
func _say_wait(key: StringName, args := []) -> void:
	if _hud == null:
		await get_tree().process_frame
		return
	await _settle()
	await _hud.say_wait(key, args)


## 一次性台词（说完就走）：这场说过就不再说。
##
## ⚠️ 顺序是**先 settle、后判 once**：反过来的话，镜头移动那半秒里两次调用会
## 同时通过检查、把同一句说两遍。
func _say_once(key: StringName, args := []) -> void:
	if _hud == null:
		return
	await _settle()
	if _hud.once_said(key):
		return
	_hud.say_once(key, args)


## 一次性台词 + 等它读完（教学那两句要用这个，不然会说一句顶一句）。
func _say_once_wait(key: StringName, args := []) -> void:
	if _hud == null:
		await get_tree().process_frame
		return
	await _settle()
	if _hud.once_said(key):
		return
	_hud.say_once(key, args)
	# 标记在 say_once 里就置上了，这里要等的是「屏幕上这句」，不是标记。
	# 借 say_wait 的等待逻辑：它只轮询 _showing，不会再说一遍。
	if not _hud.is_showing():
		return
	var left := maxf(_hud.min_show, _hud.typing_time()) + _hud.hold_sec + 0.05
	while _hud != null and _hud.is_showing() and left > 0.0:
		await get_tree().process_frame
		left -= get_process_delta_time()


# ---------------------------------------------------------------- 命令行

func _has_arg(name: String) -> bool:
	for a in OS.get_cmdline_args():
		if str(a) == name:
			return true
	for a in OS.get_cmdline_user_args():
		if str(a) == name:
			return true
	return false


func _int_arg(prefix: String) -> int:
	for a in OS.get_cmdline_args():
		var s := str(a)
		if s.begins_with(prefix):
			return int(s.substr(prefix.length()))
	for a in OS.get_cmdline_user_args():
		var s := str(a)
		if s.begins_with(prefix):
			return int(s.substr(prefix.length()))
	return 0




## 冒烟 / 截图：不等鼠标，自己把合同点掉。
## 第一下是「凑近」、第二下才是「签名」，所以这里**一直点到 is_signed 为真**（最多 4 下）——
## 镜头一凑近纸的屏幕坐标就变了，算不中就打视口正中（这时镜头正对着纸，正中必然在纸上）。
func _auto_sign_contract() -> void:
	await _wait(0.8)
	if _contract == null or not bool(_contract.call("is_showing")):
		return
	var sp := Vector2(640.0, 360.0)
	var scr = _contract.get("_screen")
	var cam := get_viewport().get_camera_3d()
	if scr != null and cam != null:
		sp = cam.unproject_position((scr as Node3D).global_position)
	_contract.call("click_at", sp)
	_contract.call("tick_look", sp, 0.2)      ## 走完 0.12 秒确认 → tapped
	print("[CONTRACT] auto click #1")
	await _wait(2.2)                             ## 等镜头凑近 + set_near
	# 之后一直点到真签掉为止（最多 4 下）：镜头一动纸的屏幕坐标就变了，
	# 算不中就打视口正中 —— 这时候镜头正对着纸，正中必然在纸上。
	for round_i in 4:
		if _contract == null or not bool(_contract.call("is_showing")):
			return
		if bool(_contract.call("is_signed")):
			return
		var p := _paper_screen_point()
		if not bool(_contract.call("click_at", p)):
			p = get_viewport().get_visible_rect().size * 0.5
			if not bool(_contract.call("click_at", p)):
				return
		_contract.call("tick_look", p, 0.2)
		print("[CONTRACT] auto click #%d（%s）" % [round_i + 2, str(p)])
		await _wait(0.6)


## 纸面中心现在的屏幕坐标（相机或纸没了 → 视口正中兜底）。
func _paper_screen_point() -> Vector2:
	var mid := get_viewport().get_visible_rect().size * 0.5
	if _contract == null:
		return mid
	var scr = _contract.get("_screen")
	var cam := get_viewport().get_camera_3d()
	if scr == null or cam == null:
		return mid
	return cam.unproject_position((scr as Node3D).global_position)


## 合同的交互：**每帧轮询**，不依赖合同自己那套 _input / _process 钩子
## （真机路径上那套没跑起来 —— 这就是「点纸没反应」的真身）。
func _tick_contract(delta: float) -> void:
	if _contract == null:
		return
	if not bool(_contract.call("is_showing")):
		_lmb_prev = false
		return
	var mp := get_viewport().get_mouse_position()
	if not _tick_logged:
		_tick_logged = true
		print("[CONTRACT] tick 在跑（鼠标 %s）" % str(mp))
	_contract.call("tick_look", mp, delta)            ## 悬停高亮 + 手形 + 呼吸


## HUD 在合同期间转过来的点击（这是唯一可靠的路径：HudRoot 铺满屏幕，必然收到）。
func _on_contract_click(pos: Vector2) -> void:
	if _contract == null:
		return
	print("[CONTRACT] screen-click %s" % str(pos))
	_contract.call("click_at", pos)



## 底部的「名称 —— 用法」：鼠标指到哪个道具就显示哪个。**不指 = 不显示**。
func _tick_item_focus() -> void:
	if _hud == null or _cards == null:
		return
	var mp := get_viewport().get_mouse_position()
	var id := ""
	# 多出来、留不住的那几张也要能报名字 —— 它们马上就要消失，
	# 这时候 _cards.interactive 还是 false（换弹后的发牌还没交回给你）。
	if _cards.get("interactive") == true or int(_cards.call("overflow_count")) > 0:
		id = str(_cards.call("item_under", mp))
	if id != _focus_item:
		_focus_item = id
		_hud.call("set_item_focus", id)
	# 指到「多出来、留不住」的那张：镜头推近一点点，让你在它消失前看清是什么。
	# 只在状态变化时调 —— 每帧都调会把镜头 tween 一直重启（画面会抽）。
	var peeking := int(_cards.call("overflow_under", mp)) >= 0
	if peeking != _peek_on:
		_peek_on = peeking
		if _pres != null:
			_pres.present_item_peek(peeking)
