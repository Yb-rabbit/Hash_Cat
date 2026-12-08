class_name HouseContract
extends Node3D
## 桌上那张**免责书**：入场后必须先点它，签完才进第一轮。
##
## 对齐原版（恶魔轮盘）：一张**平摊在桌上**的纸，黑白字，**不发光、不立起来、没有边框**。
## 离得远只看出是张纸（字太小读不清）；纸会极慢地**呼吸**（±5% 亮度）= 零文字的「点我」。
## 点一下 → 镜头移到纸正上方凑近 → 看清了再点 → 盖章 → 抬回来 → 纸淡出 1 秒。
##
## 规矩：不认识规则 / 血量 / 模式。只负责「摊着 → 被点 → 近处签 → 淡出」。

## 玩家点了纸（还远）—— 调用方据此把镜头凑近。
signal tapped
## 在近处签了。mode = -1（没开模式选择）/ 0（经典）/ 1（无尽）。
signal signed(mode: int)
## 玩家点了「先不上桌」：不签，直接进屋（决定权在玩家，纸不卡流程）。
signal declined

## 四段：远处等点 → 镜头在靠近（不吃点击）→ 近处可签 → 签完。
const STAGE_FAR := 0
const STAGE_MOVING := 1
const STAGE_NEAR := 2
const STAGE_DONE := 3

@export_group("摆放（米 / 度）")
## 纸的中心。默认在桌面、玩家卡牌行里侧（发牌前那里是空的）。
@export var board_pos := Vector3(0.0, 0.7575, 0.22)
## 绕 X 倾角：**0 = 平摊在桌上**（原版就是这样，别立起来）。
@export_range(-70.0, 70.0, 0.5) var board_pitch := 0.0
## 纸（宽 × 厚 × 长）。A4 长边朝玩家 = z 方向 297mm。
@export var board_size := Vector3(0.21, 0.0008, 0.297)
## 打印区域（字画在哪儿，比纸略小一圈当白边）。
@export var screen_size := Vector2(0.19, 0.275)

@export_group("纸")
## 纸色（做旧米白）。**不要白到发光**，屋里灯一暗它就跟着暗。
@export var paper_color := Color(0.93, 0.90, 0.82)
## 点击判定范围 = 纸面 × 这个倍数。
## 远处纸在屏幕上只两百来像素宽，玩家点边缘必然点空 —— 放过一圈，手感才对。
@export_range(1.0, 4.0, 0.1) var click_reach := 2.5
## 合同期间「点哪都算点它」—— 原版就是屏幕上随便点一下继续。
## 关掉才需要精确命中文档（调试用）。
@export var click_anywhere := true    ## 合同期间整块屏幕随便点都算（配合悬停高亮，玩家不会懵）
## 呼吸幅度（±比例）。0 = 完全不呼吸。
@export_range(0.0, 0.2, 0.005) var breathe_amount := 0.035
## 一个呼吸来回多少秒。
@export_range(0.8, 8.0, 0.1) var breathe_period := 2.4
## 鼠标指到纸上时亮多少（0 = 不做悬停反馈）。手形光标会同时出现。
@export_range(0.0, 0.5, 0.01) var hover_boost := 0.14
## 淡出用多久（秒）。
@export_range(0.0, 3.0, 0.05) var fade_out_t := 1.0

@export_group("字")
## 贴图分辨率（A4 比例）。只是清晰度，版面按 460 高自动缩放。
@export var view_size := Vector2i(640, 920)
@export var ink_color := Color(0.11, 0.10, 0.09)
## 印章红：只给底部「点击签署」和签完那一下用。
@export var accent_color := Color(0.55, 0.13, 0.10)
@export var title_size := 30
@export var body_size := 15

@export_group("文案（改这里就是改合同）")
@export_multiline var title_text := "免责书"
@export_multiline var body_text := "一、本机不含真实枪械与真实电流。\n二、「血格」是演出，一格都不疼。\n三、若中途不适，请合眼深呼吸。\n四、签名即表示你看过下面那遍演示。"
@export var sign_text := "[ 点击签署 ]"
## 「先不上桌」那一行的字：点了 = 不签也进屋（纸只是形式，不卡流程）。空串 = 不提供这条路。
@export var skip_text := "[ 先不上桌 ]"
## 签完之后纸上留一行什么（空串 = 什么都不留）。
@export var signed_text := "已签署"

@export_group("模式选择")
## 关掉 = 凑近后点纸面任意位置就是签署（signed 传 -1）。
## 打开 = 下半页分两行选项，点哪行就是哪个模式。
@export var mode_pick := false
@export var mode_classic_text := "经典 · 三局"
@export var mode_endless_text := "无尽 · 不限局"
## 无尽要不要上锁（true = 只能看不能点）。
@export var mode_endless_locked := false

@export_group("开关")
## 关掉 = 这张纸完全不出现（调试 / 自检 / 截图用）。
@export var enabled := true


var _sheet: MeshInstance3D = null    ## 纸（薄板，给厚度和阴影）
var _screen: MeshInstance3D = null   ## 字面（点它 = 点纸）
var _vp: SubViewport = null
var _sheet_mat: StandardMaterial3D = null
var _ink_mat: StandardMaterial3D = null
var _title: Label = null
var _text: RichTextLabel = null
var _hint: Label = null
var _skip: Label = null              ## 「先不上桌」那一行
var _opt_a: Label = null
var _opt_b: Label = null
var _stage := STAGE_FAR
var _done := false                   ## 签过了（一次性）
var _breath := 0.0                   ## 呼吸相位（零文字的「这里能点」）
var _hovering := false                ## 鼠标现在指在纸上吗（指上去 = 常亮 + 手形光标）
var _pending_t := 0.0                 ## 点中后的确认倒计时（0.12 秒，到点才发 tapped）
var _breath_k := 1.0
var _alpha := 1.0                    ## 淡出用的整体透明度


func _ready() -> void:
	position = board_pos
	rotation = Vector3(deg_to_rad(board_pitch), 0.0, 0.0)
	visible = false
	_build()


## 造纸 + 字面 + 纸上的字。全运行时生成：场景里只有一个空 Node3D。
## **没有机身、没有边框、没有灯** —— 原版就是一张纸，多一样都违和。
func _build() -> void:
	_sheet_mat = _make_paper_mat()
	var sheet := MeshInstance3D.new()
	sheet.name = "Sheet"
	var bm := BoxMesh.new()
	bm.size = board_size
	sheet.mesh = bm
	sheet.material_override = _sheet_mat
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(sheet)
	_sheet = sheet

	_vp = SubViewport.new()
	_vp.name = "Print"
	_vp.size = view_size
	_vp.transparent_bg = true      ## 只画墨字：纸色由下面那块薄板给，不叠两层
	_vp.disable_3d = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	_build_ui()

	_ink_mat = _make_ink_mat()
	var scr := MeshInstance3D.new()
	scr.name = "Face"
	var qm := QuadMesh.new()
	qm.size = screen_size
	scr.mesh = qm
	scr.rotation = Vector3(-PI * 0.5, 0.0, 0.0)   ## QuadMesh 在 XY 平面：转 -90° 让正面朝上
	scr.position = Vector3(0.0, board_size.y * 0.5 + 0.0002, 0.0)
	scr.material_override = _ink_mat
	scr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(scr)
	_screen = scr


## 纸：正常受光（跟着屋里的灯一起亮暗）。开透明只为了最后那 1 秒淡出。
func _make_paper_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = paper_color
	m.roughness = 0.94
	m.metallic = 0.0
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


## 字：viewport 贴图当 albedo。**不要 emission** —— 纸不发光，那是屏幕的语言。
## albedo_color 拿来做淡出的乘数（a 从 1 掉到 0）。
func _make_ink_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1, 1, 1, 1)
	m.albedo_texture = _vp.get_texture()
	m.roughness = 0.9
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


## 纸上的字。全是 Label（没有贴图）—— 改文案就是改字符串。
## **不画纸底**：纸色由下面那块薄板提供，这里只画墨字（透明底叠上去）。
## 所有坐标 / 字号都按 k 缩放（以 460 高为基准）：调大 view_size 只为更清楚，版面比例不变。
func _build_ui() -> void:
	var k := float(view_size.y) / 460.0
	var ui := Control.new()
	ui.name = "UI"
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vp.add_child(ui)

	_title = _mk_label("Title", int(round(float(title_size) * k)), Color(RED_WORD_COLOR))
	_title.position = Vector2(0.0, 44.0 * k)
	_title.size = Vector2(float(view_size.x), (float(title_size) + 14.0) * k)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER   ## 公文标题居中
	ui.add_child(_title)

	_text = _mk_body("Body", int(round(float(body_size) * k)), ink_color)
	_text.position = Vector2(28.0 * k, 112.0 * k)
	_text.size = Vector2(float(view_size.x) - 48.0 * k, float(view_size.y) - 210.0 * k)
	_text.add_theme_constant_override("line_separation", int(round(10.0 * k)))   ## 默认行距太挤
	ui.add_child(_text)

	_opt_a = _mk_label("OptA", int(round(float(body_size) * k)), ink_color)
	_opt_a.position = Vector2(28.0 * k, float(view_size.y) - 112.0 * k)
	ui.add_child(_opt_a)

	_opt_b = _mk_label("OptB", int(round(float(body_size) * k)), ink_color)
	_opt_b.position = Vector2(28.0 * k, float(view_size.y) - 88.0 * k)
	ui.add_child(_opt_b)

	_hint = _mk_label("Hint", int(round(float(body_size) * k)), accent_color)
	_hint.position = Vector2(28.0 * k, float(view_size.y) - 54.0 * k)
	ui.add_child(_hint)

	_skip = _mk_label("Skip", int(round(float(body_size) * k)), ink_color)
	_skip.position = Vector2(28.0 * k, float(view_size.y) - 86.0 * k)
	_skip.text = skip_text
	ui.add_child(_skip)


func _mk_label(n: String, fs: int, c: Color) -> Label:
	var l := Label.new()
	l.name = n
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", c)
	return l


## 正文用 RichTextLabel（Label 不支持局部染色）：开 BBCode，字体 / 字号 / 墨色与原来一致。
func _mk_body(n: String, fs: int, c: Color) -> RichTextLabel:
	var l := RichTextLabel.new()
	l.name = n
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.bbcode_enabled = true
	l.scroll_active = false          ## 默认是 true：会占掉宽度多折一行 + 冒出滚动条
	l.fit_content = true             ## 高度跟着字走：盒子比字矮时会把最后一行切掉，这里让它永远装得下
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("normal_font_size", fs)
	l.add_theme_color_override("default_color", c)
	return l


## 「红色」一词和标题「RED HASH NOTICE」共用的红（比原来的 #ff3b30 更深、更纯、少了橙色感）。
const RED_WORD_COLOR := "#e60012"


## 把正文里的「红色」单独染红，其余保持墨色（改文案不影响这层替换）。
func _redden(s: String) -> String:
	return s.replace("红色", "[color=%s]红色[/color]" % RED_WORD_COLOR)


func _fill_text() -> void:
	if _title != null:
		_title.text = title_text
	if _text != null:
		_text.text = _redden(body_text)
	if _hint != null:
		_hint.text = sign_text
	if _opt_a != null:
		_opt_a.text = mode_classic_text if mode_pick else ""
	if _opt_b != null:
		if mode_pick:
			_opt_b.text = mode_endless_text + ("（通关后开放）" if mode_endless_locked else "")
		else:
			_opt_b.text = ""


## 淡出用：纸和字一起变透明（a 从 1 掉到 0）。
func _set_alpha(a: float) -> void:
	_alpha = a
	_apply_paper_color()
	if _ink_mat != null:
		_ink_mat.albedo_color = Color(1.0, 1.0, 1.0, a)


## 纸色 = 纸色 × 呼吸系数，再乘整体透明度。
func _apply_paper_color() -> void:
	if _sheet_mat == null:
		return
	_sheet_mat.albedo_color = Color(paper_color.r * _breath_k, paper_color.g * _breath_k, paper_color.b * _breath_k, _alpha)


# ---------------------------------------------------------------- 演

## 纸摊在桌上：只是一个淡入，**不亮屏、不发光、不立起来**。摊好就开始呼吸。
func appear() -> void:
	if not enabled or _done:
		return
	visible = true
	_stage = STAGE_FAR
	_fill_text()
	_set_alpha(0.0)
	var tw := create_tween()
	tw.tween_method(_set_alpha, 0.0, 1.0, 0.30)
	await tw.finished


## 镜头已经凑近（调用方在 present_contract_look(true) 演完之后调）。
## 这时再点才是「签名」，不再是「凑近」。
func set_near(v: bool) -> void:
	if v and _stage == STAGE_MOVING:
		_stage = STAGE_NEAR


## 签完：整张纸淡出（默认 1 秒）。**一次性**。
func dismiss() -> void:
	if not visible:
		return
	_stage = STAGE_DONE
	_done = true
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	var tw := create_tween()
	tw.tween_method(_set_alpha, _alpha, 0.0, fade_out_t)
	await tw.finished
	visible = false


# ---------------------------------------------------------------- 点击（只认左键）

## 远处点 = 凑近；近处点 = 签名。
func _click(uv: Vector2) -> void:
	print("[CONTRACT] click stage=%d" % _stage)
	match _stage:
		STAGE_FAR:
			_stage = STAGE_NEAR            ## 直接进「可签」：不等镜头
			_breath_k = 1.0 + hover_boost * 1.6
			_apply_paper_color()
			Input.set_default_cursor_shape(Input.CURSOR_ARROW)
			tapped.emit()                  ## 立刻推进，没有延迟
		STAGE_NEAR:
			var pick := -1
			# 「先不上桌」：不签也进屋（在 sign_text 上面那一带）
			if not mode_pick and not skip_text.is_empty() and uv.y > 0.78 and uv.y <= 0.87:
				_stage = STAGE_DONE
				declined.emit()
				return
			if mode_pick:
				if uv.y > 0.72 and uv.y <= 0.86:
					pick = 0
				elif uv.y > 0.86:
					if mode_endless_locked:
						return
					pick = 1
				else:
					return
			_stage = STAGE_DONE
			signed.emit(pick)
		STAGE_DONE:
			pass                           ## 签过了：吃掉，不留静默死角


# ---------------------------------------------------------------- 查询（自检 / 抓图）

## 纸摊在桌上吗。
func is_showing() -> bool:
	return visible


## 镜头凑近了、可以签了吗。
func is_near() -> bool:
	return _stage == STAGE_NEAR


## 签过了吗（一次性）。
func is_signed() -> bool:
	return _done


## 视口坐标打在纸面上的哪儿：0~1 的 (u, v)，(-1,-1) = 没打中。
## 鼠标走这一个函数；悬停高亮也用它（指到纸上 → 亮 + 手形）。
##
## 局部空间：QuadMesh 绕 X 转了 -90°，纸面是 y = 0 平面，宽高落在 x / z 上
## （按 x / y 判会永远打不中）。判定范围乘 click_reach —— 远处纸太小，点边缘会空。
func screen_uv(screen: Vector2) -> Vector2:
	if _screen == null:
		return Vector2(-1.0, -1.0)
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return Vector2(-1.0, -1.0)
	var inv := _screen.global_transform.affine_inverse()
	var o := inv * cam.project_ray_origin(screen)
	var d := inv.basis * cam.project_ray_normal(screen)
	if absf(d.y) < 0.000001:
		return Vector2(-1.0, -1.0)
	var tt := -o.y / d.y
	if tt < 0.0:
		return Vector2(-1.0, -1.0)
	var hit := o + d * tt
	var hw := screen_size.x * 0.5 * click_reach
	var hh := screen_size.y * 0.5 * click_reach
	if absf(hit.x) > hw or absf(hit.z) > hh:
		return Vector2(-1.0, -1.0)
	return Vector2(hit.x / (hw * 2.0) + 0.5, hit.z / (hh * 2.0) + 0.5)


# ---------------------------------------------------------------- 交互（由 HouseGame 每帧推着走）

## 每帧由 HouseGame 调（**不用 _process 自启**：那套钩子在真机路径上不可靠）。
## mouse_pos = 视口坐标，delta = 秒。
func tick_look(mouse_pos: Vector2, delta: float) -> void:
	if not visible or _stage == STAGE_DONE:
		if _hovering:
			_hovering = false
			Input.set_default_cursor_shape(Input.CURSOR_ARROW)
		return
	# ① 点中之后那 0.12 秒的确认：到点才真正发 tapped
		if _pending_t <= 0.0:
			tapped.emit()
		return
	# ② 悬停：指到纸上 → 常亮 + 手形
	var hovering := _stage == STAGE_FAR and screen_uv(mouse_pos).x >= 0.0
	if hovering != _hovering:
		_hovering = hovering
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if hovering else Input.CURSOR_ARROW)
	# ③ 亮度：指着 = 常亮；没指 = 呼吸
	if _hovering:
		_breath_k = 1.0 + hover_boost
		_apply_paper_color()
	elif breathe_amount > 0.0:
		_breath += delta
		_breath_k = 1.0 + breathe_amount * sin(TAU * _breath / maxf(breathe_period, 0.1))
		_apply_paper_color()


## 由 HouseGame 在「左键刚按下」那一帧调。返回 true = 这一下被合同吃掉了。
func click_at(mouse_pos: Vector2) -> bool:
	if not visible or _stage == STAGE_DONE:
		return false
	var uv := screen_uv(mouse_pos)
	if uv.x < 0.0:
		if not click_anywhere:
			return false          ## 点在纸外：不吃，让别的东西去响应
		uv = Vector2(0.5, 0.5)
	_click(uv)
	return true
