extends Control
## 开场教程「猫用轮盘仪」（2D 演出）。进屋前只讲一件事：**回合是怎么换手的**。
##
## 形式照 HASH_TURN2 那台机箱（铭牌 / 席位 / 枪膛圆点 / 打字台词 / 闪屏抖屏），
## 内容按本项目的规则重写（scripts/rules.gd）：
##   空包打自己 = 还是你 ｜ 实弹打谁谁掉分并换人 ｜ 打对面不管真假都换人
##
## 结构：BEATS 表 + 一个很小的解释器（op 白名单见 OP 常量）。
## 想改文案/加拍：只动 BEATS；想改节奏：动 @export 参数。
## 收尾是**被做局**：猫说「这条是空的」，玩家自己扣扳机 → 实弹 → 黑场 → 切 HOUSE3D。
##
## 本文件不认识 Battle / MatchFlow / 道具 —— 就这一桌两发子弹，自己算。

const Settings = preload("res://scripts/settings.gd")
const GameSession = preload("res://scripts/game_session.gd")

signal finished          ## 演完了（正常收尾，已准备进屋）
signal skipped           ## 被玩家跳过（Esc）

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
@export var ammo_lab: Label
@export var say_text: RichTextLabel
@export var hint: Label
@export var choices: HBoxContainer
@export var chambers: HBoxContainer
@export var seat_player: PanelContainer
@export var seat_cat: PanelContainer
@export var hp_player: HBoxContainer
@export var hp_cat: HBoxContainer
@export var flash: ColorRect

# ---------------------------------------------------------------- 演出参数
@export_group("演出参数")
## 一秒钟打几个字（0 = 整句直接出现）。
@export var type_speed := 45.0
## 一句说完停多久再进下一拍。
@export var line_hold := 0.35
## headless / 截图：所有等待只等一帧（测试与出图用）。
@export var fast := false
## 点空白 = 打字立刻完成 / 立刻进入下一拍。关掉就只认 Esc。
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
	"ammo_lab": "Center/Machine/Body/Screen/ScreenBox/Ammo",
	"say_text": "Center/Machine/Body/Say/SayText",
	"hint": "Center/Machine/Body/Hint",
	"choices": "Center/Machine/Body/Choices",
	"chambers": "Center/Machine/Body/Screen/ScreenBox/Chambers",
	"seat_player": "Center/Machine/Body/Screen/ScreenBox/Seats/PSeat",
	"seat_cat": "Center/Machine/Body/Screen/ScreenBox/Seats/CSeat",
	"hp_player": "Center/Machine/Body/Screen/ScreenBox/Seats/PSeat/PBox/PBar",
	"hp_cat": "Center/Machine/Body/Screen/ScreenBox/Seats/CSeat/CBox/CBar",
	"flash": "Flash",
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

## op 白名单：BEATS 里出现别的字就是写错了（测试会抓）。
const OP := ["say", "roll", "load", "peek", "fire", "aim", "round", "end"]

## 演出脚本。改这里就是改教程；每一拍能用的 op 见 OP。
##   text = 正文；small = 背面那行小灰字
##   load.suit = 这一桌的弹药顺序（0 新鲜 / 1 过期），从前往后打
##   fire.who / fire.target / fire.suit = 猫演示的那一枪
##   aim.only = "self"（只亮自己的环）/ "both"（两个环都亮）；aim.gun = 先点枪再点环
const BEATS := [
	{"op": "say", "text": "坐下。规矩我只说一遍。"},
	{"op": "roll"},
	{"op": "say", "text": "两条薄荷。一条新鲜，一条过期。",
		"small": "数量公开，顺序不告诉你。"},
	{"op": "load", "suit": [FRESH, EXPIRED], "lab": "本桌 2 发"},
	{"op": "say", "text": "押一条。押中了，这条归你。"},
	{"op": "peek"},
	{"op": "say", "text": "看好。空的留给自己，实弹推给对方。"},
	{"op": "fire", "who": CAT, "target": CAT, "suit": FRESH},
	{"op": "say", "text": "咔哒。空的 —— 还是我。",
		"small": "空包打自己 = 白赚一回。"},
	{"op": "fire", "who": CAT, "target": CAT, "suit": EXPIRED},
	{"op": "say", "text": "实弹打自己，掉一分，换人。",
		"small": "打你，也一样。"},
	{"op": "say", "text": "该你了。"},
	{"op": "load", "suit": [FRESH, EXPIRED], "lab": "本桌 2 发"},
	{"op": "aim", "only": "self"},
	{"op": "say", "text": "对。空的就往自己身上打。"},
	{"op": "say", "text": "剩下这条是实弹。打谁都是打。"},
	{"op": "aim", "only": "both"},
	{"op": "say", "text": "打对面，不管空不空，回合都归我。"},
	{"op": "round", "index": 2, "hp": 2},
	{"op": "say", "text": "够了。新的一局 —— 血也是新的。"},
	{"op": "load", "suit": [EXPIRED, FRESH], "lab": "本桌 2 发"},
	{"op": "say", "text": "最后一条，我告诉你：这条是空的。"},
	{"op": "aim", "only": "self", "gun": true},
	{"op": "say", "text": "我什么时候说过实话。",
		"small": "这一发，算你的入会费。"},
	{"op": "say", "text": "进去。桌上那张纸，签了才算数。"},
	{"op": "end"},
]


func _ready() -> void:
	set_process(true)
	_resolve_refs()
	Settings.ensure_loaded()
	_build_hp()
	_show_round(1)
	_say_text("")
	if hint != null:
		hint.text = "点击任意处继续 · Esc 跳过"
	_play()


func _resolve_refs() -> void:
	for key in FALLBACK_PATHS:
		if get(key) == null:
			set(key, get_node_or_null(FALLBACK_PATHS[key]))


# ---------------------------------------------------------------- 时间与推进

func _process(delta: float) -> void:
	# 打字机：自己走，不依赖 Tween，这样"点击立刻打完"永远能打断。
	if _typing:
		_type_pos += delta * maxf(type_speed, 0.0)
		if say_text != null:
			say_text.visible_characters = int(_type_pos)
		if _type_pos >= _type_target:
			_finish_typing()
	if _holding:
		_hold_left -= delta
		if _hold_left <= 0.0:
			_holding = false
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


## Esc = 整段跳过（直接进屋）。
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo or key.keycode != KEY_ESCAPE:
		return
	skip()
	get_viewport().set_input_as_handled()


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


func _type(bb: String) -> void:
	_say_text(bb)
	if say_text == null:
		return
	if fast or type_speed <= 0.0:
		say_text.visible_characters = -1
		return
	_type_target = float(say_text.get_parsed_text().length())
	_type_pos = 0.0
	say_text.visible_characters = 0
	_typing = true
	# 等它打完（_process 里推进；点击会提前 finish）
	var gen := _gen
	while _typing and gen == _gen and is_inside_tree():
		await get_tree().process_frame


func _finish_typing() -> void:
	_typing = false
	if say_text != null:
		say_text.visible_characters = -1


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
			"end": await _op_end(gen)


# ---------------------------------------------------------------- 各种 op

func _op_say(beat: Dictionary, gen: int) -> void:
	await _say_line(str(beat.get("text", "")), str(beat.get("small", "")))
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
	_serial = n
	GameSession.serial = n
	if serial_label != null:
		serial_label.text = "#%d" % n
	_clear_choices()
	await _say_line("#%d。校验通过。" % n)


func _op_load(beat: Dictionary, gen: int) -> void:
	var list: Array = beat.get("suit", [])
	_chamber = list.duplicate()
	_ci = 0
	if ammo_lab != null:
		ammo_lab.text = str(beat.get("lab", ""))
	_build_dots(_chamber.size())
	_refresh_dots()
	await _hold(0.3)
	if gen != _gen:
		return


## 押一条：你点一条，猫点另一条，一起掀开（顺序是藏着的，这就是本项目的规则）。
func _op_peek(gen: int) -> void:
	_clear_choices()
	var a := _make_chip("①", Vector2(112, 64))
	var b := _make_chip("②", Vector2(112, 64))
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
		var gun := _make_chip("扣下扳机", Vector2(200, 58))
		gun.pressed.connect(_pick_value.bind(1))
		await _wait_pick(gen)
		if gen != _gen:
			return
	_clear_choices()
	var self_btn := _make_chip("打自己", Vector2(150, 62))
	self_btn.pressed.connect(_pick_value.bind(T_SELF))
	if only == "both":
		var foe_btn := _make_chip("打对面", Vector2(150, 62))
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
	if ammo_lab != null:
		ammo_lab.text = "—"
	_show_round(idx)
	_refresh_hp()
	_set_seat(PLAYER)
	await _hold(0.45)
	if gen != _gen:
		return


func _op_end(gen: int) -> void:
	if _leaving:
		return
	_leaving = true
	_gen += 1                 ## 让还在跑的协程闭嘴
	_done = true
	# 收尾：抖屏 / 闪屏 / 位移都归零，别把"正在抖"的样子带进下一个场景
	_shake = 0.0
	_flash_a = 0.0
	if machine != null and _shaking:
		_shaking = false
		machine.position = _shake_base
	if flash != null:
		flash.color = Color(_flash_color.r, _flash_color.g, _flash_color.b, 0.0)
	_clear_choices()
	if persist_progress:
		Settings.mark_tutorial_seen()
	finished.emit()
	await _hold(0.4)
	_goto_game()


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
		_flash(Color(1, 0.25, 0.15), 0.8)
		_shake = 1.0
	else:
		_flash(Color(1, 0.95, 0.85), 0.22)
	_spend_dot(suit)
	_ci += 1
	if not (suit == FRESH and target == T_SELF):
		_turn = 1 - who
	_refresh_hp()
	_refresh_dots()
	_set_seat(_turn)
	await _hold(0.5)


# ---------------------------------------------------------------- 台词 / 按钮

func _say_line(text: String, small := "") -> void:
	var body := text
	if not small.is_empty():
		if not body.is_empty():
			body += "\n"
		body += "[color=#8a744e]%s[/color]" % small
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


## 没有音频素材（assets 里一个 wav 都没有）：先用一个小白闪当"咔"的手感。
func _play_click() -> void:
	_flash(Color(1, 1, 1), 0.12)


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
		var cells: Array = _hp_cells.get(str(pair[0]), [])
		var hp: int = int(_hp[int(pair[1])])
		for i in cells.size():
			(cells[i] as Panel).theme_type_variation = &"Hp" if i < hp else &"HpOff"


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


## 只改"当前 / 还没打"的那几颗；已经打掉的保持它被翻开时的颜色（看得见打过什么）。
func _refresh_dots() -> void:
	if _dots.is_empty():
		return
	for i in _dots.size():
		if i < _ci:
			continue
		(_dots[i] as Panel).theme_type_variation = &"DotCur" if i == _ci else &"Dot"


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

## Esc：整段跳过，直接进屋。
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
	}



