class_name HousePresenter
extends Node
## HOUSE3D 的演出总控：把「规则层发生了什么」翻译成镜头 / 灯 / 炮 / 音效。
##
## 规矩：这里一步规则都不判。谁先手、几条新鲜、扣多少血，全部由调用方传进来；
## 本文件只负责把它们演出来，而且每个 present_* 都是可以 await 的。
##     await house.present_load(5, 3, 2)
##     await house.present_fire(Rules.AI, Rules.Suit.EXPIRED, 1)
## anim = false 时全部瞬完（headless / 自检 / 截图），和 2D 的 battle_ui 一个套路。
##
## 装填那一拍（= 2D 的「公开配比 → 洗牌封存 → 圆点落位」）：
##   1. 分堆填入：蓝段 fresh 颗 + 红段 expired 颗，从左往右一颗一颗亮
##   2. 洗牌：已装的全部转黄 + 洗牌音效，停 yellow_hold（黄是中性色，不泄题）
##   3. 落位：黄 → 中性暗白，从左往右 = 第 1 发 … 第 N 发
##   4. 回玩家视角
##
## 零件全按 NodePath 取（和 ShotState / HouseScoreboard / HouseTurret 一致）：
## 导出字段就是"路径"，默认值已经填好，tscn 里不用配也能跑。

## 某一拍开始 / 结束（id: intro / load / fire …），给调试和测试用。
signal step_started(id: StringName)
signal step_finished(id: StringName)

@export_group("零件")
@export var director: NodePath = ^"../Director"
@export var scoreboard: NodePath = ^"../Scoreboard"
@export var turret: NodePath = ^"../Turret"
## 顶灯（入场时往暗走一点，起点必须是场景里的原亮度）。
@export var main_spot: NodePath = ^"../Lights/MainSpot"
## 环境光（同上，只动 ambient_light_energy）。
@export var world_environment: NodePath = ^"../WorldEnvironment"
## 炮口火光（平时关着，开炮那一瞬间亮起）。
@export var muzzle_light: NodePath = ^"../MuzzleFlash"
## 洗牌音效。stream 留空就不播（音效文件还没做，先把挂点留好）。
@export var shuffle_player: NodePath = ^""

@export_group("入场运镜（glb 自带）")
## glb 里的 AnimationPlayer：Room/AnimationPlayer。
@export var room_anim_player: NodePath = ^"../Room/AnimationPlayer"
## 运镜驱动的相机：Room/CAM_Player（末帧正好落在 Cameras/CamPlayer 的位置上）。
@export var room_entry_camera: NodePath = ^"../Room/CAM_Player"
## 播哪一段运镜。名字就是 Blender 导出的 action 名。
@export var entry_anim: StringName = &"CAM_PlayerAction"

@export_group("灯光（default → night，只往暗走）")
## default 预设的主灯能量（= Preview 里那个亮度，玩家看得清环境）。
@export var room_energy_default := 3.2
## night 预设的主灯能量。
@export var room_energy_night := 1.8
## default 预设的环境光能量。
@export var ambient_default := 0.45
## night 预设的环境光能量。
@export var ambient_night := 0.27
## 入场结束时走到 night 的多少：0.25 = 只暗一点点，0 = 完全不动。
@export_range(0.0, 1.0, 0.01) var intro_dim := 0.25

## 关掉 = 所有节拍瞬完，只等一帧。
@export var anim := true

## 打开后：一进场景就用假数据把整条链演一遍（开场 → 装填 → 轮到谁 → 打猫一发）。
## 纯粹是给自己 F6 看效果的开关，接进真游戏之前记得关掉（规则层接进来之后它不该自己演）。
@export var demo_on_ready := false

@export_group("节拍（秒）")
## 装填：每颗灯之间隔多久。
@export var fill_step := 0.05
## 装填：分堆亮完停住（让人看清配比）。
@export var pile_hold := 0.6
## 装填：洗牌黄停多久。
@export var yellow_hold := 2.0
## 装填：落位时每颗灯之间隔多久。
@export var settle_step := 0.04
## 开炮：炮口转向用多久。
@export var aim_t := 0.35
## 开炮：那一条灯亮出真假停多久。
@export var pulse_t := 0.34
## 开炮：命中那一拍。
@export var hit_t := 0.18
## 开炮：结果落账（熄灯 + 掉血）用多久。
@export var dmg_t := 0.45
## 开炮：结果停住多久（可点跳过）。
@export var result_hold := 1.0

@export_group("瞄准")
## 炮口指向哪台镜头：打玩家 → player 机位，打猫 → opponent 机位（id 就是 Director 里的镜头名）。
@export var aim_shot_player: StringName = &"player"
@export var aim_shot_ai: StringName = &"opponent"
## 镜头找不到时的兜底点（玩家座位 / 猫座位附近）。
@export var aim_player := Vector3(0.05, 1.15, 1.3)
## 镜头找不到时的兜底点。
@export var aim_ai := Vector3(-0.05, 1.15, -1.3)

@export_group("炮口火光")
## 火光亮度。给大了整屋会闪一下（8.0 实测像核爆，别回退）。
@export_range(0.0, 8.0, 0.05) var flash_energy := 1.2
## 灭掉用多久。
@export_range(0.01, 0.5, 0.01) var flash_fade := 0.1

@export_group("卡位（占位）")
## 每侧卡位数（和 Rules.ITEM_CAP 一致）。
@export var card_slot_count := 8
## 卡位所在桌面高度。
@export var table_top := 0.735
## 卡位离中线多远（玩家 +Z，猫 -Z）。
@export var slot_z := 0.72
## 玩家侧第一个卡位的 x。
@export var slot_x0 := -0.28
## 卡位间距。
@export var slot_dx := 0.08
## 发牌时每张之间隔多久。
@export var deal_step := 0.35

var _dir: ShotDirector = null
var _board: HouseScoreboard = null
var _turret: HouseTurret = null
var _spot: SpotLight3D = null
var _ambient_env: Environment = null
var _flash_light: OmniLight3D = null
var _shuffle: AudioStreamPlayer = null
var _skip := false
var _holding := false
var _light_blend := 0.0


func _ready() -> void:
	_dir = get_node_or_null(director) as ShotDirector
	_board = get_node_or_null(scoreboard) as HouseScoreboard
	_turret = get_node_or_null(turret) as HouseTurret
	_spot = get_node_or_null(main_spot) as SpotLight3D
	var we := get_node_or_null(world_environment) as WorldEnvironment
	if we != null:
		_ambient_env = we.environment
	_flash_light = get_node_or_null(muzzle_light) as OmniLight3D
	if shuffle_player != ^"":
		_shuffle = get_node_or_null(shuffle_player) as AudioStreamPlayer
	# 起点 = 场景里的原亮度（Preview 那个），一点都不能比它亮。
	_apply_light_blend(0.0)
	if _flash_light != null:
		_flash_light.visible = false
	if demo_on_ready:
		_run_demo()

## 假数据自演一遍：开场 → 装填（5 发 / 3 新鲜 2 过期）→ 轮到玩家 → 坦克打猫一发。
## 数字全是写死的，只为了看演出；真接入时删掉这条路径（demo_on_ready = false）。
func _run_demo() -> void:
	await get_tree().process_frame
	if _board != null:
		_board.set_hp(Rules.PLAYER, 2)
		_board.set_hp(Rules.AI, 4)
	await present_intro()
	await present_load(5, 3, 2)
	present_turn(Rules.PLAYER)
	await _hold(0.8)
	await present_fire(Rules.AI, Rules.Suit.EXPIRED, 3)
	present_turn(Rules.AI)

## 演出过程中按任意键 / 点一下 = 跳过当前这一停。
func _input(event: InputEvent) -> void:
	if not _holding:
		return
	if event is InputEventKey:
		if (event as InputEventKey).pressed and not (event as InputEventKey).echo:
			_skip = true
	elif event is InputEventMouseButton:
		if (event as InputEventMouseButton).pressed:
			_skip = true
	elif event is InputEventScreenTouch:
		if (event as InputEventScreenTouch).pressed:
			_skip = true

# ---------------------------------------------------------------- 内部节拍

## 等一小段（anim 关掉时只等一帧）。
func _tick(t: float) -> void:
	if not anim or t <= 0.0:
		await get_tree().process_frame
		return
	await get_tree().create_timer(t).timeout

## 停住让人看清（可以被输入跳过）。
func _hold(t: float) -> void:
	_skip = false
	if not anim or t <= 0.0:
		await get_tree().process_frame
		return
	_holding = true
	var left := t
	while left > 0.0 and not _skip:
		var dt := minf(0.05, left)
		await get_tree().create_timer(dt).timeout
		left -= dt
	_holding = false
	_skip = false

func _cam(id: StringName) -> Camera3D:
	if _dir == null:
		return null
	return _dir.camera_for(_dir.find_shot(id))

## 轻微的变焦 + 位移（恶魔轮盘那种观感）：这一拍开始时先把机位稍微拉宽、退后一点，
## 再用 t 秒稳稳推到这个机位"本来"的取景。结束值 = tscn 里写的值，所以不用复原、
## 也不会改到你手摆的机位数据（只动 count / fire 这两台特写机位）。
func _ease_in(id: StringName, zoom: float, drift: float, t: float) -> void:
	var cam := _cam(id)
	if cam == null or not anim or t <= 0.0:
		return
	var f0 := cam.fov
	var p0 := cam.position
	var back := cam.transform.basis.z * drift
	cam.fov = f0 + zoom
	cam.position = p0 + back
	var tw := create_tween().set_parallel(true)
	tw.tween_property(cam, "fov", f0, t).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(cam, "position", p0, t).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

# ---------------------------------------------------------------- 开场

## 开场 = 播你 Blender 里 K 的那段运镜（跟着 glb 一起导出的 CAM_PlayerAction）：
##   Room/AnimationPlayer 播 5.25s，看的是 Room/CAM_Player，
##   末帧 (0.05, 1.24, 1.275306) 正好 = Cameras/CamPlayer，fov 两边都是 56.11 → 交棒不跳。
## 灯光同时从场景原亮度（default: 3.2 / ambient 0.45）往 night 走 intro_dim（0.25）：
## 只往暗走，不压黑、不回亮。
func present_intro() -> void:
	step_started.emit(&"intro")
	var ap := get_node_or_null(room_anim_player) as AnimationPlayer
	var cam := get_node_or_null(room_entry_camera) as Camera3D
	if ap != null and cam != null and ap.has_animation(entry_anim):
		var length := ap.get_animation(entry_anim).length
		cam.make_current()
		ap.play(entry_anim)
		# 灯跟着运镜一起往暗走（不 await：和动画同时跑，别把动画等丢了）。
		_blend_to_night(intro_dim, length if anim else 0.0)
		if anim:
			await ap.animation_finished
		else:
			ap.seek(length, true)
			ap.pause()
	# 交棒
	if _dir != null:
		await _dir.play(&"player")
	step_finished.emit(&"intro")

# ---------------------------------------------------------------- 灯光

## 灯光从当前比例补间到 target（0 = default 预设，1 = night 预设）。
func _blend_to_night(target: float, t: float) -> void:
	var dst := clampf(target, 0.0, 1.0)
	if not anim or t <= 0.0:
		_apply_light_blend(dst)
		return
	var tw := create_tween()
	tw.tween_method(_apply_light_blend, _light_blend, dst, t)
	await tw.finished

## 按比例铺开灯光：0 = default 预设（Preview 那个亮度），1 = night 预设。
func _apply_light_blend(v: float) -> void:
	_light_blend = clampf(v, 0.0, 1.0)
	if _spot != null:
		_spot.light_energy = lerpf(room_energy_default, room_energy_night, _light_blend)
	if _ambient_env != null:
		_ambient_env.ambient_light_energy = lerpf(ambient_default, ambient_night, _light_blend)

## 直接设到某个比例：2D 那边想在"某一方结束"时继续压暗，调这个就行。
func set_light_blend(v: float) -> void:
	_apply_light_blend(v)

# ---------------------------------------------------------------- 装填

## 装填演出。参数就是「数量公开，顺序隐藏」：只看数量，不看顺序 ——
## 这里拿不到真实排列，也不该去问。
##   total   本阶段共几发（= 亮几颗灯）
##   fresh   几条新鲜（蓝段）
##   expired 几条过期（红段）
func present_load(total: int, fresh: int, expired: int) -> void:
	step_started.emit(&"load")
	# 观察计分板：切到正对机器正面的 count 机位（8 颗灯 + 两块数字全在画面里）。
	if _dir != null:
		_dir.play(&"count")
	_ease_in(&"count", 6.0, 0.06, 1.0)
	await _tick(0.15)
	if _board == null:
		await _tick(0.1)
		if _dir != null:
			_dir.play(&"player")
		step_finished.emit(&"load")
		return
	var n_total := clampi(total, 0, _board.lamp_count())
	var n_fresh := clampi(fresh, 0, n_total)
	var n_expired := clampi(expired, 0, n_total - n_fresh)
	_board.clear_lamps()
	await _tick(0.1)
	var i := 0
	for _k in n_fresh:
		_board.lamp_on(i, Rules.Suit.FRESH)
		i += 1
		await _tick(fill_step)
	for _k in n_expired:
		_board.lamp_on(i, Rules.Suit.EXPIRED)
		i += 1
		await _tick(fill_step)
	await _hold(pile_hold)
	# 洗牌：已装的全转黄 + 音效。黄是中性色，洗完谁也不知道谁在第几发。
	_board.yellow_lit()
	play_shuffle()
	await _hold(yellow_hold)
	# 落位：黄 → 中性暗白，从左往右就是第 1 发 … 第 N 发。
	for k in i:
		_board.lamp_neutral(k)
		await _tick(settle_step)
	if _dir != null:
		_dir.play(&"player")
	await _tick(0.2)
	step_finished.emit(&"load")

## 洗牌音效：交给播放器自己放完，不占演出时间（音效多长都不影响黄灯那 2 秒）。
func play_shuffle() -> void:
	if _shuffle == null:
		return
	if _shuffle.stream == null:
		return
	_shuffle.play()

# ---------------------------------------------------------------- 轮到谁 / 血量

## 轮到某一侧：只把它那一侧的铃和血量数字点亮一档（不写字、不闪）。
## side = Rules.PLAYER / Rules.AI，-1 = 都不亮。谁先手由规则决定，这里只照做。
func present_turn(side: int) -> void:
	if _board != null:
		_board.set_turn(side)

## 血量变化（规则层算好再传进来；这里不扣血、不判断生死）。
func present_hp(side: int, hp: int) -> void:
	if _board != null:
		_board.set_hp(side, hp)

# ---------------------------------------------------------------- 开炮

## 开炮：炮口转向 → 那一条灯亮出真假 → 开炮 → 命中 → 结果落账（熄灯 + 掉血）+ 停住。
## 真假在开炮那一刻揭晓，结果在攻击动画收尾时落账 —— 不提前给答案，也不拖在动画后面。
func present_fire(victim: int, suit: int, hp_after: int) -> void:
	step_started.emit(&"fire")
	if _dir != null:
		_dir.play(&"fire")
	_ease_in(&"fire", 5.0, 0.05, 0.7)
	var lamp := -1
	if _board != null:
		lamp = _board.first_lit()
	if _turret != null:
		_turret.aim_at(_aim_point_for(victim))
	await _tick(aim_t)
	if _board != null and lamp >= 0:
		_board.lamp_on(lamp, suit)
	await _tick(pulse_t)
	if _turret != null:
		_flash(true)
		await _tick(0.08)
		_flash(false)
		await _turret.fire(anim)
	else:
		await _tick(hit_t)
	await _tick(hit_t)
	if _board != null:
		if lamp >= 0:
			_board.lamp_off(lamp)
		_board.set_hp(victim, hp_after)
	await _tick(dmg_t)
	await _hold(result_hold)
	if _turret != null:
		_turret.rest()
	if _dir != null:
		_dir.play(&"player")
	step_finished.emit(&"fire")

## 炮口特效：开炮那一瞬间亮起，位置跟着炮管走。能量刻意给小 —— 8.0 会把整屋闪一下。
func _flash(on: bool) -> void:
	if _flash_light == null:
		return
	if on:
		if _turret != null:
			_flash_light.global_position = _turret.muzzle_position()
		_flash_light.light_energy = flash_energy
		_flash_light.visible = true
		return
	var tw := create_tween()
	tw.tween_property(_flash_light, "light_energy", 0.0, flash_fade)
	tw.tween_callback(func() -> void: _flash_light.visible = false)

## 炮口指向谁：受害者那台镜头的位置（打玩家 → player 机位，打猫 → opponent 机位）。
func _aim_point_for(victim: int) -> Vector3:
	var cam := _cam(aim_shot_player if victim == Rules.PLAYER else aim_shot_ai)
	if cam != null:
		return cam.global_position
	return aim_player if victim == Rules.PLAYER else aim_ai

# ---------------------------------------------------------------- 卡位（占位）

## 一侧全部卡位的世界变换（牌面朝上）。卡牌模型还没做，这里先把仓位定死：
## 将来补卡牌只要把 mesh 摆到这些位置上，坐标不用再改。
func slot_transforms(side: int) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var z := slot_z if side == Rules.PLAYER else -slot_z
	for i in card_slot_count:
		var x := slot_x0 + slot_dx * i
		if side != Rules.PLAYER:
			x = -x
		out.append(Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(x, table_top, z)))
	return out

## 发牌：只有仓位（卡牌网格由用户后续补）。返回这次占用的几个仓位。
func present_deal(side: int, count: int) -> Array[Transform3D]:
	var slots := slot_transforms(side)
	var n := clampi(count, 0, slots.size())
	var out: Array[Transform3D] = []
	for i in n:
		out.append(slots[i])
		await _tick(deal_step)
	return out
