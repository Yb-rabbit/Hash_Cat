extends SceneTree
## 背景音乐层自检（scripts/music.gd）。
## godot --headless --path . --script res://tests/test_music.gd
## 退出码 0 = 全部通过。
##
## 守的是「契约」：挂 Music 总线、缺文件静默、**同名不重放**（幂等，整个方案的地基）、
## 换曲能切、duck 压得下去也拉得回来、stop 之后 `seconds_since_stop` 算得对。
## **不验**音色和音量 —— 换一首曲子 / 调一次响度不该让这里红。

var fails := 0
var checks := 0

func _initialize() -> void:
	# 等 SceneTree 真的跑起来再测（`_initialize` 期间 root 还没进树）
	process_frame.connect(_run, CONNECT_ONE_SHOT)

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
	Music.teardown()        # 别把两个播放器留到引擎退出（那会报「内存泄漏」）
	OS.delay_msec(250)
	quit(0 if fails == 0 else 1)

func _run() -> void:
	print("== 背景音乐层自检（scripts/music.gd）==")
	# Music 的懒建是 **deferred** 的（见 music.gd:_ensure —— 场景 _ready 期间
	# root.add_child 会被引擎拒绝，所以一律延迟）。先碰一下让它开始挂，
	# 再等一帧：之后所有 play() 才走真正的起播路径，
	# 否则测到的全是"受理但还没进树"那条分支。
	Music.current()
	await process_frame

	# ---- 总线：必须是 Music（设置页那个滑块才管得到）----
	_check(Music.bus_name() == &"Music", "播放器挂在 Music 总线（现在 %s）" % Music.bus_name())

	# ---- 曲目文件：八首的名字（缺了也只在日志里说一声，不影响演出）----
	var names := [&"menu", &"tutorial_a", &"tutorial_b", &"house_intro",
		&"house_main", &"house_low", &"result_win", &"result_lose"]
	var have := 0
	var first := &""
	for n in names:
		if Music.has(n):
			have += 1
			if first == &"":
				first = n
	print("  ----  在位 %d / %d 首（其余是等你把文件丢进 assets/audio/bgm/）" % [have, names.size()])
	_check(have >= 1, "至少有一首曲子在位（现在 %d 首）" % have)

	# ---- 缺文件：静音、不报错、计数不涨 ----
	_check(not Music.has(&"definitely_missing"), "没做过的曲子 → has = false")
	_check(not Music.has(&""), "空名字 → has = false")
	var before := Music.played_count()
	_check(not Music.play(&"definitely_missing"), "放不存在的曲子 → play 返回 false")
	_check(Music.played_count() == before, "放不存在的曲子：一次都没起播")

	if first != &"":
		# ---- 起播 ----
		_check(Music.play(first, 0.0), "play(%s) 起播成功" % first)
		_check(Music.current() == first, "current() = %s" % Music.current())
		_check(Music.length(first) > 0.0,
			"length(%s) = %.2fs（给「跟着音效收尾」用）" % [first, Music.length(first)])

		# ---- 幂等：这一条是整个方案的地基 ----
		# 菜单曲跨 3 个场景不断、每回合 _sync_music() 随便调，全靠这里把重复调用吞掉。
		# 没有它，每次 _begin_round 都会把还在放的音乐从头切一遍。
		var after_first := Music.played_count()
		Music.play(first, 0.0)
		Music.play(first, 0.0)
		Music.play(first, 0.0)
		_check(Music.played_count() == after_first,
			"同名连放 3 次 → 一次都没重放（实际 +%d）" % (Music.played_count() - after_first))
		_check(Music.current() == first, "同名连放 3 次 → current() 还是 %s" % Music.current())

		# ---- 换曲 ----
		var second := &""
		for n in names:
			if n != first and Music.has(n):
				second = n
				break
		if second != &"":
			Music.play(second, 0.0)
			_check(Music.current() == second,
				"换曲：%s → %s" % [first, Music.current()])

		# ---- duck / unduck（受击压低那一条）----
		Music.duck()
		await create_timer(Music.DUCK_IN + 0.2).timeout
		_check(Music.is_ducked(), "duck() 之后确实压低了（%.1f dB）" % Music.duck_db_now())
		Music.unduck()
		await create_timer(Music.DUCK_OUT + 0.2).timeout
		_check(not Music.is_ducked(), "unduck() 之后回满（%.1f dB）" % Music.duck_db_now())

		# ---- 分区压低：focus（专注）+ hurt（受伤）同时存在时取最深 ----
		# 这一组守的是分层 duck 的**契约**：收一层不能把另一层一起放开。
		# 没有它，「开炮过程中挨了一发实弹」会让黑幕结束后音乐直接回满 ——
		# 也就是开炮剩下那半段（最该专注的地方）反而没有压低。
		Music.duck_layer(&"focus", Music.FOCUS_DB, 0.05)
		await create_timer(0.3).timeout
		_check(absf(Music.duck_db_now() - Music.FOCUS_DB) < 0.6,
			"duck_layer(focus) 压到 %.1f dB（目标 %.1f）" % [Music.duck_db_now(), Music.FOCUS_DB])

		Music.duck()
		await create_timer(Music.DUCK_IN + 0.2).timeout
		_check(Music.duck_db_now() < Music.FOCUS_DB - 2.0,
			"两层叠加取最深：%.1f dB（focus %.1f / hurt %.1f）" % [
				Music.duck_db_now(), Music.FOCUS_DB, Music.DUCK_DB])

		Music.unduck()
		await create_timer(Music.DUCK_OUT + 0.2).timeout
		_check(absf(Music.duck_db_now() - Music.FOCUS_DB) < 0.6,
			"只收 hurt 层 → 回到 focus 那一档（%.1f dB，**不是 0**）" % Music.duck_db_now())

		Music.unduck_layer(&"focus", 0.0, 0.1)
		await create_timer(0.4).timeout
		_check(not Music.is_ducked(),
			"focus 也收掉 → 回满（%.1f dB）" % Music.duck_db_now())

		# ---- clear_duck：换局兜底 ----
		# 上一局被代际号掐断的演出不会做声音收尾，这里必须能一键清干净。
		Music.duck_layer(&"focus", Music.FOCUS_DB_FOE, 0.05)
		Music.duck()
		await create_timer(Music.DUCK_IN + 0.2).timeout
		Music.clear_duck()
		await create_timer(Music.FOCUS_OUT + 0.2).timeout
		_check(not Music.is_ducked(),
			"clear_duck() 清掉所有层（%.1f dB）" % Music.duck_db_now())

		# ---- stop ----
		Music.stop(0.0)
		_check(Music.current() == &"", "stop() 之后 current() 为空")
		var since := Music.seconds_since_stop()
		_check(since >= 0.0 and since < 10.0, "seconds_since_stop() 合理（%.2fs）" % since)

	_finish()
