class_name BattleUI
extends Control
## 2D 界面（极简版）：顶栏（局号 / 行动 pill / 说明）+ 对峙区（两只猫 / 血格 / 圆点枪膛 /
## 一行大字结果 + 一行演出）+ 行动区（我的牌 / 两颗带伤害数字的按钮 / 它的牌）。
## 日志与使用说明默认收起，L / H 按需打开；长按 Esc 回主界面只借底部那一行提示。不含任何规则判断。

signal shoot_requested(target: int)
signal item_requested(id: String)
signal overlay_pressed

const LOG_MAX := 12                     ## 日志面板保留的流水行数（精简后一行一件事，12 行约 5 个回合）
const CELL := Vector2(22, 22)
const DOT := Vector2(22, 22)
const SLOT := Vector2(76, 42)
const ESC_BAR := Vector2(200, 4)         ## 长按 Esc 的进度条尺寸（填满 = 回主界面）
const LAYOUT_DY := 28.0      ## 整个场景内容统一下移多少（给顶部留口气；一行就能调）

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
const MARK_ANT_T := 0.26     ## 耳机：顶球闪两下 + 波纹扩散
const BUTTER_FLY := 0.42     ## 黄油：整段飞行（一条抛物线飞完全程，不再分两段直线）
const BUTTER_ARC := 58.0     ## 黄油：弧顶比起飞点高多少（要高过圆点行那条线）
const BUTTER_SPIN := 360.0   ## 黄油：整圈自转 —— 终点角 = 起点角，落地那一下才对得上贴纸的角度
const BUTTER_SHRINK := 0.86  ## 黄油：落点收到多大，随后 settle 弹回 1.0
const BUTTER_MELT := 0.52    ## 黄油化掉全程（抖两下 0.28 + 压扁淡出 0.24）


var _root: Control               ## 所有内容（含演出临时节点）的共同父级，靠它整体下移
var cat_player: CatView
var cat_ai: CatView

var _round_label: Label
var _pill_panel: Panel
var _pill_label: Label
var _ammo_label: Label
var _notice_label: Label
var _tell_label: Label
var _esc_label: Label            ## 长按 Esc 时浮出来的那条提示（平时不画，屏幕上就是零文字）
var _esc_track: ColorRect        ## 提示下面那条细轨：按住时被光条一点点填满
var _esc_fill: ColorRect         ## 光条本身，宽度 = 按住进度（填满就回主界面）

var _dot_row: HBoxContainer
var _dots: Array = []
var _dot_count := -1
var _load_gen := 0               ## 装填演出代号：新的一次装填让上一轮作废（连按重开也不会越界）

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
var _marks: Array = [[], []]     ## 身上的用牌标识（side → 常驻节点），开枪那一刻清账
var _holding := false            ## 正停在「让人看清」的那一拍上
var _skip := false               ## 这一拍被玩家按掉了

func _ready() -> void:
	size = Vector2(1280, 720)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()

func _build() -> void:
	# 所有内容（含演出的临时节点）都挂到这个根上：挪它一个就等于整套布局平移，
	# 猫的本地坐标、标识的本地坐标全都不变，测试与演出逻辑不用跟着改。
	_root = Control.new()
	_root.name = "Content"
	_root.size = size
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE      # 只当坐标容器，别挡住按钮点击
	_root.position = Vector2(0, LAYOUT_DY)
	add_child(_root)

	_round_label = _make_label(Vector2(24, 4), Vector2(320, 30), 18, HORIZONTAL_ALIGNMENT_LEFT)
	_round_label.text = "第 1 / 3 局"

	_pill_panel = Panel.new()
	_pill_panel.position = Vector2(560, 4)
	_pill_panel.size = Vector2(160, 30)
	_pill_panel.add_theme_stylebox_override("panel", _flat(Color(0.14, 0.15, 0.18), Color(0.92, 0.72, 0.30), 2))
	_root.add_child(_pill_panel)
	_pill_label = _make_label(Vector2.ZERO, Vector2(160, 30), 15, HORIZONTAL_ALIGNMENT_CENTER, _pill_panel)
	_pill_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_pill_label.text = "你的回合"

	cat_player = CatView.new()
	cat_player.position = Vector2(70, 84)
	cat_player.setup("你", Color(0.96, 0.64, 0.30), Color(0.50, 0.26, 0.08))
	_root.add_child(cat_player)

	cat_ai = CatView.new()
	cat_ai.position = Vector2(970, 84)
	cat_ai.setup("对面那只", Color(0.55, 0.57, 0.62), Color(0.20, 0.21, 0.26))
	_root.add_child(cat_ai)

	_build_hp_rows()
	_build_dots()
	_build_items()
	_build_shoot_buttons()
	_build_help()
	_build_log()
	_build_overlay()
	_build_esc_hint()
func _build_hp_rows() -> void:
	var row_player := HBoxContainer.new()
	row_player.position = Vector2(78, 300)
	row_player.size = Vector2(220, 26)
	row_player.add_theme_constant_override("separation", 5)
	_root.add_child(row_player)
	_hp_rows.append(row_player)

	var row_ai := HBoxContainer.new()
	row_ai.position = Vector2(982, 300)
	row_ai.size = Vector2(220, 26)
	row_ai.alignment = BoxContainer.ALIGNMENT_END
	row_ai.add_theme_constant_override("separation", 5)
	_root.add_child(row_ai)
	_hp_rows.append(row_ai)

func _build_dots() -> void:
	_dot_row = HBoxContainer.new()
	_dot_row.position = Vector2(400, 128)
	_dot_row.size = Vector2(480, 26)
	_dot_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_dot_row.add_theme_constant_override("separation", 10)
	_root.add_child(_dot_row)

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
			_root.add_child(button)
			_item_buttons[side].append(button)
			_slot_ids[side].append("")

## 按钮上只写伤害数字：按键（空格 / 回车）和「纸巾加成」这类说明书一律不上界面 ——
## 要查键位就按 H 打开说明面板，那里列一次，屏幕上不再复述。
func _build_shoot_buttons() -> void:
	_shoot_self = Button.new()
	_shoot_self.text = "对自己 1"
	_shoot_self.position = Vector2(476, 450)
	_shoot_self.size = Vector2(156, 56)
	_shoot_self.add_theme_font_size_override("font_size", 20)
	_shoot_self.pressed.connect(func() -> void: shoot_requested.emit(Rules.Target.SELF))
	_root.add_child(_shoot_self)

	_shoot_enemy = Button.new()
	_shoot_enemy.text = "对敌人 1"
	_shoot_enemy.position = Vector2(648, 450)
	_shoot_enemy.size = Vector2(156, 56)
	_shoot_enemy.add_theme_font_size_override("font_size", 20)
	_shoot_enemy.pressed.connect(func() -> void: shoot_requested.emit(Rules.Target.ENEMY))
	_root.add_child(_shoot_enemy)
func _build_help() -> void:
	_help_button = Button.new()
	_help_button.text = "说明"
	_help_button.position = Vector2(1096, 4)
	_help_button.size = Vector2(160, 32)
	_help_button.add_theme_font_size_override("font_size", 15)
	_help_button.pressed.connect(toggle_help)
	_root.add_child(_help_button)

	_help_panel = Panel.new()
	_help_panel.position = Vector2(160, 76)
	_help_panel.size = Vector2(960, 568)
	_help_panel.add_theme_stylebox_override("panel", _flat(Color(0.07, 0.08, 0.10, 0.98), Color(0.92, 0.72, 0.30), 2))
	_help_panel.visible = false
	_root.add_child(_help_panel)

	var title := _make_label(Vector2(0, 18), Vector2(960, 36), 24, HORIZONTAL_ALIGNMENT_CENTER, _help_panel)
	title.text = "使用说明"
	_help_label = _make_label(Vector2(40, 62), Vector2(880, 430), 15, HORIZONTAL_ALIGNMENT_LEFT, _help_panel)
	_help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_help_label.text = "\n".join(PackedStringArray(Rules.HELP_LINES))

	var close := Button.new()
	close.text = "知道了"
	close.position = Vector2(400, 504)
	close.size = Vector2(160, 44)
	close.add_theme_font_size_override("font_size", 17)
	close.pressed.connect(toggle_help)
	_help_panel.add_child(close)

func _build_log() -> void:
	_log_button = Button.new()
	_log_button.text = "日志"
	_log_button.position = Vector2(24, 620)
	_log_button.size = Vector2(150, 32)
	_log_button.add_theme_font_size_override("font_size", 15)
	_log_button.pressed.connect(toggle_log)
	_root.add_child(_log_button)

	_log_panel = Panel.new()
	_log_panel.position = Vector2(330, 120)
	_log_panel.size = Vector2(620, 360)
	_log_panel.add_theme_stylebox_override("panel", _flat(Color(0.06, 0.07, 0.09, 0.99), Color(0.45, 0.47, 0.55), 2))
	_log_panel.visible = false
	_root.add_child(_log_panel)

	var title := _make_label(Vector2(0, 12), Vector2(620, 28), 20, HORIZONTAL_ALIGNMENT_CENTER, _log_panel)
	title.text = "日志"
	_log_label = _make_label(Vector2(30, 46), Vector2(560, 240), 13, HORIZONTAL_ALIGNMENT_LEFT, _log_panel)
	_log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_log_label.add_theme_color_override("font_color", Color(0.66, 0.68, 0.74))

	var close := Button.new()
	close.text = "收起"
	close.position = Vector2(230, 302)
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
	_root.add_child(_overlay)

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

## 长按 Esc 的那条提示：默认不画，按住到阈值才浮出来 —— 平时屏幕上零文字。
func _build_esc_hint() -> void:
	_esc_label = _make_label(Vector2(440, 646), Vector2(400, 24), 14, HORIZONTAL_ALIGNMENT_CENTER)
	_esc_label.text = "按住不放 · 回主界面"
	_esc_label.add_theme_color_override("font_color", Color(0.72, 0.72, 0.78))
	_esc_track = ColorRect.new()
	_esc_track.color = Color(0.22, 0.23, 0.27, 0.85)
	_esc_track.position = Vector2(540, 674)
	_esc_track.size = ESC_BAR
	_esc_track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_esc_track)
	_esc_fill = ColorRect.new()
	_esc_fill.color = Color(0.92, 0.72, 0.30)
	_esc_fill.position = Vector2(540, 674)
	_esc_fill.size = Vector2(0, ESC_BAR.y)
	_esc_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_esc_fill)
	_esc_label.visible = false
	_esc_track.visible = false
	_esc_fill.visible = false

## 按住时浮出提示并把光条填到 progress（0~1）；松开传 false 就全部收掉。
func set_esc_hint(on: bool, progress: float = 1.0) -> void:
	if _esc_label == null:
		return
	_esc_label.visible = on
	_esc_track.visible = on
	_esc_fill.visible = on
	_esc_fill.size = Vector2(ESC_BAR.x * clampf(progress, 0.0, 1.0), ESC_BAR.y)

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
	_sync_butter(battle)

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
	var faded_at: int = battle.cable_cut_at()
	for side in 2:
		var hp := int(battle.hp[side])
		var cells: Array = _hp_cells[side]
		var accent := Color(0.86, 0.32, 0.30) if side == Rules.PLAYER else Color(0.52, 0.60, 0.78)
		var cut := faded_at > 0 and hp <= faded_at
		for i in cells.size():
			var cell: Panel = cells[i]
			var alive := i < hp
			## 褪色电量 = 最后熄灭的 2 格。血格是「从右往左掉」，所以最后剩下的就是最左边那 2 格：
			## 标记必须打在这里，否则标记的那 2 格反而是最先没的，和「最后的底牌」正好说反。
			var faded := faded_at > 0 and i < faded_at
			var bg := accent if alive else Color(0.15, 0.15, 0.18)
			var border := accent.lightened(0.25) if alive else Color(0.30, 0.30, 0.34)
			if faded and alive:
				if cut:
					## 缆线已断：这两格就是全部，必须亮着喊人，而不是压暗
					bg = accent
					border = Color(1.0, 0.87, 0.45)
				else:
					bg = accent.darkened(0.30)                                     ## 暗一档：这是底牌，不是本钱
					border = Color(0.68, 0.56, 0.30)
			elif faded:
				bg = Color(0.11, 0.11, 0.14)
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
	_load_gen += 1                            # 圆点换代：正在跑的那轮落下演出立刻作废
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

## 画面中央那行大字：**演出文案**，只上屏幕，不进日志。
## 日志是另一条线（push_log），由 Battle.logged / main 显式喂「谁做了什么」的流水；
## 两条线合流过一次，结果叙事句把日志淹成了说明书。
func show_notice(text: String) -> void:
	if text.strip_edges().is_empty():
		return
	_notice_label.text = text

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
	for i in mini(_dot_count, _dots.size()):      # 两边取小：圆点刚被重建的那一帧也不会越界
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
## 每次装填都算一代（_load_gen）：重开 / 换局会插进一次新的装填，上一代必须自己收摊，
## 否则它会在 gap 里接着改已经被重建的圆点（连按 R 就是从这里崩的）。
func play_load(total: int, fresh: int, expired: int) -> void:
	_load_gen += 1
	var gen := _load_gen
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
	_root.add_child(row)
	var chips: Array = []                     # 局部：两代装填同时演也不会互相清空对方的列表
	_chip_group(row, "新鲜", fresh, Color(0.24, 0.34, 0.48), Color(0.62, 0.76, 0.94), chips)
	_chip_group(row, "过期", expired, Color(0.56, 0.20, 0.20), Color(0.70, 0.28, 0.28), chips)

	for chip in chips:
		var tw := create_tween().set_parallel(true)
		tw.tween_property(chip, "modulate:a", 1.0, 0.16)
		tw.tween_property(chip, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		await _tick(CHIP_POP)
		if gen != _load_gen:
			row.queue_free()
			return

	await _hold(CHIP_HOLD)
	if gen != _load_gen:
		row.queue_free()
		return
	var fade := create_tween()
	fade.tween_property(row, "modulate:a", 0.0, CHIP_FADE)
	await _tick(CHIP_FADE)
	row.queue_free()

	await _drop_dots()

func _chip_group(row: Control, text: String, count: int, bg: Color, border: Color, out: Array) -> void:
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
		out.append(chip)

func _drop_dots() -> void:
	var gen := _load_gen
	var dots: Array = _dots.duplicate()       # 快照：await 期间 _rebuild_dots 可能把 _dots 换成更短的一排
	for dot in dots:
		if gen != _load_gen or not is_instance_valid(dot):
			return                            # 圆点被重建了 → 这一轮落下作废，别去碰已经 free 的节点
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
	layer.position = dot.get_global_rect().position - _root.global_position
	layer.modulate.a = 0.0
	_root.add_child(layer)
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
	_root.add_child(_reticle)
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
	# 只结**开枪方自己**的账：纸巾 / 口香糖 / 手套都贴在自己身上，开完枪就用完了。
	# 对方身上那块黄油是「围住」，得等它那一回合被跳过（或者重装解围）才化掉 ——
	# 一刀切清两边，会把玩家的围困在自己开枪的那一刻白扔掉。
	clear_item_marks(actor)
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
	_root.add_child(bullet)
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
	_root.add_child(ring)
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
	var tweens: Array = []
	var at := _cat_center(side) + Vector2(-40, 26)
	for i in damage:
		var idx := hp_after + i
		if idx < 0 or idx >= cells.size():
			continue
		var cell: Panel = cells[idx]
		tweens.append(_flash_cell(cell))
		flashed.append(cell)
		var rect := cell.get_global_rect()
		at = rect.position - _root.global_position + Vector2(rect.size.x * 0.5 - 40.0, -30.0)
	await _float_text(at, "-%d" % damage, Color(0.92, 0.36, 0.34))
	for i in flashed.size():             # 复原，别把半截动画留给下一次 render
		var tw: Tween = tweens[i]
		if tw != null and tw.is_valid():
			tw.kill()                    # 先掐掉没跑完的缩放 / 淡出，否则它会在复原之后再写一次
		var node = flashed[i]
		if not is_instance_valid(node):  # 换局 / 重开会按新血量上限重建血格，旧的已经 free
			continue
		var panel: Panel = node
		panel.modulate.a = 1.0
		panel.scale = Vector2.ONE

## 掉血那一格：闪白 → 缩没（着色由随后的 _refresh 重做，这里只负责消失的动作）。
## 返回 tween：调用方复原样式前必须 kill()，不然这截动画会在复原之后又把它写回 0.35 / 全透明。
func _flash_cell(cell: Panel) -> Tween:
	cell.pivot_offset = CELL * 0.5
	cell.add_theme_stylebox_override("panel", _flat(Color(1.0, 0.96, 0.86), Color(1.0, 0.92, 0.70), 2))
	var tw := create_tween().set_parallel(true)
	tw.tween_property(cell, "scale", Vector2(0.35, 0.35), DMG_T * 0.7).set_delay(DMG_T * 0.3)
	tw.tween_property(cell, "modulate:a", 0.0, DMG_T * 0.6).set_delay(DMG_T * 0.4)
	return tw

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
	var origin := dot.get_global_rect().position - _root.global_position
	var ghost := _suit_layer(DOT, suit, 2, true)
	ghost.position = origin
	_root.add_child(ghost)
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
## 纸巾 / 口香糖贴自己、常驻到开枪；手套托一下猫头、大红叉亮一下「不要」、耳机亮一下监听天线，
## 这三个演完就走；黄油从自己这边抛过去贴在对方左耳上，常驻到开枪。
## 坐标是 CatView 本地系：size 230×210，猫头圆心 (115,104)、半径 66；
## 左耳三角顶点 (41,70) (71,-2) (101,70)，重心 (71,46)。没列的道具（火腿肠）不贴。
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
			# 3 倍大（48×36）盖住对方左耳：耳三角在 y=8 处半宽 25.8、y=44 处半宽 9.2，
			# 黄油从 y=8 起就比耳朵宽，只剩耳尖 10px 露在外头 —— 看着就是「那只耳朵被糊住了」。
			return {"shape": "rect", "pos": Vector2(71, 26), "size": Vector2(48, 36), "rot": -20.0,
				"bg": Color(0.98, 0.84, 0.32), "border": Color(0.74, 0.56, 0.14),
				"from": Vector2(0, -20), "stay": true, "gloss": true}
		Rules.RED_CROSS:
			# 白底圆 + 大红叉＝「这条不要」；贴在纸巾那一点（紧接着就是这条被弹出）
			return {"shape": "cross", "pos": Vector2(161, 150), "size": Vector2(34, 34), "rot": 0.0,
				"bg": Color(0.97, 0.97, 0.95), "border": Color(0.72, 0.74, 0.78),
				"from": Vector2(0, -10), "stay": false}
		Rules.HEADPHONES:
			# 监听天线：杆 + 顶球 + 两道信号弧，从自己猫头右上方伸出去
			return {"shape": "antenna", "pos": Vector2(166, 54), "size": Vector2(40, 56), "rot": 0.0,
				"bg": Color(0.62, 0.72, 0.90), "border": Color(0.86, 0.94, 1.0),
				"from": Vector2(6, 14), "stay": false}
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

## 正多边形（圆点 / 圆底）。
func _disc(center: Vector2, radius: float, color: Color, segments := 24) -> Polygon2D:
	var pts := PackedVector2Array()
	for i in segments:
		var a := TAU * float(i) / float(segments)
		pts.append(center + Vector2(cos(a), sin(a)) * radius)
	var poly := Polygon2D.new()
	poly.polygon = pts
	poly.color = color
	return poly

## 闭合圆环描边。
func _ring_line(center: Vector2, radius: float, color: Color, width := 2.0) -> Line2D:
	var pts := PackedVector2Array()
	for i in 25:
		var a := TAU * float(i) / 24.0
		pts.append(center + Vector2(cos(a), sin(a)) * radius)
	var line := Line2D.new()
	line.points = pts
	line.closed = true
	line.width = width
	line.default_color = color
	return line

## 圆角块：纸巾 / 口香糖 / 黄油都走这条。gloss 为真再叠一条顶部高光 —— 3 倍大的黄油
## 要是纯色块，看着像贴了张便利贴，不像一块黄油。
func _plate(box: Vector2, bg: Color, border: Color, gloss := false) -> Node2D:
	var node := Node2D.new()
	var panel := Panel.new()
	panel.size = box
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := _flat(bg, border, 2)
	sb.set_corner_radius_all(7 if gloss else 2)
	panel.add_theme_stylebox_override("panel", sb)
	node.add_child(panel)
	if gloss:
		node.add_child(_gloss(box, bg))
	return node

## 一块黄油上的那道高光（飞出去的那块也要，不然飞行途中的大小和落地后对不上）。
func _gloss(box: Vector2, bg: Color) -> Panel:
	var shine := Panel.new()
	shine.position = Vector2(5, 4)
	shine.size = Vector2(box.x - 10.0, box.y * 0.32)
	shine.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var light := bg.lightened(0.42)
	shine.add_theme_stylebox_override("panel", _flat(light, light, 0))
	return shine

## 白底圆 + 大红叉＝「这条不要」。红叉压在圆里，稍长一点，看着就是个叉。
func _cross_badge(box: Vector2, bg: Color, border: Color) -> Node2D:
	var c := box * 0.5
	var r := minf(box.x, box.y) * 0.5 - 1.0
	var node := Node2D.new()
	node.add_child(_disc(c, r, bg))
	node.add_child(_ring_line(c, r, border, 1.5))
	var arm := r * 0.5
	var red := Color(0.88, 0.24, 0.20)
	for dir in [1.0, -1.0]:
		var line := Line2D.new()
		line.points = PackedVector2Array([c + Vector2(-arm * dir, -arm), c + Vector2(arm * dir, arm)])
		line.width = 5.0
		line.default_color = red
		line.begin_cap_mode = Line2D.LINE_CAP_ROUND
		line.end_cap_mode = Line2D.LINE_CAP_ROUND
		node.add_child(line)
	return node

## 监听天线：底座 + 斜杆 + 顶球 + 两道向右上散开的信号弧。
## 耳机是「偷听」的，画成一根支棱出去的接收天线比画一副戴在头上的耳罩更说明问题。
func _antenna(box: Vector2, stem: Color, ball: Color) -> Node2D:
	var node := Node2D.new()
	var base := Vector2(box.x * 0.30, box.y * 0.92)
	var tip := Vector2(box.x * 0.56, box.y * 0.20)
	var rod := Line2D.new()
	rod.points = PackedVector2Array([base, tip])
	rod.width = 3.5
	rod.default_color = stem
	rod.begin_cap_mode = Line2D.LINE_CAP_ROUND
	rod.end_cap_mode = Line2D.LINE_CAP_ROUND
	node.add_child(rod)
	node.add_child(_disc(base, 5.0, stem))
	node.add_child(_disc(tip, 6.0, ball))
	node.add_child(_ring_line(tip, 6.0, stem.darkened(0.12), 1.5))
	for i in 2:
		var r := 11.0 + float(i) * 8.0
		var pts := PackedVector2Array()
		for k in 9:
			var a := deg_to_rad(lerpf(-72.0, -8.0, float(k) / 8.0))
			pts.append(tip + Vector2(cos(a), sin(a)) * r)
		var wave := Line2D.new()
		wave.points = pts
		wave.width = 2.5
		wave.default_color = Color(ball.r, ball.g, ball.b, 0.85 - float(i) * 0.3)
		wave.begin_cap_mode = Line2D.LINE_CAP_ROUND
		wave.end_cap_mode = Line2D.LINE_CAP_ROUND
		node.add_child(wave)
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
	match str(spec.shape):
		"hex":
			node.add_child(_hex_shape(box, spec.bg, spec.border))
		"cross":
			node.add_child(_cross_badge(box, spec.bg, spec.border))
		"antenna":
			node.add_child(_antenna(box, spec.bg, spec.border))
		_:
			node.add_child(_plate(box, spec.bg, spec.border, bool(spec.get("gloss", false))))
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
	mark.scale = Vector2(0.5, 0.5) if str(spec.shape) == "rect" else Vector2(0.7, 0.7)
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
	# 天线立起来之后，顶球闪两下（延迟到淡入结束再开始，别和上面那条抢 modulate）
	var extra := 0.0
	if id == Rules.HEADPHONES:
		extra = MARK_ANT_T
		var blink := create_tween()
		blink.tween_interval(MARK_IN * 0.7)
		blink.tween_property(mark, "modulate:a", 0.35, MARK_ANT_T * 0.30)
		blink.tween_property(mark, "modulate:a", 1.0, MARK_ANT_T * 0.25)
		blink.tween_property(mark, "modulate:a", 0.35, MARK_ANT_T * 0.30)
		blink.tween_property(mark, "modulate:a", 1.0, MARK_ANT_T * 0.15)
	await _tick(MARK_IN + MARK_HOLD + extra)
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

## 黄油：从使用者这边抛到对方左耳，落地后贴在对方身上常驻到开枪。
##
## 一条 tween_method 每帧算位置，不再是「两段直线拼一个 Λ」：
##   · 水平 from→to 匀速，竖直再叠一条 -ARC·4t(1-t) 的抛物线 → 顶点平滑，中间不会折一下；
##   · 自转匀速转满一整圈（360°）→ 终点角 = 起点角 -20°，落地那一下不会突然翻 160°；
##   · 前 15% 从 0.45 放到 1.0（像被从手里甩出去），后段再收到 BUTTER_SHRINK。
## 落地换装做到零闪：wad 和贴纸是同一套 _plate + _gloss，长得一模一样，
## 所以先把 mark 按落点的角度 / 尺寸摆好（a=1）再撤 wad，同一帧替身，看不出接缝。
func _fly_butter(actor: int) -> void:
	var other := 1 - actor
	var spec := _mark_spec(Rules.BUTTER)
	var box: Vector2 = spec.size
	var half := box * 0.5
	var from := _cat_center(actor) + Vector2(0, 24)
	var to_cat: Control = cat_player if other == Rules.PLAYER else cat_ai
	var to := to_cat.position + Vector2(spec.pos)      # 落点就跟贴纸位置对齐，别手写两份
	var rot0 := float(spec.rot)

	var wad := Panel.new()
	wad.size = box
	wad.pivot_offset = half
	wad.position = from - half
	wad.rotation_degrees = rot0
	wad.scale = Vector2.ONE * 0.45
	wad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := _flat(spec.bg, spec.border, 2)
	sb.set_corner_radius_all(7)
	wad.add_theme_stylebox_override("panel", sb)
	wad.add_child(_gloss(box, spec.bg))
	_root.add_child(wad)

	var tw := create_tween()
	tw.tween_method(_butter_at.bind(wad, from, to, half, rot0), 0.0, 1.0, BUTTER_FLY)
	await _tick(BUTTER_FLY)

	var mark := _spawn_mark(Rules.BUTTER, other)   # 先摆好替身，再撤 wad
	if mark == null:
		wad.queue_free()
		return
	mark.modulate.a = 1.0
	mark.scale = Vector2.ONE * BUTTER_SHRINK       # 接上 wad 的落点尺寸
	wad.queue_free()
	var settle := create_tween()
	settle.tween_property(mark, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await _tick(0.12)
	_marks[other].append(mark)       # 常驻在对方身上，直到某一方开枪

## 黄油飞行的每帧取位：t ∈ [0,1]。水平匀速 + 竖直抛物线（顶点在 t=0.5），自转匀速一整圈。
func _butter_at(t: float, wad: Panel, from: Vector2, to: Vector2, half: Vector2, rot0: float) -> void:
	var p := from.lerp(to, t)
	p.y -= BUTTER_ARC * 4.0 * t * (1.0 - t)              # 顶点抬 BUTTER_ARC，两端各自回到起 / 落点
	wad.position = p - half
	wad.rotation_degrees = rot0 + BUTTER_SPIN * t        # 匀速翻一整圈，终点角 = rot0
	var grow := clampf(t / 0.15, 0.0, 1.0)               # 起手 0.45 → 1.0：像被甩出去，不是凭空出现
	wad.scale = Vector2.ONE * lerpf(0.45, 1.0, grow) * lerpf(1.0, BUTTER_SHRINK, t * t)

## 开枪那一刻把身上的用牌标识收走：纸巾开完枪失效、口香糖的痕也到此为止。
## side < 0 表示两边都清（换局 / 重开）；给具体一边就只清那一边（开枪只结自己的账）。
func clear_item_marks(side := -1) -> void:
	var sides: Array = [Rules.PLAYER, Rules.AI] if side < 0 else [side]
	for s in sides:
		for node in _marks[int(s)]:
			_drop_mark(node)
		_marks[int(s)] = []

## 黄油的存亡由规则说了算：`battle.skip_next[side]` 为真 = 这一侧还被围着，标记留着；
## 为假 = 围困已经消费掉（它那一回合跳完了）或者重装解围了，耳朵上那块就该化掉。
## 每次 render 同步一遍，省得在各处演出里手写「什么时候该清黄油」。
func _sync_butter(battle: Battle) -> void:
	for side in 2:
		if bool(battle.skip_next[side]):
			continue                          # 还围着，留着
		var keep: Array = []
		var changed := false
		for node in _marks[side]:
			if not is_instance_valid(node):
				changed = true
				continue
			if str(node.get_meta("item_id", "")) == Rules.BUTTER:
				_drop_mark(node)              # 围困结束：黄油化掉
				changed = true
				continue
			keep.append(node)
		if changed:
			_marks[side] = keep

## 黄油化掉：围困被消费掉的那一刻演这一下 —— 抖两下（它确实「动过」），再压扁淡出。
##
## 节点先从 _marks 摘走再演：_sync_butter 是 render 里的同步兜底，留在册上会被它秒删，
## 玩家只看到一块黄油凭空不见。摘走之后 mark_count 立刻归零，测试里那些
## 「skip_next 置假 + _refresh() → 身上没记号」的同步断言照旧成立。
func play_butter_melt(side: int) -> void:
	var mark := _take_butter_mark(side)
	if mark == null:
		await get_tree().process_frame      # 本来就没贴（重装解围过 / anim 关着）
		return
	if not anim:
		_drop_mark(mark)
		await get_tree().process_frame
		return
	var base_y := mark.position.y
	var tw := create_tween()
	tw.tween_property(mark, "rotation_degrees", 9.0, 0.09)
	tw.tween_property(mark, "rotation_degrees", -7.0, 0.09)
	tw.parallel().tween_property(mark, "position:y", base_y + 5.0, 0.26)
	tw.parallel().tween_property(mark, "scale", Vector2(1.05, 0.88), 0.18)
	tw.tween_property(mark, "rotation_degrees", 0.0, 0.10)
	tw.parallel().tween_property(mark, "scale", Vector2(1.25, 0.12), BUTTER_MELT * 0.46)
	tw.parallel().tween_property(mark, "modulate:a", 0.0, BUTTER_MELT * 0.46)
	await tw.finished
	_drop_mark(mark)

## 把 side 身上那块黄油从 _marks 里摘出来（不 free），交给调用方去演。
func _take_butter_mark(side: int) -> Control:
	var keep: Array = []
	var found: Control = null
	for node in _marks[side]:
		if not is_instance_valid(node):
			continue
		if found == null and str(node.get_meta("item_id", "")) == Rules.BUTTER:
			found = node
			continue
		keep.append(node)
	_marks[side] = keep
	return found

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
		_root.add_child(label)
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
