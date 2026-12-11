extends SceneTree
## 字体自检：全项目的中文统一走 assets/font/LXGWNEOXIHEI.TTF（霞鹜新晰黑 LXGW Neo XiHei）。
## godot --headless --path . --script res://tests/test_fonts.gd
## 退出码 0 = 全部通过。
##
## 守的契约只有一条：**任何会显示中文的地方，最终解析到的字体链里都必须有这个 TTF**。
## 哪天换了字体（或谁把 SystemFont(微软雅黑) 加回来），这里会立刻红，并告诉你漏了哪一处。

const FONT_PATH := "res://assets/font/LXGWNEOXIHEI.TTF"
const CAT_THEME := "res://theme/cat_theme.tres"      ## 工程默认主题：游戏 UI
const START_THEME := "res://theme/start_menu.tres"   ## 旧开始页 / 设置浮层
const BOOT_THEME := "res://theme/terminal_boot.tres" ## 开头终端页
const MAO := 0x732B                                  ## 「猫」——有它才说明带中文

var fails := 0
var checks := 0

func _initialize() -> void:
	_run()

func _check(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("  PASS  " + label)
	else:
		fails += 1
		printerr("  FAIL  " + label)

func _finish() -> void:
	print("--------------------------------")
	print("检查 %d 项，失败 %d 项" % [checks, fails])
	quit(0 if fails == 0 else 1)

## 字体在 TextServer 侧的 RID 列表里，各支的名字（含回退）。
func _rid_names(font: Font) -> PackedStringArray:
	var ts := TextServerManager.get_primary_interface()
	var out := PackedStringArray()
	for rid in font.get_rids():
		out.append(ts.font_get_name(rid))
	return out

## 字体链里有没有哪一支能画出这个字（画不出 = 屏幕上是个豆腐块）。
func _chain_has_char(font: Font, code: int) -> bool:
	var ts := TextServerManager.get_primary_interface()
	for rid in font.get_rids():
		if ts.font_has_char(rid, code):
			return true
	return false

func _run() -> void:
	print("== 恶猫轮盘 字体自检（全项目中文字体）==")

	# ---- 1. 字体文件本身 ----
	var cjk := load(FONT_PATH) as FontFile
	_check(cjk != null, "字体文件能加载：" + FONT_PATH)
	if cjk == null:
		_finish()
		return
	var ts := TextServerManager.get_primary_interface()
	_check(ts.font_has_char(cjk.get_rids()[0], MAO), "LXGW 自带「猫」字（不是空壳）")

	# ---- 2. 工程级默认：主题 + 默认字体 ----
	_check(str(ProjectSettings.get_setting("gui/theme/custom", "")) == CAT_THEME,
		"工程默认主题 = cat_theme.tres")
	_check(str(ProjectSettings.get_setting("gui/theme/custom_font", "")) == FONT_PATH,
		"工程默认字体 = LXGW（gui/theme/custom_font）")

	# ---- 3. cat_theme：游戏 UI（HUD / 战斗按钮 / 免责书 / 日志…）----
	var cat := load(CAT_THEME) as Theme
	_check(cat != null and cat.default_font != null, "cat_theme 有 default_font")
	if cat != null and cat.default_font != null:
		_check(_chain_has_char(cat.default_font, MAO), "cat_theme 默认字体能画中文")
		_check(not (cat.default_font is SystemFont),
			"cat_theme 不再用 SystemFont（旧「微软雅黑」回退已删）")

	# ---- 4. start_menu：旧开始页三层 ----
	var old := load(START_THEME) as Theme
	_check(old != null and old.default_font != null, "start_menu 显式写了 default_font（不靠继承）")
	if old != null and old.default_font != null:
		_check(_chain_has_char(old.default_font, MAO), "start_menu 默认字体能画中文")

	# ---- 5. terminal_boot：ASCII 等宽 + 中文 LXGW ----
	var boot := load(BOOT_THEME) as Theme
	_check(boot != null and boot.default_font != null, "terminal_boot 有 default_font")
	if boot != null and boot.default_font != null:
		var bf := boot.default_font
		_check(bf is SystemFont, "terminal_boot 主字体仍是系统等宽（SystemFont）")
		_check(_chain_has_char(bf, MAO), "terminal_boot 字体链能画中文（LXGW 已接成 fallback）")
		_check(_chain_has_char(bf, 0x41), "terminal_boot 仍能画 ASCII（A）")
		var names := _rid_names(bf)
		var joined := " ".join(names)
		_check(names.size() >= 2, "terminal_boot 字体链不止一支（%s）" % joined)
		_check(joined.contains("LXGW") or joined.contains("霞鹜"),
			"等宽回退的正好是 LXGW（%s）" % joined)
		# 中文按字宽排：4 个汉字在 20px 下正好 80px（列对齐靠这个）
		var w_cjk := bf.get_string_size("猫猫猫猫", HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		_check(absf(w_cjk - 80.0) <= 4.0, "中文按 20px/字 排（4 字 %.1f）" % w_cjk)
		# 日志区走 TermLog 变体，字体键单独指了 SF_mono，也要能出中文
		var log_font := boot.get_font("normal_font", "TermLog")
		if log_font == null:
			log_font = bf
		_check(_chain_has_char(log_font, MAO), "TermLog（日志区）字体能画中文")

	_finish()
