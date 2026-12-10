class_name Music
extends Node
## 背景音乐层：全局 `Music.play(&"house_main")`，一个名字 = 一个文件
## （`assets/audio/bgm/<名字>.ogg`，也认 .wav / .mp3）。
##
## 和 `Sfx` 同一套骨架：`class_name` 静态单例 + **懒建**（第一次调用时挂到 root），
## 不注册 autoload —— 这样 `--script` 跑的测试里也能直接用，而且**换场景不会断**
##（节点挂在 `SceneTree.root` 下，不在 `current_scene` 里，切场景不会被带走）。
##
## **缺文件就静音**，只在第一次缺的时候打一行日志；文件丢进来就响 ——
## 曲目后补进来不用改任何一行调用代码。
##
## 为什么是 2 个播放器而不是 1 个：
##   换曲要**交叉淡化**（旧的淡出、新的淡入同时进行）。1 个播放器只能硬切，
##   或者「先停再放」中间留一段静默 —— 进 3D 那一刀尤其明显（黑接黑，声音却断一下）。
##
## 为什么 duck 走 `volume_db` 而不是 `AudioServer.set_bus_volume_db`：
##   设置页那个滑块（`Settings.music`）已经在拧 **Music 总线**的音量了
##（见 settings.gd 的 `_apply_bus(BUS_MUSIC, music)`）。这里再动总线，两条会互相覆盖 ——
##   滑块拉到 0 会被 duck 拉回来、duck 结束又会把用户设的音量冲掉。
##   所以 duck 只在**播放器自己**身上叠一层偏移，见 `_apply_volumes`。
##
## 音量 = 淡化音量 + duck 偏移。两个 tween 各写各的字段，
## `_apply_volumes` 每次把两者加起来送到播放器 —— 交叉淡化时压低、压低时换曲，都不打架。

## 曲目目录（相对 res://）。
const DIR := "res://assets/audio/bgm/"
## 认的扩展名，按这个顺序找第一个存在的。
const EXTS := ["ogg", "wav", "mp3"]

## 换曲交叉淡化时长（秒）。0 = 硬切。
const FADE := 0.8
## 「受伤」时压低多少 dB（负数 = 变小）。
const DUCK_DB := -9.0
## 压下去用多久（秒）。
const DUCK_IN := 0.25
## 拉回来用多久（秒）。
const DUCK_OUT := 0.9

## 「专注」：**自己**动手（用道具 / 开炮）时把 BGM 让开多少 dB。
## 比受伤那档（-9）浅一半 —— 听感是「注意力收拢」，不能被读成「出事了」。
const FOCUS_DB := -5.0
## 「专注」：**猫**动手时让开多少。
## 比玩家浅一档：它的动作没有镜头推进（多数是原地灯排故障 / 低头嚼），
## 压到 -5 只会像「音乐无故变小」，-3 才刚好是「让开一点、你看着」。
const FOCUS_DB_FOE := -3.0
## 让开用多久（秒）：跟手。慢了就不像专注，像换曲。
const FOCUS_IN := 0.15
## 收回来用多久（秒）：比 DUCK_OUT（0.9）干脆一点。
const FOCUS_OUT := 0.5

## 淡出到这个电平就当作「没声了」，直接 stop（dB）。−60dB 人耳已经听不见。
const SILENT_DB := -60.0
## 引擎允许的最低音量（再低会 clamp 报错）。
const FLOOR_DB := -80.0

## 唯一实例。第一次 play() 时懒建，挂在 root 下（换场景不会被带走）。
static var _inst: Music

var _players: Array[AudioStreamPlayer] = []
## 每个槽的**淡化**音量（交叉淡化 tween 写它，duck 不碰）。
var _fade_db: Array[float] = []
## 当前曲在哪个槽（0 / 1）。另一个槽是「正在退场的上一首」。
var _idx := 0
## 当前曲名。**幂等的关键**：同名还在响就什么都不做（跨场景 / 每回合调用都安全）。
var _cur := &""
## duck 叠加上去的偏移（0 = 不压）。和 `_fade_db` 相加后送到播放器。
## **它不是一个独立的数，而是各层里最深的那一个**（见 _duck_target）——
## 分区压低的机制全靠这一条：层只是「要求」，实际值只有一份。
var _duck_db := 0.0
## 分区压低：层名 → 这一层此刻要压多少 dB。
## 为什么要分层而不是一个数：「开炮过程」（-5）和「挨实弹」（-9）会同时存在。
## 单层的话，受伤那层收回时会把开炮那层一起放开 —— 表现就是
## 「挨了一下之后，剩下半段开炮演出音乐是满的」，也就是最该专注的地方反而没了。
var _layers := {}
var _fade_tween: Tween
var _duck_tween: Tween
var _cache := {}          ## 名字 → AudioStream（**只存查到的**，查不到不写；见 _stream）
var _warned := {}         ## 名字 → true：缺文件日志只打一次（但下次 play 会重查盘）
var _plays := 0           ## 真的起播过几次（测试用）
var _stopped_at := -999.0 ## 上一次 stop() 的时刻（结算要「停满 1 秒再接」）
## 还没进树时接到的 play 请求（进树后由 _ready 补放）。
## 存在的理由见 _ensure：house_game._ready 里是**同步**调 _await_entry 的，
## 那时 root 正在 set up children，add_child 会被引擎拒绝 —— 只能 deferred 挂上去。
var _pending := &""

func _ready() -> void:
	_build()
	# 进树之前接到的请求，现在补上 —— 否则「进屋那一首」会整段丢掉。
	if _pending != &"":
		var want := _pending
		_pending = &""
		_cur = &""      ## 清掉"已受理"的假状态，下面这一下才会真的起播
		_play(want, 0.0)

## 离开场景树（引擎退出）时先停干净。
## 播放中的 playback 被 AudioServer 持有时，引擎退出会报
## 「ObjectDB instances leaked / resources still in use」—— 那行日志看着像漏了东西。
func _exit_tree() -> void:
	for p in _players:
		if p != null and is_instance_valid(p):
			p.stop()
			p.stream = null

## 建两个播放器。**不放在 `_ready()` 里等它**：`--script` 跑的测试在 SceneTree
## 还没开始迭代的时候就要用了，那种时刻 add_child 不会立刻触发 _ready。
func _build() -> void:
	if not _players.is_empty():
		return
	process_mode = Node.PROCESS_MODE_ALWAYS     ## 暂停时音乐照放（结算幕那种局面）
	set_process(false)
	for _i in 2:
		var p := AudioStreamPlayer.new()
		p.name = "Layer%d" % _players.size()
		p.bus = &"Music"
		p.process_mode = Node.PROCESS_MODE_ALWAYS
		p.volume_db = SILENT_DB
		add_child(p)
		_players.append(p)
		_fade_db.append(SILENT_DB)

# ---------------------------------------------------------------- 对外入口（全静态）

## 放一首。**同名还在响就什么都不做**（返回 false）——
## 所以「每回合调一次」「每个场景的 _ready 调一次」都是安全的，不会重启、不会叠。
## 换曲是交叉淡化（`fade` 秒），0 = 硬切。
static func play(name: StringName, fade := FADE) -> bool:
	var m := _ensure()
	return m != null and m._play(name, fade)

## 淡出停下（`fade` 秒；0 = 立刻停）。记下停的时刻，给「停 1 秒再接结算曲」用。
static func stop(fade := FADE) -> void:
	var m := _ensure()
	if m != null:
		m._stop(fade)

## 压低（「玩家挨实弹」那一下）。
##   db     = 压低多少（负数；默认 DUCK_DB）
##   hold_s > 0 → **保持这么久后自己拉回**（不用外面再调 unduck）
##   hold_s = 0 → 一直压着，等外面的 unduck()
##
## 这一条固定在 `&"hurt"` 层上 —— 和「专注」那层（duck_layer）互不干扰。
static func duck(db := DUCK_DB, hold_s := 0.0) -> void:
	var m := _ensure()
	if m != null:
		m._duck_layer(&"hurt", db, DUCK_IN, hold_s)

## 拉回原音量。delay > 0 = 等这么久再开始拉（给「跟着某个音效收尾」用）。
## 只收 `&"hurt"` 这一层：别的层（专注）还在压的话，音乐回到那一档、不是回满。
static func unduck(delay := 0.0) -> void:
	var m := _ensure()
	if m != null:
		m._unduck_layer(&"hurt", delay, DUCK_OUT)

## 压一层（层名 = 谁在压）。同一层重复调用 = 改这一层的目标值，不会叠成两倍。
##
## 多层同时存在时取**最深**的那个 —— 所以「开炮过程中又挨了一发实弹」会先到 -9，
## 受伤那层收回后回到专注那一档（-5），而不是直接回满。
static func duck_layer(key: StringName, db: float, fade := DUCK_IN) -> void:
	var m := _ensure()
	if m != null:
		m._duck_layer(key, db, fade)

## 收一层。别的层还在压就只回到那一层（这就是分层和单层的区别）。
static func unduck_layer(key: StringName, delay := 0.0, fade := DUCK_OUT) -> void:
	var m := _ensure()
	if m != null:
		m._unduck_layer(key, delay, fade)

## 一键收回所有层（换局 / 停曲）。
## 上一局被代际号掐断的演出（`if gen != _gen: return`）不会留下残余压低 ——
## 没有它，一次换局就能让整首主曲闷在 -5。
static func clear_duck() -> void:
	var m := _ensure()
	if m != null:
		m._clear_duck()

## 这个名字在工程里存不存在（第 8 首那种「有就用、没有就降级」的分支靠它）。
static func has(name: StringName) -> bool:
	var m := _ensure()
	return m != null and m._stream(name) != null

## 现在在放哪一首（没在放 = &""）。
static func current() -> StringName:
	var m := _ensure()
	return m._cur if m != null else &""

## 离上一次 stop() 过了多久（秒）。结算要「停满 1 秒再接」，用它算。
static func seconds_since_stop() -> float:
	var m := _ensure()
	return (m._now() - m._stopped_at) if m != null else 999.0

## 某首曲子有多长（秒）；文件不在位就 0。
static func length(name: StringName) -> float:
	var m := _ensure()
	if m == null:
		return 0.0
	var s := m._stream(name)
	return s.get_length() if s != null else 0.0

## 测试 / 调试用。
static func is_ducked() -> bool:
	var m := _ensure()
	return m != null and m._duck_db < -0.5

static func duck_db_now() -> float:
	var m := _ensure()
	return m._duck_db if m != null else 0.0

static func played_count() -> int:
	var m := _ensure()
	return m._plays if m != null else 0

static func bus_name() -> StringName:
	var m := _ensure()
	if m == null or m._players.is_empty():
		return &""
	return m._players[0].bus

## 测试收尾：把实例从树上摘掉（不然引擎退出会报 leaked）。
static func teardown() -> void:
	if _inst == null or not is_instance_valid(_inst):
		return
	for p in _inst._players:
		p.stop()
		p.stream = null
	_inst._players.clear()
	_inst._fade_db.clear()
	_inst._cache.clear()
	_inst._layers.clear()
	_inst.free()
	_inst = null


# ---------------------------------------------------------------- 内部

## 拿实例；第一次调用时建好并挂到 root 下。引擎还没 main loop 时返回 null。
static func _ensure() -> Music:
	if _inst != null and is_instance_valid(_inst):
		return _inst
	var loop := Engine.get_main_loop() as SceneTree
	if loop == null or loop.root == null:
		return null
	var n := Music.new()
	n.name = &"Music"
	n._build()                  # 先把播放器挂上，再整体进树（不依赖 _ready 时机）
	# ⚠️ **一律 deferred，不试同步**。
	# root 在 `_propagate_ready` 期间（= 任何一个场景的 `_ready` 里）`add_child` 会被拒：
	#   ERROR: Parent node is busy setting up children, add_child() failed.
	# 这不是可以 catch 的异常，只会在后台刷一行红字（`data.blocked > 0`）。
	# 既然每个入口（TerminalBoot / TutorialShow / HouseGame）都在自己的 _ready 里
	# 第一次碰音乐，那就不试同步了 —— 试了一定失败、一定刷红。
	# 代价：这一帧的 play 请求排队，下一帧 _ready 补播（见 _pending / _play）。
	loop.root.add_child.call_deferred(n)
	_inst = n
	return n

func _play(name: StringName, fade: float) -> bool:
	if _players.is_empty():
		return false
	# 还没挂进树（deferred 那一段）：**先受理** —— 对外表现和"已经在放"一致
	#（current() / played_count() / 返回值都对），进树后由 _ready 补播。
	# 不在这里硬播：player 不在树里时 play() 引擎会直接报
	# 「Playback can only happen when a node is inside the scene tree」。
	if not is_inside_tree():
		_pending = name
		_cur = name
		_plays += 1
		return true
	# 幂等：同一首还在响 → 什么都不做。
	# 这一条是整个方案的地基：菜单曲跨 3 个场景不断、每回合 _sync_music 随便调，
	# 全靠这里把重复调用吞掉。**没有它，每回合都会把音乐从头切一遍。**
	if name == _cur and _players[_idx].playing:
		return false
	var s := _stream(name)
	if s == null:
		return false
	var old_i := _idx
	var new_i := 1 - _idx
	var nxt := _players[new_i]
	# 这一槽可能刚退场（stream 还挂着但没在播）：清掉，免得下一次换曲泄漏
	if nxt.stream != null and not nxt.playing:
		nxt.stream = null
	nxt.stream = s
	_fade_db[new_i] = SILENT_DB
	nxt.play()
	_idx = new_i
	_cur = name
	_plays += 1
	_crossfade(old_i, new_i, fade)
	return true

## 旧槽淡出 + 新槽淡入，同一条 tween 并行跑；跑完把旧槽彻底停掉。
func _crossfade(old_i: int, new_i: int, fade: float) -> void:
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	var old := _players[old_i]
	if old_i == new_i or old == null or not old.playing or fade <= 0.0:
		if old != null and old_i != new_i:
			old.stop()
			old.stream = null
		_fade_db[old_i] = SILENT_DB
		_fade_db[new_i] = 0.0
		_apply_volumes()
		return
	_fade_tween = create_tween().set_parallel(true)
	_fade_tween.tween_method(_set_fade.bind(old_i), _fade_db[old_i], SILENT_DB, fade)
	_fade_tween.tween_method(_set_fade.bind(new_i), SILENT_DB, 0.0, fade)
	_fade_tween.chain().tween_callback(_retire.bind(old_i))
	_apply_volumes()

## 交叉淡化跑完：旧的停掉、清空 stream（新曲不动）。
func _retire(old_i: int) -> void:
	var old := _players[old_i]
	if old != null:
		old.stop()
		old.stream = null
	_fade_db[old_i] = SILENT_DB
	_apply_volumes()

func _stop(fade: float) -> void:
	_stopped_at = _now()
	_cur = &""
	_pending = &""          ## 还没补播的请求也一并取消（"停"比"等一下要放的那首"优先）
	# 停曲 = 压低没有意义了。层必须清干净：结算前停 1 秒再接下一首，
	# 要是把上一局那档 -5 带过去，结算曲一上来就是闷的（而且再没人会去收它）。
	_clear_duck()
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
		_fade_tween = null
	var tw: Tween = create_tween().set_parallel(true) if fade > 0.0 else null
	var fading := false
	for i in _players.size():
		var p := _players[i]
		if p == null:
			continue
		if not p.playing:
			_fade_db[i] = SILENT_DB
			continue
		if fade <= 0.0:
			p.stop()
			p.stream = null
			_fade_db[i] = SILENT_DB
		else:
			tw.tween_method(_set_fade.bind(i), _fade_db[i], SILENT_DB, fade)
			fading = true
	if fading:
		tw.chain().tween_callback(_kill_all)
		_fade_tween = tw
	else:
		if tw != null:
			tw.kill()
		_kill_all()

func _kill_all() -> void:
	for i in _players.size():
		var p := _players[i]
		_fade_db[i] = SILENT_DB
		if p != null:
			p.stop()
			p.stream = null
	_apply_volumes()

## 压一层。`hold_s > 0` → 保持这么久后**只收这一层**（不用外面再调 unduck_layer）。
func _duck_layer(key: StringName, db: float, fade: float, hold_s := 0.0) -> void:
	_layers[key] = db
	_retarget_duck(fade)
	if hold_s > 0.0 and is_inside_tree():
		# 到期只收「还是这个值」的那一层：期间外面又 duck_layer 改了它，
		# 说明那是一次新的压低，旧的计时器不准把新的收掉。
		var held: float = db
		get_tree().create_timer(hold_s).timeout.connect(func() -> void:
			if _layers.has(key) and is_equal_approx(float(_layers[key]), held):
				_unduck_layer(key, 0.0, DUCK_OUT))

## 收一层。别的层还在 → 只回到那一层（这是分层和单层的全部区别）。
func _unduck_layer(key: StringName, delay: float, fade: float) -> void:
	_layers.erase(key)
	_retarget_duck(fade, delay)

## 所有层一起收回（换局 / 停曲）。
func _clear_duck() -> void:
	if _layers.is_empty() and is_zero_approx(_duck_db):
		return
	_layers.clear()
	_retarget_duck(FOCUS_OUT)

## 此刻该压到多少：所有层里**最深**的那一个（没有层 = 0 = 不压）。
func _duck_target() -> float:
	var t := 0.0
	for v in _layers.values():
		t = minf(t, float(v))
	return t

## 把实际压低值重新指向 `_duck_target()`。
##   fade  = 走多少秒（0 会立刻到位）
##   delay > 0 = 等这么久再走；**那时会重算一次目标** —— 等待期间层可能又变了，
##               拿一个过时的目标去拉，就会拉到错误的一档（原来的单层实现没这个问题，
##               分层之后必须重算）。
func _retarget_duck(fade: float, delay := 0.0) -> void:
	if _duck_tween != null and _duck_tween.is_valid():
		_duck_tween.kill()
		_duck_tween = null
	if delay > 0.0:
		if not is_inside_tree():
			return
		get_tree().create_timer(delay).timeout.connect(func() -> void:
			_retarget_duck(fade))
		return
	var target := _duck_target()
	if is_equal_approx(target, _duck_db):
		return
	_duck_tween = create_tween()
	_duck_tween.tween_method(_set_duck, _duck_db, target, maxf(fade, 0.001))

func _set_fade(v: float, i: int) -> void:
	_fade_db[i] = v
	_apply_volumes()

func _set_duck(v: float) -> void:
	_duck_db = v
	_apply_volumes()

## 两个分量相加后写进播放器。每次淡化 / 压低推进一帧都会走这里。
## 分开算的理由：交叉淡化和 duck 可能同时在跑（受击那一下正好在换曲），
## 各写各的字段才不会被对方覆盖掉。
func _apply_volumes() -> void:
	for i in _players.size():
		var p := _players[i]
		if p != null:
			p.volume_db = maxf(_fade_db[i] + _duck_db, FLOOR_DB)

func _now() -> float:
	return float(Time.get_ticks_usec()) / 1000000.0

## 找曲目文件。**查到才缓存**，查不到只记一次日志、下次 play 重查盘 ——
## 和 sfx.gd 同一个道理：编辑器运行时把 .ogg 丢进目录，本次会话还没导入，
## 一次失败不能让这个名字在整个进程里永久哑掉（表现就是「明明有文件，一声都没有」）。
func _stream(name: StringName) -> AudioStream:
	if _cache.has(name):
		return _cache[name]
	var found: AudioStream = null
	for ext in EXTS:
		var path: String = DIR + str(name) + "." + ext
		# ⚠️ 这里**不能**用 FileAccess.file_exists() 先探盘：导出后 .ogg/.wav 是以
		# 「导入产物 + remap 指针」打进 pck 的，原路径那个"文件"在包里根本不存在 →
		# file_exists 恒为 false → 每首曲子都在这里被 continue 掉，**导出版整段静音**
		#（编辑器里文件真在盘上，所以这么写在本机永远看不出来）。
		# ResourceLoader.exists() 走 remap，编辑器 / 导出两边都对；而「文件丢进目录、
		# 但还没导入」它照样是 false（见 test_house3d.gd ⑧d 的注释）——
		# 所以原来那次磁盘探测不但多余，还是导出版静音的唯一原因。
		if not ResourceLoader.exists(path):
			continue
		found = load(path) as AudioStream
		if found != null:
			break
	if found != null:
		_loop(found)
		_cache[name] = found
	elif not _warned.has(name):
		_warned[name] = true
		print("[音乐] 没有 %s%s（静音；文件丢进来就响）" % [DIR, name])
	return found

## 循环播放：在**资源上**设，省得每个 .ogg 都要去导入面板手动勾 loop。
## 三种流各有一套属性名，统一处理；设不了的静默跳过。
func _loop(s: AudioStream) -> void:
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	elif s is AudioStreamMP3:
		(s as AudioStreamMP3).loop = true
	elif s is AudioStreamWAV:
		(s as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD

