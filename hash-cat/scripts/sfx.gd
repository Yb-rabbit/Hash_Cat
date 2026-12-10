class_name Sfx
extends Node
## 音效播放层：全局 `Sfx.play(&"fire")`，一个名字 = 一个文件
## （`assets/audio/fx/<名字>.ogg`，也认 .wav / .mp3）。
##
## 用 `class_name` 静态单例 + **懒建**（第一次 play 时挂到场景树 root），
## 不注册 autoload —— 这样 `--script` 跑的测试里也能直接用。
## **缺文件就静音**，只在第一次缺的时候打一行日志 —— 演出代码可以放心先调，
## 音频后补进来不用改任何一行。
##
## 为什么是 8 个播放器而不是 1 个：
##   `AudioStreamPlayer.play()` 是**重启**，不是叠放。装填那一拍是 8 颗灯、
##   每颗 50ms（`fill_step`），共用一个播放器只会听见最后一声。这里池化：
##   先挑空闲的，全在响就抢「开始最早」的那个。
##
## 为什么同名音 40ms 内丢掉一次：
##   同一条波形在几毫秒内叠两遍、相位还相同时，音量直接翻倍（+6dB 的爆音）。
##   40ms 比人耳能分辨的音效粒度还短，丢掉听不出来，但能防「啪」。
##
## 所有播放器都挂在 **SFX 总线**上：设置页那个滑块（`Settings.sfx`）直接管住
## 它们，这里不碰任何音量常量，也不进 Music。

## 播放器个数。装填最密的一段是 8 颗 × 50ms、音效 70ms ⇒ 同时最多 3 个；
## 再叠上开炮 / 洗牌 / 摇铃 / 命中，8 个是「永远够」的安全值。
## 引擎默认混音通道是 32 路，这里离上限还远。
const POOL := 8
## 音效目录（相对 res://）。做好的几条都在 `assets/audio/fx/`。
const DIR := "res://assets/audio/fx/"
## 认的扩展名，按这个顺序找第一个存在的。
const EXTS := ["wav", "ogg", "mp3"]
## 同名音的最小间隔（秒）。
const MIN_GAP := 0.04
## 装填连放时每颗之间的升调量（倍率）。第 0 颗 1.0，第 7 颗 ≈ 1.084 ——
## 刚好一个半音，听感是「在往上数」，又不会跑调。
const STEP_PITCH := 0.012
## 截断前淡出多久（秒）。play() 的 max_len 到点直接 stop() 会「啪」一下
## （波形从有声突然跳到 0），淡出去听不出来。
const FADE := 0.06

## 唯一实例。第一次 play() 时懒建，挂在 root 下（换场景不会被带走）。
static var _inst: Sfx

var _players: Array[AudioStreamPlayer] = []
## 每个槽「这次是什么时候开始响的」（秒）。全占用时靠它挑最老的复用。
var _started: Array[float] = []
## 每个槽「该在什么时候淡出停掉」（秒，0 = 这次不截，播完文件）。
var _cut_at: Array[float] = []
## 每个槽这次的实际音量 —— 淡出要从它往下减，不能一律减到 0dB。
var _base_db: Array[float] = []
var _cache := {}      ## 名字 → AudioStream（**只存查到的**，查不到不写；见 _stream）
var _warned := {}     ## 名字 → true：缺文件日志只打一次（但下次 play 会重查盘）
var _last := {}       ## 名字 → 上次播放的时刻（秒），防爆音用
var _played := 0      ## 真的响过几次（测试用；被节流挡掉的不算）

func _ready() -> void:
	_build_pool()          # 有人手动 add_child 一个实例时也补上

## 离开场景树（换场景 / 引擎退出）时先停干净。
## 播放中的 playback 被 AudioServer 持有时，引擎退出会报
## 「ObjectDB instances leaked / resources still in use」—— 那行日志看着像漏了东西。
func _exit_tree() -> void:
	for p in _players:
		if p != null and is_instance_valid(p):
			p.stop()
			p.stream = null

## 建 8 个播放器。**不放在 _ready() 里等它**：`--script` 跑的测试在 SceneTree
## 还没开始迭代的时候就要用了，那种时刻 add_child 不会立刻触发 _ready。
func _build_pool() -> void:
	if not _players.is_empty():
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)      # 没人要截断时别每帧空转（_play 里按需打开）
	for _i in POOL:
		var p := AudioStreamPlayer.new()
		p.name = "Voice%d" % _players.size()
		p.bus = &"SFX"
		p.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(p)
		_players.append(p)
		_started.append(-1.0)
		_cut_at.append(0.0)
		_base_db.append(0.0)

## 放一声（全局入口）。db 加在 0 上（负数 = 轻一点），pitch 是倍率（0.75 = 低四度）。
##
## max_len > 0 = **最多响这么久**（秒），到点前 FADE 秒淡出停掉。
## 为什么要它：你做的音效自带长尾（fire 2.66s / shuffle 2.66s / impact 1.33s），
## 每次都完整播完就会和下一拍的声音叠在一起 —— 几条长尾混成一片「嗡」，
## 反而听不出「现在发生的是哪个动作」。这正是「音频好混乱」的真正原因。
## 文件本身不用剪：同一个 impact.ogg 受击留 0.6s、别的场合留 0.25s 都行。
## 文件比 max_len 短（或 max_len = 0）就正常播完，一次多余的判断。
static func play(name: StringName, db := 0.0, pitch := 1.0, max_len := 0.0) -> void:
	var s := _ensure()
	if s != null:
		s._play(name, db, pitch, max_len)

## 装填的连放：第 k 颗比第 0 颗高一点点（升调 = 「在数数」），其余同 play()。
static func play_step(name: StringName, k: int, db := 0.0) -> void:
	var s := _ensure()
	if s != null:
		s._play(name, db, 1.0 + STEP_PITCH * float(maxi(k, 0)))

## 拿实例；第一次调用时建好并挂到 root 下。引擎还没 main loop 时返回 null。
static func _ensure() -> Sfx:
	if _inst != null and is_instance_valid(_inst):
		return _inst
	var loop := Engine.get_main_loop() as SceneTree
	if loop == null or loop.root == null:
		return null
	var n := Sfx.new()
	n.name = &"Sfx"
	n._build_pool()             # 先把 8 个播放器挂上，再整体进树（不依赖 _ready 时机）
	loop.root.add_child(n)
	_inst = n
	return n

## 放一声（实例方法 —— 外面永远走上面的 static play()）。
func _play(name: StringName, db := 0.0, pitch := 1.0, max_len := 0.0) -> void:
	if _players.is_empty():
		return
	var s := _stream(name)
	if s == null:
		return
	var now := _now()
	var prev: float = float(_last.get(name, -999.0))
	if now - prev < MIN_GAP:
		return
	_last[name] = now
	var i := _slot()
	var p := _players[i]
	if not p.is_inside_tree():
		return          # 极早期调用（还没进树）：丢掉这一声，别刷引擎错误
	p.stream = s
	p.volume_db = db
	# 每次微抖 3 分：八颗连放时相位被打散，不会叠成「噗」的一声。
	p.pitch_scale = clampf(pitch * randf_range(0.97, 1.03), 0.05, 8.0)
	p.play()
	_started[i] = now
	_base_db[i] = db
	# 截断：只有文件真的比 max_len 长才启用（短文件不做无用功）。
	if max_len > 0.0 and s.get_length() > max_len:
		_cut_at[i] = now + max_len
		set_process(true)
	else:
		_cut_at[i] = 0.0
	_played += 1

## 到一个槽的截断时刻就淡出停掉。没人要截时 set_process(false)（见 _play）。
func _process(_delta: float) -> void:
	var now := _now()
	var busy := false
	for i in _players.size():
		if _cut_at[i] <= 0.0:
			continue
		var p := _players[i]
		if p == null or not p.playing:
			_cut_at[i] = 0.0
			continue
		var left := _cut_at[i] - now
		if left <= 0.0:
			p.stop()
			p.volume_db = _base_db[i]
			_cut_at[i] = 0.0
			continue
		busy = true
		if left < FADE:
			# 线性 → dB：1.0 = 原音量，0.001 ≈ −60dB（听不见）
			p.volume_db = _base_db[i] + linear_to_db(maxf(left / FADE, 0.001))
	if not busy:
		set_process(false)


## 这条音效在这个工程里存不存在（调试 / 测试用）。
static func has_sound(name: StringName) -> bool:
	var s := _ensure()
	return s != null and s._stream(name) != null

## 这条音效有多长（秒）；文件不在位就 0。
## 给「跟着这声音收尾」用 —— 比如受击时把 BGM 压低，
## 等 receive_player2 快放完了再拉回来（见 house_presenter.present_fire）。
static func length(name: StringName) -> float:
	var s := _ensure()
	if s == null:
		return 0.0
	var st := s._stream(name)
	return st.get_length() if st != null else 0.0

## 池子有几个播放器（测试用）。
static func pool_size() -> int:
	var s := _ensure()
	return s._players.size() if s != null else 0

## 播放器挂在哪个总线（测试用）。
static func bus_name() -> StringName:
	var s := _ensure()
	return s._players[0].bus if s != null and not s._players.is_empty() else &""

## 到目前为止真的响过几次（测试用；缺文件 / 被 40ms 节流挡掉的都不算）。
static func played_count() -> int:
	var s := _ensure()
	return s._played if s != null else 0

## 测试收尾：把实例从树上摘掉。不然引擎退出时会报「ObjectDB instances leaked」，
## 那行日志看着像我们漏了东西。
static func teardown() -> void:
	if _inst != null and is_instance_valid(_inst):
		for p in _inst._players:
			p.stop()
			p.stream = null          # 不断开的话，音频流会被引擎算成「退出时仍在使用」
		_inst._players.clear()
		_inst._started.clear()
		_inst._cut_at.clear()
		_inst._base_db.clear()
		_inst.free()
	_inst = null

func _now() -> float:
	return float(Time.get_ticks_usec()) / 1000000.0

## 挑一个槽：先空闲的，全在响就抢开始最早的。
func _slot() -> int:
	for i in _players.size():
		if not _players[i].playing:
			return i
	var oldest := 0
	for i in _started.size():
		if _started[i] < _started[oldest]:
			oldest = i
	return oldest

func _stream(name: StringName) -> AudioStream:
	if _cache.has(name):
		return _cache[name]
	var found: AudioStream = null
	for ext in EXTS:
		var path: String = DIR + str(name) + "." + ext
		# ⚠️ 不能先用 FileAccess.file_exists() 探盘：导出后 .wav/.ogg 是以「导入产物 +
		# remap 指针」打进 pck 的，原路径那个"文件"在包里不存在 → file_exists 恒为
		# false → 每一条音效都在这里被 continue 掉，**导出版一声都没有**
		#（编辑器里文件真在盘上，所以本机测不出来）。
		# ResourceLoader.exists() 走 remap，编辑器 / 导出两边都对；「文件丢进来了但
		# 还没导入」它照样是 false（见 test_house3d.gd ⑧d），那次磁盘探测本就多余。
		if not ResourceLoader.exists(path):
			continue
		found = load(path) as AudioStream
		if found != null:
			break
	# 查到才缓存。查不到**不写** `_cache` —— 否则「文件丢进来就响」这句是假的：
	# 一次失败会让这个名字在整个进程里永久哑掉。新增音效最常撞上这个 ——
	# 编辑器运行时把 .ogg 丢进目录，本次会话还没导入，之后连热重载都救不回来，
	# 表现就是「明明加了文件，游戏里一声都没有」。现在每次 play 都会重查盘，
	# 一旦导入完成，下一声就响了。
	if found != null:
		_cache[name] = found
	elif not _warned.has(name):
		_warned[name] = true
		print("[音效] 没有 %s%s（静音；文件丢进来就响）" % [DIR, name])
	return found
