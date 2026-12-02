class_name BattleUI
extends Control
## 2D 界面（极简版）：顶栏（局号 / 行动 pill / 说明）+ 对峙区（两只猫 / 血格 / 圆点枪膛 /
## 一行大字结果 + 一行演出）+ 行动区（我的牌 / 两颗带伤害数字的按钮 / 它的牌）。
## 日志与使用说明默认收起，L / H 按需打开。只做渲染与输入转发，不含任何规则判断。

signal shoot_requested(target: int)
signal item_requested(id: String)
signal overlay_pressed

const LOG_MAX := 9
const CELL := Vector2(22, 22)
const DOT := Vector2(22, 22)
const SLOT := Vector2(76, 42)

# 演出节拍（秒）。headless / --autoplay 下 anim = false，全部瞬时完成，只等一帧。
const CHIP_POP := 0.045      ## 分堆时逐颗弹出的间隔
const CHIP_HOLD := 3.0       ## 亮完停住，让人看清配比（可点一下跳过）
const CHIP_FADE := 0.14      ## 洗牌：两堆淡出
const DOT_DROP := 0.04       ## 枪膛圆点逐颗落位
const REVEAL_T := 0.28       ## 揭晓：当前这一条亮出来
const REVEAL_HOLD := 3.0     ## 揭晓亮完停住，让人看清真假（可点一下跳过）
const REVEAL_FADE := 0.12    ## 揭晓收回时淡出（以前是硬切）
const EJECT_T := 0.45        ## 大红叉：把这一条弹出去
const PULSE_T := 0.34        ## 私知点亮
const INTENT_T := 0.30       ## ① 瞄准：准星「咔」地锁到目标身上（之后一直留着，命中才收）
const FLY_T := 0.22          ## ③ 子弹从开枪方飞到目标
const HIT_T := 0.18          ## ④ 命中：白环炸开 + 目标抖一下
const DMG_T := 0.45          ## ⑤ 掉血：那一格闪白缩没 + 飘字
const CAT_DIM := 0.78        ## 非开枪方压暗到什么程度（轻压，别让人以为它出局了）
const RETICLE_R := 66.0      ## 准星半径＝猫身半径，环正好贴住猫脸
const RETICLE_LIFT := 14.0   ## 准星中心比猫身中心高一点（对准脸，别让下刻度戳到名字）
const RETICLE_TICK := 18.0   ## 准星四根刻度的长度
const RETICLE_GAP := 30.0    ## 刻度起始位置在环外多远（内收动画的起点）

# 用牌标识（贴在猫身上的小记号：纸巾 / 手套 / 口香糖 / 黄油）
const MARK_IN := 0.14        ## 标识出现（滑入 / 升起 / 拍下）
const MARK_HOLD := 0.18      ## 停在位，让人看清
const MARK_OUT := 0.14       ## 一次性标识收走（手套）
const MARK_SHAKE_T := 0.30   ## 口香糖：整只猫歪着头抖一下
const BUTTER_FLY := 0.17     ## 黄油：抛物线的一程（升 / 落各一程）


var cat_player: CatView
var cat_ai: CatView

var _round_label: Label
var _pill_panel: Panel
var _pill_label: Label
var _ammo_label: Label
var _notice_label: Label
var _tell_label: Label

var _dot_row: HBoxContainer
var _dots: Array = []
var _dot_count := -1

var _hp_rows: Array = []
var _hp_cells: Array = [[], []]
var _hp_max_shown := -1

var _item_buttons: Array = [[], []]
var _slot_ids: Array = [[], []]
var _shoot_enemy: Button
var _shoot_self: Button

var _help_button: Button
var _help_panel: Panel
var _help_label: Label

var _log_button: Button
var _log_panel: Panel
var _log_label: Label

var _overlay: Panel
var _overlay_title: Label
var _overlay_body: Label
var _overlay_button: Button

var _log_lines: Array = []

var anim := true                 ## false = 演出瞬时完成（headless / autoplay / 截图）
var hold_sec := -1.0             ## <0 = 用常量默认值；>=0 = 覆盖两处停留（--holdsec / 截图工具）
var _busy_override := false      ## 演出期间锁住输入，pill 淡化（有环节名时换成环节名）
var _busy_text := ""
var _reticle: Control = null     ## 本回合的准星：瞄准时锁上目标，命中那一拍收走
var _chips: Array = []           ## 装填时两堆薄荷的临时节点
var _marks: Array = [[], []]     ## 身上的用牌标识（side → 常驻节点），开枪那一刻清账
var _holding := false            ## 正停在「让人看清」的那一拍上
var _skip := false               ## 这一拍被玩家按掉了

func _ready() -> void:
	size = Vector2(1280, 720)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()

func _build() -> void:
	_round_label = _make_label(Vector2(24, 4), Vector2(320, 30), 18, HORIZONTAL_ALIGNMENT_LEFT)
	_round_label.text = "第 1 / 3 局"

	_pill_panel = Panel.new()
	_pill_panel.position = Vector2(560, 4)
	_pill_panel.size = Vector2(160, 30)
	_pill_panel.add_theme_stylebox_override("panel", _flat(Color(0.14, 0.15, 0.18), Color(0.92, 0.72, 0.30), 2))
	add_child(_pill_panel)
	_pill_label = _make_label(Vector2.ZERO, Vector2(160, 30), 15, HORIZONTAL_ALIGNMENT_CENTER, _pill_panel)
	_pill_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_pill_label.text = "你的回合"

	cat_player = CatView.new()
	cat_player.position = Vector2(70, 84)
	cat_player.setup("你", Color(0.96, 0.64, 0.30), Color(0.50, 0.26, 0.08))
	add_child(cat_player)

	cat_ai = CatView.new()
	cat_ai.position = Vector2(970, 84)
	cat_ai.setup("对面那只", Color(0.55, 0.57, 0.62), Color(0.20, 0.21, 0.26))
	add_child(cat_ai)

	_build_hp_rows()
	_build_dots()
	_build_items()
	_build_shoot_buttons()
	_build_help()
	_build_log()
	_build_overlay()
func _build_hp_rows() -> void:
	var row_player := HBoxContainer.new()
	row_player.position = Vector2(78, 300)
	row_player.size = Vector2(220, 26)
	row_player.add_theme_constant_override("separation", 5)
	add_child(row_player)
	_hp_rows.append(row_player)

	var row_ai := HBoxContainer.new()
	row_ai.position = Vector2(982, 300)
	row_ai.size = Vector2(220, 26)
	row_ai.alignment = BoxContainer.ALIGNMENT_END
	row_ai.add_theme_constant_override("separation", 5)
	add_child(row_ai)
	_hp_rows.append(row_ai)

func _build_dots() -> void:
	_dot_row = HBoxContainer.new()
	_dot_row.position = Vector2(400, 128)
	_dot_row.size = Vector2(480, 26)
	_dot_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_dot_row.add_theme_constant_override("separation", 10)
	add_child(_dot_row)

	_ammo_label = _make_label(Vector2(400, 158), Vector2(480, 24), 16, HORIZONTAL_ALIGNMENT_CENTER)
	_ammo_label.add_theme_color_override("font_color", Color(0.72, 0.72, 0.78))
	_ammo_label.text = "剩 0"

	_notice_label = _make_label(Vector2(340, 232), Vector2(600, 88), 24, HORIZONTAL_ALIGNMENT_CENTER)
	_notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	_tell_label = _make_label(Vector2(340, 330), Vector2(600, 34), 15, HORIZONTAL_ALIGNMENT_CENTER)
	_tell_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tell_label.add_theme_color_override("font_color", Color(0.74, 0.70, 0.62))
func _build_items() -> void:
	_slot_ids = [[], []]
	for side in 2:
		for i in Rules.ITEM_CAP:
			var col := i % 4
			var row := i / 4
			var x: int = 24 + col * 84 if side == Rules.PLAYER else 928 + col * 84
			var button := Button.new()
			button.position = Vector2(x, 450 + row * 50)
			button.size = SLOT
			button.add_theme_font_size_override("font_size", 13)
			button.clip_text = true
			button.visible = false
			if side == Rules.PLAYER:
				button.pressed.connect(_on_item_pressed.bind(i))
			else:
				button.disabled = true
				button.add_theme_color_override("font_disabled_color", Color(0.62, 0.64, 0.70))
			add_child(button)
			_item_buttons[side].append(button)
			_slot_ids[side].append("")

func _build_shoot_buttons() -> void:
	_shoot_self = Button.new()
	_shoot_self.text = "对自己 1"
	_shoot_self.position = Vector2(476, 450)
	_shoot_self.size = Vector2(156, 56)
	_shoot_self.add_theme_font_size_override("font_size", 20)
	_shoot_self.tooltip_text = "空格：过期会扣自己的血"
	_shoot_self.pressed.connect(func() -> void: shoot_requested.emit(Rules.Target.SELF))
	add_child(_shoot_self)

	_shoot_enemy = Button.new()
	_shoot_enemy.text = "对敌人 1"
	_shoot_enemy.position = Vector2(648, 450)
	_shoot_enemy.size = Vector2(156, 56)
	_shoot_enemy.add_theme_font_size_override("font_size", 20)
	_shoot_enemy.tooltip_text = "回车：过期就打掉对方 1 点（纸巾加成后 2 点）"
	_shoot_enemy.pressed.connect(func() -> void: shoot_requested.emit(Rules.Target.ENEMY))
	add_child(_shoot_enemy)
func _build_help() -> void:
	_help_button = Button.new()
	_help_button.text = "说明 · H"
	_help_button.position = Vector2(1096, 2)
	_help_button.size = Vector2(160, 32)
	_help_button.add_theme_font_size_override("font_size", 15)
	_help_button.pressed.connect(toggle_help)
	add_child(_help_button)

	_help_panel = Panel.new()
	_help_panel.position = Vector2(180, 100)
	_help_panel.size = Vector2(920, 470)
	_help_panel.add_theme_stylebox_override("panel", _flat(Color(0.07, 0.08, 0.10, 0.98), Color(0.92, 0.72, 0.30), 2))
	_help_panel.visible = false
	add_child(_help_panel)

	var title := _make_label(Vector2(0, 20), Vector2(920, 36), 24, HORIZONTAL_ALIGNMENT_CENTER, _help_panel)
	title.text = "使用说明"
	_help_label = _make_label(Vector2(44, 72), Vector2(832, 300), 16, HORIZONTAL_ALIGNMENT_LEFT, _help_panel)
	_help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_help_label.text = "\n".join(PackedStringArray(Rules.HELP_LINES))

	var close := Button.new()
	close.text = "知道了 · H"
	close.position = Vector2(380, 398)
	close.size = Vector2(160, 44)
	close.add_theme_font_size_override("font_size", 17)
	close.pressed.connect(toggle_help)
	_help_panel.add_child(close)

func _build_log() -> void:
	_log_button = Button.new()
	_log_button.text = "日志 · L"
	_log_button.position = Vector2(24, 620)
	_log_button.size = Vector2(150, 32)
	_log_button.add_theme_font_size_override("font_size", 15)
	_log_button.pressed.connect(toggle_log)
	add_child(_log_button)

	_log_panel = Panel.new()
	_log_panel.position = Vector2(330, 120)
	_log_panel.size = Vector2(620, 280)
	_log_panel.add_theme_stylebox_override("panel", _flat(Color(0.06, 0.07, 0.09, 0.99), Color(0.45, 0.47, 0.55), 2))
	_log_panel.visible = false
	add_child(_log_panel)

	var title := _make_label(Vector2(0, 12), Vector2(620, 28), 20, HORIZONTAL_ALIGNMENT_CENTER, _log_panel)
	title.text = "日志"
	_log_label = _make_label(Vector2(30, 46), Vector2(560, 176), 13, HORIZONTAL_ALIGNMENT_LEFT, _log_panel)
	_log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_log_label.add_theme_color_override("font_color", Color(0.66, 0.68, 0.74))

	var close := Button.new()
	close.text = "收起 · L"
	close.position = Vector2(230, 230)
	close.size = Vector2(160, 38)
	close.add_theme_font_size_override("font_size", 16)
	close.pressed.connect(toggle_log)
	_log_panel.add_child(close)
func _build_overlay() -> void:
	_overlay = Panel.new()
	_overlay.position = Vector2(330, 170)
	_overlay.size = Vector2(620, 340)
	_overlay.add_theme_stylebox_override("panel", _flat(Color(0.10, 0.10, 0.13, 0.97), Color(0.92, 0.72, 0.30), 2))
	_overlay.visible = false
	add_child(_overlay)

	_overlay_title = _make_label(Vector2(0, 44), Vector2(620, 50), 28, HORIZONTAL_ALIGNMENT_CENTER, _overlay)
	_overlay_body = _make_label(Vector2(40, 116), Vector2(540, 130), 18, HORIZONTAL_ALIGNMENT_CENTER, _overlay)
	_overlay_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_overlay_button = Button.new()
	_overlay_button.position = Vector2(210, 258)
	_overlay_button.size = Vector2(200, 54)
	_overlay_button.text = "下一局"
	_overlay_button.add_theme_font_size_override("font_size", 18)
	_overlay_button.pressed.connect(func() -> void: overlay_pressed.emit())
	_overlay.add_child(_overlay_button)

# ---------------------------------------------------------------- 渲染

func render(battle: Battle, score: Array, round_index: int, rounds := Rules.ROUNDS) -> void:
	if battle == null:
		return
	_ensure_hp_cells(battle.hp_max)
	if rounds > 0:
		_round_label.text = "第 %d / %d 局　%d : %d" % [round_index, rounds, int(score[0]), int(score[1])]
	else:
		_round_label.text = "第 %d 轮　%d : %d" % [round_index, int(score[0]), int(score[1])]
	_render_pill(battle)
	var info := battle.stage_info()
	_ammo_label.text = "剩 %d" % int(info.total)      # 配比交给圆点去数，别再写一行说明书
	_render_hp(battle)
	_render_dots(battle)
	_render_items(battle)
	var player_turn: bool = battle.state == Rules.State.ACTION_SELECT and battle.current == Rules.PLAYER and not _busy_override
	_shoot_self.disabled = not player_turn
	_shoot_enemy.disabled = not player_turn
	var dmg: int = Rules.DAMAGE + (Rules.TISSUE_BONUS if bool(battle.sawed[Rules.PLAYER]) else 0)
	_shoot_self.text = "对自己 %d" % dmg
	_shoot_enemy.text = "对敌人 %d" % dmg

func _render_pill(battle: Battle) -> void:
	if _busy_override and _busy_text != "":
		_set_pill(_busy_text, Color(0.62, 0.64, 0.70))
		return
	if battle.state == Rules.State.ROUND_OVER:
		_set_pill("本局结束", Color(0.86, 0.32, 0.30))
	elif battle.state == Rules.State.ACTION_SELECT and battle.current == Rules.PLAYER:
		_set_pill("你的回合", Color(0.92, 0.72, 0.30))
	else:
		_set_pill("对方回合", Color(0.52, 0.60, 0.78))

func _set_pill(text: String, color: Color) -> void:
	_pill_label.text = text
	_pill_label.add_theme_color_override("font_color", color)
	_pill_panel.add_theme_stylebox_override("panel", _flat(Color(0.14, 0.15, 0.18), color, 2))
func _ensure_hp_cells(hp_max: int) -> void:
	if hp_max == _hp_max_shown:
		return
	_hp_max_shown = hp_max
	for side in 2:
		var row: HBoxContainer = _hp_rows[side]
		for child in row.get_children():
			row.remove_child(child)
			child.queue_free()
		var cells: Array = []
		for i in hp_max:
			var cell := Panel.new()
			cell.custom_minimum_size = CELL
			row.add_child(cell)
			cells.append(cell)
		_hp_cells[side] = cells

func _render_hp(battle: Battle) -> void:
	for side in 2:
		var hp := int(battle.hp[side])
		var cells: Array = _hp_cells[side]
		var accent := Color(0.86, 0.32, 0.30) if side == Rules.PLAYER else Color(0.52, 0.60, 0.78)
		for i in cells.size():
			var cell: Panel = cells[i]
			var alive := i < hp
			var bg := accent if alive else Color(0.15, 0.15, 0.18)
			var border := accent.lightened(0.25) if alive else Color(0.30, 0.30, 0.34)
			cell.add_theme_stylebox_override("panel", _flat(bg, border, 2))

## 玩家对这一条「确实知道」的真假；-1 = 不知道。
## 手套 / 火腿肠只对**当前这一条**有效，耳机只对**具体下标**有效 ——
## 别把 knows_current 当成整排的钥匙（那会变成全局透视）。
func _known_suit(battle: Battle, idx: int) -> int:
	if idx == battle.chamber_index and bool(battle.knows_current[Rules.PLAYER]):
		return int(battle.known_suit[Rules.PLAYER])
	if battle.known_pos[Rules.PLAYER].has(idx):
		return int(battle.known_pos[Rules.PLAYER][idx])
	return -1

func _render_dots(battle: Battle) -> void:
	if _dot_count != battle.chamber.size():
		_rebuild_dots(battle.chamber.size())
	for i in _dot_count:
		var panel: Panel = _dots[i]
		var is_current := i == battle.chamber_index
		var fired := i < battle.chamber_index
		var known := _known_suit(battle, i)
		var knows := known >= 0
		var expired := (known if knows else int(battle.chamber[i])) == Rules.Suit.EXPIRED
		## 未揭示保持暗底：手套只点亮「该亮的那一条」，不要整排亮起来（那会像持续视野）
		var bg := Color(0.16, 0.16, 0.19)
		var border := Color(0.36, 0.36, 0.42)
		if fired or knows:
			if expired:
				bg = Color(0.62, 0.19, 0.19)
				border = Color(0.82, 0.30, 0.30)
			else:
				bg = Color(0.15, 0.23, 0.33)
				border = Color(0.50, 0.68, 0.92)
		if is_current:
			border = Color(0.95, 0.78, 0.35)
		if fired:
			bg = bg.darkened(0.45)
			border = border.darkened(0.40)
		var sb := _flat(bg, border, 3 if is_current else 2)
		sb.set_corner_radius_all(11)
		if knows and not fired:
			## 已知：同一格加一层同色外发光（纯样式，不动 tween / pulse / reveal）。
			## 暗底上「被填色 + 发光」一眼可辨，其它格子仍是暗的。
			sb.shadow_color = Color(0.98, 0.34, 0.34, 0.42) if expired else Color(0.46, 0.74, 1.0, 0.42)
			sb.shadow_size = 5
		panel.add_theme_stylebox_override("panel", sb)
	if not anim:      # 无动画时兜底：别让圆点停在半透明 / 放大态
		for dot in _dots:
			(dot as Panel).modulate.a = 1.0
			(dot as Panel).scale = Vector2.ONE

func _rebuild_dots(count: int) -> void:
	for child in _dot_row.get_children():
		_dot_row.remove_child(child)
		child.queue_free()
	_dots = []
	_dot_count = count
	for i in count:
		var panel := Panel.new()
		panel.custom_minimum_size = DOT
		panel.tooltip_text = "第 %d 条" % (i + 1)
		_dot_row.add_child(panel)
		panel.pivot_offset = DOT * 0.5
		panel.modulate.a = 1.0
		panel.scale = Vector2.ONE
		_dots.append(panel)

func _render_items(battle: Battle) -> void:
	for side in 2:
		var entries := battle.available_items(side)
		var buttons: Array = _item_buttons[side]
		for i in buttons.size():
			var button: Button = buttons[i]
			if i < entries.size():
				var id := str(entries[i].id)
				var count := int(entries[i].count)
				button.text = Rules.item_name(id) if count <= 1 else "%s×%d" % [Rules.item_name(id), count]
				button.visible = true
				button.disabled = true
				if side == Rules.PLAYER:
					var usable := battle.item_usable(Rules.PLAYER, id)
					button.disabled = not bool(usable.ok) or _busy_override
					button.tooltip_text = _item_tip(id, usable)
				else:
					button.tooltip_text = _item_tip(id, {"ok": true, "reason": ""})
				_slot_ids[side][i] = id
			else:
				button.text = ""
				button.visible = false
				button.disabled = true
				button.tooltip_text = ""
				_slot_ids[side][i] = ""

func _item_tip(id: String, usable: Dictionary) -> String:
	var head := "%s\n%s" % [Rules.item_name(id), Rules.item_desc(id)]
	if not bool(usable.get("ok", true)):
		return "%s\n（%s）" % [head, str(usable.get("reason", ""))]
	return "%s\n「%s」" % [head, Rules.item_flavor(id)]

# ---------------------------------------------------------------- 演出 / 播报

func show_tell(text: String, emotion: String) -> void:
	_tell_label.text = text
	cat_ai.set_emotion(emotion)

func show_notice(text: String) -> void:
	if text.strip_edges().is_empty():
		return
	_notice_label.text = text
	push_log(text)

func push_log(text: String) -> void:
	if text.strip_edges().is_empty():
		return
	_log_lines.append(text)
	while _log_lines.size() > LOG_MAX:
		_log_lines.pop_front()
	_log_label.text = "\n".join(PackedStringArray(_log_lines))

func set_player_emotion(emotion: String) -> void:
	cat_player.set_emotion(emotion)

func clear_tell() -> void:
	_tell_label.text = ""
	_notice_label.text = ""

func clear_log() -> void:
	_log_lines.clear()
	_log_label.text = ""
# ---------------------------------------------------------------- 遮罩 / 说明 / 日志

func show_overlay(title: String, body: String, button_text: String) -> void:
	_overlay_title.text = title
	_overlay_body.text = body
	_overlay_button.text = button_text
	_overlay.visible = true

func hide_overlay() -> void:
	_overlay.visible = false

func overlay_visible() -> bool:
	return _overlay.visible

func toggle_help() -> void:
	_help_panel.visible = not _help_panel.visible

func help_visible() -> bool:
	return _help_panel.visible

func toggle_log() -> void:
	_log_panel.visible = not _log_panel.visible

func log_visible() -> bool:
	return _log_panel.visible

# ---------------------------------------------------------------- 演出（只读数据，不改战局状态）

## 演出节拍单元：anim 关掉时只等一帧，保证协程语义又不拖慢 headless。
func _tick(seconds: float) -> void:
	if not anim or seconds <= 0.0:
		await get_tree().process_frame
		return
	await get_tree().create_timer(seconds).timeout

## 「停住让人看清」的那一拍：到点自动继续，中途按任意键 / 点屏幕立刻继续。
## hold_sec >= 0 时覆盖常量（--holdsec / 截图工具用 0 直接跳过）。
func _hold(seconds: float) -> void:
	if not anim:
		await get_tree().process_frame
		return
	var wait := hold_sec if hold_sec >= 0.0 else seconds
	if wait <= 0.0:
		await get_tree().process_frame
		return
	_skip = false
	_holding = true
	var elapsed := 0.0
	while elapsed < wait and not _skip and _holding:
		await get_tree().process_frame
		elapsed += get_process_delta_time()
	_holding = false
	_skip = false

## 停留期间的任意新输入都算「我看够了」；开枪那次点击发生在 _holding 之前，不会自己跳自己。
func _input(event: InputEvent) -> void:
	if not _holding:
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo:
			_skip = true
	elif event is InputEventMouseButton:
		if (event as InputEventMouseButton).pressed:
			_skip = true
	elif event is InputEventScreenTouch:
		if (event as InputEventScreenTouch).pressed:
			_skip = true

## 演出期间锁住发射 / 道具按钮。有环节名（装填中 / 用牌）才写进 pill；
## 开枪这种「画面自己会说话」的环节只把 pill 淡化，不往中央塞「瞄准 / 揭晓」。
func set_busy(on: bool, label := "") -> void:
	_busy_override = on
	_busy_text = label if on else ""
	if not on:
		_holding = false
		_skip = false
		_pill_panel.modulate.a = 1.0
		_drop_reticle()
		return
	_shoot_self.disabled = true
	_shoot_enemy.disabled = true
	for button in _item_buttons[Rules.PLAYER]:
		(button as Button).disabled = true
	if _busy_text != "":
		_set_pill(_busy_text, Color(0.62, 0.64, 0.70))
	_pill_panel.modulate.a = 1.0 if _busy_text != "" else 0.55

func busy() -> bool:
	return _busy_override

func _suit_color(suit: int) -> Color:
	if suit == Rules.Suit.EXPIRED:
		return Color(0.86, 0.32, 0.30)
	return Color(0.62, 0.76, 0.94)

func _dots_alpha(a: float) -> void:
	for i in _dot_count:
		(_dots[i] as Panel).modulate.a = a

## 真假色的临时圆片（揭晓 / 弹出 / 私知都用它，独立节点才不会和 render 抢 StyleBox）。
## filled = false 画成空心描边（贴在现有圆点上），true 画成实心（弹出时飞出去的"那一发"）。
func _suit_layer(box: Vector2, suit: int, width: int, filled := false) -> Panel:
	var layer := Panel.new()
	layer.size = box
	layer.pivot_offset = box * 0.5
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col := _suit_color(suit)
	var bg := col.darkened(0.30) if filled else col.darkened(0.45)
	var sb := _flat(bg, col.lightened(0.15) if filled else col, width)
	sb.set_corner_radius_all(int(box.x * 0.5))
	layer.add_theme_stylebox_override("panel", sb)
	return layer

## 装填演出：分堆亮出（公开配比）→ 洗牌封存（顺序归零）→ 圆点逐颗落位。
## 两堆各自成组，不按真实排列铺开，所以不会泄露顺序。
func play_load(total: int, fresh: int, expired: int) -> void:
	_dots_alpha(0.0)
	if not anim or (total <= 0 and fresh <= 0 and expired <= 0):
		_dots_alpha(1.0)
		await get_tree().process_frame
		return

	var row := HBoxContainer.new()
	row.position = Vector2(400, 58)
	row.size = Vector2(480, 48)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 28)
	add_child(row)
	_chips = []
	_chip_group(row, "新鲜", fresh, Color(0.24, 0.34, 0.48), Color(0.62, 0.76, 0.94))
	_chip_group(row, "过期", expired, Color(0.56, 0.20, 0.20), Color(0.70, 0.28, 0.28))

	for chip in _chips:
		var tw := create_tween().set_parallel(true)
		tw.tween_property(chip, "modulate:a", 1.0, 0.16)
		tw.tween_property(chip, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		await _tick(CHIP_POP)

	await _hold(CHIP_HOLD)
	var fade := create_tween()
	fade.tween_property(row, "modulate:a", 0.0, CHIP_FADE)
	await _tick(CHIP_FADE)
	row.queue_free()
	_chips = []

	await _drop_dots()

func _chip_group(row: Control, text: String, count: int, bg: Color, border: Color) -> void:
	if count <= 0:
		return
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 7)
	row.add_child(box)
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", Color(0.66, 0.68, 0.74))
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	box.add_child(label)
	for i in count:
		var chip := Panel.new()
		chip.custom_minimum_size = Vector2(18, 18)
		chip.size = Vector2(18, 18)
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		chip.pivot_offset = Vector2(9, 9)
		chip.scale = Vector2(0.2, 0.2)
		chip.modulate.a = 0.0
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := _flat(bg, border, 2)
		sb.set_corner_radius_all(9)
		chip.add_theme_stylebox_override("panel", sb)
		box.add_child(chip)
		_chips.append(chip)

func _drop_dots() -> void:
	for i in _dot_count:
		var dot: Panel = _dots[i]
		dot.modulate.a = 0.0
		dot.scale = Vector2(1.5, 1.5)
		var tw := create_tween().set_parallel(true)
		tw.tween_property(dot, "modulate:a", 1.0, 0.14)
		tw.tween_property(dot, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		await _tick(DOT_DROP)
	await _tick(0.14)

## 揭晓：开枪前把当前这一条亮出来（放大 + 真假色），停住让人看清，再淡出收回。
func reveal_dot(index: int, suit: int) -> void:
	if not anim or index < 0 or index >= _dot_count or suit < 0:
		await get_tree().process_frame
		return
	var dot: Panel = _dots[index]
	var layer := _suit_layer(DOT, suit, 3)
	layer.position = dot.get_global_rect().position - global_position
	layer.modulate.a = 0.0
	add_child(layer)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(layer, "modulate:a", 1.0, REVEAL_T * 0.3)
	tw.tween_property(layer, "scale", Vector2(1.45, 1.45), REVEAL_T)
	await _tick(REVEAL_T)
	await _hold(REVEAL_HOLD)
	var fade := create_tween()
	fade.tween_property(layer, "modulate:a", 0.0, REVEAL_FADE)
	await _tick(REVEAL_FADE)
	layer.queue_free()

## ① 瞄准：准星「咔」地套到被瞄准那只身上（自射就套自己），之后**一直留着**，
## 直到命中那一拍才收走 —— 那停 3 秒的揭晓期间，枪口朝着谁一眼就能看出来。
## 开枪方提亮、目标轻压暗帮忙读「谁开的枪」；自射两边都不动，免得看着像要打对面。
func play_intent(actor: int, victim: int) -> void:
	if not anim:
		_drop_reticle()
		await get_tree().process_frame
		return
	_drop_reticle()                       # 防重入：上一发没走完的准星先清掉
	_set_cat_focus(actor, victim)
	_reticle = _build_reticle(victim)
	add_child(_reticle)
	_reticle.scale = Vector2(1.9, 1.9)
	_reticle.modulate.a = 0.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_reticle, "scale", Vector2.ONE, INTENT_T).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_reticle, "modulate:a", 1.0, INTENT_T * 0.4)
	for child in _reticle.get_children():
		var tick: Panel = child
		if tick.has_meta("rest"):
			tw.tween_property(tick, "position", tick.get_meta("rest"), INTENT_T * 0.8).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await _tick(INTENT_T)

## 准星本体：外环 + 中心点 + 四根从环外内收的刻度（纯 Panel，颜色不按真假，不剧透）。
func _build_reticle(side: int) -> Control:
	var col := Color(0.96, 0.86, 0.58)
	var box := Vector2(RETICLE_R * 2.0, RETICLE_R * 2.0)
	var node := Control.new()
	node.name = "Reticle"
	node.size = box
	node.pivot_offset = box * 0.5
	node.position = _cat_center(side) - Vector2(0, RETICLE_LIFT) - box * 0.5
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var ring := Panel.new()
	ring.size = box
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rsb := _flat(Color(0, 0, 0, 0), col, 2)
	rsb.set_corner_radius_all(int(RETICLE_R))
	ring.add_theme_stylebox_override("panel", rsb)
	node.add_child(ring)

	var dot := Panel.new()
	dot.size = Vector2(6, 6)
	dot.position = box * 0.5 - Vector2(3, 3)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dsb := _flat(col, col, 0)
	dsb.set_corner_radius_all(3)
	dot.add_theme_stylebox_override("panel", dsb)
	node.add_child(dot)

	for i in 4:
		var horizontal := i % 2 == 1
		var tick := Panel.new()
		tick.size = Vector2(RETICLE_TICK, 3) if horizontal else Vector2(3, RETICLE_TICK)
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tick.add_theme_stylebox_override("panel", _flat(col, col, 0))
		tick.position = _tick_pos(box, i, RETICLE_R + RETICLE_GAP)        # 从环外远处起步
		tick.set_meta("rest", _tick_pos(box, i, RETICLE_R + RETICLE_TICK * 0.5))
		node.add_child(tick)
	return node

## 第 i 根刻度（0 上 / 1 右 / 2 下 / 3 左）中心距圆心 r 时的左上角。
func _tick_pos(box: Vector2, i: int, r: float) -> Vector2:
	var c := box * 0.5
	var half := RETICLE_TICK * 0.5
	match i:
		0: return c + Vector2(-1.5, -r - half)
		1: return c + Vector2(r - half, -1.5)
		2: return c + Vector2(-1.5, r - half)
		_: return c + Vector2(-r - half, -1.5)

## 收走准星：立即脱离树再 free，免得同帧重建时新旧节点撞名。
func _drop_reticle() -> void:
	var node := _reticle
	_reticle = null
	if node == null or not is_instance_valid(node):
		return
	if node.get_parent() != null:
		node.get_parent().remove_child(node)
	node.queue_free()

## 只有非自射才做亮度区分；自射两边都不动（额外高亮只靠准星说）。
func _set_cat_focus(actor: int, victim: int) -> void:
	if actor == victim:
		return
	var active: Control = cat_player if actor == Rules.PLAYER else cat_ai
	var idle: Control = cat_player if victim == Rules.PLAYER else cat_ai
	active.modulate = Color(1.0, 0.98, 0.90)
	idle.modulate = Color(CAT_DIM, CAT_DIM, CAT_DIM)

func _clear_cat_focus() -> void:
	cat_player.modulate = Color.WHITE
	cat_ai.modulate = Color.WHITE

## ③④⑤ 开火：子弹飞过去 → 命中环 + 抖动 → 掉血飘字。只回放结果，不碰战局。
## damage == 0（空包弹）走轻描版：只有命中环和灰色「空」，不闪红、不扣格。
func play_shot(actor: int, victim: int, suit: int, damage: int, hp_after: int) -> void:
	clear_item_marks()                                    # 开枪＝结这一回合的账：身上的用牌标识一起收走
	if not anim:
		_drop_reticle()
		await get_tree().process_frame
		return
	var from := _cat_center(actor) + Vector2(0, -26)      # 抬高一点，别从「剩 N」那行字上压过去
	var to := _cat_center(victim) + Vector2(0, -8)
	var col := _suit_color(suit)
	var bullet := Panel.new()
	bullet.size = Vector2(12, 12)
	bullet.pivot_offset = Vector2(6, 6)
	bullet.position = from - Vector2(6, 6)
	bullet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bsb := _flat(col, col.lightened(0.45), 2)
	bsb.set_corner_radius_all(6)
	bullet.add_theme_stylebox_override("panel", bsb)
	add_child(bullet)
	var tw := create_tween()
	tw.tween_property(bullet, "position", to - Vector2(6, 6), FLY_T).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await _tick(FLY_T)
	bullet.queue_free()
	await _hit(to, victim, suit, damage)
	_clear_cat_focus()                                    # 提亮 / 压暗只陪到命中这一拍
	await play_damage(victim, damage, hp_after)

## 猫身体中心的界面坐标（CatView 的圆心固定在 size/2, 104）。
func _cat_center(side: int) -> Vector2:
	var cat: Control = cat_player if side == Rules.PLAYER else cat_ai
	return cat.position + Vector2(cat.size.x * 0.5, 104.0)

## ④ 命中：白环炸开 + 目标抖两下（实弹才闪红，空包弹只是轻碰一下）。准星在这一拍收走。
func _hit(at: Vector2, victim: int, suit: int, damage: int) -> void:
	_drop_reticle()
	var ring := Panel.new()
	ring.size = Vector2(36, 36)
	ring.pivot_offset = Vector2(18, 18)
	ring.position = at - Vector2(18, 18)
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rsb := _flat(Color(0, 0, 0, 0), _suit_color(suit), 3)
	rsb.set_corner_radius_all(18)
	ring.add_theme_stylebox_override("panel", rsb)
	add_child(ring)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(ring, "scale", Vector2(2.6, 2.6), HIT_T)
	tw.tween_property(ring, "modulate:a", 0.0, HIT_T)
	var cat: Control = cat_player if victim == Rules.PLAYER else cat_ai
	var base := cat.position
	if damage > 0:
		var shake := create_tween()
		shake.tween_property(cat, "position:x", base.x + 9.0, 0.04)
		shake.tween_property(cat, "position:x", base.x - 7.0, 0.05)
		shake.tween_property(cat, "position:x", base.x + 4.0, 0.04)
		shake.tween_property(cat, "position:x", base.x, 0.05)
		var tint := create_tween()
		tint.tween_property(cat, "modulate", Color(1.0, 0.48, 0.48), 0.05)
		tint.tween_property(cat, "modulate", Color.WHITE, HIT_T - 0.05)
	await _tick(HIT_T)
	ring.queue_free()
	cat.position = base
	cat.modulate = Color.WHITE

## ⑤ 掉血：被打掉的那几格先闪白再缩没，同时飘出「-N」；空包弹只飘一个灰色「空」。
## hp_after = 结算后剩下的生命，被打掉的格下标就是 [hp_after, hp_after + damage)。
func play_damage(side: int, damage: int, hp_after: int) -> void:
	if not anim:
		await get_tree().process_frame
		return
	if damage <= 0:
		await _float_text(_cat_center(side) + Vector2(-40, 26), "空", Color(0.64, 0.66, 0.72))
		return
	var cells: Array = _hp_cells[side]
	var flashed: Array = []
	var at := _cat_center(side) + Vector2(-40, 26)
	for i in damage:
		var idx := hp_after + i
		if idx < 0 or idx >= cells.size():
			continue
		var cell: Panel = cells[idx]
		_flash_cell(cell)
		flashed.append(cell)
		var rect := cell.get_global_rect()
		at = rect.position - global_position + Vector2(rect.size.x * 0.5 - 40.0, -30.0)
	await _float_text(at, "-%d" % damage, Color(0.92, 0.36, 0.34))
	for node in flashed:                 # 复原，别把半截动画留给下一次 render
		var panel: Panel = node
		panel.modulate.a = 1.0
		panel.scale = Vector2.ONE

## 掉血那一格：闪白 → 缩没（着色由随后的 _refresh 重做，这里只负责消失的动作）。
func _flash_cell(cell: Panel) -> void:
	cell.pivot_offset = CELL * 0.5
	cell.add_theme_stylebox_override("panel", _flat(Color(1.0, 0.96, 0.86), Color(1.0, 0.92, 0.70), 2))
	var tw := create_tween().set_parallel(true)
	tw.tween_property(cell, "scale", Vector2(0.35, 0.35), DMG_T * 0.7).set_delay(DMG_T * 0.3)
	tw.tween_property(cell, "modulate:a", 0.0, DMG_T * 0.6).set_delay(DMG_T * 0.4)

## 飘字：向上飘 + 淡出（掉血写 -N，空包弹写「空」）。
func _float_text(at: Vector2, text: String, color: Color) -> void:
	var label := _make_label(at, Vector2(80, 30), 24, HORIZONTAL_ALIGNMENT_CENTER)
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", color)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(label, "position:y", at.y - 30.0, DMG_T).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(label, "modulate:a", 0.0, DMG_T * 0.5).set_delay(DMG_T * 0.5)
	await _tick(DMG_T)
	label.queue_free()

## 大红叉：那一条从枪膛里被弹出去（幽灵点向上抛、转、淡出）。
func play_eject(index: int, suit: int) -> void:
	if not anim or index < 0 or index >= _dot_count or suit < 0:
		await get_tree().process_frame
		return
	var dot: Panel = _dots[index]
	var origin := dot.get_global_rect().position - global_position
	var ghost := _suit_layer(DOT, suit, 2, true)
	ghost.position = origin
	add_child(ghost)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(ghost, "position:y", origin.y - 66.0, EJECT_T).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(ghost, "rotation", 0.55, EJECT_T)
	tw.tween_property(ghost, "modulate:a", 0.0, EJECT_T * 0.5).set_delay(EJECT_T * 0.5)
	await _tick(EJECT_T)
	ghost.queue_free()

## 私知：把「我记住了哪几条」在枪膛上点亮（只有玩家看得到）。
func pulse_dots(indices: Array) -> void:
	if not anim or indices.is_empty():
		await get_tree().process_frame
		return
	for i in indices:
		var idx := int(i)
		if idx < 0 or idx >= _dot_count:
			continue
		_pulse_one(_dots[idx])
	await _tick(PULSE_T)

func _pulse_one(dot: Panel) -> void:
	var layer := Panel.new()
	layer.size = DOT
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := _flat(Color(0, 0, 0, 0), Color(0.95, 0.78, 0.35), 2)
	sb.set_corner_radius_all(11)
	layer.add_theme_stylebox_override("panel", sb)
	layer.modulate.a = 0.0
	dot.add_child(layer)
	var tw := create_tween()
	tw.tween_property(layer, "modulate:a", 1.0, PULSE_T * 0.45)
	tw.tween_property(layer, "modulate:a", 0.0, PULSE_T * 0.55)
	tw.tween_callback(layer.queue_free)

# ---------------------------------------------------------------- 用牌标识

## 用牌标识：在「该贴的那只猫」身上贴一枚小记号，只做视觉提示，读写不到战局。
## 纸巾 / 口香糖贴自己、常驻到开枪；手套从下方托起猫头后消失；
## 黄油从自己这边抛过去贴在对方左耳上，同样常驻到开枪。
## 坐标是 CatView 本地系：size 230×210，猫头圆心 (115,104)，半径 66，左耳中心 (71,48)。
## 没列的道具（大红叉 / 耳机 / 火腿肠）不贴 —— 以后要加，在这儿加一条就够。
func _mark_spec(id: String) -> Dictionary:
	match id:
		Rules.TISSUE:
			return {"shape": "rect", "pos": Vector2(161, 150), "size": Vector2(11, 30), "rot": -14.0,
				"bg": Color(0.96, 0.96, 0.94), "border": Color(0.72, 0.74, 0.78),
				"from": Vector2(24, 0), "stay": true}
		Rules.GLOVES:
			return {"shape": "hex", "pos": Vector2(115, 164), "size": Vector2(24, 24), "rot": 0.0,
				"bg": Color(0.34, 0.84, 0.90), "border": Color(0.72, 0.96, 1.0),
				"from": Vector2(0, 18), "stay": false}
		Rules.GUM:
			return {"shape": "rect", "pos": Vector2(161, 150), "size": Vector2(30, 11), "rot": 0.0,
				"bg": Color(0.66, 0.88, 0.58), "border": Color(0.42, 0.66, 0.36),
				"from": Vector2(0, -12), "stay": true}
		Rules.BUTTER:
			return {"shape": "rect", "pos": Vector2(70, 44), "size": Vector2(16, 12), "rot": -20.0,
				"bg": Color(0.98, 0.84, 0.32), "border": Color(0.74, 0.56, 0.14),
				"from": Vector2(0, -20), "stay": true}
	return {}

## 尖角朝上的正六边形：Polygon2D 填色 + Line2D 闭合描边（CatView 画耳朵 / 身体也是这一套）。
func _hex_shape(box: Vector2, bg: Color, border: Color) -> Node2D:
	var r := box.x * 0.5
	var c := box * 0.5
	var pts := PackedVector2Array()
	for i in 6:
		var a := -PI * 0.5 + TAU * float(i) / 6.0
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	var poly := Polygon2D.new()
	poly.polygon = pts
	poly.color = bg
	var line := Line2D.new()
	line.points = pts
	line.closed = true
	line.width = 2.0
	line.default_color = border
	var node := Node2D.new()
	node.add_child(poly)
	node.add_child(line)
	return node

## 只建不演：把标识挂到猫身上并返回（名字固定 "ItemMark"，测试可以直接查几何）。
func _spawn_mark(id: String, side: int) -> Control:
	var spec := _mark_spec(id)
	if spec.is_empty():
		return null
	var box: Vector2 = spec.size
	var node := Control.new()
	node.name = "ItemMark"
	node.size = box
	node.pivot_offset = box * 0.5
	node.position = spec.pos - box * 0.5
	node.rotation_degrees = float(spec.rot)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.set_meta("item_id", id)
	node.set_meta("shape", str(spec.shape))
	node.set_meta("stay", bool(spec.stay))
	if str(spec.shape) == "hex":
		node.add_child(_hex_shape(box, spec.bg, spec.border))
	else:
		var panel := Panel.new()
		panel.size = box
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := _flat(spec.bg, spec.border, 2)
		sb.set_corner_radius_all(2)
		panel.add_theme_stylebox_override("panel", sb)
		node.add_child(panel)
	var cat: Control = cat_player if side == Rules.PLAYER else cat_ai
	cat.add_child(node)
	return node

## 用牌演出入口。anim 关掉时只等一帧，不建节点、不动猫的位置与角度（headless / autoplay 不受影响）。
func play_item(id: String, side: int) -> void:
	if not anim or _mark_spec(id).is_empty():
		await get_tree().process_frame
		return
	if id == Rules.BUTTER:
		await _fly_butter(side)      # 黄油是丢过去的，贴的是对面那只
		return
	await _pop_mark(id, side)

## 贴在自己身上：滑入 / 升起 / 拍下 → 停一拍 →（手套收走；其余常驻到开枪）。
func _pop_mark(id: String, side: int) -> void:
	var spec := _mark_spec(id)
	var cat: Control = cat_player if side == Rules.PLAYER else cat_ai
	var pos_base := cat.position
	var pivot_base := cat.pivot_offset
	var mark := _spawn_mark(id, side)
	if mark == null:
		await get_tree().process_frame
		return
	var rest := mark.position
	mark.position = rest + Vector2(spec.from)
	mark.modulate.a = 0.0
	mark.scale = Vector2(0.7, 0.7) if str(spec.shape) == "hex" else Vector2(0.5, 0.5)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(mark, "position", rest, MARK_IN).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(mark, "scale", Vector2.ONE, MARK_IN)
	tw.tween_property(mark, "modulate:a", 1.0, MARK_IN * 0.7)
	if id == Rules.GLOVES:                      # 六边形升起来时顺手把猫头托一下
		var lift := create_tween()
		lift.tween_property(cat, "position:y", pos_base.y - 5.0, MARK_IN)
		lift.tween_property(cat, "position:y", pos_base.y, MARK_OUT)
	if id == Rules.GUM:                         # 整只猫歪着头抖（绕猫头中心，不然像翻跟头）
		cat.pivot_offset = Vector2(cat.size.x * 0.5, 104.0)
		var shake := create_tween()
		shake.tween_property(cat, "rotation_degrees", -6.0, MARK_SHAKE_T * 0.25)
		shake.tween_property(cat, "rotation_degrees", 5.0, MARK_SHAKE_T * 0.25)
		shake.tween_property(cat, "rotation_degrees", -2.0, MARK_SHAKE_T * 0.25)
		shake.tween_property(cat, "rotation_degrees", 0.0, MARK_SHAKE_T * 0.25)
	await _tick(MARK_IN + MARK_HOLD)
	cat.position = pos_base                     # 托起 / 抖动之后必须回位，别留半截
	cat.rotation_degrees = 0.0
	cat.pivot_offset = pivot_base
	if bool(spec.stay):
		_marks[side].append(mark)               # 常驻到开枪
		return
	var out := create_tween()
	out.tween_property(mark, "modulate:a", 0.0, MARK_OUT)
	await _tick(MARK_OUT)
	_drop_mark(mark)

## 黄油：从使用者这边抛到对方左耳（两段抛物线 + 自转），落地后贴在对方身上常驻到开枪。
func _fly_butter(actor: int) -> void:
	var other := 1 - actor
	var from := _cat_center(actor) + Vector2(0, 16)
	var to_cat: Control = cat_player if other == Rules.PLAYER else cat_ai
	var to := to_cat.position + Vector2(_mark_spec(Rules.BUTTER).pos)      # 落点就跟贴纸位置对齐，别手写两份
	var half := Vector2(8, 6)
	var wad := Panel.new()
	wad.size = half * 2.0
	wad.pivot_offset = half
	wad.position = from - half
	wad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := _flat(Color(0.98, 0.84, 0.32), Color(0.74, 0.56, 0.14), 2)
	sb.set_corner_radius_all(3)
	wad.add_theme_stylebox_override("panel", sb)
	add_child(wad)
	var mid := from.lerp(to, 0.5) + Vector2(0, -30)
	var tw := create_tween()
	tw.tween_property(wad, "position", mid - half, BUTTER_FLY).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(wad, "rotation", PI, BUTTER_FLY)
	tw.tween_property(wad, "position", to - half, BUTTER_FLY).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(wad, "rotation", TAU * 1.5, BUTTER_FLY)
	tw.parallel().tween_property(wad, "scale", Vector2(0.82, 0.82), BUTTER_FLY)
	await _tick(BUTTER_FLY * 2.0)
	wad.queue_free()
	var mark := _spawn_mark(Rules.BUTTER, other)
	if mark == null:
		return
	mark.modulate.a = 0.0
	var settle := create_tween()
	settle.tween_property(mark, "modulate:a", 1.0, 0.10)
	await _tick(0.10)
	_marks[other].append(mark)       # 常驻在对方身上，直到某一方开枪

## 开枪那一刻把两边身上的用牌标识一起收走：纸巾开完枪失效、黄油就此解围、口香糖的痕也到此为止。
func clear_item_marks(side := -1) -> void:
	var sides: Array = [Rules.PLAYER, Rules.AI] if side < 0 else [side]
	for s in sides:
		for node in _marks[int(s)]:
			_drop_mark(node)
		_marks[int(s)] = []

## 身上还贴着几枚标识（测试用）。
func mark_count(side: int) -> int:
	if side < 0 or side >= _marks.size():
		return 0
	return _marks[side].size()

## 立即脱离树再 free（和 _drop_reticle 同一套，免得同帧重建时新旧节点撞名）。
func _drop_mark(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node.get_parent() != null:
		node.get_parent().remove_child(node)
	node.queue_free()

# ---------------------------------------------------------------- 控件工厂 / 输入

func _make_label(pos: Vector2, sz: Vector2, font_size: int, align: int, parent: Node = null) -> Label:
	var label := Label.new()
	label.position = pos
	label.size = sz
	label.horizontal_alignment = align
	label.add_theme_font_size_override("font_size", font_size)
	if parent != null:
		parent.add_child(label)
	else:
		add_child(label)
	return label

func _flat(bg: Color, border: Color, width: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(6)
	return sb

## 第 slot 格的牌 id（键位 1~8 用）。
func slot_id(slot: int) -> String:
	if slot < 0 or slot >= _slot_ids[Rules.PLAYER].size():
		return ""
	return str(_slot_ids[Rules.PLAYER][slot])

func _on_item_pressed(slot: int) -> void:
	var button: Button = _item_buttons[Rules.PLAYER][slot]
	if button.disabled:
		return
	var id := str(_slot_ids[Rules.PLAYER][slot])
	if id != "":
		item_requested.emit(id)
