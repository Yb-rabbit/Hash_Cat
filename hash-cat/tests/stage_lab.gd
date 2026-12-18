extends SceneTree
## 阶段探针：**一次只演一幕**，演完就退。改哪一幕就只跑哪一幕，10 秒出结果。
##
##   godot --headless --path . --script res://tests/stage_lab.gd -- --list
##   godot --headless --path . --script res://tests/stage_lab.gd -- --stage=deal_size
##   godot --headless --path . --script res://tests/stage_lab.gd -- --only=5,6
##   godot --headless --path . --script res://tests/stage_lab.gd -- --stage=gloves
##
## 实机看（真渲染、真节拍；不加 --hold 会演完就退）：
##   godot --path . --script res://tests/stage_lab.gd -- --stage=headphones --hold
##
## 实机看**真节奏**（一个演出时长都不改；道具节奏 / 时序只能这么看）：
##   godot --path . --script res://tests/stage_lab.gd -- --stage=gum --real --hold
##   godot --path . --script res://tests/stage_lab.gd -- --stage=headphones,sausage --real --hold
##
## **真触发**（摆一张牌到桌上 → 点它 → 规则 → 演出；验的是 house_game 那串分支接对没接对）：
##   godot --path . --script res://tests/stage_lab.gd -- --stage=live --real --hold
##   ⚠️ 这一段会真改这一局的规则状态（血 / 手牌 / 枪膛），所以它排在**最后一段**。
## ⚠️ `godot` 没进 PATH 的机器（比如本机）把 `godot --path .` 换成 `.\tools\godot.cmd`：
##    它自带 `-ExecutionPolicy Bypass` 并靠 `GODOT_PATH` 找 exe（直接跑 godot.ps1 会被
##    Restricted 策略拦）。headless 冒烟同理：`.\tools\godot.cmd --headless --script …`。
##
## 和 test_house3d 的分工：
##   test_house3d  = 整条流程必须通（回归底线，改完一律跑）
##   stage_lab     = 放大镜（哪一幕坏了只跑那一段，断言只属于它自己）
##
## 规矩：这里**只读**场景，不改 HOUSE3D.tscn、不改场景里的标记块；
##       每一段自己负责把要验的东西造出来（不靠上一段的残留）。

const HouseItems := preload("res://scripts/scene3d/house_items.gd")
## 跨场景状态（`scripts/game_session.gd` 故意没有 class_name，用 preload 拿）：
## 窗口里跑必须冒充「开始页已经选过经典」，否则屋里会先弹「经典 · 三局 / 无尽 ·
## 不限局」那张卡挡在桌上（见 _initialize 的注释）。
const GameSession = preload("res://scripts/game_session.gd")

## 阶段表。下标 + 1 = 命令行里的序号（--only=5 = deal）。
const STAGES: Array[StringName] = [
	&"entry",        ## 1  进门 → 掠桌 → 落座（交棒给 CamRig）
	&"round",        ## 2  板子初始化："-" → 局号 → 血量 0→X → 局号收走
	&"load",         ## 3  装填：N 颗灯逐颗亮 → 黄 → 中性（尺寸一帧都不许变）
	&"ammo",         ## 4  弹药盒：子弹竖立压扁插在槽位、不出盒口
	&"reload",       ## 5  重新载入：盒子只演一次，装填里不许再切过去
	&"deal",         ## 6  发牌：中间散 N 张 → 搬空 → 进自己的格子
	&"deal_size",    ## 7  牌有多大：模型占地 == 标记块 × card_scale（P2 判决器）
	&"turn",         ## 8  交接：换手才摇头，换到哪一侧铃就亮哪一侧
	&"fire",         ## 9  开炮：揭晓 → 落账 → 黑幕/熄灯
	&"gloves",       ## 10 手套：一颗灯常亮（不抖不缩放），演完回"待打"档
	&"headphones",   ## 11 耳机：只有它点的那一颗亮，且是私知亮档
	&"sausage",      ## 12 火腿肠：knew<0 = 只改不揭示（一个颜色都不给）
	&"gum",          ## 13 口香糖：数字涨（回调那一刻板子已经改好）
	&"seen",         ## 14 对面用私知：**镜头一动不动**，只有灯排亮度乱跳
	&"empty",        ## 15 空桌：低头看一眼 → 回座位（整场只演一次）
	&"revive",       ## 16 被救回来：黑屏 → 醒 → 血量 0→X
	&"over",         ## 17 结算幕 + "再来一场"按钮
	&"red_cross",    ## 18 大红叉：盒子开缝退出这一发（灯排亮真色 → 熄灭）
	&"butter",       ## 19 黄油：糊在被跳过那一方的分数上，直到围困被消费才化掉
	&"crane",        ## 20 结算抬升：镜头慢慢抬到全景（10 秒；anim 关着 = 立刻到位）
	&"tissue",       ## 21 对面擦了枪：那盏灯闪一下（不点灯排、不给颜色）
	&"hiss",         ## 22 点对面那排牌：连点只哈一次（片段不许被拽回第 0 帧）
	&"live",         ## 23 真触发：摆一张牌 → **点它** → 规则 → 演出（验接线，不验画面）
]

var fails := 0
var checks := 0
var skips := 0
var fail_labels: Array[String] = []

var _fast := true          ## 快跑（headless）：所有节拍只等一帧
var _hold := false         ## 演完不退出（实机用）
## `--real`：**一个演出时长都不改**（`_anim_on` 只开演、不压拍）—— 唯一按实机节奏跑的
## 档，专门给人看「道具动画 / 时序对不对」。不加它就是快进（每拍压短 3~6 倍）。
var _real := false

var _only: Array = []      ## 空 = 全部；否则装 "名字" 或 "序号"
## --shot=路径：在「揭晓回调」那一刻（灯正亮着）顺手抓一张图。
## 只有实机（有窗口）有用 —— headless 抓不到画面，会直接跳过。
var _shot := ""
## --shot2=路径：**第二次**揭晓回调再抓一张。
##
## 为什么需要它：`--shot` 只抓第一张（抓完就清空），而火腿肠的 `_stage_sausage`
## 第一段是 knew<0 → 灯是中性的白（设计如此：翻转是双射，给颜色 = 白送一次手套），
## 第二段才是 knew>=0 → 翻成新色（红）。只用 `--shot` 永远拍到的是那张白灯，
## 看着像「过期色改了但火腿肠没跟着改」—— 其实红色在第二段。
## 两个一起给：`--shot=a.png --shot2=b.png` → 第一段 a、第二段 b。
var _shot2 := ""

var _root: Node = null
var _game = null
var _pres = null
var _board = null
var _cards = null
var _hud = null
var _rig = null
var _flow = null

var _saved := {}


func _initialize() -> void:
	if not _parse():
		return
	# **别让屋里弹「经典 · 三局 / 无尽 · 不限局」那张卡**：那是 `house_game._wake_up()`
	# 在「没人问过模式」时问的（窗口里才问；headless 里 `_skip_wake()` 自动跳过 —— 所以
	# 以前只有窗口模式会撞上，一开就是一张卡挡在桌上）。冒充「开始页已经选过经典」。
	GameSession.mode_picked = true
	GameSession.mode = RunRules.Kind.CLASSIC
	_run()


## 解析参数。返回 false = 已经处理完（--list），不该继续跑。
func _parse() -> bool:
	_fast = DisplayServer.get_name() == "headless"
	for a in OS.get_cmdline_user_args():
		var s := str(a)
		if s == "--list":
			_list()
			quit(0)
			return false
		if s == "--hold":
			_hold = true
		elif s == "--real":
			_real = true
		elif s == "--fast":
			_fast = true
		elif s == "--slow":
			_fast = false
		elif s.begins_with("--only="):
			for part in s.substr(7).split(",", false):
				_only.append(str(part).strip_edges())
		elif s.begins_with("--stage="):
			for part in s.substr(8).split(",", false):
				_only.append(str(part).strip_edges())
		elif s.begins_with("--shot2="):
			_shot2 = s.substr(8)
		elif s.begins_with("--shot="):
			_shot = s.substr(7)
		elif not s.begins_with("--"):
			_only.append(s)
	# `--real` 按真实时长走，而 headless 默认**不限帧** → 帧循环会把 CPU 吃满，
	# 整台机器卡到看着像挂死（实测把机器拖住过一次）。没有 vsync 就把帧率钉在 60。
	if _real and DisplayServer.get_name() == "headless":
		Engine.max_fps = 60
	return true


func _list() -> void:
	print("阶段探针 · 共 %d 段（--only 用序号，--stage 用名字）" % STAGES.size())
	for i in STAGES.size():
		print("  %2d  %s" % [i + 1, STAGES[i]])
	print("")
	print("  godot --headless --path . --script res://tests/stage_lab.gd -- --only=5,6")
	print("  godot --headless --path . --script res://tests/stage_lab.gd -- --stage=deal_size")
	print("  godot --path . --script res://tests/stage_lab.gd -- --stage=headphones --hold")
	print("  godot --path . --script res://tests/stage_lab.gd -- --stage=gum --real --hold")
	print("  godot --path . --script res://tests/stage_lab.gd -- --stage=live --real --hold")


func _run() -> void:
	print("== 恶猫转盘 · 阶段探针（%s%s）==" % [
		"headless 快跑" if _fast else "实机 慢放", " · --real 真节奏" if _real else ""])
	var packed := load("res://scenes/HOUSE3D.tscn") as PackedScene
	_check(packed != null, "场景可加载")
	if packed == null:
		_finish()
		return
	var g = packed.instantiate()
	_setup(g)
	_root = g
	get_root().add_child(g)
	current_scene = g          # HouseAmmo 靠它按名字找桌子上的盒子
	await process_frame
	_bind(g)

	# **初始化即禁用坦克**（和 test_house3d 的 ㉔ 是同一对断言 —— 放在这儿是为了 `--stage=entry
	# --real --hold` 手跑时第一眼就能看到）。Battle 一建好就是 ACTION_SELECT / current = PLAYER，
	# 而 `_busy` 只由 `_begin_round` 置位，所以第 1 局从进屋、运镜、读合同到开局之前这一段是
	# **敞开的**：点坦克 → 环亮、炮管抬起，再点环就真开炮，而那时装填还没演、手里一张道具都没有。
	# 玩家原话：「坦克在合同签署之前没有『初始化』禁止使用，运镜过程中就点到坦克」。
	_check(int(_game.rounds_started) == 0, "坦克：前提，这一段还在第 1 局开局之前")
	_check(bool(_game.get("_busy")), "坦克：进屋第一帧就 _busy = true（初始化即禁用，不是等 _begin_round）")
	_game.call("_on_tank_pressed")
	_check(not bool(_game.get("_armed")) and not bool(_hud.call("is_armed")),
		"坦克：合同签之前点它 → 不亮环、不接这一下")
	if bool(_game.get("_armed")):
		_game.call("_set_idle", false)      ## 闸门要是破了，别把后面几段带坏

	# 背景：让流程自己走到第 1 局发完牌，之后每一段只验自己那一幕。
	# （第 1 局的牌是 0 张 —— 规则如此，所以它不会和后面的段落抢桌子。）
	_check(await _wait_until(func() -> bool: return int(_game.rounds_started) >= 1, 5400),
		"背景：第 1 局开完")
	await _wait_until(func() -> bool: return not bool(_game.get("_dealing")), 900)
	# 第 1 局是空桌（规则如此）—— 现在必须**说出来**，不能像以前那样只打一行日志。
	await _wait_until(func() -> bool: return bool(_hud.call("once_said", &"no_items")), 900)
	_check(bool(_hud.call("once_said", &"no_items")),
		"背景：第 1 局空桌 → 玩家被告知了（不是静默跳过）")

	for i in STAGES.size():
		var nm := str(STAGES[i])
		if not _wanted(i, nm):
			continue
		print("")
		print("-------- %d/%d  %s --------" % [i + 1, STAGES.size(), nm])
		# **实物先上桌**：这一段演的是哪件道具，桌上就得有那件（演完收走）。
		# 只调 presenter 的话桌子是空的 —— 看到的是"镜头和灯在动"，看不出演的是谁。
		var it := _item_for(nm)
		if not it.is_empty():
			_cards.call("set_hand", int(it[0]), [str(it[1])])
		await _run_stage(nm)
		if not it.is_empty():
			_cards.call("clear_all")

	_finish()


## 关演出 / 跳进门：headless 下不能真等 8 秒进场（和 2D 的 anim = false 一个套路）。
func _setup(g: Node) -> void:
	var entry := g.get_node_or_null("Entry")
	if entry != null:
		entry.set("enabled", false)
	var con := g.get_node_or_null("Props/Contract")
	if con != null:
		con.set("enabled", false)
	var pres := g.get_node_or_null("Presenter")
	if pres != null:
		pres.set("anim", not _fast)
	var hud := g.get_node_or_null("Hud")
	if hud != null and _fast:
		hud.call("debug_fast")
	var rig := g.get_node_or_null("Cameras/CamRig")
	if rig != null:
		rig.set("anim", not _fast)
		# 呼吸是「画面活着」的观感，不是被测的东西 —— 快跑时关掉，
		# 否则「镜头一动不动」这一类断言会被呼吸抖出假失败。
		rig.set("breathe", not _fast)
	var game := g.get_node_or_null("Game")
	if game != null:
		game.set("entry_quiet", 0.0)
		game.set("round_pause", 0.0)


func _bind(g: Node) -> void:
	_game = g.get_node_or_null("Game")
	_pres = g.get_node_or_null("Presenter")
	_board = g.get_node_or_null("Scoreboard")
	_cards = g.get_node_or_null("CardsView")
	_hud = g.get_node_or_null("Hud")
	_rig = g.get_node_or_null("Cameras/CamRig")
	if _game != null:
		_flow = _game.match_flow
	_check(_game != null and _pres != null and _board != null
		and _cards != null and _hud != null and _rig != null,
		"接线：Game / Presenter / Scoreboard / CardsView / Hud / CamRig 都在")


func _wanted(i: int, name: String) -> bool:
	if _only.is_empty():
		return true
	for x in _only:
		if x == name or str(i + 1) == x:
			return true
	return false


## 这一段该在桌上摆哪件道具：`[哪一侧, id]`，空数组 = 这一段没有实物可摆。
##
## 为什么要有：道具段演的是**桌上那张牌**，只调 presenter 的话桌子是空的 ——
## 看到的是"镜头和灯在动"，看不出演的是哪一件（用户原话：「全程无实物演出」）。
## 侧别按**用它的那一方**算：纸巾是猫擦枪（猫用）、黄油是你用（被跳过的是猫）。
func _item_for(name: String) -> Array:
	match name:
		"gloves": return [Rules.PLAYER, "gloves"]
		"headphones": return [Rules.PLAYER, "headphones"]
		"sausage": return [Rules.PLAYER, "sausage"]
		"gum": return [Rules.PLAYER, "gum"]
		"red_cross": return [Rules.PLAYER, "red_cross"]
		"butter": return [Rules.PLAYER, "butter"]
		"tissue": return [Rules.AI, "tissue"]
	return []


func _run_stage(name: String) -> void:
	match name:
		"entry": await _stage_entry()
		"round": await _stage_round()
		"load": await _stage_load()
		"ammo": await _stage_ammo()
		"reload": await _stage_reload()
		"deal": await _stage_deal()
		"deal_size": await _stage_deal_size()
		"turn": await _stage_turn()
		"fire": await _stage_fire()
		"gloves": await _stage_gloves()
		"headphones": await _stage_headphones()
		"sausage": await _stage_sausage()
		"gum": await _stage_gum()
		"seen": await _stage_seen()
		"empty": await _stage_empty()
		"revive": await _stage_revive()
		"over": await _stage_over()
		"red_cross": await _stage_red_cross()
		"butter": await _stage_butter()
		"crane": await _stage_crane()
		"tissue": await _stage_tissue()
		"hiss": await _stage_hiss()
		"live": await _stage_live()
		_: _check(false, "未知阶段：%s" % name)


# ---------------------------------------------------------------- 公共小工具

func _wait_until(cond: Callable, frames := 900) -> bool:
	for _i in frames:
		if not is_instance_valid(_game):
			return false
		if bool(cond.call()):
			return true
		await process_frame
	return false


func _wait_frames(n: int) -> void:
	for _i in maxi(1, n):
		await process_frame


## 这一段本来就是「时基」效果（抖动 / 常亮 / 故障乱跳）——
## 快跑把节拍压成一帧，效果会被自己下一步收尾抹掉，验不出来。
## 所以这几段临时打开 anim，并把停顿时长压短到 0.3s 级。
func _anim_on(patch := {}) -> void:
	_saved.clear()
	_saved["anim"] = _pres.get("anim")
	if _real:
		# --real：只把演出打开，**一个数都不改**。这一段本来就是给人看节奏的，
		# 压了拍就不是实机了（gum 嚼 0.85→0.25 / 手套停 2.2→0.35 全在这些 patch 里）。
		_pres.set("anim", true)
		return
	for k in patch.keys():
		_saved[k] = _pres.get(k)
		_pres.set(k, patch[k])
	_pres.set("anim", true)


func _anim_restore() -> void:
	for k in _saved.keys():
		_pres.set(k, _saved[k])
	_saved.clear()


## 所有灯的缩放（一个数组一条字符串比：Vector3 逐元素比容易踩浮点）。
func _lamps_scale() -> String:
	var out: Array[String] = []
	var lamps: Array = _board.get("_lamps")
	for l in lamps:
		var mi := l as MeshInstance3D
		out.append(str(mi.scale) if mi != null else "null")
	return "|".join(out)


## 第 i 颗灯现在的自发光强度（"亮几档"的唯一读法）。
func _lamp_energy(i: int) -> float:
	var mats: Array = _board.get("_lamp_mats")
	if i < 0 or i >= mats.size():
		return 0.0
	var m := mats[i] as StandardMaterial3D
	return m.emission_energy_multiplier if m != null else 0.0


## 哪几颗现在处于「私知亮档」（比装填亮一档）。
## 不能用 lamp_state 判 —— lamp_private 故意不写 _lamp_state（演完世界要回原样），
## 所以这里读的只能是自发光强度。
func _private_lamps() -> Array[int]:
	var lit: float = float(_board.get("energy_lit"))
	var out: Array[int] = []
	for i in _board.lamp_count():
		if _lamp_energy(i) > lit * 1.5:
			out.append(i)
	return out


## 揭晓回调里采样一次：这一刻的灯该是什么样，就是这几项。
## （拆成命名方法而不是内联多行 lambda —— 多行 lambda 塞在调用参数里极易缩进出错。）
func _probe_into(into: Dictionary) -> void:
	into["priv"] = _private_lamps()
	into["lit"] = int(_board.lit_count())
	into["states"] = str(_board.get("_lamp_state"))
	into["energy0"] = _lamp_energy(0)
	into["color0"] = _lamp_color(0)
	into["colors"] = _all_colors()
	print("[LAB] 采样 energies=%s priv=%s" % [str(_all_energies()), str(into["priv"])])
	if _shot != "":
		_grab.call_deferred()
	elif _shot2 != "":
		_grab2.call_deferred()


## 抓一张「灯正亮着」的图（--shot=）。异步跑，靠后面那几拍 await 把帧推下去。
func _grab() -> void:
	if _shot == "":
		return
	var path := _shot
	_shot = ""
	await _save_shot(path)


## 第二次揭晓回调抓图（火腿肠第二段：翻成新色那一刻）。
func _grab2() -> void:
	if _shot2 == "":
		return
	var path := _shot2
	_shot2 = ""
	await _save_shot(path)


## 真正落盘那一步。headless 抓不到画面 → 直接跳过（不留半张坏图）。
func _save_shot(path: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := get_root().get_texture().get_image()
	if img == null or img.is_empty():
		print("[shot] 抓不到画面：%s" % path)
		return
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	print("[shot] %s → %s" % [path, "ok" if img.save_png(path) == OK else "fail"])

## 第 i 颗灯现在的自发光颜色（私知到底给没给颜色，只能看这个）。
func _lamp_color(i: int) -> Color:
	var mats: Array = _board.get("_lamp_mats")
	if i < 0 or i >= mats.size():
		return Color(0, 0, 0)
	var m := mats[i] as StandardMaterial3D
	return m.emission if m != null else Color(0, 0, 0)


## 全部灯的自发光强度（调试用：一眼看出「私知到底亮没亮」）。
func _all_energies() -> Array:
	var out: Array = []
	for i in _board.lamp_count():
		out.append(snappedf(_lamp_energy(i), 0.01))
	return out


## 全部灯的自发光颜色（虚弹私知给的是 fresh_private_color 还是 fresh_color，只能看这个）。
func _all_colors() -> Array:
	var out: Array = []
	for i in _board.lamp_count():
		out.append(_lamp_color(i))
	return out


## 真节奏（`--real`）下这几段的**墙钟**预算得放大：原值是按「快进节拍」定的，
## 用真时长跑 headless 冒烟会被自己的超时判成假失败。
func _wall(ms: int) -> int:
	return int(float(ms) * (6.0 if _real else 1.0))


func _check(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("  PASS  " + label)
	else:
		fails += 1
		fail_labels.append(label)
		print("  FAIL  " + label)     ## 同时进 stdout：Windows 上 printerr 的缓冲会丢行


func _skip(label: String) -> void:
	skips += 1
	print("  SKIP  " + label)


func _finish() -> void:
	print("--------------------------------")
	if not fail_labels.is_empty():
		print("失败清单：")
		for s in fail_labels:
			print("  ✗ " + s)
	print("检查 %d 项，失败 %d 项（跳过 %d 项）" % [checks, fails, skips])
	## headless 里 `--hold` 没有窗口可关 → 必须照退，否则进程永远挂着。
	if not _hold or DisplayServer.get_name() == "headless":
		quit(0 if fails == 0 else 1)
		return
	## 窗口模式：**有失败也留窗**。以前 fails != 0 就直接 quit —— 于是「真有问题的那一段」
	## 恰恰是你看不着的那一段（先报错、再关窗）。失败清单上面已经打过了。
	print("--hold：演完了，窗口留着（关掉窗口即退出）%s" % (
		"   ⚠ 上面有失败，命令行本该以 1 退出" if fails != 0 else ""))


# ---------------------------------------------------------------- ① 进门 / 落座

func _stage_entry() -> void:
	var cam := _root.get_node_or_null("Cameras/CamPlayer") as Camera3D
	_check(cam != null, "entry：场景里有 CamPlayer（交棒目标）")
	await _pres.present_intro()
	_check(not _rig.moving(), "entry：落座之后镜头停住了（moving = false）")
	if cam != null:
		_check(_rig.global_transform.is_equal_approx(cam.global_transform),
			"entry：交棒那一刻位姿 = CamPlayer（不是跳切）")
		_check(absf(_rig.fov - cam.fov) < 0.01, "entry：视野也一起交棒（fov 一致）")
	_check(_rig.is_current(), "entry：CamRig 已经接管画面（之后的运镜都归它）")


# ---------------------------------------------------------------- ② 板子初始化

func _stage_round() -> void:
	_board.set_round(HouseScoreboard.ROUND_EMPTY)
	_board.set_hp(Rules.PLAYER, 0)
	_board.set_hp(Rules.AI, 0)
	await _pres.present_round_start(1, 2)
	_check(_board.round_text() == "1", "round：中间翻到局号 1（原来是 \"-\"）")
	_check(int(_board.hp_of(Rules.PLAYER)) == 2 and int(_board.hp_of(Rules.AI)) == 2,
		"round：双方血量 0→2")
	_check(_board.hp_visible(Rules.PLAYER) and _board.hp_visible(Rules.AI),
		"round：数字真的显示着（0 不是隐藏）")
	_check(not _board.round_visible(), "round：局号初始化完就收走（不常驻悬浮）")


# ---------------------------------------------------------------- ③ 装填

func _stage_load() -> void:
	# 装填是**三步语言**：分堆（3 蓝 + 1 红）→ 洗牌黄 → 落位中性。
	# 所以不能在结尾一次性断言（那时候颜色早收走了），必须边跑边采样。
	_anim_on({"load_in": 0.10, "fill_step": 0.01, "pile_hold": 0.30,
		"yellow_hold": 0.20, "settle_step": 0.01, "load_out": 0.10})
	_board.clear_lamps()
	var scale0 := _lamps_scale()
	var done := [false]
	var on_step := func(sid: StringName) -> void:
		if sid == &"load":
			done[0] = true
	_pres.step_finished.connect(on_step)
	_pres.present_load(4, 3, 1)

	var best_fresh := 0
	var best_expired := 0
	var saw_yellow := false
	var settled := false
	var t0 := Time.get_ticks_msec()
	while not done[0] and Time.get_ticks_msec() - t0 < 15000:
		var f := 0
		var e := 0
		var y := 0
		for i in _board.lamp_count():
			var st: int = _board.lamp_state(i)
			if st == HouseScoreboard.Lamp.FRESH:
				f += 1
			elif st == HouseScoreboard.Lamp.EXPIRED:
				e += 1
			elif st == HouseScoreboard.Lamp.YELLOW:
				y += 1
		best_fresh = maxi(best_fresh, f)
		best_expired = maxi(best_expired, e)
		if y > 0:
			saw_yellow = true
		if f == 0 and e == 0 and y == 0 and _board.lit_count() == 4:
			settled = true
		await process_frame
	_pres.step_finished.disconnect(on_step)

	_check(done[0], "load：这一幕跑完了（step_finished 发出了 load）")
	_check(_board.lit_count() == 4, "load：4 发 = 4 颗亮（实得 %d）" % _board.lit_count())
	_check(best_fresh == 3 and best_expired == 1,
		"load：中途分堆 = 3 新鲜 / 1 过期（采到 %d / %d）" % [best_fresh, best_expired])
	_check(saw_yellow, "load：中间过了「洗牌黄」那一拍（顺序正在被打乱）")
	_check(settled, "load：落位之后全变中性（颜色收走 = 不泄题）")
	_check(_lamps_scale() == scale0, "load：一颗灯的尺寸都没变（只许改亮度）")
	_check(_board.first_lit() == 0, "load：最左边那颗就是下一发（first_lit = 0）")
	_anim_restore()


# ---------------------------------------------------------------- ④ 弹药盒

func _stage_ammo() -> void:
	var ammo = _pres.get_node_or_null("Ammo")
	_check(ammo != null and bool(ammo.call("ok")), "ammo：弹药盒接上了（盒子 + 槽位都找到）")
	if ammo == null or not bool(ammo.call("ok")):
		return
	await ammo.call("present_sealed", 4, 3, 1)
	await _wait_frames(2)
	var rounds: Array = ammo.get("_rounds")
	var slots: Array = ammo.get("_slots")
	var blank = ammo.get("_blank_mat")
	var live = ammo.get("_live_mat")
	var shown := 0
	var seated := 0
	var blue := 0
	var red := 0
	var spots := {}
	for k in rounds.size():
		var r := rounds[k] as MeshInstance3D
		if r == null or not r.visible or r.mesh == null:
			continue
		shown += 1
		if r.material_override == blank:
			blue += 1
		elif r.material_override == live:
			red += 1
		# 竖立压扁之后节点原点被网格中心补偿过 —— 所以量的是**包围盒**：
		# 底面必须贴内衬（floor_y），并且四发不许落在同一个点上（一发一格）。
		var a: AABB = r.transform * r.mesh.get_aabb()
		var bottom := a.position.y
		if absf(bottom - ammo.get("floor_y")) < 0.004:
			seated += 1
		spots[Vector2i(int(round(a.get_center().x * 1000.0)), int(round(a.get_center().z * 1000.0)))] = true
	_check(shown == 4, "ammo：4 发都摆出来了（实得 %d）" % shown)
	_check(seated == 4, "ammo：4 发的底面都贴在内衬上（竖立插进槽位，实得 %d）" % seated)
	_check(spots.size() == 4, "ammo：一发一格，没有两发叠在一起（实得 %d 个位置）" % spots.size())
	_check(blue == 3 and red == 1,
		"ammo：颜色 = 配比 3 空包 / 1 实弹（实得 %d / %d）" % [blue, red])
	var lid := ammo.get("_lid") as Node3D
	if lid != null:
		_check(absf(lid.rotation.x) < 0.01, "ammo：演完盖子合回去了（rotation.x = %.3f）" % lid.rotation.x)
	else:
		_skip("ammo：场景里没有盖子节点")




# ---------------------------------------------------------------- ⑤ 重新载入（盒子）

## 盒子有两条路，这段验的是**切 CamAmmo 那条**（`HouseGame.ammo_box_in_load = false`）：
## `present_reload()` 独立演完（开盖 → 停 → 合盖），演完不回座位。
## 默认那条路在装填里：`present_load(..., show_box = true)` —— 回座位之后不聚焦地演。
## 这一段守两件事：
##   ① `present_load` 的**默认参数**不演盒子（show_box 默认 false，不用显式关）
##   ② `present_reload` 自己把盒子演完、盖子合回去（不要演一半）
func _stage_reload() -> void:
	var ammo = _pres.get_node_or_null("Ammo")
	_check(ammo != null and bool(ammo.call("ok")), "reload：弹药盒接上了（盒子 + 槽位都找到）")
	if ammo == null or not bool(ammo.call("ok")):
		return
	# ① 装填里不许切盒子（回归 show_box 默认 false）
	var saw_reload := [false]
	var on_step := func(sid: StringName) -> void:
		if sid == &"reload":
			saw_reload[0] = true
	_pres.step_started.connect(on_step)
	_anim_on({"load_in": 0.05, "fill_step": 0.01, "pile_hold": 0.05,
		"yellow_hold": 0.05, "settle_step": 0.01, "load_out": 0.05})
	await _pres.present_load(4, 3, 1)
	_pres.step_started.disconnect(on_step)
	_anim_restore()
	_check(not saw_reload[0],
		"reload：present_load 默认参数不演盒子（show_box 默认 false）")

	# ② 单独演这一拍：切 CamAmmo → 开盖 → 停 → 合盖
	var done := [false]
	var on_done := func(sid: StringName) -> void:
		if sid == &"reload":
			done[0] = true
	_pres.step_finished.connect(on_done)
	await _pres.present_reload(4, 3, 1)
	_pres.step_finished.disconnect(on_done)
	_check(done[0], "reload：这一幕跑完了（step_finished 发出了 reload）")
	var rounds: Array = ammo.get("_rounds")
	var shown := 0
	for r in rounds:
		if (r as MeshInstance3D).visible:
			shown += 1
	_check(shown == 4, "reload：盒子打开时摆着 4 发（实得 %d）" % shown)
	var lid := ammo.get("_lid") as Node3D
	if lid != null:
		_check(absf(lid.rotation.x) < 0.01, "reload：演完盖子合回去了")
	else:
		_skip("reload：场景里没有盖子节点")




# ---------------------------------------------------------------- ⑥ 发牌

func _stage_deal() -> void:
	_cards.call("clear_all")
	await _wait_frames(2)
	_check(int(_cards.call("visible_card_count")) == 0, "deal：清场之后桌上干净")
	_cards.call("sync_hand", 1, ["butter", "gloves"], &"deal")
	await _wait_frames(2)
	_check(int(_cards.call("hand_count", 1)) == 2, "deal：猫那排铺 2 张")
	_cards.call("sync_hand", 0, ["tissue", "gum", "sausage"], &"fan")
	_check(int(_cards.call("pending_count")) == 3, "deal：你中间散 3 张（= 手牌数）")

	# 散出来的牌必须在桌面之上（沉进桌子 = 看不见 = 「没发牌」）
	var slot0: Transform3D = _cards.call("_slot_xf", 0, 0)
	var sunk := 0
	var seen := 0
	for e in _cards.get("_fan"):
		var n := e.get("node") as Node3D
		if n == null:
			continue
		seen += 1
		if n.global_position.y < slot0.origin.y - 0.03:
			sunk += 1
	_check(seen == 3, "deal：中间真的是 3 个节点（实得 %d）" % seen)
	_check(sunk == 0, "deal：散出来的牌都在桌面之上（陷进桌子的 %d 张）" % sunk)

	_cards.call("finish_placement")
	await _wait_until(func() -> bool: return int(_cards.call("pending_count")) == 0, 240)
	_check(int(_cards.call("pending_count")) == 0, "deal：搬完中间清空")
	_check(int(_cards.call("hand_count", 0)) == 3, "deal：你自己的格子里 3 张")
	var filled := 0
	for i in 3:
		if not str(_cards.call("_slot_id", 0, i)).is_empty():
			filled += 1
	_check(filled == 3, "deal：3 个格子都有牌（实得 %d）" % filled)

	# 用掉一张 → 剩 2 张，**没动的那张不许被重建**（唯一的改动入口就是这个）
	var keep := _cards.call("card_at", 0, 0) as Node3D
	var keep_xf := keep.transform if keep != null else Transform3D()
	_cards.call("sync_hand", 0, ["tissue", "sausage"], &"hold")
	await _wait_until(func() -> bool: return int(_cards.call("hand_count", 0)) == 2, 240)
	_check(int(_cards.call("hand_count", 0)) == 2, "deal：用掉一张 → 只剩 2 张（不会越堆越多）")
	var still := _cards.call("card_at", 0, 0) as Node3D
	_check(still == keep and still != null and still.transform.is_equal_approx(keep_xf),
		"deal：没动的那张还是同一个节点、位置一点没挪（不是全量重建）")
	_cards.call("clear_all")


# ---------------------------------------------------------------- ⑥ 牌有多大（P2 判决器）

func _stage_deal_size() -> void:
	var marker: Vector3 = _cards.call("_card_size")
	var cs := float(_cards.get("card_scale"))
	var want := marker * cs
	_check(want.x > 0.01 and want.z > 0.01,
		"尺寸：标记块读到了（%.4f × %.4f × card_scale %.2f）" % [marker.x, marker.z, cs])

	var bad := 0
	var thin := 0
	var ids: Array = HouseItems.MODELS.keys()
	for id in ids:
		var n: Node3D = HouseItems.make_visual(str(id), want)
		if n == null:
			_check(false, "尺寸：%s 造不出来" % id)
			continue
		var fp: Vector2 = HouseItems.footprint_of(n)
		var fit_x := fp.x / maxf(want.x, 0.0001)
		var fit_z := fp.y / maxf(want.z, 0.0001)
		# 契约一：**塞得进卡位**（不越界 = 不会压到隔壁、不会越出格子）
		var inside := fp.x <= want.x * 1.02 and fp.y <= want.z * 1.02
		# 契约二：**大致填满**（长宽比和格子不一样的那一边会窄一点，但不许缩成一小块）
		var filled := maxf(fit_x, fit_z) >= 0.75
		if not inside:
			bad += 1
		if not filled:
			thin += 1
		_check(inside, "尺寸：%s 塞得进卡位（%.4f×%.4f ≤ %.4f×%.4f）"
			% [id, fp.x, fp.y, want.x, want.z])
		_check(filled, "尺寸：%s 大致填满格子（占 %.0f%% / %.0f%%）"
			% [id, fit_x * 100.0, fit_z * 100.0])
		n.free()
	_check(bad == 0, "尺寸：%d 种模型全部塞得进卡位（越界的 %d 种）" % [ids.size(), bad])
	_check(thin == 0, "尺寸：%d 种模型都没有缩成一小块（太小的 %d 种）" % [ids.size(), thin])

	# 真手牌：一张都不许越出卡位（越格 = 牌压牌 = 看起来就是「发牌乱了」）
	_cards.call("clear_all")
	_cards.call("sync_hand", 0, ["headphones", "gloves", "sausage", "tissue"], &"fan")
	var over := 0
	for e in _cards.get("_fan"):
		var n := e.get("node") as Node3D
		if n == null:
			continue
		var fp: Vector2 = HouseItems.footprint_of(n)
		if fp.x > want.x * 1.06 or fp.y > want.z * 1.06:
			over += 1
	_check(over == 0, "尺寸：散出来的牌没有一张越出卡位（越界的 %d 张）" % over)

	var xfs: Array = _cards.call("fan_transforms", 4, want.x)
	var step := 0.0
	if xfs.size() >= 2:
		var a: Transform3D = xfs[0]
		var b: Transform3D = xfs[1]
		step = absf(b.origin.x - a.origin.x)
	_check(step >= want.x, "尺寸：相邻两张的间距 ≥ 一张的宽度（%.4f ≥ %.4f）" % [step, want.x])
	_cards.call("clear_all")


# ---------------------------------------------------------------- ⑦ 交接

func _stage_turn() -> void:
	_board.clear_lamps()
	await _pres.present_handoff(Rules.PLAYER)
	await _wait_frames(2)
	_check(int(_board.get("_turn")) == Rules.PLAYER, "turn：铃 / 数字亮在你这一侧")
	_check(not _rig.moving(), "turn：交接完镜头停稳了")
	var seat: Transform3D = _rig.global_transform
	# 换手**不碰炮塔**（玩家原话：「不抢第一步，玩家看到的是猫在用道具时坦克不朝向任何一方即可」）。
	var tz = _pres.get("_turret")
	var yaw0 := 0.0
	if tz != null:
		yaw0 = float(tz.call("yaw"))
	await _pres.present_handoff(Rules.AI)
	await _wait_frames(2)
	_check(int(_board.get("_turn")) == Rules.AI, "turn：换到猫那一侧，铃跟着换")
	var dp: float = (_rig.global_transform.origin - seat.origin).length()
	_check(dp > 0.02, "turn：换到对面确实动了镜头（位移 %.3f m）" % dp)
	if tz != null:
		_check(absf(float(tz.call("yaw")) - yaw0) < 0.02,
			"turn：换手时炮塔一动没动（%.3f rad 保持零位 = 不指任何一方）" % yaw0)


# ---------------------------------------------------------------- ⑧ 开炮

func _stage_fire() -> void:
	_board.clear_lamps()
	for i in 4:
		_board.lamp_on(i, Rules.Suit.FRESH)
	_board.set_hp(Rules.PLAYER, 2)
	_board.set_hp(Rules.AI, 2)
	var shots := [0]
	var suit_seen := [-1]
	await _pres.present_fire(Rules.PLAYER, Rules.AI, Rules.Suit.EXPIRED, 1,
		Callable(),
		func() -> void:
			shots[0] += 1
			suit_seen[0] = int(_board.lamp_state(0)))
	_check(shots[0] == 1, "fire：揭晓回调正好调了一次（实得 %d）" % shots[0])
	_check(suit_seen[0] == HouseScoreboard.Lamp.EXPIRED,
		"fire：回调那一刻第 1 发已经亮成「过期」（实得 state=%d）" % suit_seen[0])
	_check(int(_board.hp_of(Rules.AI)) == 1, "fire：猫 2→1（板子落账）")
	_check(int(_board.hp_of(Rules.PLAYER)) == 2, "fire：开枪的人不掉血")
	_check(_board.lamp_state(0) == HouseScoreboard.Lamp.OFF, "fire：打完那一颗熄掉")
	_check(_board.lit_count() == 3, "fire：只剩 3 颗待打（实得 %d）" % _board.lit_count())
	_check(_hud.blackout_alpha() < 0.01, "fire：对面挨打不黑屏（黑幕收干净）")


# ---------------------------------------------------------------- ⑨ 手套

## 手套 = 探身去看计分机，把「当前这一发」那颗灯**提亮**（不抖、不缩放）。
## 这几段是「时基」效果（常亮 / 抖动 / 故障乱跳），快跑会把它们抹掉 —— 所以临时开 anim。
func _stage_gloves() -> void:
	_anim_on({"gloves_in": 0.10, "gloves_on_t": 0.20, "gloves_hold": 0.35})
	_board.clear_lamps()
	for i in 4:
		_board.lamp_on(i, Rules.Suit.FRESH)
	var scale0 := _lamps_scale()
	var probe := {}
	await _pres.present_gloves(Rules.PLAYER, Rules.Suit.EXPIRED,
		func() -> void: _probe_into(probe))
	var priv: Array = probe.get("priv", [])
	var lit_at := int(probe.get("lit", -1))
	_check(lit_at == 4, "gloves：亮灯那一刻还是 4 颗（只提亮，不多亮一颗）")
	_check(priv == [0], "gloves：私知亮档只有第 1 发那一颗（实得 %s）" % str(priv))
	_check(_board.lamp_state(0) == HouseScoreboard.Lamp.NEUTRAL,
		"gloves：演完回到「待打」档（不是熄灯 —— 熄了 first_lit 会跳过一发）")
	_check(_board.first_lit() == 0, "gloves：第一发还是可点的那一颗")
	_check(_lamps_scale() == scale0, "gloves：一颗灯的尺寸都没变（只许改亮度）")

	# 第二段：**虚弹（新鲜）私知** —— 玩家报的「虚弹看不出是哪一发」。
	# 以前私知的新染色走 fresh_color，一乘 1.525 就把 G/B 双双顶过 1.0 冲成冷白
	# （和待打灯一个亮度）→ 现在走 fresh_private_color（更深的天蓝，见它的注释）。
	# `--shot` = 上面那张（过期·红），`--shot2` = 这张（新鲜·蓝）。
	var fresh_priv_c := _board.get("fresh_private_color") as Color
	var fresh_pub_c := _board.get("fresh_color") as Color
	var probe_f := {}
	await _pres.present_gloves(Rules.PLAYER, Rules.Suit.FRESH,
		func() -> void: _probe_into(probe_f))
	var colors_f: Array = probe_f.get("colors", [])
	_check(probe_f.get("priv", []) == [0],
		"gloves：虚弹私知也只有第 1 发那一颗亮档（实得 %s）" % str(probe_f.get("priv", [])))
	_check(not colors_f.is_empty() and (colors_f[0] as Color).is_equal_approx(fresh_priv_c),
		"gloves：虚弹私知给的是 fresh_private_color（不是装填的 fresh_color —— 那个一乘私知能量就冲白）")
	_check(not fresh_priv_c.is_equal_approx(fresh_pub_c),
		"gloves：fresh_private_color 和 fresh_color 必须是两个色（防悄悄改回同一个）")
	_check(_board.lamp_state(0) == HouseScoreboard.Lamp.NEUTRAL,
		"gloves：虚弹私知演完也回「待打」档")
	_check(_lamps_scale() == scale0, "gloves：虚弹私知一颗灯的尺寸都没变")
	_anim_restore()


# ---------------------------------------------------------------- ⑩ 耳机

func _stage_headphones() -> void:
	_anim_on({"phones_in": 0.15, "phones_hold": 0.20, "phones_out": 0.15,
		"gloves_in": 0.08, "gloves_on_t": 0.15, "gloves_hold": 0.30})
	_board.clear_lamps()
	for i in 4:
		_board.lamp_on(i, Rules.Suit.FRESH)
	var scale0 := _lamps_scale()
	var probe := {}
	var done := [false]
	var on_step := func(sid: StringName) -> void:
		if sid == &"headphones":
			done[0] = true
	_pres.step_finished.connect(on_step)
	_pres.present_headphones(Rules.PLAYER, 2, Rules.Suit.EXPIRED,
		func() -> void: _probe_into(probe))

	var saw_phones := false
	var t0 := Time.get_ticks_msec()
	while not done[0] and Time.get_ticks_msec() - t0 < _wall(15000):
		if _rig.get_node_or_null("PhonesCloseup") != null:
			saw_phones = true
		await process_frame
	_pres.step_finished.disconnect(on_step)

	var priv: Array = probe.get("priv", [])
	_check(saw_phones, "headphones：耳机模型真的贴到镜头前了（PhonesCloseup 出现过）")
	_check(_rig.get_node_or_null("PhonesCloseup") == null,
		"headphones：演完自己撤走 + free（不留在场景里）")
	_check(priv == [2], "headphones：只有它点的那一颗（第 3 发）是私知亮档（实得 %s）" % str(priv))
	_check(_board.lamp_state(2) == HouseScoreboard.Lamp.NEUTRAL,
		"headphones：演完第 3 发回「待打」档")
	_check(_lamps_scale() == scale0, "headphones：一颗灯的尺寸都没变")

	# 第二段：**虚弹（新鲜）私知** —— 玩家报的「虚弹」。
	# 以前私知的新染色走 fresh_color，一乘 1.525 就冲成冷白（和待打灯一样亮）
	# → 现在走 fresh_private_color（更深的天蓝，见它的注释）。
	# `--shot` = 上面那张（过期·红），`--shot2` = 这张（新鲜·蓝）。
	var fresh_priv_c := _board.get("fresh_private_color") as Color
	var fresh_pub_c := _board.get("fresh_color") as Color
	var probe_f := {}
	await _pres.present_headphones(Rules.PLAYER, 1, Rules.Suit.FRESH,
		func() -> void: _probe_into(probe_f))
	var colors_f: Array = probe_f.get("colors", [])
	_check(probe_f.get("priv", []) == [1],
		"headphones：虚弹私知只有它点的那一颗（第 2 发）是私知亮档（实得 %s）" % str(probe_f.get("priv", [])))
	_check(colors_f.size() > 1 and (colors_f[1] as Color).is_equal_approx(fresh_priv_c),
		"headphones：虚弹私知给的是 fresh_private_color（不是装填的 fresh_color —— 那个一乘私知能量就冲白）")
	_check(not fresh_priv_c.is_equal_approx(fresh_pub_c),
		"headphones：fresh_private_color 和 fresh_color 必须是两个色（防悄悄改回同一个）")
	_check(_board.lamp_state(1) == HouseScoreboard.Lamp.NEUTRAL,
		"headphones：虚弹私知演完第 2 发回「待打」档")
	_check(_lamps_scale() == scale0, "headphones：虚弹私知一颗灯的尺寸都没变")
	_anim_restore()


# ---------------------------------------------------------------- ⑪ 火腿肠

## 翻转是双射：亮出任何一端都等于把另一端送出去 = 白送一次手套。
## 所以「翻之前不知道」时必须**一个颜色都不给** —— 这条是最容易悄悄破的。
func _stage_sausage() -> void:
	_anim_on({"gloves_in": 0.08, "gloves_on_t": 0.15, "gloves_hold": 0.30})
	_board.clear_lamps()
	for i in 4:
		_board.lamp_on(i, Rules.Suit.FRESH)
	var scale0 := _lamps_scale()
	var neutral := _board.get("neutral_color") as Color
	var fresh_c := _board.get("fresh_color") as Color
	var expired_c := _board.get("expired_color") as Color
	var hidden: Array = []
	var shown_color := Color(0, 0, 0)
	var probe := {}
	await _pres.present_sausage(Rules.PLAYER, -1, Rules.Suit.EXPIRED,
		func() -> void: _probe_into(probe))
	hidden = probe.get("priv", [])
	shown_color = probe.get("color0", Color(0, 0, 0))
	_check(hidden == [0], "sausage：knew<0 → 只提亮第 1 发那一颗（实得 %s）" % str(hidden))
	_check(shown_color.is_equal_approx(neutral),
		"sausage：knew<0 → 给的是中性白，**一个颜色都不给**（不泄题 = 不白送一次手套）")
	_check(not shown_color.is_equal_approx(fresh_c) and not shown_color.is_equal_approx(expired_c),
		"sausage：knew<0 → 既不是新鲜色也不是过期色")

	# 反过来：翻之前**知道**（你戴过手套）→ 才允许把记忆里的颜色亮出来再翻成新色
	var probe2 := {}
	await _pres.present_sausage(Rules.PLAYER, Rules.Suit.FRESH, Rules.Suit.EXPIRED,
		func() -> void: _probe_into(probe2))
	var second: Color = probe2.get("color0", Color(0, 0, 0))
	_check(second.is_equal_approx(expired_c), "sausage：knew>=0 → 翻完亮的是新色（过期）")
	_check(_board.lamp_state(0) == HouseScoreboard.Lamp.NEUTRAL,
		"sausage：演完第 1 发回「待打」档")
	_check(_lamps_scale() == scale0, "sausage：一颗灯的尺寸都没变")
	_anim_restore()



# ---------------------------------------------------------------- ⑫ 口香糖

func _stage_gum() -> void:
	_anim_on({"gum_move_t": 0.15, "gum_shake_t": 0.25, "gum_count_hold": 0.25})
	_board.set_hp(Rules.PLAYER, 1)
	var shots := [0]
	var at_count := [false]
	var hp_when := [-1]
	var elapsed := [-1.0]
	var t_start := Time.get_ticks_msec()
	await _pres.present_gum(Rules.PLAYER, func() -> void:
		shots[0] += 1
		elapsed[0] = float(Time.get_ticks_msec() - t_start) / 1000.0
		var dir = _pres.get("_dir")
		at_count[0] = dir != null and dir.current_id() == &"count"
		_board.set_hp(Rules.PLAYER, 2)
		hp_when[0] = int(_board.hp_of(Rules.PLAYER)))
	_check(shots[0] == 1, "gum：回调正好一次（实得 %d）" % shots[0])
	# 「数字什么时候涨」= 演出的后半段（低头 → 嚼 → 抬头看计分板）才涨，不是一开头就涨。
	# 阈值只按**咀嚼那一拍**算：快跑时 _rig.anim 是关的（镜头瞬移），
	# 真正占时间的只有 gum_shake_t（这里压到 0.25s）。
	_check(elapsed[0] >= 0.20,
		"gum：数字是在「嚼完、抬头看板」那一拍才涨的（回调在 %.2fs）" % elapsed[0])
	if at_count[0]:
		_check(true, "gum：回调那一刻镜头停在 count 机位（你正看着那块板）")
	else:
		_skip("gum：ShotDirector 没有 count 机位可对照（只验了「涨的时机」）")
	_check(hp_when[0] == 2 and int(_board.hp_of(Rules.PLAYER)) == 2,
		"gum：回调那一刻板子已经改好（掉过一格 → 回血看得见）")
	_check(not _rig.moving(), "gum：演完回座位停稳")

	# 第 3 局断缆之后：牌吃了、动作做完了，血一点没涨（规则层 healed = false）。
	# 数字不能干脆不动 —— 那样玩家只会以为牌卡住了。
	_board.set_hp(Rules.PLAYER, 2)
	await _pres.present_gum(Rules.PLAYER, Callable(), false)
	_check(int(_board.hp_of(Rules.PLAYER)) == 2, "gum：healed=false 时血不涨（断缆后回不上血）")
	_check(_hp_text(Rules.PLAYER) == "2", "gum：演完落回真实数字（不会一直停在「?」）")

	# 那一下的具体形状：先跳一个红色的半角「?」，再落回原数
	_check(str(_board.get("unknown_char")) == "?", "gum：那一跳用**半角**「?」（不会形变）")
	_board.hp_unknown(Rules.PLAYER, 2, 0.12)
	_check(_hp_text(Rules.PLAYER) == "?",
		"gum：断缆后数字先跳「?」（实得「%s」）" % _hp_text(Rules.PLAYER))
	await _wait_until(func() -> bool: return _hp_text(Rules.PLAYER) == "2", 240)
	_check(_hp_text(Rules.PLAYER) == "2" and int(_board.hp_of(Rules.PLAYER)) == 2,
		"gum：「?」之后落回原数，真相从头到尾没变过")

	# **落回之后必须「收干净」** —— 玩家报的「血量从『?』变回数字时卡在某一帧没更新完毕」
	# 就是这里：以前那条 tween 只把「?」冲大到 1.6×，**没有任何一步把它收回去**，
	# 于是数字是换回来了，却带着 1.6× 的尺寸停在那儿（颜色同理：tween 被杀在半路会留残留）。
	# 断言只读 text 是抓不到的 —— 必须连 scale / modulate 一起验。
	await _wait_frames(40)                      ## 落回动画 0.16s，多给几帧
	var rest_arr: Array = _board.get("_label_rest_scale")
	var on_arr: Array = _board.get("_label_turn_on")
	var lbs_arr: Array = _board.get("_labels")
	var pidx := Rules.PLAYER
	var lb_p := lbs_arr[pidx] as Label3D
	var want_mod: Color = _board.call("_turn_label_color", bool(on_arr[pidx]))
	_check(lb_p.scale.is_equal_approx(rest_arr[pidx] as Vector3),
		"gum：落回之后尺寸回到基准（%.2f× vs 基准 %.2f×）" % [
			lb_p.scale.x / maxf((rest_arr[pidx] as Vector3).x, 0.0001), (rest_arr[pidx] as Vector3).x])
	_check(lb_p.modulate.is_equal_approx(want_mod),
		"gum：落回之后颜色回到「轮到谁」的那档（实得 %s）" % str(lb_p.modulate))
	_check(_hp_text(Rules.PLAYER) == "2", "gum：收干净之后数字还是 2（没被收成空/问号）")

	# 实机抓图（--shot=）：让「?」停在板子上拍一张 —— 字形 / 红色 / 大小只能看图。
	if _shot != "":
		var dir = _pres.get("_dir")
		if dir != null and dir.has_shot(&"count"):
			await dir.play(&"count")
		_board.hp_unknown(Rules.PLAYER, 2, 1.2)
		await _grab()
		_board.set_hp(Rules.PLAYER, 2)
	_anim_restore()


## 某一侧血量数字现在写着什么（「?」那一跳要读它）。
func _hp_text(side: int) -> String:
	var labels: Array = _board.get("_labels")
	var idx := 0 if side == Rules.PLAYER else 1
	if idx >= labels.size():
		return ""
	var lb := labels[idx] as Label3D
	return str(lb.text) if lb != null else ""


# ---------------------------------------------------------------- ⑲ 黄油（糊在分数上）

## 黄油只有一片：糊在被跳过那一侧的**分数**上，一直留着，直到规则说"这次围困没了"。
## 验四件事：
##   ① 糊在谁那儿 —— 被围的那一方（对面糊我 = 我被围）
##   ② 挂在血量数字下面（跟着门板朝向走；数字被 pop_hp 砸时它一起动）
##   ③ 规则说"还围着" → sync_butter 一帧都不许收
##   ④ 规则说"解围了"（真的跳过它那一回合 / 重装 / 换局）→ 立刻收，且演过一次"化掉"
func _stage_butter() -> void:
	_anim_on({"butter_in": 0.05, "butter_hold": 0.15})
	_board.set_hp(Rules.PLAYER, 6)
	_board.set_hp(Rules.AI, 6)
	var melts0 := int(_pres.butter_melt_count())
	await _pres.present_butter(Rules.AI)
	_check(_pres.butter_side() == Rules.AI, "butter：糊在对面（被围那一方）的分数上")

	var slots: Array = _pres.get("_butter")
	var node := slots[Rules.AI] as Node3D
	_check(node != null and is_instance_valid(node), "butter：计分板上真的多了一片")
	if node != null:
		_check(node.get_parent() == _board.hp_label(Rules.AI),
			"butter：挂在那个血量数字下面（朝向 / 被砸时都跟着它）")
		var box := HouseItems.aabb_of(node)
		var longest := maxf(maxf(box.size.x * node.scale.x, box.size.y * node.scale.y),
			box.size.z * node.scale.z)
		_check(absf(longest - float(_pres.get("butter_size"))) < 0.06,
			"butter：归一化到 butter_size（最长边 %.3f m）" % longest)
		_check(float(node.position.z) > 0.0,
			"butter：往门板外侧挪了一点（不贴在门板上打架）")

	# 实机抓图（--shot=）：回到 count 机位拍一张 —— 这片到底糊在哪儿只能看图
	if _shot != "":
		var dir = _pres.get("_dir")
		if dir != null and dir.has_shot(&"count"):
			await dir.play(&"count")
		await _grab()

	# ③ 还被围着 → 同步不许收
	var battle = _game.match_flow.battle
	battle.skip_next[Rules.AI] = true
	_pres.sync_butter(battle)
	await _wait_frames(2)
	_check(_pres.butter_side() == Rules.AI, "butter：skip_next 还是真 → 痕迹留着（不许提前化掉）")

	# ④ 解围了 → 演一下"化掉"，然后板上干净
	battle.skip_next[Rules.AI] = false
	await _pres.present_butter_melt(Rules.AI)
	_check(_pres.butter_side() == -1, "butter：它那一回合真被跳过之后，痕迹收掉")
	_check(int(_pres.butter_melt_count()) == melts0 + 1, "butter：化掉那一下演过一次")

	# 收摊兜底：没有痕迹时强制清场也不能崩（换局 / 局终都走这一条）
	_pres.sync_butter(battle, true)
	_check(_pres.butter_side() == -1, "butter：强制清场在「本来就没有」时也不崩")
	_anim_restore()


# ---------------------------------------------------------------- ⑬ 对面用私知（灯排故障）

## **镜头一动不动** —— 玩家反馈过「要玩家晕 3D 是不是」。
## 只给一条信息：整排亮着的灯亮度乱跳；不给颜色、不点名、不碰状态、不碰尺寸。
func _stage_seen() -> void:
	_anim_on({"seen_hold": 0.9, "glitch_times": 4, "glitch_t": 0.09})
	_board.clear_lamps()
	for i in 4:
		_board.lamp_on(i, Rules.Suit.FRESH)
	var scale0 := _lamps_scale()
	var base := _lamp_energy(0)
	var xf0: Transform3D = _rig.global_transform
	var fov0: float = _rig.fov
	var lit0 := int(_board.lit_count())
	var first0 := int(_board.first_lit())
	var states0 := str(_board.get("_lamp_state"))

	_pres.present_seen_private(Rules.AI)
	var jumped := false
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < _wall(1600):
		if absf(_lamp_energy(0) - base) > 0.01:
			jumped = true
		await process_frame
	await _wait_until(func() -> bool: return absf(_lamp_energy(0) - base) < 0.01, 300)

	_check(jumped, "seen：亮着的灯亮度确实乱跳了（这是玩家唯一能察觉的通道）")
	_check(_rig.global_transform.is_equal_approx(xf0),
		"seen：镜头**一动没动**（不转头 / 不位移 / 不换机位）")
	_check(absf(_rig.fov - fov0) < 0.01, "seen：视野也没变（不推近）")
	_check(not _rig.shaking(), "seen：没有震屏")
	_check(int(_board.lit_count()) == lit0 and int(_board.first_lit()) == first0,
		"seen：亮几颗 / 第一发是哪儿都没变（不给位置）")
	_check(str(_board.get("_lamp_state")) == states0, "seen：灯的状态一个都没被写（不给颜色）")
	_check(_lamps_scale() == scale0, "seen：一颗灯的尺寸都没变")
	_check(absf(_lamp_energy(0) - base) < 0.01, "seen：故障演完亮度精确回基准（不会越跳越偏）")
	_anim_restore()


# ---------------------------------------------------------------- ⑭ 空桌

func _stage_empty() -> void:
	_anim_on({"empty_table_hold": 0.25})
	var seat: Transform3D = _rig.get("_seat")
	var start: Transform3D = _rig.global_transform
	var done := [false]
	var on_step := func(sid: StringName) -> void:
		if sid == &"empty":
			done[0] = true
	_pres.step_finished.connect(on_step)
	_pres.present_empty_table()
	var moved := false
	var t0 := Time.get_ticks_msec()
	while not done[0] and Time.get_ticks_msec() - t0 < _wall(15000):
		if not _rig.global_transform.is_equal_approx(start):
			moved = true
		await process_frame
	_pres.step_finished.disconnect(on_step)
	_check(done[0], "empty：这一幕跑完了（step_finished 发出了 empty）")
	_check(moved, "empty：镜头真的低头看了一眼桌子（不是原地干等）")
	_check(_rig.global_transform.is_equal_approx(seat), "empty：看完自己回座位")
	_anim_restore()


# ---------------------------------------------------------------- ⑮ 被救回来

func _stage_revive() -> void:
	_anim_on({"black_in": 0.05, "black_hold": 0.20, "black_out": 0.05,
		"count_hold": 0.20, "load_in": 0.05})
	_board.set_round("1")
	_board.set_hp(Rules.PLAYER, 0)
	_board.set_hp(Rules.AI, 0)
	_pres.present_revive(2)
	var saw_black := false
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 4000:
		if _hud.blackout_alpha() > 0.5:
			saw_black = true
		if saw_black and _hud.blackout_alpha() < 0.01 and int(_board.hp_of(Rules.PLAYER)) == 2:
			break
		await process_frame
	_check(saw_black, "revive：先黑屏（「你被打死了」那一拍必须有）")
	_check(int(_board.hp_of(Rules.PLAYER)) == 2 and int(_board.hp_of(Rules.AI)) == 2,
		"revive：两边血量 0→2 归位")
	_check(_board.round_text() == "1", "revive：局号不动（还是这一局，只是从头再打）")
	_check(_hud.blackout_alpha() < 0.01, "revive：醒来之后黑幕收干净（画面不能留在黑里）")
	_anim_restore()


# ---------------------------------------------------------------- ⑯ 结算幕

func _stage_over() -> void:
	# 通关那一幕的形状：主按钮**藏起来**，只留「回主界面」+ 底下一句小字
	#（和实机一致 —— 见 house_hud.show_terminal_result 的判据）。
	_hud.show_overlay("终局：你赢了", "三局全胜。\n对面那只把爪子收了回去。", "再来一场",
		false, HouseHud.OVERLAY_NOTE_TEXT)
	await _wait_frames(2)
	_check(_hud.overlay_visible(), "over：结算幕摆出来了")
	_check(not _hud.overlay_primary_visible(), "over：主按钮藏着（通关只留回主界面）")
	_check(_hud.overlay_note_text() == HouseHud.OVERLAY_NOTE_TEXT,
		"over：底下是那句小字（%s）" % HouseHud.OVERLAY_NOTE_TEXT)
	_game.set("_awaiting_overlay", true)
	var before := int(_game.rounds_started)
	await _game.call("_on_overlay_pressed")
	_check(not _hud.overlay_visible(), "over：点「再来一场」→ 幕收走")
	_check(await _wait_until(func() -> bool: return int(_game.rounds_started) > before, 1200),
		"over：整场归零，重新开第 1 局")


# ---------------------------------------------------------------- ⑳ 结算抬升

## 结算抬升：镜头从这里抬到 `overview`。**headless（`_fast`）下走 0 过渡**，
## 所以这一段测的是「起没起抬 / 幂等 / 落到哪台机位 / 呼吸倍数调没调大」，
## 不是那条 10 秒的缓动 —— 缓动要看就实机 `--only=crane`（有窗口时才会真播 10 秒）。
func _stage_crane() -> void:
	var rig := _root.get_node_or_null("Cameras/CamRig")
	var cam := _root.get_node_or_null("Cameras/CamOverview") as Camera3D
	_check(rig != null and cam != null, "crane：CamRig / CamOverview 都在场景里")
	if rig == null or cam == null:
		return
	_pres.start_result_crane()
	_check(bool(_pres.get("_crane_run")), "crane：起抬（幂等旗置上）")
	_check(is_equal_approx(float(rig.get("_breathe_scale")), float(_pres.get("crane_breathe"))),
		"crane：呼吸放大到 %.2f×（远景里才看得出来）" % float(_pres.get("crane_breathe")))
	_pres.start_result_crane()                    ## 第二次必须什么都不做
	await _pres.await_result_crane()
	_check(cam.current, "crane：镜头停在 overview 那台机位")
	_check(not bool(rig.call("moving")), "crane：抬完是停住的（还在飘就是没抬到位）")


# ---------------------------------------------------------------- ⑱ 大红叉

## 三件事必须同时成立，缺一条就是「演了但没说清」：
##   ① 盒子**真的少了一发**（不是演完又偷偷放回去 —— 那等于这条信息作废）
##   ② 灯排那颗先亮出**真色**（规则层公开的），演完**熄灭**（= 被弹掉了）
##   ③ 盖子在演完之后**合回去**（开缝不是全开，也不能忘了合）
## 外加一条 2026-12 实机补的（玩家报「盒子里的薄荷没实时更新、和灯对不上」）：
##   ⓪ **开炮也要从盒子里拿走一发** ——「灯灭一颗 = 盒子里少一颗」，
##      打完枪再开红叉时两个数必须是同一个（以前开炮压根不碰盒子）。
##
## **不检查「弹的是第几发」**：盒子里摆的是打乱的配比，它本来就不该知道顺序。
## 谁要是给 eject_round 加一个「第 K 发」参数，这条注释就是来拦它的 ——
## 那等于给玩家一条可以拿去算概率的假线索。
func _stage_red_cross() -> void:
	var ammo = _pres.get_node_or_null("Ammo")
	_check(ammo != null and bool(ammo.call("ok")), "red_cross：弹药盒接上了（盒子 + 槽位都找到）")
	if ammo == null or not bool(ammo.call("ok")):
		return
	# 先按 4 发装好（3 新鲜 / 1 过期）—— 盒子要是空的，弹掉一发也没得看。
	# 走 `present_reload` 只是为了**把盒子摆进槽位**（它会切 CamAmmo），
	# 所以紧接着必须**回座位**：这一拍的真实构图是「主视角 + 盒子在右下 + 灯排在左」，
	# 停在 CamAmmo 抓出来的图看不出这层关系（第一版就这么拍歪了：只拍到坦克底盘）。
	await _pres.present_reload(4, 3, 1)
	if _rig != null:
		await _rig.goto_seat(0.05)
	var before := _rounds_shown(ammo)
	_check(before == 4, "red_cross：盒子里先摆好了 4 发（实得 %d）" % before)
	# 灯排摆成「第 1 发还亮着」的状态（另加 3 颗背景灯）
	_board.clear_lamps()
	for i in 4:
		_board.lamp_on(i, Rules.Suit.FRESH)
	# ⓪ 先开一枪：**开炮也要从盒子里拿走一发**（灯灭一颗 = 盒子里少一颗）。
	#    这一段以前只验大红叉，开炮根本没碰盒子 —— 于是「打了几枪再开红叉」时
	#    盒子还立着装填时的发数、灯排已经少了几颗（玩家 2026-12 实机报「对不上」）。
	#    放在开 anim 之前跑：快跑那套，一帧一个 _tick，不占时间。
	_board.set_hp(Rules.PLAYER, 2)
	_board.set_hp(Rules.AI, 2)
	await _pres.present_fire(Rules.PLAYER, Rules.AI, Rules.Suit.FRESH, 2)
	var after_shot := _rounds_shown(ammo)
	_check(after_shot == before - 1,
		"red_cross：开一枪也从盒子里拿走一发（%d → %d）" % [before, after_shot])
	_check(after_shot == _board.lit_count(),
		"red_cross：开完枪盒子里的发数 == 灯排还亮着的颗数（%d vs %d）" % [
			after_shot, _board.lit_count()])
	# present_reload 开盖之后停 ammo_hold 秒；默认 -1 = 沿用 lid_hold（4 秒）→ 测试里压到 0.05。
	# `rc_yaw/rc_pitch` 这里特意填**非零**：默认 0 走的是「严格主视角」那条分支，
	# 转头（`_look`）那条就永远没人测。填 −8 / −5 同时也让 `--shot` 抓出来的图
	# 更接近「实机觉得读不清、于是把视线往盒子带一点」的真实用法。
	_anim_on({"rc_reveal_t": 0.10, "rc_after": 0.10, "ammo_hold": 0.05,
		"rc_yaw": -8.0, "rc_pitch": -5.0})
	# ① 接在开枪后面开大红叉：从「3 发 / 3 颗灯」往下弹 —— 一致性就是这一条链。
	var expired_c := _board.get("expired_color") as Color
	var rc_lamp: int = int(_board.first_lit())   ## 打完那一枪，下一颗是第 2 颗（下标 1）
	var probe := {}
	await _pres.present_red_cross(Rules.PLAYER, Rules.Suit.EXPIRED,
		func() -> void:
			_probe_into(probe)
			probe["rc_state"] = _board.lamp_state(rc_lamp)
			probe["rc_color"] = _lamp_color(rc_lamp))
	var after := _rounds_shown(ammo)
	_check(after == after_shot - 1,
		"red_cross：盒子真的少了一发（%d → %d）" % [after_shot, after])
	_check(after == _board.lit_count(),
		"red_cross：演完盒子里的发数 == 灯排还亮着的颗数（%d vs %d）" % [
			after, _board.lit_count()])
	# 弹掉的必须是**同色**那一颗（2026-12-18 玩家报「剩余的薄荷还不对」）：
	# 这一拍之前盒里是 2 新鲜 + 1 过期（装填 3/1，又开了一枪新鲜）；弹掉过期之后
	# 盒里就不该再有实弹。以前 eject_round 只弹最靠镜头那颗再改色 → 随机留一颗红的。
	_check(_live_shown(ammo) == 0,
		"red_cross：弹掉的是**同色**那一颗（盒里剩下的实弹 1 → %d）" % _live_shown(ammo))
	_check((probe.get("rc_color", Color(0, 0, 0)) as Color).is_equal_approx(expired_c),
		"red_cross：揭晓那一刻亮的那颗是**真色**（过期 = 规则层公开的那一发）")
	_check(int(probe.get("rc_state", -1)) == HouseScoreboard.Lamp.EXPIRED,
		"red_cross：揭晓那一刻那颗灯已经亮成「过期」（实得 state=%d）"
			% int(probe.get("rc_state", -1)))
	_check(_board.lamp_state(rc_lamp) == HouseScoreboard.Lamp.OFF,
		"red_cross：演完那颗灯熄灭了（被弹掉，不是还挂着）")
	var lid := ammo.get("_lid") as Node3D
	if lid != null:
		_check(absf(lid.rotation.x) < 0.01, "red_cross：盖子在演完之后合回去了")
	else:
		_skip("red_cross：场景里没有盖子节点")
	_anim_restore()


## 盒子里此刻可见的子弹数。
func _rounds_shown(ammo) -> int:
	var rounds: Array = ammo.get("_rounds")
	var n := 0
	for r in rounds:
		var mi := r as MeshInstance3D
		if mi != null and mi.visible:
			n += 1
	return n


## 盒子里此刻**露着**的实弹（红）发数 —— 验「大红叉弹掉的是同色那一颗」。
func _live_shown(ammo) -> int:
	var rounds: Array = ammo.get("_rounds")
	var live = ammo.get("_live_mat")
	var n := 0
	for r in rounds:
		var mi := r as MeshInstance3D
		if mi != null and mi.visible and mi.material_override == live:
			n += 1
	return n

# ---------------------------------------------------------------- ㉑ 对面擦了枪

## 纸巾是唯一「当场什么都不发生」的道具（它改的是**下一枪**）——
## 以前 3D 里对猫这条**零反馈**，玩家只能看见「它那回合好像什么都没干」。
## 现在借对面那盏追光闪一下，这条断言钉住三件事：
##   ① 灯**真的闪了**（不闪 = 玩家永远不知道它擦了枪）
##   ② 闪完回到基准（欠着 = 下一次开炮的 2.2 被这一下顶掉，就看不出是「砰」）
##   ③ 灯排 / 镜头一动不动（擦枪不在公开弹药信息上，不该点亮任何一颗灯）
func _stage_tissue() -> void:
	_anim_on({"tissue_hold": 0.60, "tissue_flash": 1.5,
		"tissue_flash_in": 0.02, "tissue_flash_out": 0.12})
	_board.clear_lamps()
	for i in 4:
		_board.lamp_on(i, Rules.Suit.FRESH)
	var base := float(_pres.call("cat_energy_now"))
	var scale0 := _lamps_scale()
	var states0 := str(_board.get("_lamp_state"))
	var lit0 := int(_board.lit_count())
	var xf0: Transform3D = _rig.global_transform

	_pres.present_tissue(Rules.AI)
	var flashed := await _wait_until(func() -> bool:
		return float(_pres.call("cat_energy_now")) > base + 0.01, 240)
	_check(flashed, "tissue：对面那盏灯确实闪了一下（基准 %.2f → 峰值 %.2f）"
		% [base, float(_pres.call("cat_energy_now"))])
	await _wait_until(func() -> bool:
		return absf(float(_pres.call("cat_energy_now")) - base) < 0.01, 600)
	_check(absf(float(_pres.call("cat_energy_now")) - base) < 0.01,
		"tissue：闪完回到基准（不留提亮欠账）")
	_check(_rig.global_transform.is_equal_approx(xf0), "tissue：镜头一动不动")
	_check(_lamps_scale() == scale0 and str(_board.get("_lamp_state")) == states0
		and int(_board.lit_count()) == lit0,
		"tissue：灯排一颗都没被点（擦枪不是公开弹药信息）")
	_anim_restore()


# ---------------------------------------------------------------- ㉒ 点对面那排牌

## 连点对面那排牌：**只哈一次**。
##
## 以前每一下点击都 `anim.play(HISS)` —— 那是把片段**拽回第 0 帧**，而 Hiss 全长 2.63 s，
## 于是连点时它永远停在开头鼓起来那一下（看着像动画坏了，其实一次都没播完）；
## 声音也跟着叠：`Sfx.MIN_GAP` 只有 0.04 s，2.66 s 的 receive_foe 能叠五六条 =「一直哈气」。
##
## 四条断言，缺一条这套防抖就漏：
##   ① 第一下真开演（hiss() 返回 true）
##   ② 第二下被吃掉（false），且片段位置没被按回 0
##   ③ 只有真开演那一下放音效（连点不叠长尾）
##   ④ 演出中（_busy）点它整条不吃 —— Hiss 会顶掉开炮 / 倒地那几支动画
func _stage_hiss() -> void:
	var cat = _game.get("_cat")
	_check(cat != null, "hiss：猫在场上")
	if cat == null:
		return
	var anim := cat.get("anim") as AnimationPlayer
	_check(anim != null, "hiss：猫身上接了 AnimationPlayer")
	if anim == null:
		return
	var saved_busy = _game.get("_busy")
	var saved_dealing = _game.get("_dealing")
	_game.set("_busy", false)
	_game.set("_dealing", false)
	# 前面的阶段可能把它打趴下了（Hiss 从站姿开始，躺着会被拽起来）
	if bool(cat.call("is_down")):
		var tw = cat.call("get_up")
		if tw is Tween:
			await (tw as Tween).finished
	cat.call("play_idle")
	await _wait_frames(2)

	_check(bool(cat.call("hiss")), "hiss：点它的牌 → 真的开演")
	await _wait_frames(4)
	var mid := anim.current_animation_position
	_check(mid > 0.001, "hiss：片段在往前走（%.3f s）" % mid)
	_check(not bool(cat.call("hiss")), "hiss：连点被吃掉（正在哈 = 不重播）")
	_check(anim.current_animation_position + 0.001 >= mid,
		"hiss：连点没把片段拽回第 0 帧（%.3f → %.3f s）"
		% [mid, anim.current_animation_position])

	# 音效只跟着「真开演」走（house_game._on_cat_annoyed 里那一句 if）
	cat.call("play_idle")
	await _wait_frames(2)
	if Sfx.has_sound(&"receive_foe"):
		var n0 := Sfx.played_count()
		await _game.call("_on_cat_annoyed", 0)
		var n1 := Sfx.played_count()
		_check(n1 == n0 + 1, "hiss：第一下放一声 receive_foe（+%d）" % (n1 - n0))
		await _game.call("_on_cat_annoyed", 0)
		_check(Sfx.played_count() == n1,
			"hiss：连点不再叠第二条（2.66 s 的长尾叠起来就是一锅嗡）")
	else:
		_skip("hiss：没有 receive_foe 这个音效文件，音效那两条跳过")

	# 演出中（_busy）：整条不吃 —— 哈气会把开炮 / 倒地 / 换弹那几支动画顶掉
	cat.call("play_idle")
	await _wait_frames(1)
	_game.set("_busy", true)
	await _game.call("_on_cat_annoyed", 0)
	_check(str(anim.current_animation) != "Hiss",
		"hiss：演出中（_busy）点它 → 不抢戏（片段仍是 %s）" % str(anim.current_animation))

	_game.set("_busy", saved_busy)
	_game.set("_dealing", saved_dealing)
	cat.call("play_idle")


# ---------------------------------------------------------------- ㉓ 真触发（点牌 → 规则 → 演出）

## 这一段验的是**接线**，不是画面：把牌真摆到桌上、把 battle 摆成「轮到你、这张能用」，
## 然后调**游戏自己的入口** `_on_card_clicked(slot, id)`（`house_game.gd:1204` ——
## `HouseCards.card_clicked` 信号挂的就是它）。它会自己走
## `b.use_item()` → house_game 里那串 `if id == …` 分支 → `present_*`。
##
## 为什么非要有这一段：⑩~⑬、⑱⑲㉑ 那些道具段都是**直接调 presenter**，参数是探针手挑的
## （手套写死 EXPIRED、耳机写死第 3 发、黄油写死糊猫那侧）—— house_game 里那串分支
## 一条都没走。于是「演出本身对不对」验到了，「这张牌会不会演、演的是哪一幕」没验到。
## 这一段补的就是后半句。
##
## ⚠️ 它会**真的改这一局的规则状态**（血量 / 手牌 / 枪膛 / 已知）。所以：
##   · 排在**最后一段**（序号 23）；
##   · 每件道具用之前都重新摆一次（`_rig_live`）；
##   · 大红叉放最后 —— 它可能把弹匣弹空 → 规则层自动重装 + 换局。
func _stage_live() -> void:
	var b = _game.call("_battle")
	if b == null:
		_check(false, "live：拿不到 Battle（_battle() 返回 null）")
		return
	print("  live：走的是 _on_card_clicked（真触发），不是直接调 presenter")
	var fired: Array = []
	var on_step := func(sid: StringName) -> void:
		fired.append(sid)
	_pres.step_finished.connect(on_step)

	# 背景刚演完「轮到你」那一下交接（`present_handoff` 也占 `_busy`）。等它落定再点第一张 ——
	# 否则第一下会被 house_game 自己的闸门挡掉（"用牌被挡：正在演 busy=true"），
	# 后面每一件就都"过了"，只有第一件假失败（实测踩到过）。
	await _live_wait_idle()

	## [牌, 该演的那一幕]。空串 = 这一侧**本来就不该出戏**：你自己擦枪只有底部 flash_item
	## 亮一下（house_game.gd:1253 那条注释），presenter 不该被叫起来。
	var plan := [
		[Rules.GLOVES, &"gloves"],
		[Rules.HEADPHONES, &"headphones"],
		[Rules.SAUSAGE, &"sausage"],
		[Rules.BUTTER, &"butter"],
		[Rules.GUM, &"gum"],
		[Rules.TISSUE, &""],
		[Rules.RED_CROSS, &"red_cross"],
	]
	for row in plan:
		var id := str(row[0])
		var want: StringName = row[1]
		fired.clear()
		_rig_live(b, id)
		_cards.call("set_hand", Rules.PLAYER, [id])
		var slot := int(_cards.call("slot_of", Rules.PLAYER, id))
		if slot < 0:
			_check(false, "live/%s：牌没摆到桌上（slot_of = -1）" % id)
			continue
		# **不 await**：真流程里这是 `card_clicked` 信号打进来的，没有任何人等它。
		_game.call("_on_card_clicked", slot, id)
		await process_frame
		# `use_item()` 在第一个 await 之前就同步 erase 了 —— 所以「牌没了」= 真走到了规则层。
		# 被挡住（正在演 / 不是你的选择阶段）时它会 shake 然后 return，牌还在。
		_check(not (b.items[Rules.PLAYER] as Array).has(id),
			"live/%s：点牌走到了规则层（use_item 真的吃掉了这张）" % id)
		var idle := await _live_wait_idle()
		_check(idle, "live/%s：这一拍演完自己放开了（_busy / _dealing 归位）" % id)
		if want != &"":
			_check(fired.has(want),
				"live/%s：该演的这一幕真的起来了（step_finished = %s）" % [id, str(fired)])
		else:
			_check(fired.is_empty(),
				"live/%s：这一侧不该出戏（presenter 一幕都没起，实得 %s）" % [id, str(fired)])

	_pres.step_finished.disconnect(on_step)
	await _wait_frames(2)


## 把 battle 摆成「轮到你、这张牌能用」——**只造前置条件**，判断还是规则层自己做
## （`Battle.item_usable()` 的闸门一个都没绕过，`use_item()` 里那串 match 也原样跑）。
##
## 每一条都对着 `item_usable()` 的某一个闸门（`battle.gd:321`）：
##   通用四条：state / current / 手里有这张 / 枪膛里还有薄荷
##   单张：手套 已经知道这一条 · 口香糖 满血 · 纸巾 这一枪已经擦过 · 黄油 对方已被围 · 耳机 没有未知
func _rig_live(b, id: String) -> void:
	b.state = Rules.State.ACTION_SELECT
	b.current = Rules.PLAYER
	b.items[Rules.PLAYER] = [id]
	# 通用闸门 ④：枪膛里得还有薄荷（大红叉连着弹会一路把它走光）
	if int(b.chamber_index) >= (b.chamber as Array).size():
		b.chamber_index = maxi(0, int(b.chamber_index) - 1)
	# 手套：得「还不知道这一条」
	b.knows_current[Rules.PLAYER] = false
	b.known_suit[Rules.PLAYER] = -1
	# 口香糖：得「掉过血」（满血嚼不了）
	b.hp[Rules.PLAYER] = mini(1, int(b.hp_max))
	# 纸巾：得「这一枪还没擦过」
	b.sawed[Rules.PLAYER] = false
	# 黄油：得「对面还没被围过」
	b.buttered[Rules.AI] = false
	b.skip_next[Rules.AI] = false
	# 耳机：得「还有没听过的」→ 清掉自己那本私知（chamber 本身一个字不动）
	(b.known_pos[Rules.PLAYER] as Dictionary).clear()


## 等这一拍演完：`_busy` 和 `_dealing` 都归位。
##
## 用**墙钟**而不是帧数：`--real` 下真节奏的大红叉（弹空 → 自动重装 + 重新发牌）要好几秒，
## 按帧数给的预算在真节奏里会不够（见 `_wall()` 的注释）。
func _live_wait_idle() -> bool:
	var t0 := Time.get_ticks_msec()
	while (bool(_game.get("_busy")) or bool(_game.get("_dealing"))) \
			and Time.get_ticks_msec() - t0 < _wall(9000):
		await process_frame
	return not (bool(_game.get("_busy")) or bool(_game.get("_dealing")))

