extends SceneTree
## 一次性取证（工具，不属于游戏逻辑）：**开场那 7 行在任何操作下都不许出现第二次**。
## 用法：& $env:GODOT_PATH --headless --path . --script res://tools/check_boot_once.gd
##
## 玩家原话："为什么不能保证 WAITING 跟它上面那些，在 menu 的任何时刻都不输出第二次" /
## "那七行就是会在点开始游戏的时候一起被重放啊？"
## 这里把每一次操作前后日志里 `mount` / `WAITING` / `READY` 的出现次数与行数都记下来，
## 一旦哪一步变成 2 次，报告里立刻看得见。产物：shots/boot_once.txt

const SCENE := "res://scenes/menu/TerminalBoot.tscn"
const REPORT := "shots/boot_once.txt"

var _lines: Array = []

func _initialize() -> void:
	_run()

func _log(text: String) -> void:
	print(text)
	_lines.append(text)

## 某个子串在文本里出现了几次（不重叠）。
func _count(text: String, sub: String) -> int:
	var n := 0
	var from := 0
	while true:
		var at := text.find(sub, from)
		if at < 0:
			break
		n += 1
		from = at + sub.length()
	return n

func _snap(lab: RichTextLabel) -> String:
	var t := lab.get_parsed_text()
	return "行数=%d · mount×%d · READY×%d · WAITING×%d · verify×%d" % [
		t.split("\n").size(), _count(t, "mount"), _count(t, "READY"),
		_count(t, "WAITING"), _count(t, "verify")]

func _run() -> void:
	var page = (load(SCENE) as PackedScene).instantiate()
	page.go_to_game = false              ## 不真切场景，好在这一页反复操作
	page.persist_settings = false
	page.type_speed = 2000.0
	page.line_pause = 0.0
	page.menu_delay = 0.0
	page.menu_fade = 0.01
	get_root().add_child(page)
	await process_frame
	var lab: RichTextLabel = page.log_label

	var ok := true

	# ---- ① 演出中「跳过」：不该把已经打出来的字再写一遍 ----
	await process_frame
	await process_frame
	var mid := _snap(lab)
	page._unhandled_input(_key(KEY_SPACE))
	await process_frame
	_log("① 演出中跳过：前 [%s] → 后 [%s]" % [mid, _snap(lab)])
	ok = ok and _count(lab.get_parsed_text(), "mount") == 1

	# ---- ② 播完（菜单可点）----
	var guard := 0
	while guard < 900 and not page._menu_shown:
		await process_frame
		guard += 1
	var base := _snap(lab)
	_log("② 演出播完：%s" % base)
	ok = ok and _count(lab.get_parsed_text(), "WAITING") == 1

	# ---- ③ 点「开始游戏」：那 7 行一个字都不许重打 ----
	# 把打字速度调慢，专门抓"光标从第 0 个字重新爬"这种重放 ——
	# 只比对最终文本是抓不到的（打完之后内容一模一样）。
	var before := lab.get_parsed_text()
	var before_len := before.length()
	page.type_speed = 30.0
	page.start_game()
	var min_vc := 1 << 30
	for _i in 300:
		await process_frame
		if lab.visible_characters >= 0:
			min_vc = mini(min_vc, lab.visible_characters)
	var after := lab.get_parsed_text()
	var replayed := min_vc < before_len
	_log("③ 点「开始游戏」：旧长度=%d · 打字过程中可见字数最小=%s %s" % [
		before_len, str(min_vc) if min_vc < (1 << 30) else "全文可见",
		"→ 从头重播了！" if replayed else "→ 只打新行"])
	_log("   新增的行：%s" % str(_added(before, after)))
	ok = ok and not replayed and _count(after, "mount") == 1 and _count(after, "WAITING") == 1
	page.type_speed = 2000.0

	# ---- ④ 返回 → 再点「开始游戏」：不该再打一遍 ----
	page._on_menu_row(2)
	var t_back := _snap(lab)
	page.start_game()
	for _i in 120:
		await process_frame
	var t_again := _snap(lab)
	_log("④ 返回再点开始：返回后 [%s] → 再点后 [%s]" % [t_back, t_again])
	ok = ok and t_back == t_again

	# ---- ⑤ 选一次模式（go_to_game 关着：只记账）----
	page._on_menu_row(0)
	await process_frame
	_log("⑤ 选「经典模式」后：%s" % _snap(lab))
	ok = ok and _count(lab.get_parsed_text(), "mount") == 1

	_log("结论：%s" % ("全通（那 7 行全程只出现一次）" if ok else "有重复！"))
	var f := FileAccess.open(REPORT, FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_lines) + "\n" + ("OK" if ok else "FAIL") + "\n")
		f.close()
	quit(0 if ok else 1)

## 后一版比前一版多出来的行（按行比对，不关心内容被改写的情况）。
func _added(before: String, after: String) -> Array:
	var a := before.split("\n")
	var b := after.split("\n")
	var out: Array = []
	for i in b.size():
		if i >= a.size() or b[i] != a[i]:
			out.append(b[i])
	return out

func _key(code: int) -> InputEventKey:
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = code
	return event
