class_name HouseHud
extends CanvasLayer
## HOUSE3D 的 2D 叠层，只有两件事：
##   1. 底部一条台词（3D 场景里仍然是零文字 —— 文字全在这个屏幕层上）
##   2. 两个「目标环」：点坦克 → 环出现 → 点环 = 开炮（两步确认，防手滑）
##
## 规矩：这里不认识规则（谁的血、该打谁、几条新鲜），只负责「显示」和
## 「把鼠标变成一次点击」；真正的 request_shoot / use_item 由 house_game.gd 调。
##
## 点击优先级（GUI 输入在 _unhandled_input 之前，所以天然抢在散牌前面）：
##   环亮着     → 点环 = 发射；点环外 / 右键 = 取消（吃掉）
##   点在坦克上 → 激活（吃掉）
##   其它       → 不 accept，继续流给 house_cards 的散牌逻辑
## 注意：**台词不吃点击**（原版就没有"跳过台词"），字在屏幕上时点环照样开炮。

# ╔══════════════════════════════════════════════════════════════════════╗
# ║  台词表 —— 想改词只改这个框，别的地方一个字都不用动。                 ║
# ║  空字符串 "" = 这一拍不出字幕。（%d / %s 由代码填，别删。）           ║
# ║                                                                      ║
# ║  这是**字幕**，不是按钮：原版（2D）也没有"跳过台词"，所以这里不吃任何  ║
# ║  点击 —— 点什么就落到什么上（环 / 坦克 / 卡牌），节奏靠节拍自己撑住。  ║
# ║                                                                      ║
# ║  人格：对面是猫。冷脸、极嚣张、不解释。一句 4–8 字，说清事就停。       ║
# ╚══════════════════════════════════════════════════════════════════════╝
const LINES := {
	&"entry":        ["请查阅知情协议……", "你来了，坐下吧"],
	&"reload":       ["看清楚：%d 发 —— %d 新鲜、%d 过期"],
	&"revived":      ["打起精神……", "别分心……"],
	&"aim_hint":     ["让我看看你有多大的胆子"],
	&"pick_target":  ["想清楚你的目标……"],
	&"your_turn":    ["现在，该你了", "轮到你了", "手别抖", "现在，冻手！"],
	&"ai_turn":      ["该我了"],
	&"no_items":     ["道具先欠着，试试手气", "桌上什么都没有 —— 这局拼的是运气"],
	&"ai_aim":       ["别动", "给我看过来","我会数到三"],
	&"hit":          ["过期薄荷的臭味", "这一下记住了", "疼吗，你还没到我手里呢"],
	&"blank":        ["运气挺好", "怎么是滚木", "哈！"],
	&"win":          ["匹配准确", "你赢了", "扣no抛瓦！"],
	&"lose":         ["你也没什么实力嘛", "放轻松，头晕是正常的"],
	&"last_two":     ["最后那两分，不再仁慈地给你机会……"],
	&"stack":        ["这么多道具，不使用的话，栈堆可是会溢出的"],
	## 被黄油围住、整个回合作废。**不说「谁被围住，这回合没了」** ——
	## 那是在念规则；黄油会糊在那一侧分数上、抖两下化掉，画面已经把事说完了。
	## 这里只要一声反应，节奏才跟得上（它被围时是它自己失态，你被围时是它在幸灾乐祸）。
	&"butter_skip":  ["哎呀……", "再无话说……", "哎呀呀……", "会好吃吗？"],
	## 结算抬升（三局打完 / 无尽收手，镜头慢慢抬到全景那一路上说的）。
	## 两句话一个意思：账已经记完了，这一段只是收尾。**不报输赢** ——
	## 幕上写着呢，台词再报一遍就成了复读。
	&"crane":        ["本次哈希校验改造完毕", "请你查收，再见"],
}

## 信息卡第三行：这一条永远不变，变了就是规则变了、该去改 2D。
const INFO_RULE := "过期打中谁，谁掉一分"

## 台词播完（自动淡出 / 被点掉都算）。
signal line_finished
## 鼠标点了坦克（说明玩家要开炮了 → house_game 打开目标环）。
signal tank_pressed
## 玩家点了某一个目标环：target = Rules.Target.ENEMY / SELF。
signal target_pressed(target: int)
## 环被取消（点环外 / 右键）。
signal targeting_canceled
## 遮罩上的按钮被点了（整场结算 → 再来一场）。
signal overlay_pressed
## 遮罩最底下那颗「回主界面」被点了（house_game 接到 request_home —— 和长按 Esc 同一条路）。
signal overlay_home_pressed
## 玩家在「选模式」卡里点了一项：0 = 经典三局 / 1 = 无尽。
signal choice_picked(index: int)

const TARGET_NONE := -1
## 结算幕最底下那颗按钮（第二颗：回主界面）的文案。
const OVERLAY_HOME_TEXT := "回主界面"
## 通关那一幕、主按钮被藏起来之后底下那句小字（落款，不是按钮）。
## 无尽轮不到它：收手 / 被打空都是「离席」，没有通关的意思，挂上会被读成「你赢了」。
const OVERLAY_NOTE_TEXT := "是时候试试鱼干加薄荷了！"

@export_group("台词条")
## 一秒钟打几个字（0 = 立刻整句出现）。
@export_range(0.0, 120.0, 1.0) var chars_per_sec := 34.0
## 打完停多久再自己收走（秒）。台词不能点掉（原版也没有跳过），所以这一项就是节奏。
@export_range(0.0, 20.0, 0.1) var hold_sec := 2.2
## 一句台词最少让玩家看多久（秒）—— say_wait() 据此等，别让信息一闪而过。
@export_range(0.0, 8.0, 0.1) var min_show := 1.2
## 淡入 / 淡出用多久。
@export var fade_in := 0.12
@export var fade_out := 0.20
## 条子的宽 / 高（像素）和离屏幕底部多远。高度够两行（22px 字 × 2 + 边距）。
@export var bar_size := Vector2(800, 72)
@export var bar_bottom := 48.0

@export_group("道具行（屏幕底部，玩家一侧）")
## 离屏幕底部多远（px）。默认在台词条上方。**只在鼠标指到道具时显示**。
@export var item_row_bottom := 180.0
## 名称字号 / 用法字号（用法比名称小一号，只占一行）。
@export var item_name_size := 26
@export var item_desc_size := 19
@export var item_row_hot := Color(1.0, 0.86, 0.55, 0.95)

@export_group("目标环")
## 环的半径（像素）和四根刻度的长度 / 离环多远。
@export var ring_radius := 46.0
@export var ring_tick := 16.0
@export var ring_gap := 12.0
## 悬停判定：鼠标离环心多近算「指到它」（环半径的倍数）。
@export_range(1.0, 3.0, 0.05) var ring_reach := 1.6
## 滞回：已经指着某个环时，要退到 ring_reach + 这个值之外才松开。
## 没有它，鼠标在环边缘一抖，炮口就跟着来回甩（锁定就废了）。
@export_range(0.0, 1.5, 0.05) var focus_reach_pad := 0.35
## 焦点排他：指着一个环时，另一个环压到多暗（1 = 不变）。
@export_range(0.0, 1.0, 0.01) var focus_dim := 0.5
## 环出现时的入场：从几倍收回来（1 = 不做动画）。
@export_range(1.0, 3.0, 0.05) var arm_scale := 1.9
## 入场用多久（秒）。
@export_range(0.05, 1.0, 0.01) var arm_pop := 0.18
## 锁上那一刻往外扩的一圈脉冲用多久（秒）。
@export_range(0.05, 1.5, 0.01) var focus_pulse := 0.25
## 悬停色 / 非悬停色。
@export var ring_color := Color(0.92, 0.88, 0.80, 1.0)
@export var ring_color_dim := Color(0.92, 0.88, 0.80, 0.35)
## 两个目标的锚点（世界坐标）：猫那侧 / 你这侧。默认悬在两侧牌的上一拳处。
@export var enemy_point := Vector3(0.02, 1.15, -0.20)
@export var self_point := Vector3(0.0, 0.67, 0.40)
## 想用节点当锚点就填这里（填了优先于上面的点）。
@export var enemy_node: NodePath = ^""
@export var self_node: NodePath = ^""

@export_group("坦克")
## 坦克车体节点（点它的屏幕范围 = 激活）。
@export var tank_node: NodePath = ^"../Room/TANK_Root"
## 可点矩形的**外扩余量（像素）**，给手抖留的。
##
## 为什么是「矩形 + 余量」而不是「圆 + 半径」：圆心只能取 `TANK_Root.global_position`，
## 而那个原点在**履带底面**（= 桌面），车体 ×1.3 之后中心还比它高 6.4 cm、半宽 0.237 m；
## 0.09 的圆只盖住车底中间一小块，车两侧 / 炮塔 / 炮管全在圈外 —— 测试的同学报
## 「坦克点选范围太有限」。而圆又**不能简单调大**：0.13 那版会盖住第 8 格牌的角
## （老 bug「选不到第八个格子」，见 tank_radius 那段）。矩形跟着车体轮廓走，
## 横宽竖窄，正好绕开那一排牌。
@export_range(0.0, 40.0, 1.0) var tank_hit_pad_px := 6.0
## **兜底**半径（米，按屏幕投影换算成像素）：只有拿不到车体网格、或车体有角跑到镜头
## 后面（投影会翻折）时才退回这个圆。正常情况下判定走 `tank_rect()`。
##
## **别再往回调大**：这个圆是**屏幕上的圆**，盖住牌就变成「点牌 → 激活坦克」。
## 实测（一次性探针，视口 1280×1280）：坦克圆心离第 8 格牌的**右后角**只有 154 px，
## 而 0.13 × 车体缩放 1.3 投出来是 157.5 px —— 那一个角正好落进圆里，
## 玩家点第 8 格牌时炮塔就抬起来了（玩家报的「选不到第八个格子」）。
## 0.09 投出 109 px，离牌角留 45 px（29%）余量。
@export_range(0.03, 0.5, 0.01) var tank_radius := 0.09

@export_group("信息卡（顶栏三行）")
## **已停用**（默认关）：3D 场景里已经有计分板了，左上角再挂三行常驻文字只会挡视线。
## 代码先留着（2D 那边还有一张同款卡），要开就把这里改 true。
@export var info_enabled := false
## 离屏幕左边 / 上边多远。
@export var info_left := 26.0
@export var info_top := 24.0
@export var info_fade := 0.22

@export_group("遮罩（终局 / 被救回来）")
## 压暗层的颜色 / 面板底色 / 边框。
@export var overlay_dim := Color(0.02, 0.03, 0.04, 0.74)
@export var overlay_bg := Color(0.07, 0.08, 0.10, 0.97)
@export var overlay_border := Color(0.92, 0.72, 0.30, 0.85)
## 面板尺寸（像素）。高度按结算正文 8 行算（6 行统计 + 落点句 + 空行）：
## 19px 字号约 198px，加标题 38 / **两颗按钮 46 + 38** / 三处间距 42 ≈ 364。
## ⚠️ 364 是「只有一颗按钮」时代的尺寸：再加一颗**必须**跟着加高，
##    不然 VBox 里 Body（EXPAND_FILL）会被压到 min size 以下，正文直接被裁掉。
@export var overlay_size := Vector2(560, 430)
## 「选模式」卡：半梦半醒时（黑幕还压着）用的那种，没有压暗层，只有一块板 + N 个按钮。
@export var choice_size := Vector2(620, 320)

@export_group("命中 / 黑屏")
## 命中那一拍：目标处白环炸开用多久（秒）/ 炸到几倍大。
@export_range(0.05, 1.0, 0.01) var hit_ring_t := 0.35
@export_range(1.0, 4.0, 0.05) var hit_ring_scale := 3.2
## 黑屏（只给"玩家被过期弹打中"用）：闭眼 / 全黑停 / 睁眼（秒）。
@export var black_in := 0.06
@export var black_hold := 0.10
@export var black_out := 0.18

# ╔══════════════════════════════════════════════════════════════════════╗
# ║  长按 Esc 的提示条：平时不画，按住才浮出来（和 2D 对局同一套语言）。   ║
# ╚══════════════════════════════════════════════════════════════════════╝
## 光条尺寸（像素）。3D 画面比 2D 大，所以比那边（200 × 4）宽一档。
const ESC_BAR := Vector2(260, 4)
## 提示文案。屋里要按住 2 秒，所以写「不放」比写「长按」更贴近手感。
const ESC_HINT_TEXT := "按住不放 · 回主界面"

var _root: Control = null
var _esc_label: Label = null      ## 长按 Esc 时浮出来的那条提示（平时不画，屏幕上零文字）
var _esc_track: ColorRect = null  ## 提示上面那条细轨：按住时被光条一点点填满
var _esc_fill: ColorRect = null   ## 光条本身，宽度 = 按住进度（填满就回主界面）
var _bar: Panel = null
var _label: Label = null
var _black: ColorRect = null
var _line_full := ""
var _reveal := 0.0
var _show_left := 0.0
var _showing := false
var _fading := false
var _shown_ms := 0               ## 这一句是什么时候出来的（line_age() 用）
var _armed := false
var _hover := TARGET_NONE
var _focus := TARGET_NONE        ## 锁上焦点的那个环（画脉冲用）
var _arm_t := 1.0                ## 入场动画进度 0→1（1.9× 收回 1.0×）
var _focus_t := 1.0              ## 锁定脉冲进度 0→1
var _tween: Tween = null
var _hint_on := false            ## 「现在能点车」的提示开着吗（只有鼠标真指到车上才画十字）
var _hint_t := 0.0               ## 提示相位（秒）—— 只用来让十字轻轻起伏
var _item_box: VBoxContainer = null   ## 底部那块：名称一行 + 用法一行（只有指到道具时才显示）
var _item_name: Label = null
var _item_desc: Label = null
var _item_flash_t := 0.0          ## > 0 = 「刚用过这张」，这段时间别被鼠标移开打断
var _cursor: int = -1            ## 上一次设的鼠标形状（Input.CursorShape；和 house_cards 不抢）
var _fx_target := TARGET_NONE    ## 命中白环炸在哪一**环**（Rules.Target，不是 Side）
var _fx_t := 1.0                 ## 白环进度 0→1（1 = 已经放完）
var _black_tw: Tween = null
var _info_bar: PanelContainer = null   ## 左上角信息卡（容器面板：板子跟着字长）
var _info: Label = null
var _info_tw: Tween = null
var _overlay: Control = null     ## 终局 / 被救回来遮罩
var _overlay_title: Label = null
var _overlay_body: Label = null
var _overlay_btn: Button = null
var _overlay_home: Button = null  ## 第二颗：回主界面（视觉上退一档，不抢「再来一场」）
var _overlay_note: Label = null   ## 通关那一幕底下那句小字（空串时 visible=false，不占位）
var _overlay_on := false
var _choice: Control = null       ## 「选模式」卡
var _choice_title: Label = null
var _choice_body: Label = null
var _choice_buttons: VBoxContainer = null
var _choice_locked: Array = []
var _choice_on := false


## 画环 + 收鼠标的那个满屏 Control（CanvasLayer 自己不能 _draw，借它一手）。
class HudRoot extends Control:
	var hud: HouseHud = null

	func _draw() -> void:
		if hud != null:
			hud.paint_rings(self)
			hud.paint_tank_hint(self)
			hud.paint_hit(self)

	func _gui_input(event: InputEvent) -> void:
		if hud != null:
			hud.handle_click(event, self)


func _ready() -> void:
	layer = 5
	_build()
	set_process(true)


func _build() -> void:
	_root = HudRoot.new()
	_root.hud = self
	_root.name = "HudRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_PASS   # 收到点击，但只吃自己那份
	add_child(_root)

	_bar = Panel.new()
	_bar.name = "LineBar"
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.add_theme_stylebox_override("panel", _flat(
		Color(0.05, 0.06, 0.08, 0.82), Color(0.92, 0.72, 0.30, 0.55), 1, 6))
	_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_bar.offset_left = -bar_size.x * 0.5
	_bar.offset_right = bar_size.x * 0.5
	_bar.offset_top = -bar_bottom - bar_size.y
	_bar.offset_bottom = -bar_bottom
	_root.add_child(_bar)

	_label = Label.new()
	_label.name = "Line"
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_label.offset_left = 18.0
	_label.offset_right = -18.0
	_label.offset_top = 8.0
	_label.offset_bottom = -8.0
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# 字体不覆盖：走 project 的 cat_theme（SystemFont = 微软雅黑），中文直接能出。
	_label.add_theme_font_size_override("font_size", 22)
	_label.add_theme_color_override("font_color", Color(0.96, 0.93, 0.86))
	_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	_label.add_theme_constant_override("outline_size", 6)
	_bar.add_child(_label)

	_bar.modulate = Color(1, 1, 1, 0)
	_bar.visible = false

	# 黑屏层：盖在台词条和环上面（后加的 child 画在上层），但不吃鼠标。
	# 只给「玩家被过期弹打中」那一拍用 —— 闭眼 → 全黑 → 睁眼。
	_black = ColorRect.new()
	_black.name = "Black"
	_black.color = Color(0.0, 0.0, 0.0, 0.0)
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_black.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_black)

	# 信息卡不建了：3D 有计分板，左上角再挂三行常驻文字只会挡视线。
	# （set_info / clear_info / info_text 都做了 null 保护，不建就是彻底不出现。）
	# 道具介绍：屏幕底部**名称一行 + 用法一行**（用法小一号、只占一行）。
	# 平时不显示（玩家不瞎），鼠标指到道具才冒出来。
	_item_box = VBoxContainer.new()
	_item_box.name = "ItemRow"
	_item_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_item_box.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_item_box.offset_top = -(item_row_bottom + 92.0)
	_item_box.offset_bottom = -item_row_bottom
	_item_box.alignment = BoxContainer.ALIGNMENT_END
	_item_box.add_theme_constant_override("separation", 2)
	_item_box.visible = false
	_root.add_child(_item_box)

	_item_name = _mk_item_label(item_name_size, item_row_hot)
	_item_box.add_child(_item_name)
	_item_desc = _mk_item_label(item_desc_size, item_row_hot)
	_item_desc.modulate = Color(1.0, 1.0, 1.0, 0.80)   ## 用法比名称暗一档
	_item_box.add_child(_item_desc)
	_build_choice()
	_build_overlay()
	_build_esc_hint()      # 最后建：长按提示要压在结算幕上面，结算时也能随时走


## 左上角信息卡：三行、不吃鼠标。装填时亮起来，局终收走。
## 用 PanelContainer 让板子自己跟着字长（写死宽高的 Panel 一旦换文案就露馅）。
func _build_info() -> void:
	_info_bar = PanelContainer.new()
	_info_bar.name = "InfoCard"
	_info_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_info_bar.add_theme_stylebox_override("panel", _flat(
		Color(0.05, 0.06, 0.08, 0.55), Color(0.92, 0.72, 0.30, 0.30), 1, 6))
	_info_bar.position = Vector2(info_left, info_top)
	_info_bar.visible = false
	add_child(_info_bar)

	var m := MarginContainer.new()
	m.name = "Pad"
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_theme_constant_override("margin_left", 12)
	m.add_theme_constant_override("margin_right", 14)
	m.add_theme_constant_override("margin_top", 8)
	m.add_theme_constant_override("margin_bottom", 9)
	_info_bar.add_child(m)

	_info = Label.new()
	_info.name = "Info"
	_info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.custom_minimum_size = Vector2(300, 0)
	_info.add_theme_font_size_override("font_size", 16)
	_info.add_theme_color_override("font_color", Color(0.92, 0.90, 0.84))
	_info.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	_info.add_theme_constant_override("outline_size", 4)
	m.add_child(_info)


## 长按 Esc 的那条提示：默认不画，按住到阈值才浮出来 —— 平时屏幕上零文字。
## 位置：台词条正上方（再往上就是道具介绍那一行，两处都不抢地方）。
func _build_esc_hint() -> void:
	var text_h := 26.0
	var gap := 4.0      ## 文字紧贴光条（往上留太多会撞到道具介绍那一行）
	## 台词条顶边再往上让 10px。屏上由下往上是：台词条(600~672) → 光条 → 文字 → 道具介绍(≤540)，
	## 这一条缝是固定的，整体往上一挪文字就会压到道具名。
	var edge := bar_bottom + bar_size.y + 10.0

	_esc_track = ColorRect.new()
	_esc_track.name = "EscTrack"
	_esc_track.color = Color(0.22, 0.23, 0.27, 0.85)
	_esc_track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_esc_track.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_esc_track.offset_left = -ESC_BAR.x * 0.5
	_esc_track.offset_right = ESC_BAR.x * 0.5
	_esc_track.offset_bottom = -edge
	_esc_track.offset_top = -(edge + ESC_BAR.y)
	_root.add_child(_esc_track)

	_esc_fill = ColorRect.new()
	_esc_fill.name = "EscFill"
	_esc_fill.color = Color(0.92, 0.72, 0.30)
	_esc_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_esc_fill.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_esc_fill.offset_left = -ESC_BAR.x * 0.5
	_esc_fill.offset_right = -ESC_BAR.x * 0.5   ## 宽度 0 起：set_esc_hint 里往右长出去
	_esc_fill.offset_bottom = -edge
	_esc_fill.offset_top = -(edge + ESC_BAR.y)
	_root.add_child(_esc_fill)

	_esc_label = Label.new()
	_esc_label.name = "EscHint"
	_esc_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_esc_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_esc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_esc_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_esc_label.text = ESC_HINT_TEXT
	# 字体不覆盖：走 project 的 cat_theme（SystemFont = 微软雅黑），中文直接能出。
	# 3D 背景有亮有暗，所以加描边 —— 和台词条同一手，不然白字会糊在墙上。
	_esc_label.add_theme_font_size_override("font_size", 15)
	_esc_label.add_theme_color_override("font_color", Color(0.72, 0.72, 0.78))
	_esc_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	_esc_label.add_theme_constant_override("outline_size", 4)
	_esc_label.offset_left = -160.0
	_esc_label.offset_right = 160.0
	_esc_label.offset_bottom = -(edge + ESC_BAR.y + gap)
	_esc_label.offset_top = -(edge + ESC_BAR.y + gap + text_h)
	_root.add_child(_esc_label)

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
	## 锚点在中下、左边固定，所以「长出去」= 改右边那个 offset。
	_esc_fill.offset_right = -ESC_BAR.x * 0.5 + ESC_BAR.x * clampf(progress, 0.0, 1.0)


## 遮罩：全屏压暗 + 一块面板 + 一个按钮。**只有按钮吃点击**，
## 所以遮罩出现时点别处等于没点（不会误开炮、不会漏给散牌）。
func _build_overlay() -> void:
	_overlay = Control.new()
	_overlay.name = "Overlay"
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.visible = false
	add_child(_overlay)

	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = overlay_dim
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(dim)

	var panel := Panel.new()
	panel.name = "Panel"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _flat(overlay_bg, overlay_border, 2, 10))
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -overlay_size.x * 0.5
	panel.offset_right = overlay_size.x * 0.5
	panel.offset_top = -overlay_size.y * 0.5
	panel.offset_bottom = overlay_size.y * 0.5
	_overlay.add_child(panel)

	var vb := VBoxContainer.new()
	vb.name = "Lines"
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	vb.offset_left = 26.0
	vb.offset_right = -26.0
	vb.offset_top = 24.0
	vb.offset_bottom = -22.0
	vb.add_theme_constant_override("separation", 14)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(vb)

	_overlay_title = Label.new()
	_overlay_title.name = "Title"
	_overlay_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_title.add_theme_font_size_override("font_size", 30)
	_overlay_title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.62))
	vb.add_child(_overlay_title)

	_overlay_body = Label.new()
	_overlay_body.name = "Body"
	_overlay_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_body.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_overlay_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_overlay_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_overlay_body.add_theme_font_size_override("font_size", 19)
	_overlay_body.add_theme_color_override("font_color", Color(0.92, 0.90, 0.86))
	vb.add_child(_overlay_body)

	_overlay_btn = Button.new()
	_overlay_btn.name = "Again"
	_overlay_btn.add_theme_font_size_override("font_size", 20)
	_overlay_btn.custom_minimum_size = Vector2(0, 46)
	_overlay_btn.focus_mode = Control.FOCUS_ALL
	_overlay_btn.pressed.connect(_on_overlay_button)
	vb.add_child(_overlay_btn)

	## 小字：**只在通关那一幕**用（主按钮被藏起来之后的那句落款）。
	## 空串时 visible = false，VBox 会自己跳过它 —— 其它三种幕的排版一毫米都不动。
	_overlay_note = Label.new()
	_overlay_note.name = "Note"
	_overlay_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_overlay_note.add_theme_font_size_override("font_size", 18)
	_overlay_note.add_theme_color_override("font_color", Color(0.74, 0.74, 0.80))
	_overlay_note.visible = false
	vb.add_child(_overlay_note)

	## 第二颗：**回主界面**。和「再来一场」同一个出口（house_game.request_home），
	## 但视觉上退一档 —— 结算幕的主语还是「再来一场」，回主界面是退路，不该抢焦点。
	## 以前这条路只有「长按 Esc 2 秒」，而提示条只在按住时才浮出来：
	## 玩家看到结算幕上只有一颗按钮，以为走不掉。
	_overlay_home = Button.new()
	_overlay_home.name = "Home"
	_overlay_home.add_theme_font_size_override("font_size", 17)
	_overlay_home.add_theme_color_override("font_color", Color(0.74, 0.74, 0.80))
	_overlay_home.custom_minimum_size = Vector2(0, 38)
	_overlay_home.focus_mode = Control.FOCUS_ALL
	_overlay_home.pressed.connect(_on_overlay_home)
	vb.add_child(_overlay_home)


## 一个扁平的 StyleBox（和 battle_ui.gd 的 _flat 一个路子）。
func _flat(bg: Color, border: Color, width: int, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(radius)
	return sb


# ---------------------------------------------------------------- 台词

## 放行名单。**不在这里 = 一辈子说不出**（LINES 里留着只是备查）。
## 经典：全套（含开荒教学 + 被救回来）
const SAY_KEYS_CLASSIC := [
	&"entry", &"revived", &"reload", &"aim_hint", &"pick_target",
	&"your_turn", &"ai_aim", &"hit", &"blank", &"win", &"lose", &"no_items",
	## 第 3 局（无 `cable_cut_at()` 即最后一局）开局那两句：规则说明挂在台词条上，
	## 因为 3D 里没有教程面板 —— 不念一遍，玩家不知道"最后两格回不上血"。
	&"last_two", &"stack", &"butter_skip",
	## 结尾那句（结算抬升时说）：三局打完和「被救回来」都要能说，所以放在这里。
	&"crane",
]

## 无尽：去掉「被救回来」和开荒教学 —— 无尽输一轮直接回起点，也没有新手可教。
const SAY_KEYS_ENDLESS := [
	&"entry", &"reload", &"your_turn", &"ai_aim", &"hit", &"blank", &"win", &"lose",
	&"no_items", &"butter_skip",
	## 无尽收手也是抬到全景结束的，那句结尾照样要有（见 SAY_KEYS_CLASSIC）。
	&"crane",
]

## 关掉 = 永远取池里第一条（测试 / 复现某句话 / 抓图时用；命令行 `--lines=first`）。
## 开着 = 洗牌袋轮转（见 _pick_line）。2026-12-05 曾被改成 false 求稳定，
## 结果一台词永远只有第一句 —— 玩家原话「怎么现在都是默认第一条」。
@export var random_lines := true

var _say_keys: Array = SAY_KEYS_CLASSIC
var _once_said := {}            ## key → true：这场已经说过了
var _round_once := {}           ## key → true：这一局已经说过了（换局清空）
var _cur_key: StringName = &""  ## 屏幕上这句是哪个 key
var _bag := {}                  ## key → Array[int]：洗牌袋（这一轮还没说过的下标）
var _last_pick := {}            ## key → 上一次抽到的下标（新袋子第一条要避开它）


## 切模式（house_game 在开局 / 换模式时调）。
func set_mode(endless: bool) -> void:
	_say_keys = SAY_KEYS_ENDLESS if endless else SAY_KEYS_CLASSIC


## 按台词表的键说一句。池里**抽一条**；不在放行名单 = 静默跳过。
func say(key: StringName, args := []) -> void:
	if not _say_keys.has(key) or not LINES.has(key):
		return
	var pool: Array = LINES[key]
	if pool.is_empty():
		return
	var text := _pick_line(key, pool)
	# 只有带 % 占位符的句子才格式化：以后给池子加短句（没有占位符）不会炸。
	if not args.is_empty() and text.contains("%"):
		text = text % args
	_cur_key = key
	say_text(text)


## 池里抽一条 —— **洗牌袋**，不是每次 randi()。
##
## 为什么不用「每次纯随机」：`your_turn` / `ai_aim` / `hit` / `blank` 都只有三条，
## 纯随机会连着说同一句，听起来是「它卡住了」，不是「它在换着说」。
## 洗牌袋：一轮把池子走完才重洗，且**新袋子的第一条避开刚说过的那条** ——
## 既有随机感，又能保证「每条都听得到」。
##
## random_lines = false 或池子只有一条 → 恒取第一条（测试 / 抓图可复现）。
func _pick_line(key: StringName, pool: Array) -> String:
	if not random_lines or pool.size() <= 1:
		return str(pool[0])
	var bag: Array = _bag.get(key, [])
	if bag.is_empty():
		bag = []
		for i in pool.size():
			bag.append(i)
		## Fisher-Yates（和 loader.gd 同一套写法，不引新随机源）
		for i in range(bag.size() - 1, 0, -1):
			var j := randi() % (i + 1)
			var t = bag[i]
			bag[i] = bag[j]
			bag[j] = t
		## 新袋子第一条不许是刚说过的那条（不然换袋那一刻就是一次重复）
		var last: int = int(_last_pick.get(key, -1))
		if bag.size() > 1 and int(bag[0]) == last:
			var k := 1 + randi() % (bag.size() - 1)
			var t2 = bag[0]
			bag[0] = bag[k]
			bag[k] = t2
		_bag[key] = bag
	var idx: int = int(bag.pop_front())
	_last_pick[key] = idx
	return str(pool[idx])


## 整场一次。
func say_once(key: StringName, args := []) -> void:
	if _once_said.has(key):
		return
	_once_said[key] = true
	say(key, args)


## 每局一次（house_game 在 _begin_round 里调 reset_round_once 清空）。
func say_round_once(key: StringName, args := []) -> void:
	if _round_once.has(key):
		return
	_round_once[key] = true
	say(key, args)


func reset_round_once() -> void:
	_round_once.clear()


func once_said(key: StringName) -> bool:
	return _once_said.has(key)


## 整场归零：**「再来一场」/ 测试重开必须调**，否则第二场一句教学都没有。
func reset_once() -> void:
	_once_said.clear()


## 屏幕上这句的 key（没在显示就是空）。自检 / 抓图靠它断言「说出口的是哪一句」。
func current_key() -> StringName:
	return _cur_key if _showing else &""


## 调试快进：台词瞬出瞬收。
##
## headless 自检 / 批量跑流程**只翻这一个开关**，别再各自去 set 三个参数 ——
## 那样测试和实机的台词节奏是两套，测出来的东西不代表画面。
## **不影响「说没说过」的记录**：once 标记该消耗还是消耗，否则测试和真机行为不一致。
func debug_fast() -> void:
	chars_per_sec = 0.0
	hold_sec = 0.0
	min_show = 0.0


## 直接说一句（调试 / 临时一句都走这个）。空串 = 这一拍不出字幕。
func say_text(text: String) -> void:
	var body := text.strip_edges()
	if body.is_empty():
		_hide_line(true)
		return
	_line_full = text
	# 台词日志：只在 debug 构建打（正式导出不刷屏）。查「第一局才提示」靠它。
	if OS.is_debug_build():
		print("[台词] " + text)
	_reveal = 0.0
	_showing = true
	_fading = false
	_shown_ms = Time.get_ticks_msec()
	_bar.visible = true
	_label.text = "" if chars_per_sec > 0.0 else text
	_show_left = hold_sec
	if chars_per_sec <= 0.0:
		_reveal = float(text.length())
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_bar.modulate = Color(1, 1, 1, 0)
	_tween = create_tween()
	_tween.tween_property(_bar, "modulate", Color(1, 1, 1, 1), maxf(fade_in, 0.01))


## 台词正在屏幕上吗（house_game 用它决定「这一下点击算跳过」）。
func is_showing() -> bool:
	return _showing


## 把当前这句**钉住**：不再按 hold_sec 自己消失，等 fade_line / clear 来收。
## 给「醒来」那一拍用 —— 那句「醒了？」必须和黑幕一起淡出，
## 不能在黑幕还没升起来的时候就被计时收走（玩家原话："字先没了"）。
func pin_line() -> void:
	if not _showing:
		return
	_show_left = 1.0e9


## 这一句已经在屏幕上多久了（秒；没在显示就返回很大，等于"随便切"）。
## HouseGame 靠它保证"字至少给玩家看一眼再切"—— 刚出来的字被运镜立刻抹掉，
## 那一句就等于没说过。
func line_age() -> float:
	if not _showing:
		return 999.0
	return float(Time.get_ticks_msec() - _shown_ms) / 1000.0


## 说一句并**等它读完**（自然淡出 / 被点掉 / 被下一句顶掉都算读完）。
##
## 为什么用轮询而不是 await line_finished：
##   line_finished 可能在我们挂上监听之前就发出了（空台词立刻收、chars_per_sec 极快），
##   那样就永远等不到 —— 这个坑在 house_game 的 placement_done 上已经踩过一次。
## 上限 = max(min_show, 这一句的打字时间) + hold_sec，所以永远不会卡死。
func say_wait(key: StringName, args := []) -> void:
	say(key, args)
	if not _showing:
		return
	var left := maxf(min_show, typing_time()) + hold_sec + 0.05
	while _showing and left > 0.0:
		await get_tree().process_frame
		left -= get_process_delta_time()


## 当前这句打完字要多久（秒；chars_per_sec = 0 → 0）。
func typing_time() -> float:
	if chars_per_sec <= 0.0:
		return 0.0
	return float(_line_full.length()) / chars_per_sec


## 立刻收走（换幕 / 换局时用）。
func clear() -> void:
	_hide_line(true)


func _hide_line(instant: bool) -> void:
	if not _showing:
		if instant:
			_bar.visible = false
		return
	_showing = false
	_fading = true
	if _tween != null and _tween.is_valid():
		_tween.kill()
	if instant or fade_out <= 0.0:
		_bar.visible = false
		_fading = false
		line_finished.emit()
		return
	_tween = create_tween()
	_tween.tween_property(_bar, "modulate", Color(1, 1, 1, 0), maxf(fade_out, 0.01))
	_tween.tween_callback(func() -> void:
		_bar.visible = false
		_fading = false
		line_finished.emit())


## 醒来那一拍：字幕跟着黑幕**一起淡出**（时长由外面给，见 house_game.wake_text_fade）。
## 和 _hide_line(false) 走同一条 tween 通道，只是时长不取 fade_out —— 这样才能和
## set_blackout(0.0, t) 同时归零：黑升起来的那一刻，字也刚好没了。
func fade_line(dur: float) -> void:
	if not _showing:
		_bar.visible = false
		return
	if dur <= 0.0:
		_hide_line(true)
		return
	_showing = false
	_fading = true
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_bar, "modulate", Color(1, 1, 1, 0), dur)
	_tween.tween_callback(func() -> void:
		_bar.visible = false
		_fading = false
		line_finished.emit())


func _process(delta: float) -> void:
	_tick_line(delta)
	_tick_rings(delta)
	_tick_fx(delta)
	_tick_item_flash(delta)
	_tick_cursor()


## 提示环的呼吸 / 命中白环的扩散 —— 都**不受 armed 影响**（环收掉了它们也可能还在放）。
func _tick_fx(delta: float) -> void:
	if _hint_on:
		_hint_t += delta
	var was := _fx_t
	if _fx_t < 1.0:
		_fx_t = minf(_fx_t + delta / maxf(hit_ring_t, 0.01), 1.0)
		if _fx_t >= 1.0:
			_fx_target = TARGET_NONE          ## 到点就清索引
	if _root != null and (_hint_on or was < 1.0):
		_root.queue_redraw()            ## 用 was：到点那一帧也要重画一次（画成空）


func _tick_line(delta: float) -> void:
	if not _showing or _fading:
		return
	if _reveal < float(_line_full.length()) and chars_per_sec > 0.0:
		_reveal = minf(_reveal + chars_per_sec * delta, float(_line_full.length()))
		_label.text = _line_full.substr(0, int(_reveal))
		if _reveal >= float(_line_full.length()):
			_show_left = hold_sec
		return
	_show_left -= delta
	if _show_left <= 0.0:
		_hide_line(false)


# ---------------------------------------------------------------- 目标环

## 打开 / 关掉目标环（关掉 = 顺手取消悬停）。
## 打开那一下从 arm_scale 收回来 = "焦点出现"（不是淡进来）。
func arm(on: bool) -> void:
	if _armed == on:
		return
	_armed = on
	_hover = TARGET_NONE
	_focus = TARGET_NONE
	_focus_t = 1.0
	_arm_t = 0.0 if on else 1.0
	if _root != null:
		_root.queue_redraw()


func is_armed() -> bool:
	return _armed


## 现在鼠标指着的那个目标（TARGET_NONE = 没指着）。
func hovered() -> int:
	return _hover


func _tick_rings(delta: float) -> void:
	if not _armed:
		return
	# 入场 / 锁定脉冲是逐帧动画，得自己推进（不然只在 hover 变化时才重画）。
	if _arm_t < 1.0:
		_arm_t = minf(_arm_t + delta / maxf(arm_pop, 0.01), 1.0)
	if _focus_t < 1.0:
		_focus_t = minf(_focus_t + delta / maxf(focus_pulse, 0.01), 1.0)
	var h := _hover_target_at(get_viewport().get_mouse_position())
	if h != _hover:
		_hover = h
		if h != TARGET_NONE:
			_focus = h
			_focus_t = 0.0
	_root.queue_redraw()


## 悬停判定（带滞回）：进环用 ring_reach，出环要退到 ring_reach + focus_reach_pad。
## 和 ring_target_at()（点击判定，永远用紧的那个半径）分开：点击要准，悬停要稳。
func _hover_target_at(screen: Vector2) -> int:
	var reach := ring_reach
	if _hover != TARGET_NONE:
		reach += focus_reach_pad
	var best := TARGET_NONE
	var best_d := ring_radius * reach
	for side in 2:
		var p := ring_screen(side)
		if p == Vector2.INF:
			continue
		var d := p.distance_to(screen)
		if d <= best_d:
			best_d = d
			best = side
	return best


## 环画在哪（把 3D 锚点投到屏幕上）。
##
## 三层叠起来才是「焦点」：入场缩放（啪地出现）→ 悬停高光（变亮 / 变粗 / 弹一点 / 加十字）
## → 锁定脉冲（从环心往外扩一圈淡掉）。指着某一个时，另一个压暗（焦点排他）。
func paint_rings(c: Control) -> void:
	if not _armed:
		return
	var pop := _arm_pop_scale()
	for side in 2:
		var p := ring_screen(side)
		if p == Vector2.INF:
			continue
		var on := _hover == side
		var col := ring_color if on else ring_color_dim
		if _hover != TARGET_NONE and not on:
			col.a *= focus_dim
		var width := 2.0 if on else 1.2
		var r := ring_radius * pop * (1.06 if on else 1.0)
		c.draw_arc(p, r, 0.0, TAU, 64, col, width, true)
		for k in 4:
			var a := TAU * float(k) / 4.0 + PI * 0.25
			var d := Vector2(cos(a), sin(a))
			c.draw_line(p + d * (r + ring_gap), p + d * (r + ring_gap + ring_tick), col, width, true)
		if on:
			c.draw_line(p - Vector2(5, 0), p + Vector2(5, 0), col, 1.0, true)
			c.draw_line(p - Vector2(0, 5), p + Vector2(0, 5), col, 1.0, true)
	# 锁上那一刻：从环心往外扩的一圈，focus_pulse 秒淡掉。
	if _focus != TARGET_NONE and _focus_t < 1.0:
		var fp := ring_screen(_focus)
		if fp != Vector2.INF:
			var pc := ring_color
			pc.a = ring_color.a * (1.0 - _focus_t) * 0.7
			var pr := ring_radius * (1.0 + 0.55 * _focus_t)
			c.draw_arc(fp, pr, 0.0, TAU, 64, pc, 2.0, true)


## 入场缩放：arm_scale（1.9×）收回 1.0×，末端轻轻过冲一点（0.94）再落定 —— "啪"地出现。
func _arm_pop_scale() -> float:
	var t := clampf(_arm_t, 0.0, 1.0)
	if t >= 1.0:
		return 1.0
	if t < 0.65:
		return lerpf(arm_scale, 0.94, t / 0.65)
	return lerpf(0.94, 1.0, (t - 0.65) / 0.35)


## 屏幕上这一点指着哪个环（够近才算；两个都够近取更近的）。
func ring_target_at(screen: Vector2) -> int:
	if not _armed:
		return TARGET_NONE
	var best := TARGET_NONE
	var best_d := ring_radius * ring_reach
	for side in 2:
		var p := ring_screen(side)
		if p == Vector2.INF:
			continue
		var d := p.distance_to(screen)
		if d <= best_d:
			best_d = d
			best = side
	return best


## 某侧环心的屏幕坐标（在相机背后 → Vector2.INF）。公开给 driver / 自检用。
func ring_screen(target: int) -> Vector2:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return Vector2.INF
	var p := _anchor(target)
	if cam.is_position_behind(p):
		return Vector2.INF
	return cam.unproject_position(p)


## 某一环锚点的世界坐标（填了节点就用节点，否则用导出的点）。
## **参数是 Rules.Target 语义**：0 = 对面环（enemy_node / enemy_point）、
## 1 = 自己环（self_node / self_point）—— **不是 Rules.Side**（0 = 玩家 / 1 = 猫）。
## 两者的数字撞车但含义相反，转换一律走 Rules.ring_of。
func _anchor(target: int) -> Vector3:
	var path := enemy_node if target == 0 else self_node
	if path != ^"":
		var n := get_node_or_null(path) as Node3D
		if n != null:
			return n.global_position
	return enemy_point if target == 0 else self_point


## 某侧"焦点"的世界坐标：炮塔锁定用它（和画环用同一个锚点，所以锁到的就是看到的）。
func aim_point(target: int) -> Vector3:
	return _anchor(target)


# ---------------------------------------------------------------- 提示 / 命中 / 黑屏

## 打开 / 关掉「现在能点车」的提示。**零文字** —— 3D 场景里一个字都不加。
const HouseItems := preload("res://scripts/scene3d/house_items.gd")


## 鼠标指到哪个道具 → 屏幕底部显示「名称」+「用法」（两行，用法小一号）。
## 空串 = 收起。**平时不显示**：玩家不瞎，指到才说。
func set_item_focus(id: String) -> void:
	if _item_box == null:
		return
	var info := HouseItems.info_of(id)
	if info.is_empty():
		if _item_flash_t > 0.0:
			return              ## 刚用过、正亮着：别被鼠标移开打断
		_item_box.visible = false
		return
	_item_name.text = str(info[0])
	_item_desc.text = str(info[1]) if info.size() > 1 else ""
	_item_desc.visible = _item_desc.text != ""
	_item_box.visible = true


## 用掉一张道具：底部「名称 + 用法」亮 hold 秒再自己收。
## 为什么要有：牌一收走，屏幕上什么都没发生 —— 玩家不知道它生效了（这就是「道具没效果」）。
func flash_item(id: String, hold := 1.8) -> void:
	set_item_focus(id)
	_item_flash_t = hold
	if _item_box != null:
		_item_box.visible = true


func _tick_item_flash(delta: float) -> void:
	if _item_flash_t <= 0.0:
		return
	_item_flash_t = maxf(_item_flash_t - delta, 0.0)
	if _item_flash_t <= 0.0 and _item_box != null:
		_item_box.visible = false


## 底部道具介绍用的小标签（居中 + 描边，暗场景也读得清）。
func _mk_item_label(fs: int, col: Color) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	l.add_theme_constant_override("outline_size", 5)
	return l


## 注意：打开 ≠ 屏幕上立刻有圈。只有鼠标**真的指到车身上**才画那个十字
## （以前是一圈常亮的呼吸环，自己在那儿动，难看还抢目标环的戏）。
func set_tank_hint(on: bool) -> void:
	if _hint_on == on:
		return
	_hint_on = on
	if on:
		_hint_t = 0.0
	if _root != null:
		_root.queue_redraw()


func tank_hint_on() -> bool:
	return _hint_on


## 鼠标现在是不是指在车身上（可点范围内）。
func hovering_tank() -> bool:
	if not _hint_on or _armed or _overlay_on:
		return false
	return in_tank(get_viewport().get_mouse_position())


## 「现在能点车」的提示：**鼠标指到车上**才在车身上画一个小十字。
## armed 之后立刻不画（目标环已经出来了，再指车就是多余）。
func paint_tank_hint(_c: Control) -> void:
	# **画面上不画任何东西**：车身上的圆环 / 十字都删了（用户要求连十字一起省掉）。
	# 「现在能点车」这件事只由鼠标指针自己说 —— 指到车上变手形，见 _tick_cursor()。
	# 函数壳留着，是因为 HudRoot._draw() 还挂在这儿；要恢复视觉提示就填这里。
	pass



## 鼠标形状：指到车上是手、指到环上是手，其它是箭头。只在变化时才设，
## 免得每帧跟别处抢默认光标。
## 注意枚举是 Input.CursorShape（不是 Control.CursorShape）：set_default_cursor_shape 只收前者。
func _tick_cursor() -> void:
	if input_blocked:
		return          ## 合同在管光标，别抢
	var mouse := get_viewport().get_mouse_position()
	var want: Input.CursorShape = Input.CURSOR_ARROW
	if _overlay_on:
		want = Input.CURSOR_ARROW
	elif _armed:
		want = Input.CURSOR_POINTING_HAND if ring_target_at(mouse) != TARGET_NONE else Input.CURSOR_ARROW
	elif hovering_tank():
		want = Input.CURSOR_POINTING_HAND
	if want != _cursor:
		_cursor = want
		Input.set_default_cursor_shape(want)


## 命中：在**被打中的那一环**炸开一个白环。
## 对齐 2D 的 HIT_T（"白环炸开 + 目标抖一下"）—— 3D 里"抖一下"由相机的震屏负责。
func flash_hit(target: int) -> void:
	_fx_target = target
	_fx_t = 0.0
	if _root != null:
		_root.queue_redraw()


func paint_hit(c: Control) -> void:
	if _fx_target == TARGET_NONE:
		return
	if _fx_t >= 1.0:
		_fx_target = TARGET_NONE          ## 状态坏了：清掉，别画
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var w := _anchor(_fx_target)
	if cam.is_position_behind(w):
		return
	var col := ring_color
	col.a = (1.0 - _fx_t) * 0.9
	var r := ring_radius * (1.0 + (hit_ring_scale - 1.0) * _fx_t)
	c.draw_arc(cam.unproject_position(w), r, 0.0, TAU, 64, col, 2.0, true)


## 白环 / 悬停 / 焦点全部收掉（黑幕上来、换局、结算时用）。
## 为什么要它：环的 alpha 到 0 之后**画布还留着最后一帧**，不重画就一直挂在那儿。
func clear_fx() -> void:
	_fx_target = TARGET_NONE
	_fx_t = 1.0
	_hover = TARGET_NONE
	_focus = TARGET_NONE
	if _root != null:
		_root.queue_redraw()


## 黑屏到 a（0 = 透明，1 = 全黑），用 t 秒（0 = 立刻）。
## **只给「玩家被过期弹打中」用**：闭眼 → 全黑停一拍 → 睁眼（睁眼那一拍相机在抖）。
func set_blackout(a: float, t := 0.0) -> void:
	if _black == null:
		return
	if _black_tw != null and _black_tw.is_valid():
		_black_tw.kill()
	var to := clampf(a, 0.0, 1.0)
	if t <= 0.0:
		_black.color.a = to
		return
	_black_tw = create_tween()
	_black_tw.tween_property(_black, "color:a", to, t)


func blackout_alpha() -> float:
	return 0.0 if _black == null else _black.color.a


# ---------------------------------------------------------------- 信息卡

## 写信息卡（三行）：局号 / 本次装填配比 / 掉血规则。
## 前两行是「本局事实」（规则层给的），第三行是常量 —— 不看计分板也知道打中谁掉血。
func set_info(round_text: String, ammo_text: String) -> void:
	if not info_enabled or _info == null or _info_bar == null:
		return
	_info.text = "%s\n%s\n%s" % [round_text, ammo_text, INFO_RULE]
	if _info_bar.visible:
		return                                   # 已经亮着：换字就行，不用再淡入一次
	_info_bar.visible = true
	if _info_tw != null and _info_tw.is_valid():
		_info_tw.kill()
	_info_bar.modulate = Color(1, 1, 1, 0)
	_info_tw = create_tween()
	_info_tw.tween_property(_info_bar, "modulate", Color(1, 1, 1, 1), maxf(info_fade, 0.01))


## 局终 / 结算：把信息卡收走（下一局重新写）。
func clear_info() -> void:
	if _info_tw != null and _info_tw.is_valid():
		_info_tw.kill()
	if _info_bar != null:
		_info_bar.visible = false
	if _info != null:
		_info.text = ""


## 信息卡现在写的什么（自检 / 冒烟断言用；没显示就是空串）。
func info_text() -> String:
	if _info == null or _info_bar == null or not _info_bar.visible:
		return ""
	return _info.text


# ---------------------------------------------------------------- 遮罩

## 终局 / 被救回来的遮罩。**只有按钮吃点击**：点别处等于没点。
##
## `show_primary` = 主按钮（「再来一场」）露不露；`note` = 主按钮下面那行小字。
## 两个都有默认值 —— `stage_lab` 那种只传三个参数的老调用点一个字都不用改。
func show_overlay(title: String, body: String, button: String,
		show_primary := true, note := "") -> void:
	if _overlay == null:
		return
	_overlay_title.text = title
	_overlay_body.text = body
	_overlay_btn.text = button
	## 通关 / 收手那一幕：主按钮藏起来，幕上只留「回主界面」。
	## VBox 会自己跳过不可见的子节点 → Body（EXPAND_FILL）反而多出 46+14px，
	## 所以藏按钮不会把正文挤小，小字那 22+14px 也有地方站（面板不用加高）。
	_overlay_btn.visible = show_primary
	if _overlay_note != null:
		_overlay_note.text = note
		_overlay_note.visible = not note.strip_edges().is_empty()
	if _overlay_home != null:
		_overlay_home.text = OVERLAY_HOME_TEXT
	_overlay_on = true
	arm(false)
	set_tank_hint(false)
	_overlay.visible = true
	_overlay.modulate = Color(1, 1, 1, 0)
	var tw := create_tween()
	tw.tween_property(_overlay, "modulate", Color(1, 1, 1, 1), 0.18)
	## 焦点只给**看得见**的那一颗：藏在幕上的主按钮如果还拿着焦点，
	## 键盘 / 手柄按确认会像「没反应」（焦点在隐形控件上，回调的是一条断路）。
	if _overlay_btn.visible:
		_overlay_btn.grab_focus()
	elif _overlay_home != null:
		_overlay_home.grab_focus()
	if _root != null:
		_root.queue_redraw()


func hide_overlay() -> void:
	_overlay_on = false
	if _overlay != null:
		_overlay.visible = false
	if _overlay_btn != null and _overlay_btn.has_focus():
		_overlay_btn.release_focus()
	if _overlay_home != null and _overlay_home.has_focus():
		_overlay_home.release_focus()


func overlay_visible() -> bool:
	return _overlay_on


## 结算幕的主按钮（「再来一场」）现在看得见吗？
## 通关 / 无尽收手那两幕它是藏起来的，幕上只留「回主界面」。
## `--auto3d` 冒烟据此决定点哪一颗（点一颗藏着的不算验证）。
func overlay_primary_visible() -> bool:
	return _overlay_btn != null and _overlay_btn.visible


## 小字（只有通关那一幕有；其它幕是空串 = 不显示）。
func overlay_note_text() -> String:
	if _overlay_note == null or not _overlay_note.visible:
		return ""
	return _overlay_note.text


## 结算正文**打完了**吗（逐行打字动画结束）。
## 抓图 / 冒烟用：`show_terminal_result` 刚摆出来那一刻只有标题，
## 拍早了等于拍了个空屏 —— 等这个变 true 再按快门。
## `visible_characters = -1` 是「全部可见」（有别的路径会把遮罩正文整段铺开）；
## 正常打完是 == text.length()。
func overlay_typing_done() -> bool:
	if _overlay_body == null:
		return false
	var shown := _overlay_body.visible_characters
	return shown < 0 or shown >= _overlay_body.text.length()


func _on_overlay_button() -> void:
	if not _overlay_on:
		return
	overlay_pressed.emit()


## 第二颗按钮（回主界面）：只发信号，走不走由 house_game 决定
## （那边 request_home() 自带 _leaving 防重入，而且管着菜单曲和切场景）。
func _on_overlay_home() -> void:
	if not _overlay_on:
		return
	overlay_home_pressed.emit()


# ---------------------------------------------------------------- 选模式卡

## 一块面板 + N 个按钮。锁住的项**不禁用**（禁用就点不出提示了），
## 而是灰掉 + 后缀「未解锁」，点它只出一句话。
func _build_choice() -> void:
	_choice = Control.new()
	_choice.name = "Choice"
	_choice.set_anchors_preset(Control.PRESET_FULL_RECT)
	_choice.mouse_filter = Control.MOUSE_FILTER_STOP
	_choice.visible = false
	add_child(_choice)

	var panel := Panel.new()
	panel.name = "Panel"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _flat(overlay_bg, overlay_border, 2, 10))
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -choice_size.x * 0.5
	panel.offset_right = choice_size.x * 0.5
	panel.offset_top = -choice_size.y * 0.5
	panel.offset_bottom = choice_size.y * 0.5
	_choice.add_child(panel)

	var vb := VBoxContainer.new()
	vb.name = "Lines"
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	vb.offset_left = 28.0
	vb.offset_right = -28.0
	vb.offset_top = 26.0
	vb.offset_bottom = -24.0
	vb.add_theme_constant_override("separation", 12)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(vb)

	_choice_title = Label.new()
	_choice_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_choice_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_choice_title.add_theme_font_size_override("font_size", 28)
	_choice_title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.62))
	vb.add_child(_choice_title)

	_choice_body = Label.new()
	_choice_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_choice_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_choice_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_choice_body.add_theme_font_size_override("font_size", 17)
	_choice_body.add_theme_color_override("font_color", Color(0.86, 0.82, 0.74))
	vb.add_child(_choice_body)

	_choice_buttons = VBoxContainer.new()
	_choice_buttons.add_theme_constant_override("separation", 10)
	vb.add_child(_choice_buttons)


## 摆出「这一桌怎么算」。locked 里的下标会灰掉（点它只给一句提示）。
func show_choice(title: String, body: String, options: PackedStringArray, locked: Array = []) -> void:
	if _choice == null:
		return
	_choice_title.text = title
	_choice_body.text = body
	_choice_locked = locked.duplicate()
	for c in _choice_buttons.get_children():
		_choice_buttons.remove_child(c)
		c.queue_free()
	for i in options.size():
		var locked_i := _choice_locked.has(i)
		var b := Button.new()
		b.text = options[i] + ("　· 未解锁" if locked_i else "")
		b.add_theme_font_size_override("font_size", 20)
		b.custom_minimum_size = Vector2(0, 54)
		b.focus_mode = Control.FOCUS_ALL
		b.modulate = Color(1, 1, 1, 0.45) if locked_i else Color(1, 1, 1, 1)
		b.pressed.connect(_on_choice_button.bind(i))
		_choice_buttons.add_child(b)
	_choice_on = true
	arm(false)
	set_tank_hint(false)
	_choice.visible = true
	_choice.modulate = Color(1, 1, 1, 0)
	var tw := create_tween()
	tw.tween_property(_choice, "modulate", Color(1, 1, 1, 1), 0.22)
	if _choice_buttons.get_child_count() > 0:
		(_choice_buttons.get_child(0) as Button).grab_focus()
	if _root != null:
		_root.queue_redraw()


func hide_choice() -> void:
	_choice_on = false
	if _choice != null:
		_choice.visible = false


## 醒来那一拍：选项面板跟着黑幕**一起淡出**（不是啪一下消失，玩家原话：
## 「醒来应该是字跟黑幕一起淡出，而不是字先没了」）。
## 时长由外面给（house_game.wake_text_fade）；调用瞬间就不再吃点击。
func fade_choice(dur: float) -> void:
	_choice_on = false
	if _choice == null or not _choice.visible:
		return
	if dur <= 0.0:
		_choice.visible = false
		_choice.modulate = Color(1, 1, 1, 1)
		return
	var tw := create_tween()
	tw.tween_property(_choice, "modulate", Color(1, 1, 1, 0), dur)
	tw.tween_callback(func() -> void: _choice.visible = false)


func choice_visible() -> bool:
	return _choice_on


## 某一行叫什么（自检用）。
func choice_option_text(i: int) -> String:
	if _choice_buttons == null or i < 0 or i >= _choice_buttons.get_child_count():
		return ""
	return (_choice_buttons.get_child(i) as Button).text


func _on_choice_button(i: int) -> void:
	if not _choice_on:
		return
	if _choice_locked.has(i):
		say_text("先通关经典三局。")
		return
	choice_picked.emit(i)


# ---------------------------------------------------------------- 结算终端

## 一整场的结算：终端味道的逐行打字。
## ⚠️ 文案里**不许出现「 : 」**（自检 test_house3d 第 179 行盯着这一条：结算幕不写比分）。
## ⚠️ **不写局数 / 每局血量**：板子上一直亮着，结算再报一遍是噪音（玩家原话：
##    「不需要提醒每局的血量……玩家玩的时候不瞎」）。
## 头两句是胜负各自的落点。「终局对决」= 经典第 3 局，这个不用传参：match.gd 的
## on_round_ended 里 failed 只在「不能救」的那一局成立（第 3 局断缆），前两局输了
## 走 revived（被救回来重打），根本到不了这里。
## **无尽也走这块幕**，两个出口：收手（cleared / failed 都是假）/ 被打空（failed）。
## 以前无尽输了黑 0.35s 归零、屏幕上什么都不留 → 玩家原话「无尽模式无法结算」。
## 落点句里带「撑到第 N 轮」：无尽没有局数可报，轮次就是它的成绩。
func show_terminal_result(stats: Dictionary) -> void:
	if _overlay == null:
		return
	var kind := "终局"
	var lead := ""
	## 无尽没有「通关」：出口只有两个 —— 收手离席 / 被打空，两种都带「撑到第 N 轮」。
	var endless := bool(stats.get("endless", false))
	var rounds_done := int(stats.get("rounds", 0))
	if bool(stats.get("cleared", false)):
		kind = "恭喜"
		lead = "你获得了本场所有鱼干！"
	elif endless:
		if bool(stats.get("failed", false)):
			kind = "哈尽了"
			lead = "你撑到了第 %d 轮，然后被击飞" % rounds_done
		else:
			kind = "收手"
			lead = "你带着第 %d 轮的战绩离席" % rounds_done
	elif bool(stats.get("failed", false)):
		kind = "哈尽了"
		lead = "你在终局对决中遗憾被击飞"
	var serial := int(stats.get("serial", 0))
	var head := kind
	if serial > 0:
		head = "#%d · %s" % [serial, kind]
	var rows := PackedStringArray()
	if not lead.is_empty():
		rows.append(lead)
		rows.append("")            ## 空一行：落点句和战绩表分开，别糊成一块
	# 四行，一行只讲一件事。以前是六行、而且全是「A × B」的并列结构，
	# 主语还在「开枪 / 自己 / 你」之间来回跳 —— 玩家原话「很杂，没有特别突出」。
	# 现在主语统一成「你」，唯一带方向的是「最大分差」（括号里说谁领先）。
	#
	# ⚠️「有效的过期」不是笔误：这个游戏里 **过期才是实弹**（Rules.Suit：
	#    FRESH 新鲜 = 空包弹，EXPIRED 过期 = 有杀伤）。所以 expired 就是真弹发数。
	var fav: Array = stats.get("fav_item", [])
	var fav_line := "你一件道具都没碰"
	if fav.size() == 2:
		fav_line = "最喜欢 %s 的味道，触摸 %d 次" % [str(fav[0]), int(fav[1])]
	var gap := int(stats.get("lead_max", 0))
	var gap_line := "最大分差 0（不哈伯仲）"
	if gap > 0:
		gap_line = "最大分差 %d（%s领先）" % [gap, "你" if bool(stats.get("lead_you", false)) else "它"]
	rows.append_array(PackedStringArray([
		"坦克 %d 发 · 有效的过期 %d 次" % [
			int(stats.get("shots", 0)), int(stats.get("expired", 0))],
		fav_line,
		gap_line,
		"本场用时 %s" % str(stats.get("time", "0:00")),
	]))
	var text := "\n".join(rows)
	## 幕的形状由**结果**决定，不由调用方决定 —— house_game 那两处调用一个字都不用改：
	##   通关（cleared）        → 主按钮藏起来，只留「回主界面」+ 底下那句小字
	##   判负（failed）        → 保住「再来一场」这条主路（玩家输了一定还想再来）
	##   无尽收手（都不是）      → 也藏主按钮：收手 = 主动离席，回主界面才是出口
	##   无尽被打空（failed）   → 同上，给「再来一场」
	## 判据就是上面那两行已经算好的 cleared / failed，不多引入一个参数。
	var is_failed := bool(stats.get("failed", false))
	var note := "" if is_failed or not bool(stats.get("cleared", false)) else OVERLAY_NOTE_TEXT
	show_overlay(head, text, "再来一场", is_failed, note)
	# 逐行打出来（终端味）。自检只等 overlay_visible()，不等这个动画。
	var total := text.length()
	_overlay_body.visible_characters = 0
	var tw := create_tween()
	tw.tween_property(_overlay_body, "visible_characters", total,
		minf(0.35 + 0.09 * float(total), 2.4))


# ---------------------------------------------------------------- 鼠标

## 合同没签之前：HUD 一个点击都不接（连「点坦克」都不算）。
## 用 mouse_filter = IGNORE 比在 handle_click 里 return 更彻底：GUI 阶段就不派发给它。
var input_blocked := false
## 合同期间：HUD 自己不干活，但**仍然接住点击**，转给合同。
signal contract_click(pos: Vector2)


## 合同期间把 HUD 变成「不存在」，签完再放开。
func set_blocked(v: bool) -> void:
	input_blocked = v


## 只在 _gui_input 里被 HudRoot 调：认领这一下点击（认领了就 accept）。
func handle_click(event: InputEvent, c: Control) -> void:
	if input_blocked:
		var mb2 := event as InputEventMouseButton
		if mb2 != null and mb2.pressed and mb2.button_index == MOUSE_BUTTON_LEFT:
			contract_click.emit(mb2.position)     ## 转给合同
		c.accept_event()                          ## 吃掉：坦克不会响应
		return
	if _overlay_on:
		return                       # 遮罩自己吃点击：只有它的按钮算数
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed:
		return
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		if _armed:
			_cancel_target()
			c.accept_event()
		return
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	# ① 环亮着：点环 = 发射，点别处 = 取消
	#    （**没有**"台词正在显示 → 这一下只用来跳过/收字"这一支：原版就没有跳过台词，
	#     字不该把一次开炮吃掉 —— 否则玩家只会觉得"点了没反应"。点击永远落在游戏上。）
	if _armed:
		var t := ring_target_at(mb.position)
		if t != TARGET_NONE:
			# 收环，但不发 targeting_canceled —— 这不是「取消」，是「打出」。
			arm(false)
			target_pressed.emit(t)
		else:
			_cancel_target()
		c.accept_event()
		return
	# ② 点在坦克上：激活（接下来等玩家点环）
	if in_tank(mb.position):
		tank_pressed.emit()
		c.accept_event()
		return
	# ④ 其它：不 accept，继续流给 house_cards


func _cancel_target() -> void:
	if not _armed:
		return
	arm(false)
	targeting_canceled.emit()


## 屏幕上这一点在坦克的可点范围内吗。
##
## 判定 = 「车体真实包围盒的屏幕矩形（含 `tank_hit_pad_px` 余量）」里有没有这一点。
## 拿不到网格 / 有角跑到镜头后面时才退回老那个屏幕圆（`tank_radius`）。
func in_tank(screen: Vector2) -> bool:
	var r := tank_rect()
	if r.has_area():
		return r.has_point(screen)
	return _in_tank_circle(screen)


## 车体在屏幕上的可点矩形（已含 `tank_hit_pad_px`）。空 Rect2 = 这个办法用不了。
##
## 八个角都是**车体自己**的包围盒角（`_tank_local_box`），所以转炮塔、车体缩放、
## 镜头推拉都不用重调任何数字 —— 这一点和老那个「半径写死 0.09」是本质区别。
func tank_rect() -> Rect2:
	var tank := get_node_or_null(tank_node) as Node3D
	if tank == null or not tank.is_inside_tree():
		return Rect2()
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return Rect2()
	var box := _tank_local_box(tank)
	if box.size == Vector3.ZERO:
		return Rect2()
	var xf := tank.global_transform
	var r := Rect2()
	var first := true
	for i in 8:
		var w: Vector3 = xf * box.get_endpoint(i)
		if cam.is_position_behind(w):
			return Rect2()          ## 有角在镜头后面：投影会翻折，退回圆更安全
		var sp := cam.unproject_position(w)
		if first:
			r = Rect2(sp, Vector2.ZERO)
			first = false
		else:
			r = r.expand(sp)
	if not r.has_area():
		return Rect2()
	r = r.grow(tank_hit_pad_px)
	# 远处 / 正侧看时别缩成一条线：至少留 18px 见方（和老圆的最小半径一个量级）。
	var min_side := 18.0
	if r.size.x < min_side:
		r = r.grow_individual((min_side - r.size.x) * 0.5, 0.0, (min_side - r.size.x) * 0.5, 0.0)
	if r.size.y < min_side:
		r = r.grow_individual(0.0, (min_side - r.size.y) * 0.5, 0.0, (min_side - r.size.y) * 0.5)
	return r


## 车体在它自己局部空间里的包围盒（所有 MeshInstance3D 子节点的并集）。
##
## **只量一次就缓存**：炮塔转起来之后测出来的盒子会跟着歪，可点范围就会「忽大忽小」——
## 那不是玩家想要的。第一次见到什么姿态就按那个姿态算（正常是待机姿势）。
var _tank_box := AABB()
var _tank_box_ok := false

func _tank_local_box(tank: Node3D) -> AABB:
	if _tank_box_ok:
		return _tank_box
	var inv := tank.global_transform.affine_inverse()
	var first := true
	for n in tank.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var rel := inv * mi.global_transform
		var lb := mi.mesh.get_aabb()
		for i in 8:
			var p: Vector3 = rel * lb.get_endpoint(i)
			if first:
				_tank_box = AABB(p, Vector3.ZERO)
				first = false
			else:
				_tank_box = _tank_box.expand(p)
	_tank_box_ok = not first
	return _tank_box


## 兜底：老那个「屏幕圆」（圆心 = TANK_Root 原点 = 履带底面）。
## 只有拿不到网格时才走这里 —— 它盖不住上半车身，别当主力用。
func _in_tank_circle(screen: Vector2) -> bool:
	var tank := get_node_or_null(tank_node) as Node3D
	if tank == null or not tank.is_inside_tree():
		return false
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return false
	var c := tank.global_position
	if cam.is_position_behind(c):
		return false
	var rad := _tank_radius(tank)
	var center := cam.unproject_position(c)
	var edge := cam.unproject_position(c + Vector3(rad, 0.0, 0.0))
	var r := maxf(center.distance_to(edge), 18.0)
	return center.distance_to(screen) <= r


## 可点半径（米）：跟着车体缩放走。放大了还按老半径算，车身边缘就点不着了。
func _tank_radius(of: Node3D) -> float:
	if of == null:
		return tank_radius
	return tank_radius * maxf(of.get_scale().x, 0.01)


## 坦克在屏幕上的位置和半径（调试 / 自检用；不在画面里 → [{}, 0]）。
func tank_screen() -> Dictionary:
	var tank := get_node_or_null(tank_node) as Node3D
	var cam := get_viewport().get_camera_3d()
	if tank == null or cam == null or cam.is_position_behind(tank.global_position):
		return {"pos": Vector2.ZERO, "radius": 0.0}
	var rad := _tank_radius(tank)
	var center := cam.unproject_position(tank.global_position)
	var edge := cam.unproject_position(tank.global_position + Vector3(rad, 0.0, 0.0))
	return {"pos": center, "radius": maxf(center.distance_to(edge), 18.0)}


