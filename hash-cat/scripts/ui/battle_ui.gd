class_name BattleUI
extends Control
## 单局界面：血条 ×2 / 弹匣方块排 / 道具 2×3 / 演出文案 / 两发按钮 / 遮罩面板。
## 只做渲染与输入转发，不含任何规则判断。

signal shoot_requested(target: int)
signal item_requested(id: String)
signal overlay_pressed

var cat_player: CatView
var cat_ai: CatView

var _score_label: Label
var _live_label: Label
var _tell_label: Label
var _notice_label: Label
var _turn_label: Label
var _hint_label: Label
var _ai_items_label: Label
var _hp_bar: Array = []
var _hp_text: Array = []
var _cells: Array = []
var _item_buttons: Array = []
var _slot_ids: Array = []
var _shoot_enemy: Button
var _shoot_self: Button

var _overlay: Panel
var _overlay_title: Label
var _overlay_body: Label
var _overlay_button: Button

func _ready() -> void:
	size = Vector2(1280, 720)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()

func _build() -> void:
	_score_label = _make_label(Vector2(0, 10), Vector2(1280, 34), 24, HORIZONTAL_ALIGNMENT_CENTER)
	_score_label.text = "你 0 : 0 对面那只"

	cat_player = CatView.new()
	cat_player.position = Vector2(40, 26)
	cat_player.setup("你", Color(0.96, 0.64, 0.30), Color(0.50, 0.26, 0.08))
	add_child(cat_player)

	cat_ai = CatView.new()
	cat_ai.position = Vector2(1010, 26)
	cat_ai.setup("对面那只", Color(0.55, 0.57, 0.62), Color(0.20, 0.21, 0.26))
	add_child(cat_ai)

	_hp_bar.append(_make_bar(Vector2(50, 244), Vector2(212, 26)))
	_hp_bar.append(_make_bar(Vector2(1018, 244), Vector2(212, 26)))
	_hp_text.append(_make_label(Vector2(268, 240), Vector2(70, 30), 18, HORIZONTAL_ALIGNMENT_LEFT))
	_hp_text.append(_make_label(Vector2(944, 240), Vector2(70, 30), 18, HORIZONTAL_ALIGNMENT_RIGHT))

	_live_label = _make_label(Vector2(0, 60), Vector2(1280, 26), 18, HORIZONTAL_ALIGNMENT_CENTER)
	_live_label.add_theme_color_override("font_color", Color(0.72, 0.72, 0.78))

	_build_chamber()

	_tell_label = _make_label(Vector2(280, 292), Vector2(720, 64), 23, HORIZONTAL_ALIGNMENT_CENTER)
	_tell_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice_label = _make_label(Vector2(280, 358), Vector2(720, 52), 17, HORIZONTAL_ALIGNMENT_CENTER)
	_notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice_label.add_theme_color_override("font_color", Color(0.70, 0.70, 0.76))

	_turn_label = _make_label(Vector2(280, 412), Vector2(720, 26), 19, HORIZONTAL_ALIGNMENT_CENTER)
	_hint_label = _make_label(Vector2(50, 620), Vector2(520, 40), 15, HORIZONTAL_ALIGNMENT_LEFT)
	_hint_label.text = "道具不消耗行动权，用完仍须开一枪。"

	_ai_items_label = _make_label(Vector2(972, 300), Vector2(268, 96), 15, HORIZONTAL_ALIGNMENT_RIGHT)
	_ai_items_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ai_items_label.add_theme_color_override("font_color", Color(0.62, 0.62, 0.68))

	_build_items()
	_build_shoot_buttons()
	_build_overlay()

func _build_chamber() -> void:
	var cell_size := Vector2(72, 96)
	var gap := 10.0
	var count := Rules.CHAMBER_SIZE
	var total := float(count) * cell_size.x + float(count - 1) * gap
	var start_x := (1280.0 - total) * 0.5
	for i in count:
		var panel := Panel.new()
		panel.position = Vector2(start_x + float(i) * (cell_size.x + gap), 92)
		panel.size = cell_size
		add_child(panel)
		var label := Label.new()
		label.size = cell_size
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 20)
		panel.add_child(label)
		_cells.append({"panel": panel, "label": label})

func _build_items() -> void:
	_slot_ids.resize(Rules.MAX_ITEMS)
	_slot_ids.fill("")
	for i in Rules.MAX_ITEMS:
		var col := i % 3
		var row := i / 3
		var button := Button.new()
		button.position = Vector2(50 + col * 172, 448 + row * 86)
		button.size = Vector2(160, 74)
		button.add_theme_font_size_override("font_size", 16)
		button.pressed.connect(_on_item_pressed.bind(i))
		add_child(button)
		_item_buttons.append(button)

func _build_shoot_buttons() -> void:
	_shoot_enemy = Button.new()
	_shoot_enemy.text = "哈对方"
	_shoot_enemy.position = Vector2(860, 470)
	_shoot_enemy.size = Vector2(180, 78)
	_shoot_enemy.add_theme_font_size_override("font_size", 22)
	_shoot_enemy.pressed.connect(func() -> void: shoot_requested.emit(Rules.Target.ENEMY))
	add_child(_shoot_enemy)

	_shoot_self = Button.new()
	_shoot_self.text = "哈自己"
	_shoot_self.position = Vector2(1056, 470)
	_shoot_self.size = Vector2(180, 78)
	_shoot_self.add_theme_font_size_override("font_size", 22)
	_shoot_self.pressed.connect(func() -> void: shoot_requested.emit(Rules.Target.SELF))
	add_child(_shoot_self)

func _build_overlay() -> void:
	_overlay = Panel.new()
	_overlay.position = Vector2(330, 170)
	_overlay.size = Vector2(620, 340)
	_overlay.add_theme_stylebox_override("panel", _flat(Color(0.10, 0.10, 0.13, 0.97), Color(0.92, 0.72, 0.30), 2))
	_overlay.visible = false
	add_child(_overlay)

	_overlay_title = _make_label(Vector2(0, 40), Vector2(620, 50), 30, HORIZONTAL_ALIGNMENT_CENTER, _overlay)
	_overlay_body = _make_label(Vector2(40, 110), Vector2(540, 120), 20, HORIZONTAL_ALIGNMENT_CENTER, _overlay)
	_overlay_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_overlay_button = Button.new()
	_overlay_button.position = Vector2(210, 250)
	_overlay_button.size = Vector2(200, 60)
	_overlay_button.text = "下一局"
	_overlay_button.add_theme_font_size_override("font_size", 20)
	_overlay_button.pressed.connect(func() -> void: overlay_pressed.emit())
	_overlay.add_child(_overlay_button)

# ---------------------------------------------------------------- 渲染

func render(battle: Battle, score: Array, round_index: int) -> void:
	_score_label.text = "你 %d : %d 对面那只        第 %d 局" % [score[0], score[1], round_index]

	var rem := battle.remaining()
	_live_label.text = "本匣剩余：实弹 %d · 虚弹 %d" % [rem.live, rem.total - rem.live]

	for side in 2:
		var bar: ProgressBar = _hp_bar[side]
		bar.max_value = Rules.HP_MAX
		bar.value = battle.hp[side]
		_hp_text[side].text = "%d / %d" % [battle.hp[side], Rules.HP_MAX]

	_render_chamber(battle)
	_render_items(battle)

	var player_turn: bool = battle.state == Rules.State.ACTION_SELECT and battle.current == Rules.PLAYER
	_shoot_enemy.disabled = not player_turn
	_shoot_self.disabled = not player_turn
	_turn_label.text = "轮到你了：用道具，或者开一枪。" if player_turn else "对面那只正在动…"
	_apply_self_warning(battle.hp[Rules.PLAYER] <= 1)

func _render_chamber(battle: Battle) -> void:
	for i in _cells.size():
		var cell: Dictionary = _cells[i]
		var panel: Panel = cell.panel
		var label: Label = cell.label
		var is_current := i == battle.chamber_index
		var opened := i < battle.chamber_index
		var revealed: bool = is_current and battle.knows_current[Rules.PLAYER]
		var text := "?"
		var bg := Color(0.16, 0.16, 0.19)
		var border := Color(0.35, 0.35, 0.40)
		var width := 2

		if opened or revealed:
			var live: bool = battle.chamber[i] == Rules.Suit.LIVE
			text = "实" if live else "虚"
			bg = Color(0.52, 0.18, 0.18) if live else Color(0.20, 0.24, 0.32)
			border = Color(0.55, 0.22, 0.22) if live else Color(0.34, 0.40, 0.52)
		if is_current:
			border = Color(0.95, 0.78, 0.35)
			width = 3
		if opened and not is_current:
			bg = bg.darkened(0.35)
			border = border.darkened(0.3)

		panel.add_theme_stylebox_override("panel", _flat(bg, border, width))
		label.text = text
		label.add_theme_color_override("font_color", Color(0.92, 0.92, 0.95))

func _render_items(battle: Battle) -> void:
	var entries := battle.available_items(Rules.PLAYER)
	for i in _item_buttons.size():
		var button: Button = _item_buttons[i]
		if i < entries.size():
			var id: String = entries[i].id
			var count: int = entries[i].count
			var usable := battle.item_usable(Rules.PLAYER, id)
			button.text = "%s ×%d" % [Rules.item_name(id), count]
			button.disabled = not usable.ok
			button.tooltip_text = Rules.ITEM_DESC.get(id, "") if usable.ok else usable.reason
			_slot_ids[i] = id
		else:
			button.text = "空"
			button.disabled = true
			button.tooltip_text = ""
			_slot_ids[i] = ""

	var ai_entries := battle.available_items(Rules.AI)
	var parts: PackedStringArray = PackedStringArray()
	for entry in ai_entries:
		parts.append("%s×%d" % [Rules.item_name(entry.id), entry.count])
	_ai_items_label.text = "对面道具：" + ("、".join(parts) if parts.size() > 0 else "无")

func _apply_self_warning(warn: bool) -> void:
	if warn:
		_shoot_self.add_theme_stylebox_override("normal", _flat(Color(0.42, 0.12, 0.12), Color(1.0, 0.30, 0.30), 3))
		_shoot_self.add_theme_stylebox_override("hover", _flat(Color(0.50, 0.16, 0.16), Color(1.0, 0.40, 0.40), 3))
		_shoot_self.add_theme_stylebox_override("pressed", _flat(Color(0.36, 0.10, 0.10), Color(1.0, 0.30, 0.30), 3))
	else:
		_shoot_self.remove_theme_stylebox_override("normal")
		_shoot_self.remove_theme_stylebox_override("hover")
		_shoot_self.remove_theme_stylebox_override("pressed")

# ---------------------------------------------------------------- 演出

func show_tell(text: String, emotion: String) -> void:
	_tell_label.text = text
	cat_ai.set_emotion(emotion)

func show_notice(text: String) -> void:
	_notice_label.text = text

func set_player_emotion(emotion: String) -> void:
	cat_player.set_emotion(emotion)

func clear_tell() -> void:
	_tell_label.text = ""
	_notice_label.text = ""

# ---------------------------------------------------------------- 遮罩

func show_overlay(title: String, body: String, button_text: String) -> void:
	_overlay_title.text = title
	_overlay_body.text = body
	_overlay_button.text = button_text
	_overlay.visible = true

func hide_overlay() -> void:
	_overlay.visible = false

func overlay_visible() -> bool:
	return _overlay.visible

# ---------------------------------------------------------------- 控件工厂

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

func _make_bar(pos: Vector2, sz: Vector2) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.position = pos
	bar.size = sz
	bar.show_percentage = false
	bar.max_value = Rules.HP_MAX
	bar.value = Rules.HP_MAX
	bar.add_theme_stylebox_override("background", _flat(Color(0.14, 0.14, 0.17), Color(0.32, 0.32, 0.36), 1))
	bar.add_theme_stylebox_override("fill", _flat(Color(0.86, 0.30, 0.28), Color(0, 0, 0, 0), 0))
	add_child(bar)
	return bar

func _flat(bg: Color, border: Color, width: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(6)
	return sb

# ---------------------------------------------------------------- 输入

func _on_item_pressed(slot: int) -> void:
	var button: Button = _item_buttons[slot]
	if button.disabled:
		return
	var id: String = _slot_ids[slot]
	if id != "":
		item_requested.emit(id)
