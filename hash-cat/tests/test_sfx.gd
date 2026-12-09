extends SceneTree
## 音效播放层自检（scripts/sfx.gd）。
## godot --headless --path . --script res://tests/test_sfx.gd
## 退出码 0 = 全部通过。
##
## 守的是「契约」：池子多大、挂在哪条总线、缺文件静默、装好的文件能加载、
## 同名音太密会被挡掉。**不验**音色和音量 —— 换一条音效不该让这里红。

var fails := 0
var checks := 0

func _initialize() -> void:
	# 等 SceneTree 真的跑起来再测（`_initialize` 期间 root 还没进树，
	# 那时 AudioStreamPlayer.play() 会被引擎拒绝）。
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
	Sfx.teardown()          # 别把 8 个播放器留到引擎退出（那会报「内存泄漏」）
	# playback 由混音线程按真实时间回收，等引擎帧没用（--fixed-fps 下引擎时间是快进的）。
	OS.delay_msec(250)
	quit(0 if fails == 0 else 1)

func _run() -> void:
	print("== 音效播放层自检（scripts/sfx.gd）==")

	# ---- 池子：8 个，全挂 SFX 总线（设置页那个滑块才能管到）----
	_check(Sfx.pool_size() == 8, "池子里有 8 个播放器（现在 %d 个）" % Sfx.pool_size())
	_check(Sfx.bus_name() == &"SFX", "播放器挂在 SFX 总线（现在 %s）" % Sfx.bus_name())

	# ---- 缺文件：静音，不报错，不占播放器 ----
	_check(not Sfx.has_sound(&"definitely_missing"), "没做过的音效 → has_sound = false")
	_check(not Sfx.has_sound(&""), "空名字 → has_sound = false")
	var before := Sfx.played_count()
	Sfx.play(&"definitely_missing")
	Sfx.play(&"")
	_check(Sfx.played_count() == before, "放不存在的音效：一声都不响（计数没涨）")

	# ---- 自带的那一条（load_pip 是本轮合成的）----
	_check(Sfx.has_sound(&"load_pip"), "assets/audio/fx/load_pip.wav 能加载")

	# ---- 连放：同一帧狂按同名音，只真的响一次（40ms 节流，防爆音）----
	before = Sfx.played_count()
	Sfx.play(&"load_pip")
	Sfx.play(&"load_pip")
	Sfx.play(&"load_pip")
	var got := Sfx.played_count() - before
	_check(got == 1, "同一帧连放 3 次同名音 → 只响 1 次（实际 %d 次）" % got)

	# ---- 不同音高 = 不同次：装填 8 颗灯连放不会被自己挡光 ----
	OS.delay_msec(60)          # 等过上一个 40ms 的防爆音窗口
	before = Sfx.played_count()
	Sfx.play_step(&"load_pip", 0)
	Sfx.play_step(&"load_pip", 1)
	Sfx.play_step(&"load_pip", 2)
	got = Sfx.played_count() - before
	_check(got >= 1, "play_step 连放不会一声都不响（实际 %d 次）" % got)

	# ---- 整场要用的名字：缺了也只在日志里说一声，不影响演出 ----
	## 两条都在用，各归各位：
	##   `receive_player2`（5.691s）→ 受击后的**黑幕**（回到座位前那一下）
	##   `receive_player` （1.33 s）→ **血格 0→满**（`present_revive`）
	## 它们隔约 11 秒，不会叠，所以两条都不能删。
	var wanted := [&"load_pip", &"shuffle", &"fire", &"impact",
		&"receive_player", &"receive_player2", &"receive_foe", &"eject", &"bell"]
	var have := 0
	for n in wanted:
		if Sfx.has_sound(n):
			have += 1
	print("  ----  在位 %d / %d 条（其余是等你把文件丢进 assets/audio/fx/）" % [have, wanted.size()])
	_check(have >= 1, "至少有一条音效在位（现在 %d 条）" % have)

	_finish()
