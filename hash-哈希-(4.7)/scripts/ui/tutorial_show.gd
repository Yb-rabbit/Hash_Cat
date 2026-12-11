extends Control
## 开场教程「猫用轮盘仪」（2D 演出）。进屋前只讲一件事：**回合是怎么换手的**。
##
## 形式照 HASH_TURN2 那台机箱（铭牌 / 席位 / 枪膛圆点 / 打字台词 / 闪屏抖屏），
## 内容按本项目的规则重写（scripts/rules.gd）：
##   空包打自己 = 还是你 ｜ 实弹打谁谁掉分并换人 ｜ 打对面不管真假都换人
##
## 结构：BEATS 表 + 一个很小的解释器（op 白名单见 OP 常量）。
## 想改文案/加拍：只动 BEATS；想改节奏：动 @export 参数。
## 收尾是**被做局**：猫说「这条是空的」，玩家自己扣扳机 → 实弹 → **世界随那一枪塌掉** →
## 黑底上只剩猫的两句话 → 切 HOUSE3D（那边从纯黑里淡入 2.5s，像睁眼）。
##
## 本文件不认识 Battle / MatchFlow / 道具 —— 就这一桌两发子弹，自己算。

const Settings = preload("res://scripts/settings.gd")
const GameSession = preload("res://scripts/game_session.gd")

signal finished          ## 演完了（正常收尾，已准备进屋）
signal skipped           ## 被跳过（skip()：自检 / 工具用；玩家已经不能按 Esc 跳了）

## 谁的座位（和 Rules.Side 一致，直接用常量免得混）
const PLAYER := 0
const CAT := 1
## 这一条是什么（和 Rules.Suit 一致：0 新鲜 / 1 过期）
const FRESH := 0
const EXPIRED := 1

const MAX_DOTS := 8
const SERIAL_MAX := 6
## 打谁（和 Rules.Target 一致：0 对面 / 1 自己）
const T_ENEMY := 0
const T_SELF := 1

# ---------------------------------------------------------------- 接线
@export_group("接线")
@export var machine: Control
@export var plate: Label
@export var serial_label: Label
@export var round_lab: Label
@export var say_text: RichTextLabel
@export var hint: Label
@export var choices: HBoxContainer
@export var chambers: HBoxContainer
@export var seat_player: PanelContainer
@export var seat_cat: PanelContainer
@export var hp_player: HBoxContainer
@export var hp_cat: HBoxContainer
@export var flash: ColorRect
@export var void_bg: ColorRect            ## 黑底：dissolve 时红 → 黑，垫在独白文字下面
@export var solo_text: RichTextLabel      ## 世界塌掉之后唯一还在的东西：台词

# ---------------------------------------------------------------- 演出参数
@export_group("演出参数")
## 一秒钟打几个字（0 = 整句直接出现）。
@export var type_speed := 45.0
## 开场从黑里亮起来用多久（秒）—— 上一页（开场终端）被打乱成黑，这头接住。
## 0 = 不淡入（直接亮）；fast（自检 / 截图）也直出。
@export var rise_time := 0.45
## 一句说完停多久再进下一拍。
@export var line_hold := 0.35
## headless / 截图：所有等待只等一帧（测试与出图用）。
@export var fast := false
## 点空白 = 打字立刻完成 / 立刻进入下一拍。关掉就只剩"自动播完"这一条路。
@export var skip_on_click := true

# ---------------------------------------------------------------- 目标
@export_group("目标")
## 演完切到哪个场景（拖 scenes/HOUSE3D.tscn）。
@export var game_scene: PackedScene
## 测试 / 截图时关掉，免得真的切场景。
@export var go_to_game := true
## 测试时关掉，免得写玩家真实的 settings.cfg。
@export var persist_progress := true

const FALLBACK_SCENE := "res://scenes/HOUSE3D.tscn"

## Inspector 引用丢了时按这些约定路径兜底（和 terminal_boot 一个套路）。
const FALLBACK_PATHS := {
	"machine": "Center/Machine",
	"plate": "Center/Machine/Body/TopBar/Plate",
	"serial_label": "Center/Machine/Body/TopBar/Serial",
	"round_lab": "Center/Machine/Body/Screen/ScreenBox/Seats/Mid/Round",
	"say_text": "Center/Machine/Body/Say/SayText",
	"hint": "Center/Machine/Body/Hint",
	"choices": "Center/Machine/Body/Choices",
	"chambers": "Center/Machine/Body/Screen/ScreenBox/Chambers",
	"seat_player": "Center/Machine/Body/Screen/ScreenBox/Seats/PSeat",
	"seat_cat": "Center/Machine/Body/Screen/ScreenBox/Seats/CSeat",
	"hp_player": "Center/Machine/Body/Screen/ScreenBox/Seats/PSeat/PBox/PBar",
	"hp_cat": "Center/Machine/Body/Screen/ScreenBox/Seats/CSeat/CBox/CBar",
	"flash": "Flash",
	"void_bg": "Void",
	"solo_text": "Solo/SoloText",
}

# ---------------------------------------------------------------- 状态
var _hp := [2, 2]                ## 双方血格（第 1 局上限，来自 Rules）
var _chamber: Array = []         ## 这一桌的弹药（按开火顺序）
var _ci := 0                     ## 打到第几发
var _turn := PLAYER
var _serial := 0
var _dots: Array = []
var _hp_cells := {"p": [], "c": []}

var _gen := 0                    ## 代际号：skip / 重开时 +1，旧协程自己退场
var _picking := false            ## 正在等玩家点按钮（这时点空白不算推进）
var _pick := -1
var _typing := false
var _type_lab: RichTextLabel = null   ## 正在打字的那个框（机箱面板 / 黑底独白）
var _type_target := 0.0
var _type_pos := 0.0
var _holding := false
var _hold_left := 0.0
var _shake := 0.0
var _shake_base := Vector2.ZERO   ## 抖动前 machine 的位置（容器排的，不能自己归零）
var _shaking := false
var _flash_a := 0.0
var _flash_color := Color(1, 1, 1)
var _leaving := false
var _done := false
## 世界塌掉之后：say 一律投到 solo_text（黑底独白），机箱不再出现。
var _solo := false
## 只剩一条命：那一格血变红并闪三下（见 _blink_last_hp / _refresh_hp）。
var _last_life := false
var _blink_left := 0.0
var _blink_t := 0.0
var _blink_on := true

## op 白名单：BEATS 里出现别的字就是写错了（测试会抓）。
## 加 music 是为了让「换曲」也留在 BEATS 里 —— 改拍子只看这一张表，
## 不用去翻 _run 的解释器（和这个文件「想改文案/加拍：只动 BEATS」的约定一致）。
const OP := ["say", "roll", "load", "peek", "fire", "aim", "round", "dissolve", "music", "end"]

## 演出脚本。改这里就是改教程；每一拍能用的 op 见 OP。
##   text = 正文；small = 背面那行小灰字
##   load.suit = 这一桌的弹药顺序（0 新鲜 / 1 过期），从前往后打
##   fire.who / fire.target / fire.suit = 猫演示的那一枪
##   aim.only = "self"（只亮自己的环）/ "both"（两个环都亮）；aim.gun = 先点枪再点环
const BEATS := [
	{"op": "say", "text": "坐下，先选一个数，规矩我只说一遍"},
	{"op": "roll"},
	{"op": "say", "text": "两条薄荷：一条新鲜，一条过期",
		"small": "数量公开，顺序你猜"},
	{"op": "load", "suit": [FRESH, EXPIRED]},
	{"op": "say", "text": "你来押一条。押中了，这条归你"},
	{"op": "peek"},
	{"op": "say", "text": "看好：新鲜的留给自己，过期的推给对方"},
	{"op": "fire", "who": CAT, "target": CAT, "suit": FRESH},
	{"op": "say", "text": "真新鲜 —— 而且我的回合还在",
		"small": "运气好，没掉分"},
	{"op": "fire", "who": CAT, "target": CAT, "suit": EXPIRED},
	{"op": "say", "text": "吃到过期的，掉一分，换猫",
		"small": "明明没做错坏事喵"},
	{"op": "say", "text": "该你了"},
	{"op": "load", "suit": [FRESH, EXPIRED]},
	{"op": "aim", "only": "self"},
	{"op": "say", "text": "对，新鲜的就得这样大口大口撕咬……"},
	{"op": "say", "text": "剩下这条是变味了……打谁都是打"},
	{"op": "aim", "only": "both"},
	{"op": "say", "text": "有异味，不管什么味道，都换猫"},
	{"op": "round", "index": 2, "hp": 2},
	{"op": "say", "text": "就这样。新的一局 —— 薄荷也是新的"},
	# ★ A / B 分界：上一句是「新的一局」，从这一句开始就是做局 —— 换 B 段曲子。
	# （A 段那首从 _ready 起，放完这句才被顶掉，所以分界正好落在"新的薄荷"之后。）
	{"op": "music", "name": "tutorial_b"},
	{"op": "load", "suit": [EXPIRED, FRESH]},
	# 撒谎这句：整句一个字一个字抖着打出来（机器不抖，只有字抖）。
	{"op": "say", "text": "最后一条，我告诉你：这条是最新鲜的:)", "shake": true},
	{"op": "aim", "only": "self", "gun": true},
	# 世界跟着这一枪塌掉：机箱淡出、红漫上来压成黑，之后台面上一个字都不留。
	{"op": "dissolve"},
	{"op": "say", "text": "哦呀，本喵什么时候说过实话喵？", "small": "这一发，记下了", "shake": true},
	# 最后一句和前面两句同款：逐字形抖（黑底上只剩这点动静）
	{"op": "say", "text": "我难道真的是一只很坏的小猫咪吗……", "shake": true},
	{"op": "end"},
]


func _ready() -> void:
	set_process(true)
	_resolve_refs()
	Settings.ensure_loaded()
	# 教程 A 段：从开场终端切过来时菜单曲还在响，这里做一次交叉淡化。
	# 中途会在 BEATS 里被 tutorial_b 顶掉（见那个 {"op": "music"} 拍）。
	Music.play(&"tutorial_a")
	_build_hp()
	_show_round(1)
	_say_text("")
	if hint != null:
		hint.text = "本作没有任何猫咪受伤"
	_rise_from_black()
	_play()


## 从黑里亮起来：上一页（开场终端）选完校验方式就「打乱」成近黑，这头接住 ——
## 接缝两侧都有东西，才不会像两个不相干的页面硬切在一起。
## fast（自检 / 截图）直接亮满：不影响后面 dissolve 那条 world → 0 的断言。
func _rise_from_black() -> void:
	if machine == null:
		return
	if fast or rise_time <= 0.0:
		machine.modulate.a = 1.0
		return
	machine.modulate.a = 0.0
	create_tween().tween_property(machine, "modulate:a", 1.0, rise_time)


func _resolve_refs() -> void:
	for key in FALLBACK_PATHS:
		if get(key) == null:
			set(key, get_node_or_null(FALLBACK_PATHS[key]))


# ---------------------------------------------------------------- 时间与推进

func _process(delta: float) -> void:
	# 打字机：自己走，不依赖 Tween，这样"点击立刻打完"永远能打断。
	if _typing:
		_type_pos += delta * maxf(type_speed, 0.0)
		if _type_lab != null:
			_type_lab.visible_characters = int(_type_pos)
		if _type_pos >= _type_target:
			_finish_typing()
	if _holding:
		_hold_left -= delta
		if _hold_left <= 0.0:
			_holding = false
	# 最后一条命：那一格红 / 琥珀交替闪（0.12s 一次）
	if _blink_left > 0.0:
		_blink_left = maxf(0.0, _blink_left - delta)
		_blink_t += delta
		if _blink_t >= 0.12 or _blink_left <= 0.0:
			_blink_t = 0.0
			_blink_on = not _blink_on if _blink_left > 0.0 else true
			_refresh_hp()
	# 抖屏 / 闪屏：都是指数衰减
	# 注意：machine 的位置是 MarginContainer 排出来的，只能"基准 + 偏移"，不能自己归零。
	if _shake > 0.0:
		_shake = maxf(0.0, _shake - delta * 2.6)
		if machine != null:
			if not _shaking:
				_shake_base = machine.position
				_shaking = true
			var a := 10.0 * _shake
			machine.position = _shake_base + Vector2(randf_range(-a, a), randf_range(-a, a))
	elif _shaking:
		_shaking = false
		if machine != null:
			machine.position = _shake_base
	if _flash_a > 0.0:
		_flash_a = maxf(0.0, _flash_a - delta * 2.2)
		if flash != null:
			flash.color = Color(_flash_color.r, _flash_color.g, _flash_color.b, _flash_a)
	elif flash != null and flash.color.a != 0.0:
		flash.color = Color(_flash_color.r, _flash_color.g, _flash_color.b, 0.0)


## 点空白：正在打字就立刻打完；正在等待就立刻进下一拍。
func _gui_input(event: InputEvent) -> void:
	if not skip_on_click:
		return
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if _picking:
		return                       # 等玩家按按钮的时候，点空白不算数
	_advance()
	accept_event()


## 没有 Esc 跳过这条路：Esc 在这里什么都不做（玩家定的：手滑一下就跳掉整段教学，
## 比"看不完"更糟）。想跳过 2D 教学只能在开始页选「无尽校验」。
## 仍然保留"点空白 = 打字立刻完成 / 立刻进下一拍"（skip_on_click）。
func _advance() -> void:
	if _typing:
		_finish_typing()
		return
	if _holding:
		_hold_left = 0.0
		_holding = false


# ---------------------------------------------------------------- 打字 / 停顿 / 等点击

func _say_text(bb: String) -> void:
	if say_text == null:
		return
	say_text.text = bb


## 打字机。lab = 打到哪个框（null = 机箱面板里那个；世界塌掉之后走 solo_text）。
func _type(bb: String, lab: RichTextLabel = null) -> void:
	var target: RichTextLabel = lab if lab != null else say_text
	if target == null:
		return
	target.text = bb
	_type_lab = target
	if fast or type_speed <= 0.0:
		target.visible_characters = -1
		return
	_type_target = float(target.get_parsed_text().length())
	_type_pos = 0.0
	target.visible_characters = 0
	_typing = true
	# 等它打完（_process 里推进；点击会提前 finish）
	var gen := _gen
	while _typing and gen == _gen and is_inside_tree():
		await get_tree().process_frame


func _finish_typing() -> void:
	_typing = false
	if _type_lab != null:
		_type_lab.visible_characters = -1


func _hold(sec: float) -> void:
	if fast or sec <= 0.0:
		await get_tree().process_frame
		return
	_hold_left = sec
	_holding = true
	var gen := _gen
	while _holding and gen == _gen and is_inside_tree():
		await get_tree().process_frame


## 等玩家点一个按钮（返回 _pick 的值）。
func _wait_pick(gen: int) -> int:
	_pick = -1
	_picking = true
	while _pick < 0 and gen == _gen and is_inside_tree():
		await get_tree().process_frame
	_picking = false
	return _pick


func _pick_value(v: int) -> void:
	_pick = v


# ---------------------------------------------------------------- 解释器

func _play() -> void:
	_gen += 1
	var gen := _gen
	await _run(BEATS, gen)
	if gen != _gen:
		return
	# 表跑完还没收尾（正常会被 end 收掉）：兜底也走一遍收尾
	if not _leaving:
		await _op_end(gen)


func _run(list: Array, gen: int) -> void:
	for beat in list:
		if gen != _gen or _leaving:
			return
		var op := str(beat.get("op", ""))
		if not OP.has(op):
			push_error("[tutorial] BEATS 里有个不认识的 op：'%s'" % op)
			return
		match op:
			"say": await _op_say(beat, gen)
			"roll": await _op_roll(gen)
			"load": await _op_load(beat, gen)
			"peek": await _op_peek(gen)
			"fire": await _op_fire(beat, gen)
			"aim": await _op_aim(beat, gen)
			"round": await _op_round(beat, gen)
			"dissolve": await _op_dissolve(gen)
			"music": _op_music(beat, gen)
			"end": await _op_end(gen)


# ---------------------------------------------------------------- 各种 op

func _op_say(beat: Dictionary, gen: int) -> void:
	await _say_line(str(beat.get("text", "")), str(beat.get("small", "")),
		bool(beat.get("shake", false)))
	if gen != _gen:
		return


## 报号：六格数字 → 你点一个 → 机器自扫一遍落定 → 记成 #N（只当记号，不改规则）。
func _op_roll(gen: int) -> void:
	_clear_choices()
	for i in SERIAL_MAX:
		var b := _make_chip(str(i + 1), Vector2(58, 50))
		b.pressed.connect(_pick_value.bind(i + 1))
	var n: int = await _wait_pick(gen)
	if gen != _gen:
		return
	_clear_choices()
	var labels: Array = []
	for i in SERIAL_MAX:
		var l := _make_label(str(i + 1))
		labels.append(l)
	# 自扫两圈再落定（纯仪表感，不影响任何规则）
	for k in SERIAL_MAX * 2 + n:
		if gen != _gen:
			return
		for j in labels.size():
			(labels[j] as Label).modulate = Color(1, 1, 1, 0.2)
		(labels[k % SERIAL_MAX] as Label).modulate = Color(1, 1, 1, 1)
		await _hold(0.05)
	Sfx.play(&"dial", 14.0)          ## 落定那一声「嗒」；自扫的十几格不逐格响（会哗啦啦一片）
	_serial = n
	GameSession.serial = n
	if serial_label != null:
		serial_label.text = "#%d" % n
	_clear_choices()
	await _say_line("#%d 校验通过，已放行" % n)


func _op_load(beat: Dictionary, gen: int) -> void:
	var list: Array = beat.get("suit", [])
	_chamber = list.duplicate()
	_ci = 0
	_build_dots(_chamber.size())
	_refresh_dots()
	Sfx.play(&"load", 6.0)           ## 装填：一颗的机件声（和 3D 的 play_step 同一条）
	await _hold(0.3)
	if gen != _gen:
		return


## 押一条：你点一条，猫点另一条，一起掀开（顺序是藏着的，这就是本项目的规则）。
func _op_peek(gen: int) -> void:
	_clear_choices()
	var a := _make_chip("这个", Vector2(112, 64))
	var b := _make_chip("要它", Vector2(112, 64))
	a.pressed.connect(_pick_value.bind(0))
	b.pressed.connect(_pick_value.bind(1))
	var mine: int = await _wait_pick(gen)
	if gen != _gen:
		return
	var theirs := 1 - mine
	_clear_choices()
	_play_click()
	_reveal_dot(mine)
	await _hold(0.35)
	_reveal_dot(theirs)
	await _hold(0.25)
	var good := _chamber.size() > mine and int(_chamber[mine]) == FRESH
	if good:
		await _say_line("眼光不错。")
	else:
		await _say_line("……行，你手气不好。")


func _op_fire(beat: Dictionary, gen: int) -> void:
	var who := int(beat.get("who", CAT))
	var target := int(beat.get("target", T_SELF))
	var suit := int(beat.get("suit", _suit_at(_ci)))
	await _resolve_shot(who, target, suit, gen)


## 目标环：先（可选）点枪，再点环 = 开炮（和 3D 屋里同一套两步确认）。
func _op_aim(beat: Dictionary, gen: int) -> void:
	var only := str(beat.get("only", "both"))
	if bool(beat.get("gun", false)):
		_clear_choices()
		var gun := _make_chip("看看包装", Vector2(200, 58))
		gun.pressed.connect(_pick_value.bind(1))
		await _wait_pick(gen)
		if gen != _gen:
			return
	_clear_choices()
	var self_btn := _make_chip("给自己", Vector2(150, 62))
	self_btn.pressed.connect(_pick_value.bind(T_SELF))
	if only == "both":
		var foe_btn := _make_chip("给对面", Vector2(150, 62))
		foe_btn.pressed.connect(_pick_value.bind(T_ENEMY))
	var tgt: int = await _wait_pick(gen)
	if gen != _gen:
		return
	_clear_choices()
	if _ci >= _chamber.size():
		return
	await _resolve_shot(PLAYER, tgt, _suit_at(_ci), gen)


func _op_round(beat: Dictionary, gen: int) -> void:
	var idx := int(beat.get("index", 1))
	## hp 不写就按经典曲线取（第 2 局是 4 点）；教程里写 hp = 2 是为了和进屋第一局一致。
	var cap := int(beat.get("hp", Rules.hp_max_for_round(idx)))
	_hp = [cap, cap]
	_chamber = []
	_ci = 0
	_turn = PLAYER
	_build_dots(0)
	_show_round(idx)
	_last_life = false                ## 新的一局：血条重新算，"最后一条命"是上一局的事
	_blink_left = 0.0
	_blink_on = true
	_refresh_hp()
	_set_seat(PLAYER)
	await _hold(0.45)
	if gen != _gen:
		return


## 换 BGM。`name` = `assets/audio/bgm/` 下的文件名（不带扩展名）。
##
## **不 await**：交叉淡化在后台自己跑完，这一拍立刻往下走 ——
## 换曲不该卡住演出（音乐是要"垫在下面"的，不是"等它"的）。
## 名字写错 / 文件缺失也不会停：Music 缺文件就静音，只打一行日志。
func _op_music(beat: Dictionary, _gen: int) -> void:
	var n := StringName(str(beat.get("name", "")))
	if n == &"":
		push_error("[tutorial] music 拍少了 name：%s" % [beat])
		return
	print("[tutorial] 换曲：%s → %s" % [Music.current(), n])
	Music.play(n)


## 世界跟着玩家那一枪塌掉：机箱整体淡出，红色从血里漫上来再压成纯黑。
## 之后 say 一律投到 solo_text（黑底独白），台面上一个字都不留 —— 只有猫还在说话。
## 逐帧手写补间（和本文件其它地方一致，不用 Tween）；fast 模式一帧到底。
func _op_dissolve(gen: int) -> void:
	_solo = true
	Sfx.play(&"bang", 2.0, 0.6)                 ## 世界跟着这一枪塌掉：同一条爆炸降到 60% 音高 = 闷塌
	_flash(Color(1, 0.25, 0.15), 0.55)          ## 那一枪的红：最上层盖一下，0.2s 内退掉
	var red := Color(0.62, 0.09, 0.05)
	var black := Color(0.02, 0.016, 0.012)
	var dur := 0.7
	var t := 0.0
	while gen == _gen and is_inside_tree():
		var k := 1.0 if fast else clampf(t / dur, 0.0, 1.0)
		if machine != null:
			machine.modulate.a = 1.0 - k
		if void_bg != null:
			void_bg.modulate.a = k
			void_bg.color = red.lerp(black, k * k)      ## 先血色，后塌成黑
		if fast or k >= 1.0:
			break
		await get_tree().process_frame
		t += get_process_delta_time()
	if machine != null:
		machine.modulate.a = 0.0
	if void_bg != null:
		void_bg.modulate.a = 1.0
		void_bg.color = black
	await _hold(0.45)
	if gen != _gen:
		return


func _op_end(gen: int) -> void:
	if _leaving:
		return
	_leaving = true
	_gen += 1                 ## 让还在跑的协程闭嘴
	_done = true
	# 收尾：抖屏 / 位移归零，别把"正在抖"的样子带进下一个场景
	_shake = 0.0
	if machine != null and _shaking:
		_shaking = false
		machine.position = _shake_base
	_clear_choices()
	if persist_progress:
		Settings.mark_tutorial_seen()
	finished.emit()
	if _solo:
		# 黑底上最后一句自己退场：退完是纯黑，3D 从那片黑里淡入（黑接黑，不闪白）。
		await _fade_solo_out()
	else:
		# 老收尾（没走 dissolve 的兜底路径）：闪屏归零，留 0.4s 再切。
		_flash_a = 0.0
		if flash != null:
			flash.color = Color(_flash_color.r, _flash_color.g, _flash_color.b, 0.0)
		await _hold(0.4)
	_goto_game()


## 黑底上最后一句自己退场（0.6s）—— 结尾停在纯黑，交给 3D 的"睁眼"。
func _fade_solo_out() -> void:
	var dur := 0.0 if fast else 0.6
	var t := 0.0
	while t < dur and is_inside_tree():
		await get_tree().process_frame
		t += get_process_delta_time()
		if solo_text != null:
			solo_text.modulate.a = clampf(1.0 - t / dur, 0.0, 1.0)
	if solo_text != null:
		solo_text.modulate.a = 0.0
	await _hold(0.25)


# ---------------------------------------------------------------- 开这一枪

func _suit_at(i: int) -> int:
	return int(_chamber[i]) if i >= 0 and i < _chamber.size() else FRESH


## 谁开、打谁、这一条是什么 → 掉血 + 换手 + 把枪膛那一颗点成真色。
## 规则只有四条（和 scripts/rules.gd 一致）：
##   自己 + 新鲜 → 不掉血，**还是你**；其余三种全部换人
##   实弹打中谁，谁掉 1 点（Rules.DAMAGE）
func _resolve_shot(who: int, target: int, suit: int, gen: int) -> void:
	var victim := who if target == T_SELF else 1 - who
	_set_seat(who)
	_mark_current()
	await _hold(0.3)
	if gen != _gen:
		return
	if suit == EXPIRED:
		_hp[victim] = maxi(0, int(_hp[victim]) - Rules.DAMAGE)
		Sfx.play(&"bang", 2.0)        ## 实弹：和 3D 那边 fire_sound(true) 是同一条
		_flash(Color(1, 0.25, 0.15), 0.8)
		_shake = 1.0
		if victim == PLAYER and int(_hp[victim]) <= 1:
			_blink_last_hp()      ## 只剩一条命：演给人看，别让"1"变成一个没人注意的数字
	else:
		Sfx.play(&"click", 4.0)       ## 空包：机件咔哒，不是「砰」（3D 同一条）
		_flash(Color(1, 0.95, 0.85), 0.22)
	_spend_dot(suit)
	_ci += 1
	if not (suit == FRESH and target == T_SELF):
		_turn = 1 - who
		Sfx.play(&"bell", 8.0)        ## 换人那一下敲铃（3D 是 +12；这里黑底无环境音，压低 4dB）
	_refresh_hp()
	_refresh_dots()
	_set_seat(_turn)
	await _hold(0.5)


# ---------------------------------------------------------------- 台词 / 按钮

## 一句台词。shake = 逐字形抖着打出来（RichTextLabel 的 [shake]，和打字机兼容）。
## 世界塌掉之后（_solo）自动改投 solo_text —— BEATS 里不用逐条写 solo。
func _say_line(text: String, small := "", shake := false) -> void:
	var body := text
	if not small.is_empty():
		if not body.is_empty():
			body += "\n"
		body += "[color=#8a744e]%s[/color]" % small
	if shake:
		body = "[shake rate=14.0 level=7.0]%s[/shake]" % body
	if _solo:
		## 黑底独白：居中（机箱里是左对齐，黑底上居中才像"飘在黑里的声音"）
		await _type("[center]%s[/center]" % body, solo_text)
	else:
		await _type(body)
	await _hold(line_hold)


func _clear_choices() -> void:
	if choices == null:
		return
	for c in choices.get_children():
		choices.remove_child(c)
		c.queue_free()


func _make_chip(text: String, size: Vector2) -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = &"Chip"
	b.custom_minimum_size = size
	b.focus_mode = Control.FOCUS_ALL
	choices.add_child(b)
	return b


func _make_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = &"Amber"
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.custom_minimum_size = Vector2(34, 40)
	l.modulate = Color(1, 1, 1, 0.2)
	choices.add_child(l)
	return l


## 掀牌那一下：白闪 +「咔」（assets/audio/fx/click.wav —— 和 3D 开空包同一条）。
## （以前的注释写着"assets 里一个 wav 都没有"，那是真的，现在有 12 条了。）
func _play_click() -> void:
	_flash(Color(1, 1, 1), 0.12)
	Sfx.play(&"click", 4.0)


func _flash(c: Color, a: float) -> void:
	_flash_color = c
	_flash_a = a
	if flash != null:
		flash.color = Color(c.r, c.g, c.b, a)


# ---------------------------------------------------------------- 屏幕上的东西

func _show_round(i: int) -> void:
	if round_lab != null:
		round_lab.text = "第 %d 局" % i


func _set_seat(active: int) -> void:
	if seat_player != null:
		seat_player.theme_type_variation = &"SeatOn" if active == PLAYER else &"Seat"
	if seat_cat != null:
		seat_cat.theme_type_variation = &"SeatOn" if active == CAT else &"Seat"


func _build_hp() -> void:
	_hp_cells = {"p": [], "c": []}
	for pair in [["p", hp_player], ["c", hp_cat]]:
		var key := str(pair[0])
		var box := pair[1] as HBoxContainer
		if box == null:
			continue
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
		var cells: Array = []
		for i in 2:
			var cell := Panel.new()
			cell.theme_type_variation = &"Hp"
			cell.custom_minimum_size = Vector2(30, 12)
			box.add_child(cell)
			cells.append(cell)
		_hp_cells[key] = cells
	_refresh_hp()


func _refresh_hp() -> void:
	for pair in [["p", PLAYER], ["c", CAT]]:
		var side := int(pair[1])
		var cells: Array = _hp_cells.get(str(pair[0]), [])
		var hp: int = int(_hp[side])
		for i in cells.size():
			var v: StringName = &"Hp" if i < hp else &"HpOff"
			# 你只剩一条命：那一格是红的（闪烁期间红 / 琥珀交替，闪完就一直是红）
			if i < hp and side == PLAYER and _last_life and i == hp - 1:
				v = &"HpLast" if (_blink_left <= 0.0 or _blink_on) else &"Hp"
			(cells[i] as Panel).theme_type_variation = v


## 最后一条命：那一格变红并闪三下（0.7s）。计时在 _process 里走，这里只起个头。
func _blink_last_hp() -> void:
	_last_life = true
	_blink_left = 0.7
	_blink_t = 0.0
	_blink_on = true
	_refresh_hp()


func _build_dots(n: int) -> void:
	_dots.clear()
	if chambers == null:
		return
	for c in chambers.get_children():
		chambers.remove_child(c)
		c.queue_free()
	for i in n:
		var d := Panel.new()
		d.theme_type_variation = &"Dot"
		d.custom_minimum_size = Vector2(20, 20)
		chambers.add_child(d)
		_dots.append(d)


## 还没打的那几颗**一律保持未知暗色**；已经打掉的保持它被翻开时的颜色（看得见打过什么）。
##
## ⚠️ 这里**绝不许**给 `_ci` 上高亮：那就是"光先于选择被暴露" —— 玩家还没押哪一条，
## 第一颗就已经亮着一团冷白蓝，看着就像"这颗是新鲜的"（玩家报的 bug）。
## "正在打这一颗"只在开火那一瞬由 `_mark_current()` 标（暖色细边、不发光，见 theme）。
func _refresh_dots() -> void:
	if _dots.is_empty():
		return
	for i in _dots.size():
		if i < _ci:
			continue
		(_dots[i] as Panel).theme_type_variation = &"Dot"


## "正在打的就是这一颗"：只在 _resolve_shot 开火前那 0.3 秒标一下。
## 玩家做选择的那整段时间里，一颗未打的灯都不许亮（见 _refresh_dots 上面那段）。
func _mark_current() -> void:
	if _ci < _dots.size():
		(_dots[_ci] as Panel).theme_type_variation = &"DotCur"


## 把某一颗点翻成真色（押一条那次用）。
func _reveal_dot(i: int) -> void:
	if i < 0 or i >= _dots.size():
		return
	(_dots[i] as Panel).theme_type_variation = &"DotBlank" if _suit_at(i) == FRESH else &"DotLive"


## 打出去的那一颗：亮出真色（之后就留在这个颜色上）。
func _spend_dot(suit: int) -> void:
	if _ci < _dots.size():
		(_dots[_ci] as Panel).theme_type_variation = &"DotBlank" if suit == FRESH else &"DotLive"


# ---------------------------------------------------------------- 收尾 / 跳过 / 自检

## 整段跳过，直接进屋。**Esc 已经不再触发这里**（见 _advance 上面那段），
## 只留给自检 / 截图工具用。
func skip() -> void:
	if _leaving:
		return
	_leaving = true
	_gen += 1
	_clear_choices()
	skipped.emit()
	_goto_game()


func _goto_game() -> void:
	if not go_to_game:
		return
	if _solo:
		## 这头停在纯黑：让 3D 从黑里淡入（GameSession 一个一次性标记，见 house_game._await_entry）
		GameSession.from_tutorial = true
	var scene: PackedScene = game_scene
	if scene == null:
		scene = load(FALLBACK_SCENE) as PackedScene
	if scene == null:
		push_error("[tutorial] 找不到目标场景：" + FALLBACK_SCENE)
		return
	get_tree().change_scene_to_packed(scene)


# ---- 自检 / 截图用（不参与演出）----

## BEATS 里实际用到的 op（去重，顺序按首次出现）。
func beat_ops() -> Array:
	var out: Array = []
	for beat in BEATS:
		var op := str(beat.get("op", ""))
		if not out.has(op):
			out.append(op)
	return out


func beats_size() -> int:
	return BEATS.size()


func hp_now() -> Array:
	return _hp.duplicate()


func turn_now() -> int:
	return _turn


func serial_now() -> int:
	return _serial


func chamber_now() -> Array:
	return _chamber.duplicate()


func is_done() -> bool:
	return _done


func is_picking() -> bool:
	return _picking


## 世界已经塌掉了（之后的台词都打在黑底上）。
func is_solo() -> bool:
	return _solo


## 玩家只剩一条命的那一下演过没有（HpLast 闪红）。
func last_life_flashed() -> bool:
	return _last_life


## 自检用：现在有几颗"**还没打、却亮着**"的灯。应该永远是 0 ——
## 亮着就等于把顺序提前告诉了玩家（"光先于选择被暴露"）。
## 已经打出去的那几颗亮着是对的（"看得见打过什么"），所以不算在内。
func lit_dots() -> int:
	var n := 0
	for i in _dots.size():
		if i < _ci:
			continue
		if _dots[i] != null and (_dots[i] as Panel).theme_type_variation != &"Dot":
			n += 1
	return n


## 当前那一组按钮有几个（测试用来判断"现在在等玩家点什么"）。
func choice_count() -> int:
	return choices.get_child_count() if choices != null else 0


## 测试用：替玩家按下当前按钮组的第 idx 个。
func click_choice(idx := 0) -> bool:
	if choices == null or idx < 0 or idx >= choices.get_child_count():
		return false
	var c := choices.get_child(idx)
	if not (c is BaseButton):
		return false
	(c as BaseButton).pressed.emit()
	return true


## 截图 / 调试用：把当前屏上的一切读出来。
func debug_state() -> Dictionary:
	return {
		"serial": _serial,
		"hp": _hp.duplicate(),
		"turn": _turn,
		"chamber": _chamber.duplicate(),
		"index": _ci,
		"round": round_lab.text if round_lab != null else "",
		"say": say_text.get_parsed_text() if say_text != null else "",
		"solo": solo_text.get_parsed_text() if solo_text != null else "",
		"void": void_bg.modulate.a if void_bg != null else 0.0,       ## 黑底不透明度（1 = 世界没了）
		"world": machine.modulate.a if machine != null else 1.0,      ## 机箱不透明度（0 = 塌干净了）
		"last_life": _last_life,
	}
