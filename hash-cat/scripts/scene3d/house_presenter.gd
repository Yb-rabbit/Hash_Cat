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

## 卡位坐标（用户手摆的方块导出而来，见 tools/dump_slots.gd）。
const HouseSlots := preload("res://scripts/scene3d/house_slots.gd")
const HouseSlotYaw := preload("res://scripts/scene3d/house_slot_yaw.gd")
## 道具长什么样（耳机贴镜要用 —— 有真模型就用模型，没有就退回色块）。
const HouseItems := preload("res://scripts/scene3d/house_items.gd")
## 弹药盒（装填的实体版）。用 preload 而不是靠 class_name：
## 新加的 class_name 要先被编辑器记进全局类缓存，`--headless` 直接跑会解析不到。
const AmmoScript := preload("res://scripts/scene3d/house_ammo.gd")

## 某一拍开始 / 结束（id: intro / load / fire …），给调试和测试用。
signal step_started(id: StringName)
signal step_finished(id: StringName)

@export_group("零件")
@export var director: NodePath = ^"../Director"
## 眼线相机（CamRig）：整场唯一在输出的那台。所谓「切镜头」= 让它连续移动到某个姿势。
@export var rig: NodePath = ^"../Cameras/CamRig"
@export var scoreboard: NodePath = ^"../Scoreboard"
@export var turret: NodePath = ^"../Turret"
## 2D 叠层（台词条 / 目标环 / 黑屏 / 命中白环）。演出要用的只有"屏幕上那点东西"。
@export var hud: NodePath = ^"../Hud"
## 顶灯（入场时往暗走一点，起点必须是场景里的原亮度）。
@export var main_spot: NodePath = ^"../Lights/MainSpot"
## 补光（对面挨打时和顶灯一起压暗 —— 只压顶灯的话墙角会先亮起来，闪得很脏）。
@export var fill_spot: NodePath = ^"../Lights/FillSpot"
## 猫那盏追光（**只照对面椅子上那只**，窄角短射程，照不到墙也不铺桌面）。
##
## 为什么要有它：顶灯在 (0, 2.355, 0) 垂直往下、半角 37°，锥半径随高度收窄 ——
## 猫头顶 y≈1.27 时只剩 0.825 m，而猫坐在 z=-1.12（离灯轴 1.15 m）→ **整颗头在锥外**，
## 只剩 ambient 0.27 和间接光，于是它跟背景糊成一团黑（玩家原话）。补光 FillSpot 在
## z=+1.4、range 4，只盖玩家这侧，也救不到它。所以单独给它一盏。
@export var cat_spot: NodePath = ^"../Lights/CatSpot"
## 环境光（同上，只动 ambient_light_energy）。
@export var world_environment: NodePath = ^"../WorldEnvironment"
## 炮口火光（平时关着，开炮那一瞬间亮起）。
@export var muzzle_light: NodePath = ^"../MuzzleFlash"
## 对面椅子上那只猫（HOUSE3D/Cat）：挨实弹时倒地、你挨打坐回来时它哈气嘲讽。
## 找不到（老场景 / 被删了）= 这两段跳过，别的照演。
@export var cat: NodePath = ^"../Cat"
## 洗牌音效。stream 留空就不播（音效文件还没做，先把挂点留好）。
@export var shuffle_player: NodePath = ^""

@export_group("入场运镜（glb 自带）")
## glb 里的 AnimationPlayer：Room/AnimationPlayer。
@export var room_anim_player: NodePath = ^"../Room/AnimationPlayer"
## 运镜驱动的相机：Room/CAM_Player（末帧正好落在 Cameras/CamPlayer 的位置上）。
@export var room_entry_camera: NodePath = ^"../Room/CAM_Player"
## 播哪一段运镜。名字就是 Blender 导出的 action 名。
@export var entry_anim: StringName = &"CAM_PlayerAction"

@export_group("入院交接（门外机位 → 运镜）")
## 门外那台固定机位（CamEntry）。过渡期间画面看它，逐帧朝运镜相机靠拢。
@export var transition_camera: NodePath = ^"../Cameras/CamEntry"
## 追上运镜第 0 帧用多久（秒）。0 = 直接切（等于硬跳，别用）；0.7 左右最顺。
@export_range(0.0, 2.0, 0.01) var cam_blend := 0.7

@export_group("入场分段（秒，相对这条运镜的绝对时间）")
## 第 1 段「进门」播到这里为止：从门外飘进屋子。
@export var enter_end := 1.8
## 第 2 段「掠桌」播到这里为止：路过往桌上扫一眼。
## 第 3 段「落座」= 这一刻 → 运镜长度（末帧 = Cameras/CamPlayer，交棒不跳）。
@export var look_end := 3.6

@export_group("灯光（default → night，只往暗走）")
## default 预设的主灯能量（= Preview 里那个亮度，玩家看得清环境）。
@export var room_energy_default := 3.2
## night 预设的主灯能量。
@export var room_energy_night := 1.8
## default 预设的环境光能量。
@export var ambient_default := 0.45
## night 预设的环境光能量。
@export var ambient_night := 0.27
## 猫那盏追光在 default 预设里的能量。
##
## 定值依据：灯的照距 ≈1.22 m（桌面主灯到台面 ≈1.6 m），照度 ∝ 1/d²，
## 所以 3.0 落在台面亮度附近、再高一点点当「主角光」。
@export var cat_energy_default := 3.0
## 猫那盏追光在 night 预设里的能量。
##
## **故意压得比顶灯少**（顶灯 4.0→2.3 掉 42%，这盏 3.0→2.4 只掉 20%）：
## 夜里屋里越暗，越需要看清对面是谁 —— 但也不能比桌子亮，不然像打在舞台上的光斑。
@export var cat_energy_night := 2.4
## 入场结束时走到 night 的多少：0.25 = 只暗一点点，0 = 完全不动。
@export_range(0.0, 1.0, 0.01) var intro_dim := 0.25

## 关掉 = 所有节拍瞬完，只等一帧。
@export var anim := true

@export_group("节拍（秒）")
## 装填：探身到计分机之后先空镜停多久（让眼睛先认机器，别一上来就点灯）。
@export var load_in := 0.5
## 装填：每颗灯之间隔多久。
@export var fill_step := 0.05
## 装填：分堆亮完停住（让人看清配比）。对齐 2D 的 CHIP_HOLD = 3.0。
@export var pile_hold := 3.0
## 装填：洗牌黄停多久。
@export var yellow_hold := 2.2
## 装填：落位时每颗灯之间隔多久。
@export var settle_step := 0.10
## 装填：落位完停住多久再回主视角（读这一排灯）。
@export var load_out := 0.8

## ── 结算抬升（三局打完 / 无尽收手：镜头从座位慢慢抬到全景）──
## 抬到 `overview` 用多久（秒）。玩家要的就是「十秒」，这是定稿值 ——
## 它不是过场，是给结算幕垫的那一段静，别调快。
@export var crane_time := 10.0
## 抬起来之后呼吸放大多少倍。远景里人和桌子在画面中都变小，
## 0.12° / 0.004m 那个幅度就彻底看不出来了（`CamRig.breathe_to`）。
@export_range(0.0, 4.0, 0.05) var crane_breathe := 2.2

## ── 音效长度上限（秒）：0 = 播完整文件 ──
## 你做的几条音效自带长尾（fire 2.66s / shuffle 2.66s / impact 1.33s）。
## 长尾完整播完会和下一拍撞在一起 —— 几条叠着就是「嗡」的一片，听不出
## 现在发生的是哪个动作。这里给每个动作一个上限，到点前 60ms 淡出
## （Sfx.FADE），被切断那一下听不出来。
## 值是按演出节奏定的，想改直接拖这几个数：
##   shuffle   洗完只停 yellow_hold（短局 ×0.6 = 1.32s）就落位
##   fire      「砰」在最开头 0.3s 内，后面全是尾音；紧接着要播 impact
##   impact    受击那一下的余韵，再长就压住下一拍
##   receive2  受击后黑幕那一段（receive_player2，5.691s 完整版，**不截断**）
##   receive   血格 0→满（present_revive，receive_player 1.33s，截到 sfx_receive_len）
@export var sfx_shuffle_len := 0.50      ## 文件真实只有 0.488s 有声（后面 2.17s 是编码 padding）
@export var sfx_fire_len := 0.20         ## 画面：火光 0.08 + 后坐 0.05 + 0.22 = 0.35s；
                                         ## 文件前 0.5s 是恒定 −9dB 的平坦轰鸣，截在 0.20 才干脆
@export var sfx_impact_len := 0.18       ## 画面 hit_t 0.18s；文件真实只有 0.125s 有声
## `present_revive` 里「血格 0→满」那一声（`receive_player` 1.33s）的截断长度。
## **黑幕那条 `receive_player2`（5.691s）不归它管** —— 那条不截断，见 `_blackout_beat`。
## 为什么截到 1.2：这一拍后面还有 `count_hold` 0.9s，完整 1.33s 会蹭到下一局装填的
## 第一颗 `load_pip`（8 颗连放，起音一糊就听不出「在装弹」了）。
@export var sfx_receive_len := 1.2
## 黑幕走到这个比例时开始放「被电回来」的那一声（`receive_player2`，5.691s 完整版）。
## **0.0 = 黑幕第一帧就通电**：5.691s 远长于黑幕（`black_in + black_hold = 2.40s`），
## 「卡在中段」在算术上不成立（起点会是负数 `(2.40 − 5.691) / 2 = −1.645`），只能贴 0；
## 抬到 0.75 的话 1.80s 起播、7.49s 才收尾，连下一局的装填都要盖住。
## 已知代价：音效跨出黑幕约 3.29s，盖住「探身看板 → 血格归位 → count_hold」。
## 这是有意的取舍：听感上「电一下 → 慢慢缓过来」，比在 2.40s 处硬切断更像复活。
@export_range(0.0, 1.0, 0.01) var blackout_sound_at := 0.0
## ---- 新音效的响度补偿（dB）----
## gen_fx.py 烘的是 html 里**原始相对音量**（bang .9 vs dial .1 = 19dB 差）。
## 那套关系是给网页调的，搬进 3D 后有两处必须抬：
##   bell  峰值只有 -15.8dB —— 它是唯一的「轮到谁」听觉信号，**硬编码**在
##         house_scoreboard.gd 的 bell_pulse 里（那块板子是独立组件，拿不到这里的导出）
##   load  峰值 -12.0dB，装填是连续 8 声，太轻会整段糊进背景
##   bang  html 那版是 400ms、能量全挤在 600Hz 以下，笔记本喇叭根本放不出来
##         （听感是一声「噗」）。gen_fx.py 里已重烘成 270ms 的瞬时爆炸
##         （能量搬到 2~12kHz），峰值仍钉在 -1.0dBFS；这里再 +2dB。
##         **别往上加太多**：SFX 总线没有 limiter，过了 0dBFS 是硬削波 ——
##         那是「破音」，不是「变响」。
## 改这几个数就能调，不用重新烘 wav。
@export var sfx_bang_db := 2.0
@export var sfx_click_db := 4.0
@export var sfx_load_db := 6.0
@export var sfx_land_db := 4.0
## 空桌：第 1 局没有道具时，拍空桌停多久（要够看清「桌上真的什么都没有」）。
@export var empty_table_hold := 1.5
## 空桌：低头凑近多少（fov 变化，负数 = 推近）。
@export var empty_look_fov := -5.0
## 空桌：前探多少米。
@export var empty_look_dolly := 0.16
## 空桌：低头多少度（负数 = 低头看桌面）。
@export var empty_look_pitch := -7.0
## 开炮：炮口转向的**兜底**时长（没有 Turret 节点时才用；有炮塔就按角度自己算）。
@export var aim_t := 0.45
## 开炮：那一条灯**亮出来**用多久。对齐 2D 的 REVEAL_T = 0.28。
@export var reveal_t := 0.28
## 开炮：亮完**停住**多久再开火。对齐 2D 的 REVEAL_HOLD = 3.0。
## **这一拍不许跳**（走 _tick，不走 _hold）：中间那段空档是双方一起吃的惩罚，
## 谁开枪都一样长 —— 快了就等于少受罚，那是规则问题，不是节奏问题。
@export var reveal_hold := 3.0
## 开炮：命中那一拍。对齐 2D 的 HIT_T = 0.18。
@export var hit_t := 0.18
## 开炮：结果落账（熄灯 + 掉血）用多久。对齐 2D 的 DMG_T = 0.45。
@export var dmg_t := 0.45
## 开炮：结果停住多久。
@export var result_hold := 0.8
## 开炮时镜头推近多少（fov 变化，负数 = 推近）。
## -24 = 视野从 56° 收到 32°（约 1.75× 变焦），这才是"凑到炮口跟前"。
@export var fire_fov := -24.0
## 开炮时镜头前探多少米（探身，不是换机位）。
@export var fire_dolly := 0.16
## 炮口对着你时前探多少米（"怼到脸上"）。
@export var fire_dolly_hit := 0.26
## 凑近 / 回座位用多久。
@export var fire_move_t := 0.45
## 对面被打中：镜头推过去**慢一档**（配合余震，世界像慢了半拍）。
@export var fire_move_t_foe := 0.85
## 炮口火光亮多久（**空包不亮**，只抖一下）。
@export var flash_on_t := 0.08
## 空包：炮管只轻轻抖一下（后坐倍率）。1 = 和实弹一样，0 = 完全不动。
@export_range(0.0, 1.0, 0.01) var blank_kick := 0.22

@export_group("玩家被打中（黑屏 → 醒来 → 计分板特写）")
## 这一段**只**在「玩家被过期弹打中」时才走：闭眼 / 全黑停 / 睁眼（秒）。
@export var black_in := 0.0
## 全黑停住。**2.10** = 原来 0.10 的基础上按用户要求 +2 秒：
## 挨了实弹要有一整段「什么都看不见」的时间，那才是惩罚；一闪而过的黑屏等于没罚。
@export var black_hold := 2.40
@export var black_out := 0.22
## 睁开眼之后相机还要"噩梦醒来"一样抖多久。
@export var wake_t := 0.55
## 计分板特写里数字落账之后停多久（这是全场唯一会改你这个数字的地方）。
@export var count_hold := 0.9

@export_group("过期弹灯光冲击（只在你挨那一发时闪）")
## 开炮那一瞬把**顶灯 / 环境光**各乘多少（只往上）。1.0 = 这一整组关掉。
## 基准：顶灯运行中是 3.2→1.8（room_energy_*），环境光 0.45→0.27，
## 场景开了 glow（intensity 0.15 / hdr_threshold 1.3）+ tonemap_exposure 0.68，
## 所以 1.5 出头只会让高光泛一层，不会死白；上到 2.5 墙角就开始糊。
@export_range(1.0, 3.0, 0.01) var hit_flash_mul := 1.55
## 补光**单列一档**：FillSpot 场景值是 6.0 且 `_apply_light_blend` 根本不碰它，
## 跟着顶灯 ×1.55 会到 9.3 —— 墙角比顶灯先爆，屋里看起来像漏光。
@export_range(1.0, 2.0, 0.01) var hit_flash_fill_mul := 1.20
## 快入（秒）：开炮那一瞬就要到顶，0.06 最像爆炸；0.15 往上就变成"渐亮"，没有冲击感。
@export_range(0.0, 0.5, 0.01) var hit_flash_in := 0.06
## 缓出（秒）：从**黑幕睁眼**那一拍往回落，越长越"意犹未尽"。
@export_range(0.01, 2.0, 0.01) var hit_flash_out := 0.55

@export_group("对面被打中（灯闪暗，不黑屏）")
## 灯光压到原来的多少倍。0.5 = 暗一半。
@export_range(0.1, 1.0, 0.01) var foe_dim := 0.25
## 比玩家那一段**多**停几秒。玩家黑屏总长 = black_in + black_hold + black_out
## = 0.06 + 2.10 + 0.18 = 2.34s → 对面 3.34s。
@export_range(0.0, 5.0, 0.1) var foe_extra := 1.0
## 暗下去 / 亮回来用多久（秒）。0 = 硬切（别用）。
@export_range(0.0, 1.0, 0.01) var foe_dim_t := 0.16

@export_group("猫追光的响应（开炮频闪 / 命中提亮 / 被击飞时压暗）")
## 开炮那一瞬把猫追光**乘**多少（1.0 = 不闪）。
##
## 为什么这盏灯也要闪：炮口那盏 Omni（MuzzleFlash）只在炮口点亮一丁点，
## 而猫那盏是**唯一一盏照在「那一刻的主角」脸上的灯** —— 炮一响它闪一下，
## 读起来最像相机闪光灯，也最先把「开枪了」送进眼里。
@export_range(1.0, 4.0, 0.05) var cat_fire_flash := 2.2
## 频闪冲上去用多久（秒）。0.02 才是「闪」；0.10 往上就变成「渐亮」，没有冲击感。
@export_range(0.0, 0.30, 0.01) var cat_fire_flash_in := 0.02
## 落回来用多久（秒）。
@export_range(0.01, 1.0, 0.01) var cat_fire_flash_out := 0.14
## 空包也闪，但只「机件松了一下」：和实弹的 2.2 拉开距离 ——
## 要是两者一样狠，玩家就只能靠音效分真假，那这盏灯就没在说事。
@export_range(1.0, 4.0, 0.05) var cat_blank_flash := 1.25
## 被命中：这盏灯亮到这个**绝对值**（玩家实测「亮到 5 就够用」），再**线性**落回基准。
## 场景里基准是 2.0（`cat_energy_default/night`），所以 5.0 ≈ 2.5 倍。
##
## 用绝对值不用倍数：5.0 是玩家在编辑器里试出来的手感数字，乘出来的数会随昼夜变，
## 那个「够用」就不成立了。
@export_range(0.0, 20.0, 0.1) var cat_hit_energy := 5.0
## 命中提亮落回用多久（秒）。**线性**（TRANS_LINEAR）——「一下亮起来、慢慢褪掉」，
## 不是「意犹未尽地拖着」。0 = 立刻落回。
@export_range(0.0, 2.0, 0.01) var cat_hit_out := 0.55
## 对面被击飞 / 躺在地上：灯压到基准的多少倍。0.5 = **暗一倍**（玩家原话），0 = 全灭。
##
## 为什么该压：它已经不在椅子上了，还按常态朝那张空椅子打光，等于告诉玩家「它还坐着」。
@export_range(0.0, 1.0, 0.01) var cat_down_dim := 0.5
## 压暗 / 闪回去用多久（秒）。0 = 硬切（别用）。
@export_range(0.0, 1.0, 0.01) var cat_down_fade := 0.10
## 它爬起来时频闪几下。
@export_range(0, 6, 1) var cat_up_strobes := 3
## 每一侧（亮 / 暗）多久（秒）。总时长 = 这个 × 2 × 次数 ——
## **必须远小于 getup_time（1.75s）**，那才做得到「坐稳之前必然亮回来」（见 cat_strobe_time）。
@export_range(0.03, 0.40, 0.01) var cat_up_strobe_t := 0.09
## 频闪「亮」的那一侧乘多少（1.6 = 比常态亮 60%）。
@export_range(1.0, 3.0, 0.05) var cat_up_strobe_gain := 1.6

## 对面挨打：**短暂慢动作**（世界慢半拍）。关掉 = 只靠镜头余震。
@export var foe_slowmo := true
@export_range(0.1, 1.0, 0.05) var foe_slowmo_scale := 0.45
@export_range(0.05, 0.6, 0.01) var foe_slowmo_t := 0.22
## 命中之后**先让它全速飞**多久再压时间（秒）。
## 0.30 ≈ 头后仰（0.056s）+ 起飞前段（0.16s）已经演完 —— 冲击力全在这段里。
## 以前是一进来就压时间，把最该快的那一下拉慢 2.9 倍，读起来是「黏住了」而不是「被打飞」。
## 现在慢镜落点在「砸到地砖」那 0.24 秒上：起飞快、砸地慢，一快一慢才立得住。
@export_range(0.0, 1.0, 0.01) var foe_slowmo_at := 0.30

@export_group("交接（换手）")
## 抬头看对面多少度（正数 = 抬头）。
@export var handoff_look_up := 4.0
## 后仰多少米（负数 = 往后退一点，"把视线抬起来看对面"）。
@export var handoff_lean_back := -0.10
## 交接这一拍用多久。
@export var handoff_t := 0.45

@export_group("用道具（口香糖：低头嚼 → 看计分板）")
## 低头多少度（负数 = 低头看桌上那张牌）。
@export var gum_pitch := -8.0
## 前探多少米（凑近桌上那包口香糖）。
@export var gum_dolly := 0.10
## **对面嚼**的时候：镜头只轻微前探这么多米 / 低这么多度。
##
## 对面嚼的时候镜头绝不能像你嚼那样低头凑近 + 点头 —— 那读起来就是「你也在嚼」
##（玩家原话：「对面嚼口香糖，怎么我也跟着嚼」）。它嚼，只有**它自己的头**动，
## 你这边的视角只轻轻往前一点，表示「你在看它嚼」。
@export var gum_foe_dolly := 0.03
@export var gum_foe_pitch := -2.0
## 低头 / 回座位用多久。
@export var gum_move_t := 0.40
## 嚼的时候**上下点多少度**（正数 = 先低头再抬头的点头，只有俯仰一根轴）。
##
## 以前这一下是「震屏 + 滚转 2.8°」：绕视轴一转，玩家读到的是"镜子歪了 / 看得头晕"，
## 而不是"在嚼东西"。3D 里嚼只能由俯仰说（猫的 chew() 也是俯仰），所以统一成点头。
@export_range(0.0, 10.0, 0.1) var gum_bob_deg := 2.5
## 嚼几下（整周期数）。半整数也回到 0（sin(TAU × 2.5) = 0），收尾不会停在歪着。
@export_range(1.0, 8.0, 0.1) var gum_bob_cycles := 2.5
## 嚼多久（秒）。点头频率由「几下 / 这么久」算出来，改一个不用改另一个。
@export var gum_shake_t := 0.85
## 看着计分板停多久 —— 数字就在这一拍涨上去。
@export var gum_count_hold := 0.9


@export_group("看牌（多出来、留不住的那张：鼠标指上去推近一点点）")
## 指上去时 FOV 收多少（负数 = 推近）。**只推一点点** —— 这是「看清是什么」，
## 不是特写机位：不换机位、不位移，座位的朝向一动不动。
@export var peek_fov := -6.0
## 顺手前探多少米。
@export var peek_dolly := 0.03
## 顺手低多少度（负数 = 往下看桌上那张牌）。
@export var peek_pitch := -3.0
## 推进 / 退回用多久。
@export var peek_t := 0.22


@export_group("用手套（看当前这一发是真是假）")
## 探身到计分机之后先空镜停多久（让眼睛先认机器）。
@export_range(0.0, 2.0, 0.01) var gloves_in := 0.25
## 那颗灯亮起来之后先愣多久。灯是**瞬时**亮的（HouseScoreboard._set_lamp 直接赋值），
## 所以这一段是"等你发现它"，不是渐亮。
@export_range(0.0, 2.0, 0.01) var gloves_on_t := 0.35
## 亮完停多久 —— 这是你知道答案的唯一窗口，**不许跳**。
@export_range(0.5, 8.0, 0.05) var gloves_hold := 2.2


@export_group("私知道具（耳机 / 火腿肠 / 对面用时）")
## 私知高亮比常规亮档亮多少倍。**必须明显大于 1** ——
## 装填也亮在这排灯上，私知如果和它一样亮，玩家分不出「这一颗是刚被看过的」。
##
## 唯一的手段是**亮度**（和颜色）：不放大、不抖动。
## 玩家反馈过「灯被搞得一直动、看不懂」—— 尺寸变化读不出信息，
## 只会让人觉得灯在报错。
@export_range(1.0, 4.0, 0.05) var private_gain := 1.35


@export_group("耳机：道具贴镜")
## 耳机贴在镜头前多远（米，负数 = 眼前）。
@export_range(0.12, 0.60, 0.01) var phones_near := 0.26
## 贴镜时这只模型再乘多少（1 = 原尺寸）。0.26 米已经贴脸了，嫌占满屏就压下来。
@export_range(0.3, 2.0, 0.01) var phones_scale := 1.0
## 从镜头下方贴进来到位用多久（秒）。
@export_range(0.05, 1.50, 0.01) var phones_in := 0.30
## 贴在脸前停多久 —— 「戴上了」这一拍。
@export_range(0.10, 3.00, 0.01) var phones_hold := 0.55
## 撤走用多久（秒）。
@export_range(0.05, 1.50, 0.01) var phones_out := 0.25
## 贴镜模型的**俯仰**（度）—— 耳机 glb 是**平躺着**的导入姿态（罩杯朝天，桌上也是躺的），
## 直接贴到脸前看到的是"躺着的一个东西"（用户原话：「耳机方向不对」）。
##   **−90 = 立起来、罩杯朝玩家（默认）**；0 = 原来的躺姿。
## ⚠️ 实测 **+90 是上下颠倒的**（2026-12-10，用户看了一眼就说"颠倒了"）——
##    这个数是绕 X 转，正负差 180°，别想当然。
@export_range(-180.0, 180.0, 1.0) var phones_pitch_deg := -90.0
## 贴镜模型的**偏转**（度）。模型正面是 +Z（见 assets/items/README.md「+Z 朝玩家」），
## 贴到镜头前本来就朝着你，所以默认 0；想"歪着戴"再调这个数。
@export_range(-180.0, 180.0, 1.0) var phones_yaw_deg := 0.0


@export_group("黄油（抹在分数上，一直留到那一次围困被消费）")
## 糊痕最长边多大（米）。血量数字本身只有 ~0.07 米高 —— 0.12 是"糊住下半截、上半截还认得出来"：
## 盖死整个数字会让玩家读不到对面血量（那是公开信息，不该被一次演出吃掉）。
@export_range(0.05, 0.60, 0.01) var butter_size := 0.12
## 沿门板法线往前推多少米（≥0.01，免得和门板打架闪烁）。
@export_range(0.0, 0.10, 0.001) var butter_forward := 0.02
## 在数字上再偏一点（米）—— 偏一下才像"抹上去的"，而且给数字留半截。
@export var butter_offset := Vector3(0.014, -0.026, 0.0)
## 走到板子前先停多久（和手套的 gloves_in 同一个作用：让眼睛先认机器）。
@export_range(0.0, 2.0, 0.01) var butter_in := 0.25
## 糊上之后停多久让你看清（走 _tick，不是可跳过的 _hold）。
@export_range(0.2, 4.0, 0.05) var butter_hold := 0.80
## butter_used.glb 的朝向修正（实机抓图确认一次就定下来，以后不用再动）。
@export var butter_pitch_deg := -90.0
@export var butter_yaw_deg := 0.0
## 抹开的那一下歪多少度（绕门板法线）—— 一点点就够，太多会转出板面。
@export var butter_roll_deg := -9.0


@export_group("对面用私知：灯排故障")
## 故障乱跳的幅度（1.3 = 亮度在基准 ±71% 之间跳）。
@export_range(1.0, 2.0, 0.05) var glitch_gain := 1.3
## 跳几下。
@export_range(1, 10, 1) var glitch_times := 4
## 每下多久（秒）。
@export_range(0.03, 0.40, 0.01) var glitch_t := 0.09
## 故障持续多久（秒）—— 玩家察觉"它动了手脚"的唯一窗口。
@export_range(0.2, 5.0, 0.05) var seen_hold := 1.6

@export_group("对面擦了枪（纸巾）：那盏灯闪一下")
## 擦枪改的是**下一枪**（+1 伤害），当场什么都不发生 —— 它没有「此刻」可演。
## 所以借对面那盏追光闪一下，替它说一句「接下来这一枪会更疼」：
##   · 不点灯排（那里是公开弹药信息的位置，擦枪不在灯排上）
##   · 不给颜色（擦完是什么弹一点没变）
##   · 1.5 ≈ 亮到一倍半：和开炮的 2.2 拉开距离（一个是枪响，一个是磨刀）
@export_range(1.0, 3.0, 0.05) var tissue_flash := 1.5
## 冲上去用多久（秒）。
@export_range(0.0, 0.30, 0.01) var tissue_flash_in := 0.06
## 落回来用多久（秒）。比开炮慢一档 —— 它不是「砰」，是「一下」。
@export_range(0.05, 1.5, 0.01) var tissue_flash_out := 0.45
## 这一拍再停多久（秒）：闪完留一点余味，玩家才记得住「它擦过枪了」。
@export_range(0.0, 2.0, 0.01) var tissue_hold := 0.25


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

@export_group("卡位")
## 发牌时每张之间隔多久。
@export var deal_step := 0.35

@export_group("合同（桌上那张纸）")
## 纸的中心（和 HouseContract.board_pos 对齐）。
@export var contract_point := Vector3(0.0, 0.7575, 0.22)
## 凑近时相机在纸上方多高（米）。
@export var contract_height := 0.40
## 凑近时的**绝对 FOV**（度）。48 ≈ 纸占屏幕八成高。
@export_range(20.0, 80.0, 1.0) var contract_fov_abs := 48.0
## 凑近 / 抬回来用多久（秒）。
@export var contract_move_t := 0.75

@export_group("弹药盒（盒子的两拍，二选一）")
## 总开关。关掉就彻底不演盒子，灯照演。
##
## **默认路线**（`HouseGame.ammo_box_in_load = true`）：**装填里演** ——
## 分堆 → 洗黄 → 落位 → **回座位** → 盒子在座位视野右下角自己开盖 / 摆 / 合盖。
## **不给它切镜头**（不横移到 CamAmmo 再横回来）：落位逐颗本来就是「按顺序数一遍」，
## 如果它是这一幕的最后一拍，看起来就像「洗牌等于没洗」；远处动一下能把视线带走
## （2026-12-07 玩家提的）。
##
## **另一条路**（`HouseGame.ammo_box_in_load = false`）：`present_reload()` 在
## `_begin_round` 里、`present_round_start` **之前**演 —— 切 CamAmmo 开盖，
## 演完不回座位（present_round_start 自己接 `count` 机位）。
## 由 `HouseGame.ammo_box_rounds` 决定演第几局（默认只第 1 局）。
## **两条路互斥**：HouseGame._want_ammo_box() 里守着，不会演两遍。
@export var use_ammo_box := true
## 远处（不聚焦）盒子开盖后停多久（秒）。-1 = 沿用 HouseAmmo.lid_hold（4.0）。
## 默认 1.6：在座位视角看不清子弹，只看得出「这一局的弹匣装好了」。
@export_range(-1.0, 12.0, 0.1) var box_off_hold := 1.6
## 回座位之后要不要把头往盒子那边带一点。0 = 严格回主视角。
## 负 yaw = 向右转，负 pitch = 向下看（盒子在座位视角的**右下角**：
## 水平 34°、垂直 -23°，画面半角 43.5° / 28° —— 在画里，但贴边）。
## 实机觉得不够显眼就调到 -15 / -8。
@export_range(-30.0, 0.0, 1.0) var box_off_yaw := 0.0
@export_range(-30.0, 0.0, 1.0) var box_off_pitch := 0.0
## `present_reload()` 那条路（切 CamAmmo）开盖之后停多久。-1 = 沿用 lid_hold（4.0）。
@export_range(-1.0, 12.0, 0.1) var ammo_hold := -1.0

@export_group("弹药盒 · 盒身材质（Compatibility 下金属会黑）")
## 盒身是 glb 里的 MAT_CanAlu：**metallicFactor 字段缺失 = glTF 规范默认 1.0**、无贴图。
## 金属的漫反射≈0，能量全在镜面反射上 —— Compatibility 关掉 SSR 后拿不到反射就是一块黑
##（reflect_warmup.gd 记过：黑 cubemap 时弹药盒反射只有 13.1/255），ACES 再把暗部一压
## 就更看不见。所以降成「半金属漆面」，让光走 albedo 漫反射：**不依赖探针**。
## 这些值在 `_ready` 里转发给 HouseAmmo —— 那个节点是**运行时 new 出来的**，编辑器里
## 点不到它，所以面板只能挂在这里（和上面 `ammo_hold` 一个道理）。
@export var ammo_restyle := true
## 盒身（盒壁 / 盖 / 底盘）：军灰绿。
@export var ammo_body_color := Color(0.29, 0.32, 0.27)
## 盒身金属度。**不是** 0.4 —— 那是「有反射源」的量级；0.15 = 85% 走漫反射。
@export_range(0.0, 1.0, 0.01) var ammo_body_metallic := 0.05
@export_range(0.0, 1.0, 0.01) var ammo_body_roughness := 0.45
## 内衬：模型里是近黑 (0.006)，开盖时一片黑洞，提一点看得到底。
@export var ammo_inset_color := Color(0.055, 0.06, 0.05)
@export_range(0.0, 1.0, 0.01) var ammo_inset_roughness := 0.75
## 卡扣 / 铰链：五金件，留一点金属感（它们不和「大面」抢观感）。
@export var ammo_hardware_color := Color(0.42, 0.44, 0.46)
@export_range(0.0, 1.0, 0.01) var ammo_hardware_metallic := 0.55
@export_range(0.0, 1.0, 0.01) var ammo_hardware_roughness := 0.35
## 自发光补偿：Compatibility 下 SSR / GI / 探针都指望不上，金属面会塌成死黑。
## 一点点 emission 把「环境反射本该给的能量」补回来，压在 glow 阈值（1.3）以下不冒光。
@export_range(0.0, 1.0, 0.01) var ammo_body_emission := 0.15
@export_range(0.0, 1.0, 0.01) var ammo_hardware_emission := 0.10

@export_group("大红叉（盒子开缝 → 退出这一发 → 灯排熄灭）")
## 灯排那一颗先亮出**真色**、停多久，再熄灭（秒）。
## 亮是「这一发是什么」（公开：规则层 use_item 直接返回 suit，日志照写），
## 灭是「它没了」—— 两件事必须分两拍，一次做完就只会看到「闪了一下」。
@export_range(0.0, 3.0, 0.05) var rc_reveal_t := 0.55
## 熄灭之后停多久（秒）—— 给玩家看清「盒子里和灯排上各少了一发」。
@export_range(0.0, 3.0, 0.05) var rc_after := 0.60
## 要不要顺带把头往盒子那边带一点。0 = 严格主视角（默认）。
## 负 yaw = 向右转、负 pitch = 向下看（盒子在座位视角右下角：水平 34° / 垂直 −23°）。
## `house_off` 那条路是同一个问题：主视角里盒子只占右下角一点点，
## 实机觉得「看不出少了一发」就调到 −8 / −5（转头不是切机位，仍然在一个镜头里）。
@export_range(-30.0, 0.0, 1.0) var rc_yaw := 0.0
@export_range(-30.0, 0.0, 1.0) var rc_pitch := 0.0

var _dir: ShotDirector = null
## 过期弹灯光冲击：正在跑的 tween / 是否已经打亮、等睁眼那一拍往回落 /
## 这一下**加了**多少（回落 = 当前值 − delta，见 _hit_flash_down 的注释）。
var _hit_flash_tw: Tween = null
var _hit_flash_armed := false
var _hit_flash_delta := Vector3.ZERO
var _rig: CamRig = null
var _board: HouseScoreboard = null
var _turret: HouseTurret = null
var _hud: HouseHud = null
var _ammo = null                 ## HouseAmmo（走 preload，见文件头的 AmmoScript）
var _spot: SpotLight3D = null
var _fill: SpotLight3D = null
## 猫那盏追光。找不到（老场景没这一节点）= 灯那几处全跳过，别的照演。
var _cat_spot: SpotLight3D = null
var _ambient_env: Environment = null
var _flash_light: OmniLight3D = null
var _shuffle: AudioStreamPlayer = null
## 对面那只猫（House Game 也用同一个节点；这里只做「倒地 / 哈气」两个动作）。
var _cat: Node3D = null
var _butter: Array = [null, null]        ## 黄油糊痕：每侧一片（挂在血量数字下面，见 place_butter）
var _butter_melts := 0                   ## "化掉"被叫过几次（测试用，不做任何判断）
var _skip := false
var _holding := false
var _light_blend := 0.0
## ── 猫追光的响应层（三层合成，见 cat_energy_now）──
## 「该有的亮度」：只由 `_apply_light_blend` 写（昼 / 夜两条基准之间插值）。
var _cat_base := 2.0
## 乘法层：开炮频闪 / 被击飞压暗 / 起身频闪。1.0 = 不干预。
var _cat_mul := 1.0
## 绝对值层：命中提亮（cat_hit_energy），线性衰减到 0。
var _cat_peak := 0.0
## 提亮是不是挂着等睁眼（玩家挨打那一路：黑幕 2.40s 里看不见，攒到睁眼才落）。
var _cat_armed := false
var _cat_tw: Tween = null
var _cat_peak_tw: Tween = null
var _blend_cam_saved := Transform3D.IDENTITY   ## 门外机位接管前的位姿（过渡完原样还回去）
var _blend_cam_fov := 0.0
## 结算抬升起过一次没有（起过 = 幂等短路；新的一场在 present_round_start 里复位）。
var _crane_run := false


func _ready() -> void:
	_dir = get_node_or_null(director) as ShotDirector
	_rig = get_node_or_null(rig) as CamRig
	if _rig != null:
		# 演出总控关掉动画时，相机也不许自己慢慢移（headless / 截图要一次到位）。
		_rig.anim = anim
	_board = get_node_or_null(scoreboard) as HouseScoreboard
	_turret = get_node_or_null(turret) as HouseTurret
	_hud = get_node_or_null(hud) as HouseHud
	_spot = get_node_or_null(main_spot) as SpotLight3D
	_fill = get_node_or_null(fill_spot) as SpotLight3D
	_cat_spot = get_node_or_null(cat_spot) as SpotLight3D
	var we := get_node_or_null(world_environment) as WorldEnvironment
	if we != null:
		_ambient_env = we.environment
	_flash_light = get_node_or_null(muzzle_light) as OmniLight3D
	_cat = get_node_or_null(cat) as Node3D
	if shuffle_player != ^"":
		_shuffle = get_node_or_null(shuffle_player) as AudioStreamPlayer
	# 起点 = 场景里的原亮度（Preview 那个），一点都不能比它亮。
	_apply_light_blend(0.0)
	if _flash_light != null:
		_flash_light.visible = false
	# 弹药盒：运行时挂在演出总控下面（**不往 Room 里加节点、不改场景**）。
	_ammo = AmmoScript.new()
	_ammo.name = "Ammo"
	_ammo.anim = anim        # 关掉演出时盖子也要瞬开瞬合（headless 自检用）
	# 盒身观感：Ammo 是运行时建的、编辑器里点不到，面板在上面那组，这里转发进去
	#（必须在 add_child 之前赋值 —— _ready 里 _resolve 会立刻重刷材质）
	_ammo.restyle = ammo_restyle
	_ammo.body_color = ammo_body_color
	_ammo.body_metallic = ammo_body_metallic
	_ammo.body_roughness = ammo_body_roughness
	_ammo.inset_color = ammo_inset_color
	_ammo.inset_roughness = ammo_inset_roughness
	_ammo.hardware_color = ammo_hardware_color
	_ammo.hardware_metallic = ammo_hardware_metallic
	_ammo.hardware_roughness = ammo_hardware_roughness
	_ammo.body_emission = ammo_body_emission
	_ammo.hardware_emission = ammo_hardware_emission
	add_child(_ammo)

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

## 从座位偏移一个姿势（转头 / 抬头 / 探身 / 推近）—— 不换机位，只动"人"。
## fov_delta 负数 = 推近；dolly 正数 = 沿新朝向前探；yaw 正 = 左转；pitch 正 = 抬头。
func _look(fov_delta := 0.0, dolly := 0.0, yaw := 0.0, pitch := 0.0, t := -1.0) -> void:
	if _rig == null:
		await get_tree().process_frame
		return
	await _rig.look(fov_delta, dolly, yaw, pitch, t)


## 原地转头**对准某个世界点**（推近 + 转头，不换机位、不位移）。
## 可以**不 await** 地调用：它在第一个 await 之前就把 tween 起好了，
## 所以能和炮塔转向并行跑（不然一枪会凭空多等一秒多）。
func _face(point: Vector3, fov_delta := 0.0, dolly := 0.0, t := -1.0) -> void:
	if _rig == null:
		return
	await _rig.face(point, fov_delta, dolly, t)


## 回座位（永远是连续移动，不是切回来）。
func _sit(t := -1.0) -> void:
	if _rig == null:
		await get_tree().process_frame
		return
	await _rig.goto_seat(t)


## 到位提示：给 HouseGame 挂台词用 —— 镜头/炮口到位的那一刻回调一次。
func _cue(on_arrive: Callable) -> void:
	if on_arrive.is_valid():
		on_arrive.call()


## 镜头落定（没在移动）之后才继续 —— **台词一律等这个**。
##
## 为什么要有：字是钉在屏幕底部的，镜头一滑，背景在动、字不动，读起来就像
## "台词粘在画面上跟着一起飘"。所以规矩是「到位了才开口」，不是「边动边说」。
## timeout 是保险：相机真出问题（被别处打断之类），台词也不能永远不出来。
func settle(margin := 0.06, timeout := 2.0) -> void:
	if _rig == null:
		await get_tree().process_frame
		return
	var left := timeout
	while _rig.moving() and left > 0.0 and is_inside_tree():
		await get_tree().process_frame
		left -= get_process_delta_time()
	if margin > 0.0:
		await _tick(margin)

# ---------------------------------------------------------------- 开场

## 开场 = 播你 Blender 里 K 的那段运镜（跟着 glb 一起导出的 CAM_PlayerAction）：
##   Room/AnimationPlayer 播 5.25s，看的是 Room/CAM_Player，
##   末帧 (0.05, 1.24, 1.275306) 正好 = Cameras/CamPlayer，fov 两边都是 56.11 → 交棒不跳。
## 灯光同时从场景原亮度（default: 3.2 / ambient 0.45）往 night 走 intro_dim（0.25）：
## 只往暗走，不压黑、不回亮。
##
## ⚠️ 这条运镜现在切成三段（进门 / 掠桌 / 落座），三段是**连续播**的：
##    不停、不 seek、不重播，所以 enter → look → sit 连起来和整段播一模一样。
##    单独调某一段也行（没在播就自动从这一段的起点接上）。
func present_intro() -> void:
	step_started.emit(&"intro")
	await present_enter()
	await present_look()
	await present_sit()
	step_finished.emit(&"intro")

## 第 1 段「进门」：先把门外机位滑到运镜第 0 帧（不跳切），再从第 0 秒播到 enter_end。
## 灯从这一刻起就往 night 走（不 await：和运镜同时跑，别把动画等丢了）。
func present_enter() -> void:
	_begin_entry()
	await _blend_into_entry()
	await _run_entry_to(0.0, enter_phase_end())

## 第 2 段「掠桌」：从 enter_end 播到 look_end。
func present_look() -> void:
	await _run_entry_to(enter_phase_end(), look_phase_end())

## 第 3 段「落座」：播完运镜，交棒给眼线相机（CamRig）。
## 交棒那一刻运镜末帧和 Cameras/CamPlayer 的位姿重合 —— 直接坐上去看不出来；
## 从那之后所有「切镜头」都变成这一台相机的**连续移动**，不再 make_current 硬切。
func present_sit() -> void:
	await _run_entry_to(look_phase_end(), _entry_length())
	await _take_over()


## 接管画面：记下「座位」基准，把 CamRig 摆到座位上并抢 current。
func _take_over() -> void:
	var cam := _cam(&"player")
	if _rig == null or cam == null:
		if _dir != null:
			await _dir.play(&"player")
		return
	_rig.bind_seat(cam)
	_rig.adopt(cam)

## 运镜的播放器（= Room/AnimationPlayer，glb 带出来的）。
func _entry_player() -> AnimationPlayer:
	return get_node_or_null(room_anim_player) as AnimationPlayer

## 这条运镜多长（秒）；拿不到 → 0。
func _entry_length() -> float:
	var ap := _entry_player()
	if ap == null or not ap.has_animation(entry_anim):
		return 0.0
	return ap.get_animation(entry_anim).length


## 整段入场一共演多久（秒）= 门外机位追上运镜（cam_blend）+ 这条运镜本身的长度。
## house_game 用它把猫的入场收尾正好压在「玩家镜头落定」那一帧。
func intro_total_time() -> float:
	return cam_blend + _entry_length()

## 第 1 段的结束时刻（夹在 [0, 总长] 内）。
func enter_phase_end() -> float:
	var length := _entry_length()
	if length <= 0.0:
		return 0.0
	return clampf(enter_end, 0.0, length)

## 第 2 段的结束时刻（夹在 [第 1 段末, 总长] 内）。
func look_phase_end() -> float:
	var length := _entry_length()
	if length <= 0.0:
		return 0.0
	return clampf(maxf(look_end, enter_phase_end()), 0.0, length)

## 开播：运镜相机从第 0 秒开始（**先不抢 current**：过渡期间还要看门外那一台），
## 灯同时开始往暗走。
func _begin_entry() -> void:
	var ap := _entry_player()
	if ap == null or not ap.has_animation(entry_anim):
		return
	ap.play(entry_anim)
	ap.seek(0.0, true)
	var length := _entry_length()
	_blend_to_night(intro_dim, length if anim else 0.0)

## 把门外机位「滑」到运镜第 0 帧：位置 lerp、朝向 slerp、fov 一起走，
## 走完才把 current 交给运镜相机 —— 那一刻两者完全重合，交棒看不出接缝。
##
## 为什么必须这么做：CamEntry 是你摆的门外机位（0, 1.30, 4.55 / 下俯 2° / fov 45.7），
## 而运镜第 0 帧是（0.05, 1.24, 4.948 / 下俯 11.2° / fov 56.1）—— 直接切等于
## 后退 40cm + 低头 9° + 视野张开 10° 四件事叠一帧，看着就是硬跳。
func _blend_into_entry() -> void:
	var anim_cam := get_node_or_null(room_entry_camera) as Camera3D
	if anim_cam == null:
		return
	var from_cam := get_node_or_null(transition_camera) as Camera3D
	if from_cam == null or not anim or cam_blend <= 0.0:
		anim_cam.make_current()
		return
	_blend_cam_saved = from_cam.global_transform
	_blend_cam_fov = from_cam.fov
	var t0 := _blend_cam_saved
	var f0 := _blend_cam_fov
	var f1 := anim_cam.fov
	var elapsed := 0.0
	while elapsed < cam_blend:
		await get_tree().process_frame
		elapsed += get_process_delta_time()
		var w := smoothstep(0.0, 1.0, clampf(elapsed / cam_blend, 0.0, 1.0))
		var to := anim_cam.global_transform
		from_cam.global_transform = Transform3D(
			t0.basis.slerp(to.basis, w).orthonormalized(),
			t0.origin.lerp(to.origin, w))
		from_cam.fov = lerpf(f0, f1, w)
	# 交棒前对齐到运镜相机当帧的精确值，然后才切 —— 切的那一帧位姿一致。
	from_cam.global_transform = anim_cam.global_transform
	from_cam.fov = f1
	anim_cam.make_current()
	# 门外机位已经不是当前相机了，把它的数据还回 tscn 里的原值（不脏手摆的机位）。
	from_cam.global_transform = _blend_cam_saved
	from_cam.fov = _blend_cam_fov

## 把运镜播到 t_to（含）为止，起点是 t_from。
## 逐帧看 current_animation_position，不用计时器 —— 计时器和动画的误差会一路累到
## 「交棒时差一帧」的跳变。已经在播就顺着播（连续），没在播才从 t_from 接上。
func _run_entry_to(t_from: float, t_to: float) -> void:
	var ap := _entry_player()
	if ap == null or not ap.has_animation(entry_anim):
		await get_tree().process_frame
		return
	if not anim:
		ap.seek(t_to, true)
		ap.pause()
		await get_tree().process_frame
		return
	if not ap.is_playing():
		ap.play(entry_anim)
		ap.seek(t_from, true)
	while ap.is_playing() and ap.current_animation_position < t_to:
		await get_tree().process_frame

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
##
## 猫那盏追光**只跟这一条 blend 走基准，不参加 `_lerp_lights` / `foe_dim`**：
## 它是给「对面那只」打的追光，屋里整体暗下来的时候更该把它留在身上
## （对面挨打那一拍屋子暗到 25%，如果连它也压，最该看清的倒地反而看不见了）。
##
## 但「响应」是另一回事：开炮频闪 / 命中提亮 / 被击飞时压暗全部叠在**它自己**头上
##（`_cat_mul`、`_cat_peak`，见 cat_energy_now）—— 屋子那套亮暗一律不碰它，
## 它自己的闪灯也不去碰屋子，两边各管各的，才不会互相抹掉。
func _apply_light_blend(v: float) -> void:
	_light_blend = clampf(v, 0.0, 1.0)
	if _spot != null:
		_spot.light_energy = lerpf(room_energy_default, room_energy_night, _light_blend)
	_cat_base = lerpf(cat_energy_default, cat_energy_night, _light_blend)
	_apply_cat()
	if _ambient_env != null:
		_ambient_env.ambient_light_energy = lerpf(ambient_default, ambient_night, _light_blend)

## 直接设到某个比例：2D 那边想在"某一方结束"时继续压暗，调这个就行。
func set_light_blend(v: float) -> void:
	_apply_light_blend(v)


## 冒烟 / 自检用：整场到底切了几次（硬切应该恒为 0）。
func camera_stats() -> String:
	if _dir == null:
		return "（没有 director）"
	return _dir.stats()

# ---------------------------------------------------------------- 结算抬升

## 结算前的「慢慢抬起来」：镜头从这里抬到 `overview`。**不 await** ——
## 起抬那一刻就该和台词一起跑，别把 10 秒加在结算前面。
##
## 三条规矩：
##   ① **幂等**：`_round_over` 先起一次（和「你赢了」那句并行，抢满那 10 秒），
##      结算幕摆出来之前再调一次只是确认 —— 第二次什么都不做，不会又抬一遍。
##   ② **先判 is_current**：眼线相机没接管（截图工具用固定机位）时不许抢镜头。
##   ③ `anim` 关着（自检 / 抓图）走 0 过渡：直接坐到全景。不为一段看不见的
##      慢动作让测试白等 10 秒，而且抓图拿到的是「抬完之后」那一帧。
func start_result_crane() -> void:
	if _crane_run or _dir == null or _rig == null:
		return
	if not _rig.is_current():
		return
	_crane_run = true
	_rig.breathe_to(crane_breathe)
	_dir.play(&"overview", crane_time if anim else 0.0)


## 等抬到位（结算幕要等镜头停下来才落）。没起过 / anim 关着 = 只等一帧。
func await_result_crane() -> void:
	if not _crane_run or _rig == null or not anim:
		await get_tree().process_frame
		return
	var left := crane_time + 0.6
	while _rig.moving() and left > 0.0 and is_inside_tree():
		await get_tree().process_frame
		left -= get_process_delta_time()

# ---------------------------------------------------------------- 开局初始化

## 开局初始化 —— 顺序就是玩家看到的顺序，一拍都不许加戏：
##   1. 探身看计分机（坐下去之后第一次抬头）
##   2. 中间那块先是 "-"（还没开局），停一拍让人看见
##   3. "-" → 本局局号（1 / 2 / 3），砸一下
##   4. 两侧血量 0 → 本局上限（滚上去，不跳）
##   5. **局号淡出消失** —— 它是「初始化工具」，不是常驻数字：
##      把两侧血格点亮之后就没它的事了，留在板子上只会浮在机器前面挡视线
##   6. 停住 —— 接着 present_load(from_board = true) 在同一台机位点灯
##
## 之后每一局都走这里（第 2 局是 "1"→"2"）；一场归零重开时先 set_round("-") 再进来。
# ---------------------------------------------------------------- 醒来（进屋第一拍）

## 醒来：镜头从"趴在桌上"的位姿抬到座位，配四组递减的小抖。
## 黑幕（全黑 → 拉亮）由 HouseGame 用 HUD 的 set_blackout 负责，这里只管镜头。
## anim = false（自检 / 截图）时直接跳过 —— 别让测试等一段看不见的抖。
##
## ⚠️ 唯一调用者是 `house_game._wake_up`，而"模式已在开始页定过"（`_mode_from_boot`）时
## 那一拍整段不演（`wants_wake()` = false）—— 从开始页进来的玩家永远看不到这 8 次横摇。
## 玩家原话："进屋那段眩晕提醒当前模式可以清理掉了，我看着都要晕3D了"。
func present_wake() -> void:
	step_started.emit(&"wake")
	if not anim:
		step_finished.emit(&"wake")
		return
	# ① 先趴下（这一段在黑幕后面，看不见也不要紧）
	await _look(-4.0, 0.0, 0.0, -12.0, 0.01)
	await _tick(0.45)
	# ② 抬头：四组递减的抖动，抖完正好坐正
	var amps := [1.5, 1.1, 0.7, 0.35]
	for i in amps.size():
		var amp: float = float(amps[i])
		await _look(0.0, 0.0, amp * 0.8, amp, 0.11)
		await _look(0.0, 0.0, -amp * 0.8, -amp * 0.55, 0.11)
	await _look(0.0, 0.0, 0.0, 0.0, 0.55)
	await settle(0.05, 1.5)
	step_finished.emit(&"wake")


func present_round_start(round_index: int, hp_max: int) -> void:
	step_started.emit(&"board")
	## 上一场是「抬到全景」结束的（结算抬升）：新的一场第一件事是**硬坐回座位**。
	## 不这么做的话会从高空用 0.7s 被吸回 `count` —— 那一下比黑幕还晕，
	## 而且玩家刚点完「再来一场」，眼前应该已经是牌桌。
	if _crane_run:
		_crane_run = false
		if _rig != null:
			_rig.breathe_to(1.0)
			var seat := _cam(&"player")
			if seat != null and not _rig.moving():
				_rig.adopt(seat)
	## 新一局：上一条命留下的灯光冲击欠账一律作废（黑幕里被打断 / 换局也不许带过来）。
	_kill_hit_flash()
	## 猫那盏也归位：上一局它可能是「被打死 → 灯一直压着」结束的
	##（见 _foe_hit_beat 的致命支路），而这一局开场 cat.stand_up() 会把它扶起来。
	cat_restore_now()
	if _dir != null:
		await _dir.play(&"count")
	# **上电**：镜头已经探到板子前面，玩家正看着它 —— 这时候「-」「0」才有资格出现。
	# 待机期间（进场 / 违约书摊在桌上）板子必须是暗的，见 HouseScoreboard.standby()。
	if _board != null:
		_board.wake()
		# **上电就把铃点上**：整段装填（约 10s）要等到 _deal() 才第一次 present_turn，
		# 中间两只铃都停在 energy_bell_off(0.10)，玩家读到的是「铃被关了」。
		# 发牌那一拍固定回玩家座位（_deal 里硬编码 PLAYER），所以点玩家侧不会错。
		_board.set_turn(Rules.PLAYER)
	play_board_boot()                          # 「这台机器启动了」
	await _tick(load_in)                       # 先看清那块板（这时中间是 "-"）
	if _board != null:
		_board.set_round(str(round_index), true)
		_board.set_hp(Rules.PLAYER, 0)
		_board.set_hp(Rules.AI, 0)
		await _tick(0.25)
		_board.roll_hp(Rules.PLAYER, hp_max)
		_board.roll_hp(Rules.AI, hp_max)
		print("[板] 局=%d 生命 0→%d 灯=0/%d" % [round_index, hp_max, _board.lamp_count()])
	await _tick(count_hold)
	if _board != null:
		_board.fade_round(0.0 if not anim else -1.0)                    # 初始化完了，收走
	step_finished.emit(&"board")


## 被救回来（经典第 1、2 局输掉）：黑屏 → 电极（睁眼那一下相机在抖）→ 探身看板 →
## 血量重新 0 → X。**局号不动**：还是这一局，只是从头再打。
## 局号也要重新点亮一次（它同样是「初始化工具」，点完血格就收走）。
func present_revive(hp_max: int, skip_blackout := false) -> void:
	step_started.emit(&"revive")
	# 玩家刚被打黑过（致命那一发）就**别再黑一次**：直接从「看板 + 血格归位」接上。
	if not skip_blackout:
		await _blackout_beat()
	if _dir != null:
		await _dir.play(&"count")
	# 血格 0→满 这一拍用**旧那条 `receive_player`**（1.33 s 电流嗡）。
	# 和新加的 `receive_player2`（5.691 s）各归各位：
	#   黑幕（受击后、回到座位前那一下） = receive_player2，5.691 s 放完
	#   这里（数字回来了）             = receive_player，截 1.2 s
	# 两条隔 5 秒以上（中间是 `_say_wait(lose)` ~3.5s + `round_pause` 1.2s），不会叠。
	# 放在 `_board != null` **之前**：「活过来了」不依赖计分机节点在不在。
	Sfx.play(&"receive_player", 4.0, 1.0, sfx_receive_len)
	if _board != null:
		_board.wake()          ## 保险：任何原因被收回暗里（归零 / 重开），这里补上电
		_board.set_round(_board.round_text(), true)
		_board.set_hp(Rules.PLAYER, 0)
		_board.set_hp(Rules.AI, 0)
		await _tick(0.3)
		_board.roll_hp(Rules.PLAYER, hp_max)
		_board.roll_hp(Rules.AI, hp_max)
		print("[板] 被救回来：局=%s 生命 0→%d" % [_board.round_text(), hp_max])
	await _tick(count_hold)
	if _board != null:
		_board.fade_round(0.0 if not anim else -1.0)
	step_finished.emit(&"revive")


## 黑屏 → 全黑停一拍 → 睁眼（相机"噩梦醒来"一样抖）。
## 「你被过期弹打中」和「被救回来」共用这一拍 —— 后者多一句台词、多一次血量归位。
func _blackout_beat(defib := false) -> void:
	if _hud != null:
		_hud.clear_fx()          ## 黑幕盖上去之前先把白环擦掉（不然醒来又露出来）
		_hud.set_blackout(1.0, black_in)
	# 声音：**从黑幕第一帧就放，一直放完**（receive_player2，5.691s，不截断）。
	# 它是 receive_player（1.33s 电流嗡）的替代品 —— 那条现在不再被播放。
	# 放不放由 wants_blackout_sound 决定：**挨了实弹就放**（掉一格血也放 ——
	# 黑屏 2.40s 全静默会被读成「卡住了」）；只有真死那一下静着，别骗人。
	var dark := black_in + black_hold
	if defib:
		var lead := clampf(dark * blackout_sound_at, 0.0, dark)
		await _tick(lead)                    ## lead 现在是 0：黑幕一压上来就通电
		# +4dB 是照旧版 receive_player 定的（旧文件峰值 −19.7dBFS、全程 −30dB 的平稳嗡）。
		# **新文件的电平还没听过**：觉得炸就把这个 4.0 调小，觉得闷就调大。
		# max_len = 0 → **不截断，放完**（5.691s > 黑幕 2.40s，尾巴会盖到看板段）。
		Sfx.play(&"receive_player2", 4.0, 1.0)
		# ★ 压低回收：跟着这条音效的**尾巴**一起回来（提前 DUCK_OUT 秒开始拉，
		#   让「音效放完」和「音乐回满」大致同时落点）。
		#   用 Sfx.length() 而不是写死 5.691 —— 以后换短版 / 长版音频，
		#   拉回点会自己跟上，不用改这里。
		#   文件不在位（length = 0）→ 立刻拉回，总比一直压着强。
		var recv_len := Sfx.length(&"receive_player2")
		Music.unduck(maxf(recv_len - Music.DUCK_OUT, 0.0))
		# 这一行是给「听不到声音」留的证据：日志里**没有**它 = 根本没走到 defib 支路
		# （wants_blackout_sound 判了 false：空包 / 第 3 局真死）；有它但「文件不在位」
		# = 音频没导进来。两种情况的表现都是「静音」，但修法完全不同。
		print("[3d] 黑幕通电：receive_player2 %s · 黑幕 %.2fs" % [
			"在位" if Sfx.has_sound(&"receive_player2") else "**文件不在位 → 静音**", dark])
		# 睁眼发生在黑幕末尾，此时音效**还剩约 2.7s** —— 不 await，让它自己退干净。
		await _tick(dark - lead)
	else:
		await _tick(dark)
	# 醒来：**镜头从被打歪的姿势滑回座位**（和睁眼同时），归位之后再抖一下。
	# revive 时镜头本来就在座位，这一下是空操作，不会出副作用。
	if _rig != null:
		_rig.goto_seat(0.35)          ## 不 await：和睁眼同时滑回正
	if _hud != null:
		_hud.set_blackout(0.0, black_out)
	## 灯从被打亮的状态往回落：和睁眼**同一拍**开始，才读得出「亮了一下，眼睛花了」。
	## 全黑那 2.40s 里灯一直亮着（看不见），就是为了攒到这一拍。
	if _hit_flash_armed:
		_hit_flash_down()
	# 猫那盏同理，同一拍才落（它在黑幕里一直亮着 = 攒到睁眼那一下）。
	if _cat_armed:
		_cat_flash_release()
	await _tick(maxf(0.35, black_out))
	if _rig != null:
		_rig.shake_wake()             ## 归位之后再抖一下
	if _hud != null:
		_hud.set_blackout(0.0, black_out)
	await _tick(black_out)
	await _tick(maxf(wake_t - black_out, 0.0))
	if _hud != null and _hud.blackout_alpha() > 0.0:
		_hud.set_blackout(0.0, 0.0)      # 保险：画面绝不能留在黑里

# ---------------------------------------------------------------- 装填

## 「重新载入」：切到 CamAmmo → 开盖 → 停 → 合盖。
##
## **只在整场第一次装填之前演**（由 `HouseGame.ammo_box_rounds` 决定），
## 目的是先让玩家认识「盒子 = 一局的弹匣」，之后就把焦点全交给计分板那 8 颗灯 ——
## 它们才说得出「这是第几发」，盒子只说得出一局的总配比。
##
## 演完**不回座位**：紧接着的 present_round_start 会自己 `_dir.play(&"count")`，
## CamRig 从盒子连续滑到计分机 —— 眼睛跟着桌面从左扫到右，比「回座位再出发」少一次折返。
##
## 参数就是「数量公开，顺序隐藏」的同一条规矩：这里只拿得到配比，拿不到排列，也不该去问。
func present_reload(total: int, fresh: int, expired: int) -> void:
	step_started.emit(&"reload")
	var n := maxi(int(total), 0)
	if not use_ammo_box or _ammo == null or not _ammo.ok() or n <= 0:
		await get_tree().process_frame
		step_finished.emit(&"reload")
		return
	if _dir != null and _dir.has_shot(&"ammo"):
		await _dir.play(&"ammo")
	else:
		await _tick(0.2)
	var hold_save: float = _ammo.lid_hold
	if ammo_hold >= 0.0:
		_ammo.lid_hold = ammo_hold
	await _ammo.present_sealed(n, clampi(int(fresh), 0, n), clampi(int(expired), 0, n))
	_ammo.lid_hold = hold_save
	step_finished.emit(&"reload")


## 装填演出。参数就是「数量公开，顺序隐藏」：只看数量，不看顺序 ——
## 这里拿不到真实排列，也不该去问。
##   total   本阶段共几发（= 亮几颗灯）
##   fresh   几条新鲜（蓝段）
##   expired 几条过期（红段）
##   short   换弹匣（不是开局那一拍）：停短一点，别让一局被装填拖死
##   on_arrive 镜头探到计分机、**停稳**的那一刻回调一次。
##           台词必须挂在这儿说：在函数开头就喊，整句都是打在滑动的画面上的。
##   from_board 开局初始化（present_round_start）已经把镜头挪到计分机了 ——
##            别再播一次 count 机位，不然同一帧连播两遍、画面会抖一下。
##   show_box  **默认 false**：盒子这一拍演不演由 HouseGame 决定 ——
##            默认 true（`ammo_box_in_load`），在**回座位之后、不聚焦**地演；
##            false = 盒子走 `present_reload()`，在第 1 局开场单独演。
##            两条路互斥，HouseGame._want_ammo_box() 守着。
func present_load(total: int, fresh: int, expired: int, short := false,
		on_arrive := Callable(), from_board := false, show_box := false) -> void:
	step_started.emit(&"load")
	# 观察计分板：**探身过去**（0.79 米的连续移动，不是切过去），8 颗灯 + 两块数字全在画面里。
	if not from_board and _dir != null:
		await _dir.play(&"count")
	_cue(on_arrive)
	await _tick(load_in)
	if _board == null:
		# 没有计分板（降级）也要把盒子的账本对齐新弹匣 —— 见下面 set_rounds 的说明。
		if use_ammo_box and _ammo != null and _ammo.ok() and total > 0:
			_ammo.set_rounds(total, fresh, expired)
		await _tick(0.1)
		if _dir != null:
			await _dir.play(&"player")
		step_finished.emit(&"load")
		return
	var n_total := clampi(total, 0, _board.lamp_count())
	var n_fresh := clampi(fresh, 0, n_total)
	var n_expired := clampi(expired, 0, n_total - n_fresh)
	_board.clear_lamps()
	# 盒子**不演**的那条路（`show_box = false` / `ammo_box_in_load = false`）也要
	# 把盒子对齐新弹匣（set_rounds：只摆、不开盖）。演的那条走下面的 present_sealed
	# （它自己 `_arrange`）—— 不补这一句，盒子会一直停在上一局的配比上，
	# 下一次大红叉开缝看到的是旧弹匣。
	if not show_box and use_ammo_box and _ammo != null and _ammo.ok() and n_total > 0:
		_ammo.set_rounds(n_total, n_fresh, n_expired)
	await _tick(0.1)
	var i := 0
	for _k in n_fresh:
		_board.lamp_on(i, Rules.Suit.FRESH)
		Sfx.play_step(&"load", i, sfx_load_db)
		i += 1
		await _tick(fill_step)
	for _k in n_expired:
		_board.lamp_on(i, Rules.Suit.EXPIRED)
		Sfx.play_step(&"load", i, sfx_load_db)
		i += 1
		await _tick(fill_step)
	# 逐颗的「嗒」就是「装了几发」的听觉版（一句 8 声、音高往上爬）。
	# 以前这里是「整排只响一声 load_pip」—— 那条 70ms 单音叠 8 遍会糊成「嚓嚓嚓」，
	# 所以当时退成了整排一声。新的 load 起音更脆（3ms 噪声 + 320Hz），50ms 一颗
	# （fill_step）分辨得出来；**要是现场听糊了，把 fill_step 提到 0.09**。
	# 分堆亮完停住：看清配比。**这一拍不跳**（_tick 不是 _hold）——
	# 和开炮前那 3 秒一样，中间的空档是双方一起吃的，谁也不能点掉。
	await _tick(pile_hold * (0.55 if short else 1.0))
	# 洗牌：已装的全转黄 + 音效。黄是中性色，洗完谁也不知道谁在第几发。
	_board.yellow_lit()
	# 洗牌**不出声**：shuffle 挪去计分机上电了（见 present_round_start）。
	# 黄灯 + 紧接着逐颗落位已经把「打乱了」说完，再叠 0.5s 噪声只会和装填的「嗒」抢耳朵。
	await _hold(yellow_hold * (0.6 if short else 1.0))
	# 落位：黄 → 中性暗白，从左往右就是第 1 发 … 第 N 发。
	for k in i:
		_board.lamp_neutral(k)
		await _tick(settle_step)
	await _hold(load_out * (0.6 if short else 1.0))
	if _dir != null:
		await _dir.play(&"player")                    # 先回主视角
	# 实体版：**不给盒子切镜头** —— 它就在座位视野的右下角自己开盖 / 摆 / 合盖。
	#
	# 为什么不再去 CamAmmo：落位逐颗本来就是「按第 1 发 … 第 N 发数一遍」，
	# 盒子要是演在别处（或干脆不演），落位就成了这一幕的最后一拍，看起来像
	# 「洗完牌还是原来的顺序，一一对应」。远处动一下能把视线带走，
	# 又不用横移到右边 1.57m 再横回来（省一趟折返）。
	# 两条路互斥：HouseGame 传 show_box = ammo_box_in_load。
	if show_box and use_ammo_box and _ammo != null and _ammo.ok() and n_total > 0:
		var turned := not is_zero_approx(box_off_yaw) or not is_zero_approx(box_off_pitch)
		if turned:
			await _look(0.0, 0.0, box_off_yaw, box_off_pitch, 0.4)
		var hold_save: float = _ammo.lid_hold
		_ammo.lid_hold = ammo_hold if ammo_hold >= 0.0 else box_off_hold
		if short:
			_ammo.lid_hold = minf(_ammo.lid_hold, 1.0)   # 换弹匣别让远处站太久
		await _ammo.present_sealed(n_total, n_fresh, n_expired)
		_ammo.lid_hold = hold_save
		if turned:
			await _look(0.0, 0.0, 0.0, 0.0, 0.4)         # 回正，发牌接着走
	await _tick(0.2)
	step_finished.emit(&"load")


## 合同：凑近看桌上那张纸（on = true）/ 看完抬回来（on = false）。
##
## **垂直俯视，不是低头斜看**：纸上的小字一旦用 60° 俯角看，垂直方向被压掉一半，
## 分辨率再高也是糊的。凑近就必须移到纸的正上方 —— 仍然是一次连续移动，不硬切。
func present_contract_look(on: bool) -> void:
	step_started.emit(&"contract")
	if on:
		var xf := Transform3D(Basis.looking_at(Vector3.DOWN, Vector3.FORWARD), contract_point + Vector3(0.0, contract_height, 0.0))
		if _rig != null:
			await _rig.move_to(xf, contract_fov_abs, contract_move_t)
		else:
			await _tick(contract_move_t)
	else:
		await _sit(contract_move_t)
	step_finished.emit(&"contract")


func present_empty_table(t := -1.0) -> void:
	step_started.emit(&"empty")
	var hold := empty_table_hold if t < 0.0 else t
	await _look(empty_look_fov, empty_look_dolly, 0.0, empty_look_pitch, 0.6)
	await _hold(hold)
	await _sit(0.55)
	await _tick(0.2)
	step_finished.emit(&"empty")

## 计分机**上电**：「这台机器启动了」那一声。
## 原来是洗牌音效，洗牌现在走纯视觉（见 present_load）。
## 交给播放器自己放完，不占演出时间。
## +6dB：这个文件峰值只有 −19.3dBFS，比 fire 的 −3.6 低 16dB —— 不加根本听不见。
func play_board_boot() -> void:
	Sfx.play(&"shuffle", 6.0, 1.0, sfx_shuffle_len)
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


## 换手那一拍：**「对手也有动作」的另一半就在这儿**。
##
## 没有猫的模型、没有手臂、没有枪（glb 里只有一把空椅子和一台玩具坦克），
## 所以「它动手了」只能靠三件事同时发生：
##   1. 视线：抬头 + 后仰（从桌面抬到对面）/ 轮到你时回座位 —— 全程连续，不切
##   2. 铃：那一侧的铃亮起并**摇一下**
##   3. 台词（house_game 里那句「我。」）
##
## ★ **这里不碰炮塔**（玩家原话：「不抢第一步，玩家看到的是猫在用道具时坦克
##   不朝向任何一方即可」）。以前一换到猫就 aim_to(_seat_point(AI))：炮口慢慢
##   扫向对面 —— 于是每次轮到猫，**第一个动的永远是车**，读起来像「车替猫先
##   动手了」；而且那把炮指着的正是猫自己的座位，语义也说不通（真要打谁，
##   present_fire 里会自己指过去）。
##   现在只做一件事：**收回零位**（水平、朝模型正面）= 「没在瞄任何人」。
##   上一枪结尾 present_fire 已经起过一次 rest()，所以这里多数时候是空调用
##   （_resting 挡着：不另起缓动，也不多等）。
func present_handoff(side: int) -> void:
	step_started.emit(&"handoff")
	if _board != null:
		_board.set_turn(side)
		_board.bell_pulse(side)          # 铃只放缩（不旋转 —— 一转就是原地拧一下，太丑）
	if side == Rules.PLAYER:
		await _sit(handoff_t)
	else:
		await _look(0.0, handoff_lean_back, 0.0, handoff_look_up, handoff_t)
		if _turret != null:
			await _turret.rest()         # 零位 = 不指任何人（见上面 ★）
	step_finished.emit(&"handoff")


## 口香糖：低头看牌 → 上下嚼几下 → 抬头看计分板 → 数字涨上去（或者跳个「?」）。
##
## 对齐 2D 那一套「确实动了」的语言，但**只保留一根轴**：
##   · 镜头俯仰点头（CamRig.nod，gum_bob_deg × gum_bob_cycles）—— 只有**你**嚼才有
##   · 猫自己的头小幅上下摆（cat_actor.chew()）—— 只有**它**嚼才有
## 「谁在嚼」必须分清楚：两边都动，读起来就是「你们一起嚼上了」（玩家原话）。
## 猫那边走的是**叠加层**（_chew_deg 只往瞄准角度上做加法），所以 AI 用它时
## 「use_beat 探完 → recoil 缩回」和「点头」能同时跑，谁也不把谁拉回零点。
##
## on_count 在**镜头切到计分板、停稳之后**才回调 —— 数字必须是在你看着它的时候涨的，
## 不能趁低头偷偷改（和 _player_hit_beat 同一个规矩）。
##
## healed = false（只在第 3 局断缆之后出现）：牌确实吃掉了、动作也做完了，但一点血都不涨。
## 这时数字先跳一个红色的「?」再落回原数 —— 什么都不发生的话，玩家只会以为牌卡住了。
func present_gum(side: int, on_count: Callable = Callable(), healed := true) -> void:
	step_started.emit(&"gum")
	print("[3d] %s 嚼口香糖：低头 → 嚼 → 看计分板%s" % [
		Rules.side_name(side), "" if healed else "（缆线已断，回不上血）",
	])
	# 1. 低头：牌在桌上，先看它。**谁嚼不一样**：
	#    你嚼 → 低头凑近（牌就在你面前）；
	#    它嚼 → 只轻微前探一点点，绝不把你的视角拽到桌上。
	var mine := side == Rules.PLAYER
	var dolly := gum_dolly if mine else gum_foe_dolly
	var pitch := gum_pitch if mine else gum_foe_pitch
	await _look(0.0, dolly, 0.0, pitch, gum_move_t)
	# 2. 咀嚼：**各点各的头**。
	#    镜头点头 = 「你在嚼」（频率 = 几下 / 这么久，改一个不用改另一个）；
	#    对面嚼的时候镜头一点头，读起来就是「你也跟着嚼了」——所以那一侧只让它自己的头动。
	#    （这里原来还有一声 impact：道具使用借受击音。精简后去掉 —— 嚼的反馈全在
	#     镜头点头 / 猫的头 / 计分板数字上，再配一声「被打了一下」反而误导。）
	if mine:
		if _rig != null and gum_bob_deg > 0.0 and gum_bob_cycles > 0.0 and gum_shake_t > 0.0:
			_rig.nod(gum_bob_deg, gum_bob_cycles / gum_shake_t, gum_shake_t)
	elif _cat != null and _cat.has_method("chew"):
		_cat.call("chew", gum_shake_t + 0.15)        # 比镜头长一点点，收尾更顺
	await _tick(gum_shake_t)
	# 3. 抬头看计分板（你手摆的 count 机位）—— 数字在这一拍才动
	if _dir != null:
		await _dir.play(&"count")
	_cue(on_count)
	if not healed and _board != null:
		# 断缆了：牌确实吃了，血一点没涨。数字先跳「?」再落回原数 —— 两件事都必须
		# 发生在你正看着板子的时候，所以这一拍比平时长一点（hold + 抖进 / 落回）。
		_board.hp_unknown(side, _board.hp_of(side), gum_count_hold)
		await _tick(gum_count_hold + 0.30)
	else:
		await _tick(gum_count_hold)
	# 4. 回座位（连续移动，不切 —— 和 present_fire 收尾一个路子）
	await _sit(gum_move_t)
	step_finished.emit(&"gum")


## 鼠标指到「多出来、留不住的那张牌」上：镜头**只推近一点点**，让你看清它是什么。
##
## 这张牌是规则层判了「道具格已满，抽到也留不住」的那张（HouseCards.show_overflow）：
## 玩家必须能与「我手上有什么」区分开 —— 所以它会在桌上停一小会儿，指上去给个近看，
## 然后当场没了。**不换机位、不位移**：座位朝向一动不动，只收 FOV + 一点点前探。
##
## on = false 原样退回。可以来回随便调（它只改姿势，不碰座位基准）。
func present_item_peek(on: bool) -> void:
	if on:
		await _look(peek_fov, peek_dolly, 0.0, peek_pitch, peek_t)
	else:
		await _look(0.0, 0.0, 0.0, 0.0, peek_t)


## 黄油：糊在**被跳过那一方**的分数上，然后**一直留着**，直到那一次围困真的被消费掉。
##
## 为什么糊在计分板、而不是别处：
##   · 3D 里你低头看不见自己，也没有"耳朵"可以贴（2D 贴的是耳朵上的小图标）；
##   · 计分板是全场双方**共用的一张脸** —— "分数被糊住"是唯一一眼能读出来的位置；
##   · 而且它正好就长在「谁的回合被抹掉」这件事上：被围的那一方，数字上盖着一片黄油。
##
## 物件只有一片（butter_used.glb = 抹开的那一片），手牌桌上那张走 &"quiet" 安静退场
## （house_game.QUIET_CONSUME）—— 同一个物体绝不在同一时刻出现两个尺度。
##
## 生命周期不在这里判断：交给 sync_butter() 按 battle.skip_next 同步（规则说了算）。
func present_butter(skipped: int) -> void:
	step_started.emit(&"butter")
	print("[3d] 黄油：糊在%s的分数上（那一侧整个回合被围住）" % Rules.side_name(skipped))
	# ① 抬头看计分板 —— 和手套同一套镜头语言（一个 count 机位，用完就回）
	if _dir != null and _dir.has_shot(&"count"):
		await _dir.play(&"count")
	await _tick(butter_in)
	# ② 糊上去。**不配音**：黄油是「糊上去」不是「打中」，用受击音会读成挨了一下。
	var node := place_butter(skipped)
	if node != null:
		node.scale = node.scale * 0.15
		var full: Vector3 = node.scale * (1.0 / 0.15)
		var tw := create_tween()
		tw.tween_property(node, "scale", full, 0.16) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# ③ 停住让你看清（走 _tick，不是 _hold：这是"它被围住了"的宣告，不是可跳过的过场）
	await _tick(butter_hold)
	if _dir != null and _dir.has_shot(&"player"):
		await _dir.play(&"player")
	await _tick(0.2)
	step_finished.emit(&"butter")


## 把一片"抹开的黄油"贴到某一侧的血量数字上（运行时造节点，不改场景）。
##
## 挂在数字 Label3D 下面：父节点已经是门板坐标系（朝 +Z），所以不用自己算朝向；
## 数字被 pop_hp 砸一下的时候，糊痕会**跟着一起动**——"糊在分数上"的物理感。
## 返回 null 表示这局没有可贴的位置（headless / 板子没解析出来），调用方保持原行为。
func place_butter(side: int) -> Node3D:
	if _board == null:
		return null
	var lb: Label3D = _board.hp_label(side)
	if lb == null:
		return null
	_drop_butter(side)                       ## 重糊：旧的那片先走
	var node := HouseItems.make_used_visual(Rules.BUTTER)
	if node == null:
		return null
	node.name = "ButterSplat"
	lb.add_child(node)
	# glb 原始尺寸彼此不等（实测 0.10~0.19 差 1.5~2.9 倍），所以按 aabb 归一化到 butter_size。
	# aabb_of 只在 root 局部空间合并、不含 root.scale，可以当分母。
	var box := HouseItems.aabb_of(node)
	var longest := maxf(maxf(box.size.x, box.size.y), maxf(box.size.z, 0.0001))
	var k := butter_size / longest if butter_size > 0.0 else 1.0
	node.scale = Vector3.ONE * k
	node.position = butter_offset + Vector3(0.0, 0.0, butter_forward)
	node.rotation_degrees = Vector3(butter_pitch_deg, butter_yaw_deg, butter_roll_deg)
	_butter[side] = node
	return node


## 化掉：围困被消费的那一刻演 —— 抖两下（它确实"动过"）→ 胀一下 → 缩没。
## 不碰材质透明度（glb 的材质不一定开了 alpha），只用**尺寸**说"化开了"。
func present_butter_melt(side: int) -> void:
	var node: Node3D = null
	if side >= 0 and side < _butter.size():
		node = _butter[side]
		_butter[side] = null
	if node == null or not is_instance_valid(node):
		_butter_melts += 1               ## 没糊过也记一笔：测试要能验"真的被叫过"
		await _tick(0.01)
		return
	if not anim:
		node.queue_free()
		await _tick(0.01)
		return
	var full: Vector3 = node.scale
	var tw := create_tween()
	tw.tween_property(node, "rotation_degrees:z", 9.0, 0.09)
	tw.tween_property(node, "rotation_degrees:z", -7.0, 0.09)
	tw.tween_property(node, "rotation_degrees:z", 0.0, 0.08)
	tw.parallel().tween_property(node, "scale", full * 1.18, 0.26)
	tw.tween_property(node, "scale", Vector3.ZERO, 0.16)
	await tw.finished
	if is_instance_valid(node):
		node.queue_free()
	_butter_melts += 1


## 黄油的存亡由**规则**说了算（对应 2D 的 battle_ui._sync_butter）：
##   battle.skip_next[side] 为真 → 这一侧还被围着，痕迹留着；
##   false → 围困已被消费（它那一回合跳完了）或重装解围 → 收走。
## force = true 时无条件清（换局 / 局终：拿不着戏也要先收拾干净）。
##
## 这里只做**静默**收走；「看见它化掉」那一下由 present_butter_melt 负责（house_game 在
## 规则层报告 res.skipped 的那一拍调它，抢在本函数之前）。
func sync_butter(battle, force := false) -> void:
	for side in 2:
		if not force and battle != null and bool(battle.skip_next[side]):
			continue
		_drop_butter(side)


## 现在有一片黄油糊在哪一侧（-1 = 没有）。给测试 / 调试读。
func butter_side() -> int:
	for side in _butter.size():
		var node = _butter[side]
		if node != null and is_instance_valid(node):
			return side
	return -1


## "化掉"被叫过几次（含"本来就没糊"的空跑）。给测试读，不参与任何判断。
func butter_melt_count() -> int:
	return _butter_melts


func _drop_butter(side: int) -> void:
	if side < 0 or side >= _butter.size():
		return
	var node = _butter[side]
	_butter[side] = null
	if node != null and is_instance_valid(node):
		node.queue_free()


## 手套：**探身去看计分机，把「当前这一发」那颗灯点亮** —— 这就是 2D 的 pulse_dots。
##
## 为什么不是新镜头、也不是让坦克亮灯：
##   · 计分机那排灯是全场唯一**有序**的弹仓可视化（第 1 发 … 第 N 发）；
##     弹药盒里那 8 颗子弹是**打乱的配比**（故意不泄题）—— 手套要给的是"第 K 发"，
##     只有灯排能表达顺序。
##   · 坦克上没有可亮的灯（house_turret.gd 只有角度 / 后坐 / muzzle_position），
##     要加就得改 glb 或给 Room 加子节点，两条都违反硬约定。
##   · count 机位 present_load 一直在用，玩家已经认得这块板子 —— 不新增任何镜头语言。
##
## suit 是**规则层已经授权给你的那一条**（Battle.known_suit[side]），不是 current_suit() 现查：
## 演出层不许自己偷看规则层的底牌。
## on_reveal 在灯亮起来之后才回调（台词挂这儿说，别在开头喊 —— 开头镜头还在滑）。
##
## 收尾一定要走 lamp_neutral，**不是 lamp_off**：灯排的 first_lit() 靠"最左边还亮着的那颗"
## 定位下一发，熄成 OFF 会让它跳过一发，后面开炮就会点亮错误的灯。
##
## 亮法是 **lamp_private（私知高亮）**，不是 lamp_on：
## 装填 / 揭晓也亮这排灯，如果私知和它们一样亮，玩家分不出"这一颗是刚被看过的"。
## 私知语言 = 一颗**更亮的**灯（静止）；装填语言 = 从左到右逐颗亮起的顺序。
func present_gloves(side: int, suit: int, on_reveal: Callable = Callable()) -> void:
	step_started.emit(&"gloves")
	var lamp := -1
	if _board != null:
		lamp = _board.first_lit()
	print("[3d] %s 戴上手套：看第 %d 发 → %s" % [
		Rules.side_name(side), lamp + 1, Rules.suit_name(suit),
	])
	# ① 探身到计分机（0.79 米的连续移动，不是硬切）
	if _dir != null and _dir.has_shot(&"count"):
		await _dir.play(&"count")
	await _tick(gloves_in)
	# ② 私知高亮「当前这一发」：比装填亮一档（**静止**，不抖）
	if _board != null and lamp >= 0:
		_board.lamp_private(lamp, suit, private_gain)
		Sfx.play(&"land", sfx_land_db)		# 灯一变就一声「滴」（html 的 land）
	await _tick(gloves_on_t)
	_cue(on_reveal)
	# ③ 停住 —— 走 _tick 不是 _hold：这是你花一张牌换来的答案，不该被点掉
	await _tick(gloves_hold)
	# ④ 恢复待打（NEUTRAL，不是 OFF —— 见上面的注释）
	if _board != null and lamp >= 0:
		_board.lamp_neutral(lamp)
	# ⑤ 回主视角
	if _dir != null and _dir.has_shot(&"player"):
		await _dir.play(&"player")
	await _tick(0.2)
	step_finished.emit(&"gloves")


## 耳机：**先把耳机糊到眼前（戴上了）**，再凑过去看那排灯。
##
## 和手套的区别必须一眼看出来，否则"听来的"和"凑近看的"在画面上完全一样：
##   手套 = 直接探身去看 → 灯亮在 first_lit()（你只能看"下一发"，因为你就站在它前面）
##   耳机 = **耳机先贴到镜头前** → 然后才是同一台机器，但灯亮在规则层挑的那一条
##          （可以是很远的一发 —— 所以它才是"听来的情报"）
##
## 演出层**不挑灯**，只演规则层挑好的那颗（house_game 从 known_pos 的 diff 里取）。
## 这条规矩和手套那条一样：不许偷看规则层的底牌。
func present_headphones(side: int, lamp_index: int, suit: int,
		on_reveal: Callable = Callable()) -> void:
	step_started.emit(&"headphones")
	print("[3d] %s 戴上耳机：听见第 %d 发 → %s" % [
		Rules.side_name(side), lamp_index + 1, Rules.suit_name(suit),
	])
	# ① 耳机贴到镜头前 —— 「戴上了」这一拍
	await _phones_closeup()
	# ② 然后才探身去看计分机（和手套同一个机位）
	if _dir != null and _dir.has_shot(&"count"):
		await _dir.play(&"count")
	await _tick(gloves_in)
	if _board != null and lamp_index >= 0:
		_board.lamp_private(lamp_index, suit, private_gain)
		Sfx.play(&"land", sfx_land_db)		# 灯一变就一声「滴」（html 的 land）
	await _tick(gloves_on_t)
	_cue(on_reveal)
	await _tick(gloves_hold)
	if _board != null and lamp_index >= 0:
		_board.lamp_neutral(lamp_index)
	if _dir != null and _dir.has_shot(&"player"):
		await _dir.play(&"player")
	await _tick(0.2)
	step_finished.emit(&"headphones")


## 耳机「戴上」：模型从镜头下方贴到眼前，停一拍，再撤走。
##
## 挂在 `_rig` 下面（不是 `Room` 里）—— 这样它跟着镜头走，看起来是**贴在脸上**，
## 而不是飘在房间里；拍完直接 free，和 `_ammo` 一样「运行时才加节点，不改场景」。
##
## anim 关掉（headless / 截图）时：直接落到位、等一帧、撤走，绝不卡住。
func _phones_closeup() -> void:
	if _rig == null:
		await _tick(phones_in + phones_hold + phones_out)
		return
	var node: Node3D = HouseItems.make_visual(Rules.HEADPHONES, Vector3(0.12, 0.002, 0.16))
	if node == null:
		await _tick(phones_in + phones_hold + phones_out)
		return
	node.name = "PhonesCloseup"
	_rig.add_child(node)
	if phones_scale > 0.0 and not is_equal_approx(phones_scale, 1.0):
		node.scale = node.scale * phones_scale
	# 站好朝向：glb 是**平躺**的（罩杯朝天），绕 X 立起来罩杯才朝玩家 ——
	# 不转的话贴到脸前的就是"躺着的一个东西"（用户原话：耳机方向不对）。
	node.rotation_degrees = Vector3(phones_pitch_deg, phones_yaw_deg, 0.0)
	var near := Vector3(0.0, -0.05, -phones_near)     ## 终：贴在眼前
	if not anim:
		node.position = near
		await get_tree().process_frame
		if is_instance_valid(node):
			node.queue_free()
		return
	node.position = Vector3(0.0, -0.34, -0.70)        ## 起：镜头下方、更远
	var tw_in := create_tween()
	tw_in.tween_property(node, "position", near, phones_in) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await _tick(phones_in)
	await _tick(phones_hold)
	var tw_out := create_tween()
	tw_out.tween_property(node, "position", Vector3(0.0, -0.55, -0.88), phones_out) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	await _tick(phones_out)
	if is_instance_valid(node):
		node.queue_free()


## 火腿肠：把「当前这一发」翻过去。
##
## knew = 你在**翻之前**知不知道原色（-1 = 不知道）。
##   知道（>= 0）→ 先亮出你记忆里的那颗，再翻成新色（"你记住的那个，现在不对了"）
##   不知道      → **一颗颜色都不给**，只让那一颗中性闪一下
##
## 为什么不知道时绝不能给结果：翻转是双射（新鲜↔过期一一对应），
## 亮出任何一端都等于把另一端同时送出去 —— 那不只是"多知道一件事"，
## 而是白送一次手套。规则层已经不给（Battle._flip_current 只在原本知道时
## 才写 known_suit），这里也不许替它给。
func present_sausage(side: int, knew: int, new_suit: int,
		on_reveal: Callable = Callable()) -> void:
	step_started.emit(&"sausage")
	var lamp := -1
	if _board != null:
		lamp = _board.first_lit()
	var what := "翻完还是不知道"
	if knew >= 0:
		what = "%s → %s" % [Rules.suit_name(knew), Rules.suit_name(new_suit)]
	print("[3d] %s 咬了口火腿肠：第 %d 发 %s" % [Rules.side_name(side), lamp + 1, what])
	if _dir != null and _dir.has_shot(&"count"):
		await _dir.play(&"count")
	await _tick(gloves_in)
	if _board != null and lamp >= 0:
		if knew >= 0:
			# ① 先把你原本记住的那颗亮出来（你确实知道过）
			_board.lamp_private(lamp, knew, private_gain)
			Sfx.play(&"land", sfx_land_db)
			await _tick(gloves_on_t)
			# ② 再翻成新的：这一颗从蓝变红（或反过来）
			_board.lamp_private(lamp, new_suit, private_gain)
			Sfx.play(&"land", sfx_land_db)
		else:
			# 中性白：只表示"这一发被动了"，不表示它现在是什么
			_board.lamp_private(lamp, -1, private_gain)
			Sfx.play(&"land", sfx_land_db)
	await _tick(gloves_on_t)
	_cue(on_reveal)
	await _tick(gloves_hold)
	if _board != null and lamp >= 0:
		_board.lamp_neutral(lamp)
	if _dir != null and _dir.has_shot(&"player"):
		await _dir.play(&"player")
	await _tick(0.2)
	step_finished.emit(&"sausage")


## 大红叉：**盒子开一条缝 → 这一发退出去 → 灯排那颗先亮出真色、再熄灭。**
##
## 和手套 / 火腿肠是**两类事**，演法也必须不一样：
##   手套 = 「我知道了什么」（私知）→ 探身到计分板特写，只点亮那一颗
##   大红叉 = 「这一发被扔掉了」（公开）→ 规则层 `use_item` 直接返回
##            `{"ejected": true, "suit": ...}`，日志照写「这一条被弹出，是新鲜/过期」
##
## 所以**全程不切机位**：盒子在座位视角右下角、灯排在左边，两样都在画里。
## 一转镜头就把「东西从盒子里出去」这个动作切碎了 —— 而那正是它唯一要说的事。
##
## suit 是规则层授权公开的那一发（-1 = 理论上不会有，只影响配色和日志）。
func present_red_cross(side: int, suit: int, on_reveal := Callable()) -> void:
	step_started.emit(&"red_cross")
	var lamp := -1
	if _board != null:
		lamp = _board.first_lit()
	var known := suit >= 0
	print("[3d] %s 举起大红叉：第 %d 发被弹出（%s），回合不结束" % [
		Rules.side_name(side), lamp + 1, Rules.suit_name(suit) if known else "未知",
	])
	# ① 先带一下头（`rc_yaw/pitch` 默认 0 = 严格主视角）。
	#    **转头不是切机位** —— 从头到尾仍然在一个镜头里，只是把视线挪了 8°。
	var turned := not is_zero_approx(rc_yaw) or not is_zero_approx(rc_pitch)
	if turned:
		await _look(0.0, 0.0, rc_yaw, rc_pitch, 0.4)
	# ② 盒子里那一发真的出去了（开缝 → 抬起 → 出盒口 → 落下 → 合缝）。
	#    盒子那边自己知道「还剩几发」，这里不重复记数。
	if _ammo != null and _ammo.ok():
		await _ammo.eject_round(known and suit == Rules.Suit.EXPIRED)
	else:
		await _tick(rc_reveal_t)
	# ③ 灯排：先亮出它是什么（公开），再熄灭 = 被弹掉了
	if _board != null and lamp >= 0:
		if known:
			_board.lamp_on(lamp, suit)
		await _tick(rc_reveal_t)
	_cue(on_reveal)
	await settle(0.0, 2.0)
	if _board != null and lamp >= 0:
		_board.lamp_off(lamp)
	await _tick(rc_after)
	if turned:
		await _look(0.0, 0.0, 0.0, 0.0, 0.4)     # 回正，下一次交接接着走
	step_finished.emit(&"red_cross")


## 对面用了私知道具。
##
## **镜头一动不动** —— 不切机位、不转头、不位移。你坐在哪儿就还在哪儿。
## 替玩家做一个"低头看板子"的动作，画面上却是一个读不出来的结果，
## 只会变成一场挫败（"它知道了什么？我为什么看不见？"），而且容易让人晕。
##
## 只做一件事：**那排灯整排故障** —— 所有亮着的灯亮度随机乱跳几下。
##   · 不给颜色（否则等于替它把私知念出来）
##   · 不点名（不告诉你是第几发）
##   · 不碰状态（first_lit / lit_count 一个都不变）
##   · **不碰尺寸**（永远 —— 灯的大小只属于场景里手摆的那个值）
##
## 给出去的只有「它动了手脚」这一条信息，而这一条本来就公开
## （日志写「对面用【手套】（你看不见）」）。
func present_seen_private(side: int) -> void:
	step_started.emit(&"seen")
	print("[3d] %s 用了私知道具：灯排故障一下（不给颜色、不给位置、镜头不动）"
		% Rules.side_name(side))
	if _board != null:
		_board.lamps_glitch(glitch_gain, glitch_times, glitch_t)
		Sfx.play(&"land", sfx_land_db, 0.92)   # 降 8%：对手机灵，比你的低一档
	await _tick(seen_hold)
	if _board != null:
		_board.lamps_rest()
	step_finished.emit(&"seen")

## 对面擦了枪（纸巾）：对面那盏灯闪一下。
##
## 为什么需要这一拍：擦枪改的是**下一枪**（+1 伤害），当场什么都不变 ——
## 以前 3D 里这条**零反馈**（`_ai_turn` 的 else 分支只 `_sync_hp(false)`），
## 玩家只会觉得「它那一回合什么都没干，然后突然挨了两点」。
##
## 为什么借对面那盏追光，而不是灯排 / 计分板：
##   · 灯排是**公开弹药信息**的位置，擦枪不在那上面 —— 点亮任何一颗都是撒谎；
##   · 计分板在演血量和围困，这一枪还没打，那里没有东西可改；
##   · 那盏灯本来就是「那一刻的主角」脸上的灯（开炮 / 命中都靠它说事），
##     磨刀也属于那一刻 —— 同一个语言最省，但**分量要低**（1.5，开炮是 2.2）。
##
## 只给对面：玩家自己擦枪，那张牌底部已经亮过（`_hud.flash_item`），
## 而且你知道自己在干什么 —— 需要被提醒的只有「对面擦了枪」。
func present_tissue(side: int) -> void:
	if side != Rules.AI:
		return
	step_started.emit(&"tissue")
	print("[3d] 对面擦了枪（下一枪 +1 伤害）：对面那盏灯闪一下")
	_cat_pulse(tissue_flash, tissue_flash_in, tissue_flash_out)
	await _tick(tissue_hold)
	if not anim:
		cat_restore_now()        # 快跑 / 自检：_cat_pulse 关着 anim 会停在顶上，不许留欠账
	step_finished.emit(&"tissue")


## 血量变化（规则层算好再传进来；这里不扣血、不判断生死）。
func present_hp(side: int, hp: int) -> void:
	if _board != null:
		_board.set_hp(side, hp)

# ---------------------------------------------------------------- 开炮

## 开炮：凑近看炮口 → **揭晓**（那一条灯亮出真假，停满 reveal_hold）→ 开炮 → 命中 → 落账。
##
## 五拍对齐 2D（REVEAL_T 0.28 / REVEAL_HOLD 3.0 / HIT_T 0.18 / DMG_T 0.45），
## 另外多一条**只在玩家被过期弹打中**时才走的支路：
##   黑屏（闭眼）→ 睁开 + 相机"噩梦醒来"一样抖 → 探身到计分板特写 → **这时才改数字**。
## 换句话说：你掉的那一格，是在你看着那块板子的时候掉的，不是偷偷改的。
##
## 不切 fire 机位：原地转头 + 推近（fov 56 → 32）就算"凑到炮口跟前"。
## 炮口对着你的时候怼得更狠（fire_dolly_hit）—— 你要看清它对着谁。
##
## on_aim：炮口**已经指着目标**的那一拍回调一次（"别动。"就挂在这儿说，
## 不能在开头就喊 —— 那时候镜头还在推近）。
## stay_at_board：演完**不回座位**，就停在计分机上 —— 给「这一枪把弹匣打空了」用：
## 紧接着的装填在同一块板子上接着演，受击 + 装填读成**一个**镜头。
## （装填那边不用传 from_board：`ShotDirector` 会认出「已经站在这台机位上了」，
## 不会为了同一个姿势再挪 0.7 秒。）
func present_fire(actor: int, victim: int, suit: int, hp_after: int,
		on_aim := Callable(), on_reveal := Callable(), stay_at_board := false,
		revivable := true) -> void:
	step_started.emit(&"fire")
	# ★ 专注压低：从「炮塔开始转」到「镜头坐回来」这一段把 BGM 让开。
	#   自己在打 = -5（FOCUS_DB）；猫在打 = -3（FOCUS_DB_FOE）—— 它没有自己的
	#   镜头推进，压到 -5 只会像音乐无故变小。
	#   **和下面揭晓那一拍的 `Music.duck()`（-9，hurt 层）是两层**：
	#   你挨实弹时取更深的 -9；黑幕末尾只收 hurt 层 → 回到 -5 继续压到这一枪演完，
	#   而不是直接回满（单层 duck 做不到这件事，见 music.gd:_layers）。
	#   收尾在函数最后一行附近，和 step_finished 成对。
	Music.duck_layer(&"focus",
		Music.FOCUS_DB if actor == Rules.PLAYER else Music.FOCUS_DB_FOE,
		Music.FOCUS_IN)
	var live := suit == Rules.Suit.EXPIRED
	var aimed_at_me := victim == Rules.PLAYER and actor != Rules.PLAYER
	var lamp := -1
	if _board != null:
		lamp = _board.first_lit()
	# ① 凑近：原地转头 + 推近。**和炮塔转向同时开始**（不 await 就是后台起跑），
	#    不然一枪会凭空多等一秒多 —— 炮塔现在是按角度慢慢转的。
	var move_t := fire_move_t_foe if victim == Rules.AI else fire_move_t
	_face(fire_look_point(victim), fire_fov,
		fire_dolly_hit if aimed_at_me else fire_dolly, move_t)
	if _turret != null:
		await _turret.aim_to(_aim_point_for(victim))      # 时长按角度算（坦克转速）
	else:
		await _tick(aim_t)
	await settle(0.0, 2.5)                                 # 等镜头也到齐
	_cue(on_aim)
	# ② 揭晓：那一条灯亮出真假 → **停满 reveal_hold，不许跳**。
	# ★ 玩家挨实弹：**就在灯亮这一瞬把 BGM 压下去** ——
	#   玩家原话：「是过期弹揭晓的那一刻，无需等待坦克的声音」。
	#   压低从揭晓起（比炮声早 ~1.3s、比黑幕早 ~2s），
	#   拉回点在 _blackout_beat（跟着 receive_player2 的尾巴，用 Sfx.length 算）。
	if live and victim == Rules.PLAYER:
		Music.duck()
	if _board != null and lamp >= 0:
		_board.lamp_on(lamp, suit)
	await _tick(reveal_t)
	print("[3d] 揭晓：%s · 停 %.1fs（不跳）" % ["过期" if live else "新鲜", reveal_hold])
	await _tick(reveal_hold)
	_cue(on_reveal)                    ## 灯亮完、炮还没响的那一拍
	# ③ 开炮：实弹才有火光 + 后坐；空包只有机件松一下（2D 那边也是"空的"）。
	# 声音：**空包也有声，但不是「砰」** —— 是 120ms 的机件「咔哒」（click）。
	# 以前空包完全静音，扣扳机那一下整段没反馈，玩家会以为按键没生效。
	#
	# ★ 过期弹**朝你**打出来这一下：整个屋子的灯猛一亮（快入 0.06s），之后一直亮着 ——
	#   黑幕 2.40s 里观众看不见，睁眼那一拍才往回落（见 _blackout_beat）。
	#   只在这一支：实弹 + 打你。它挨实弹走的是「灯暗一半」，方向正好相反。
	if live and aimed_at_me:
		_hit_flash_up()
	Sfx.play(fire_sound(live), sfx_bang_db if live else sfx_click_db, 1.0)
	# 炮一响，照对面那只的灯也闪一下：实弹狠（×2.2）、空包轻（×1.25）。
	# 和火光 / 后坐同帧起跑，所以读起来是「这一下把屋子震了一下」而不是「灯坏了」。
	_cat_pulse(cat_fire_flash if live else cat_blank_flash,
		cat_fire_flash_in, cat_fire_flash_out)
	if _turret != null:
		if live:
			_flash(true)
			await _tick(flash_on_t)
			_flash(false)
			await _turret.fire(anim)
		else:
			await _turret.fire(anim, blank_kick)
	else:
		await _tick(flash_on_t)
	# ④ 命中：目标处炸开白环 + 震屏（2D 的 HIT_T）。
	if _hud != null:
		# **不是 victim**：victim 是 Rules.Side（0 = 玩家 / 1 = 猫），而 HUD 的锚点
		# 是 Rules.Target（0 = 对面环 / 1 = 自己环）—— 两套枚举都 0/1、含义相反。
		# 直传的后果：打中对面 → 环锚在玩家座位（相机背后被裁掉，屏幕上什么都没有）；
		#             被猫打中 → 环炸在对面椅子上。见 Rules.ring_of。
		_hud.flash_hit(Rules.ring_of(victim))
	if _rig != null:
		_rig.shake_impact()
	if live:
		Sfx.play(&"impact", 0.0, 1.0, sfx_impact_len)   # 命中：只有实弹才算「打到了」
	await _tick(hit_t)
	if _board != null and lamp >= 0:
		_board.lamp_off(lamp)
	# 这一发也从盒子里拿走（静默：盒子盖着，不演）。**灯灭一颗 = 盒子里少一颗** ——
	# 以前只有大红叉动盒子、开炮一发都不拿，于是「打了几枪再开红叉」时
	# 灯排 / 盒子两个数对不上（2026-12 实机反馈）。suit 是这一发公开出来的真假。
	if _ammo != null and _ammo.ok():
		_ammo.consume_round(suit == Rules.Suit.EXPIRED)
	# ⑤ 落账。
	if live and victim == Rules.PLAYER:
		# 挨了实弹 = 黑幕里必须有声音（掉血也放）；只有真死那一下静着（见 wants_blackout_sound）。
		await _player_hit_beat(hp_after, wants_blackout_sound(live, victim, hp_after, revivable))
	elif live and victim == Rules.AI:
		# 它挨实弹：灯暗一半、停得比你多一秒（你的黑屏 2.34s + 1s）——
		# 这一拍自己含「停住」，不再叠 dmg_t / result_hold，别罚站两遍。
		await _foe_hit_beat(hp_after)
	else:
		_ledger(victim, hp_after)
		# 空包打它：不掉血，但它不知道 —— 缩一下再松开。真的挨了一发才倒地（上面那两支路）。
		if victim == Rules.AI and _cat != null and _cat.has_method("flinch"):
			_cat.call("flinch")
		await _tick(dmg_t)
		await _hold(result_hold)
	if _turret != null:
		_turret.rest()          # 按角度慢慢松回零位（不是"啪"地弹回去）
	# 这一拍演完镜头到底在哪儿：只有「你挨了实弹」（黑幕 → 看板）和
	# 「它被打死」（探身看板）这两条支路会停在计分机上，其余都还在炮口。
	var board_end := live and (victim == Rules.PLAYER or hp_after <= 0)
	var stayed := stay_at_board and board_end
	# stay_at_board：这一枪之后紧接着是「换弹」，镜头**就留在计分机上**接着演
	#（灯排清空 → 分堆 → 洗黄 → 落位），座位等装填演完再回。
	# 以前是「先回座位 → 下一拍再探身过来」：同一块板子凑近两遍，中间白跑一趟，
	# 而且两段之间那 0.7 秒画面一动不动（见 争议.md 十七）。
	if not stayed:
		await _sit(fire_move_t)
	# 你挨了实弹、镜头刚坐回座位 —— 它哈一声，当嘲讽。
	# 只在「你真挨了这一发」时哈：空包不哈（没受伤，嘲讽不成立）；
	# 它自己挨打时也不哈（那一刻它正躺在地上）。你打自己 ⇒ 它照样在看笑话。
	# 留在板子上（换弹那一支）也不哈：那一刻它在画面外，哈了也看不见。
	if live and victim == Rules.PLAYER and not stayed \
			and _cat != null and _cat.has_method("hiss"):
		print("[3d] 坐回来了 → 它哈你一声（嘲讽）")
		_cat.call("hiss")
		# 哈气的配套声：receive_foe 2.658s，正好卡在 Hiss 2.63s 上（差 28ms）。
		# 声音挂在**这条支路**而不是 cat_actor.hiss() 里 —— 「开局爬起来重整旗鼓」
		# 那一处也走 hiss()，但那时镜头在计分板上、紧接着是装填的 8 颗 load_pip。
		Sfx.play(&"receive_foe", 0.0, 1.0)
	# 这一枪演完（镜头已经坐回来 / 或者停在计分机上），专注压低收回。
	# 放在 step_finished 之前：下面是「这一拍结束」的信号，声音该跟着这一拍一起走。
	Music.unduck_layer(&"focus", 0.0, Music.FOCUS_OUT)
	step_finished.emit(&"fire")


## 这一发在黑幕里要不要出声。
## **只要是你挨了实弹就出声** —— 黑屏 2.40s 完全静默会被读成「卡住了」，
## 而手上唯一能填住这段的就是 receive_player2 这条（它本来就是「昏迷 / 被电」的音色，
## 5.691s 完整版，见 _blackout_beat）。
## 唯一不放的是**真死**（经典第 3 局 / 无尽）：那一声会被读成「我会被救回来」，
## 紧接着结算屏就是打脸 —— 见 match.can_revive()。
## 开炮该用哪条音效：实弹 = bang（400ms 低沉「砰」），空包 = click（120ms 机件「咔哒」）。
##
## 两条都来自 HASH_TURN2.html 那套 WebAudio 合成音（gen_fx.py 烘成 wav）。比原来的
## fire.ogg 短促得多 —— 那条 2.66s，前 0.5s 是恒定 -9dB 的平坦轰鸣（**没有起音**），
## 所以必须靠 sfx_fire_len 截到 0.20s 才干脆，玩家反馈「炮打完才有声音」。
static func fire_sound(live: bool) -> StringName:
	return &"bang" if live else &"click"


static func wants_blackout_sound(live: bool, victim: int, hp_after: int, revivable: bool) -> bool:
	if not live or victim != Rules.PLAYER:
		return false
	return hp_after > 0 or revivable


## 玩家吃到过期弹的专属四段：黑屏 → 醒来（抖）→ 计分板特写 → **数字在这时才改**。
func _player_hit_beat(hp_after: int, defib := false) -> void:
	print("[3d] 被撞了一下 → 黑幕（hp=%d → defib=%s）" % [hp_after, str(defib)])
	# 你被打中：照对面那只的灯亮到 cat_hit_energy 并**挂着**。
	# 黑幕 2.40s 里什么都看不见，所以这一下不许当场衰减 —— 攒到睁眼那一拍
	# 由 `_blackout_beat` 的 `_cat_flash_release()` 线性落回，和 `_hit_flash_down` 同时。
	_cat_hit_flash(true)
	# 炮响之后：**镜头被撞歪 + 变焦**，停在那儿，黑幕紧跟着压上来。
	if _rig != null:
		_rig.impact()
		await _tick(0.10)
	await _blackout_beat(defib)
	# 计分板特写：探身过去看那两块数字（就是你手摆的 count 机位）。
	if _dir != null:
		await _dir.play(&"count")
	_ledger(Rules.PLAYER, hp_after)
	await _tick(count_hold)


## 对面吃到实弹：**灯闪暗片刻**（不黑屏 —— 你看得见，只是那一下屋子暗了）。
## 时长 = 玩家那一段黑屏的总长 + foe_extra，也就是「它挨的那一下比你多一秒」。
##
## 致命的那一发多一拍：灯亮回来之后**探身去看计分机**，猫那一格当着你的面掉到 0
##（见 _foe_board_beat）—— 和玩家被打死时「黑幕 → 看板掉一格」对称。
func _foe_hit_beat(hp_after: int) -> void:
	# 致命那一发（hp_after <= 0）：数字**先不写** —— 等镜头探到计分机前面才掉。
	# 和玩家挨打同一条规矩：被你看着的那块板子才是数字该动的地方。
	var fatal := hp_after <= 0
	if not fatal:
		_ledger(Rules.AI, hp_after)
	# 它挨了这一发 → 顺着炮口来向被砸飞。**不 await**：和余震、压灯同时发生，才像被同一下打中。
	# 把炮口位置递过去：往哪边飞由「炮弹从哪来」决定，不是写死一侧（坦克在它左前 ⇒ 往右后砸）。
	if _cat != null and _cat.has_method("fall_down"):
		var from := _turret.muzzle_position() if _turret != null else Vector3.INF
		_cat.call("fall_down", -1.0, from)
	# 它挨了这一发：照它的那盏灯（唯一一盏）**先亮到 cat_hit_energy，再线性落回**；
	# 同时按「被击飞」压到 cat_down_dim（0.5 = 暗一倍）—— 人都飞离椅子了，
	# 还按常态朝那张空椅子打光，等于告诉玩家「它还坐着」。
	# 两层走 max() 合成（见 cat_energy_now）：落地那一下正好是「闪亮收尾、只剩压暗」。
	_cat_hit_flash()
	_cat_down()
	# 一快一慢的对比：对面是「先一下脆的 + 慢半拍的低频余震 + 落地那一下慢镜」。
	if _rig != null:
		# 命中那一瞬就抖（和玩家挨打同一套 16Hz 短促）—— 少了这一下，命中读作"这屋子在晃"
		# 而不是"我打中了"。shake_foe() 自己等 foe_shake_delay 才抖，两段不会互相顶掉。
		_rig.shake_impact()
		_rig.shake_foe()               ## 不 await：0.16s 后自己起低频余震
	# 慢镜**挪到砸地那一下**：先让起飞全速演完，再压时间。以前一进来就压，
	# 把最该快的「头仰 + 起飞」拉慢 2.9 倍，猫在 0.24 秒真实时间里只走了 12cm。
	await _tick(foe_slowmo_at)
	if foe_slowmo and anim:
		Engine.time_scale = foe_slowmo_scale
		await get_tree().create_timer(foe_slowmo_t, true, false, true).timeout
		Engine.time_scale = 1.0
	var hold := black_in + black_hold + black_out + foe_extra
	print("[3d] 它挨了一下 → 灯暗到 %.2f 倍，停 %.2fs" % [foe_dim, hold])
	var s0: float = _spot.light_energy if _spot != null else 0.0
	var f0: float = _fill.light_energy if _fill != null else 0.0
	var a0: float = _ambient_env.ambient_light_energy if _ambient_env != null else 0.0
	await _lerp_lights(s0 * foe_dim, f0 * foe_dim, a0 * foe_dim, foe_dim_t)
	# 致命的那一发（hp_after <= 0）：它就躺在椅子上不动了 —— 整场结束也不起来，
	# 直到下一局开场（HouseGame._begin_round → cat.stand_up）才被扶起来。
	# 没死：灯亮回来之前自己爬起来（起身要看得见，所以留出 getup_time 提前起）。
	var up_t := 0.0
	if hp_after > 0 and _cat != null and _cat.has_method("get_up"):
		up_t = clampf(float(_cat.get("getup_time")), 0.1, hold * 0.6)
	await _tick(maxf(hold - up_t, 0.0))
	# 爬起来的同时频闪几下，**收在该有的亮度**上 —— 不是靠参数凑，是算出来的：
	# `_cat_strobe` 按 up_t 夹次数（参数被调大也越不过「坐稳」），并返回真正占掉的时间，
	# 这里用 getup_time 减掉它，剩下的就是「坐着不动」的那一段。
	# 致命那一发（hp ≤ 0）没有 up_t：它就躺着 → 灯也一直压着，
	# 下一局开场（present_round_start 的 cat_restore_now）才归位。
	if up_t > 0.0:
		_cat.call("get_up")
		var flashed: float = await _cat_strobe(up_t)
		await _tick(maxf(up_t - flashed, 0.0))
	await _lerp_lights(s0, f0, a0, foe_dim_t)
	# 它被打死了：**探身到计分机前面**，看着它那一格掉到 0 —— 然后才回座位
	#（present_fire 收尾的 _sit）。玩家要的是「受击 → 计分板（数字跟着更新）→
	# 恢复位置 → 换局 / 道具」这一条连贯的线；以前这一笔是在炮口机位上偷偷写的。
	if fatal:
		await _foe_board_beat(hp_after)


## 对面被打死之后那一拍：探身看板，猫那一格在你眼前掉到 0。
## 只演「看板 + 落账」，回座位交给 present_fire 的收尾（一个镜头到底）。
func _foe_board_beat(hp_after: int) -> void:
	if _dir != null:
		await _dir.play(&"count")
	if _board != null:
		_board.wake()          ## 保险：正常这时早就在台上，已经被调用过就是空操作
	_ledger(Rules.AI, hp_after)
	await _tick(count_hold)


## 灯光从**当前值**补间到 (顶灯, 补光, 环境光) —— 乘倍率之前先记住基准，恢复才回得去。
func _lerp_lights(s1: float, f1: float, a1: float, t: float) -> void:
	var s0: float = _spot.light_energy if _spot != null else 0.0
	var f0: float = _fill.light_energy if _fill != null else 0.0
	var a0: float = _ambient_env.ambient_light_energy if _ambient_env != null else 0.0
	if t <= 0.0 or not anim:
		_set_lights(s1, f1, a1)
		await get_tree().process_frame
		return
	var tw := create_tween()
	tw.tween_method(
		func(w: float) -> void:
			_set_lights(lerpf(s0, s1, w), lerpf(f0, f1, w), lerpf(a0, a1, w)),
		0.0, 1.0, t)
	await tw.finished


func _set_lights(s: float, f: float, a: float) -> void:
	if _spot != null:
		_spot.light_energy = s
	if _fill != null:
		_fill.light_energy = f
	if _ambient_env != null:
		_ambient_env.ambient_light_energy = a


## 过期弹朝你开炮那一瞬：三盏灯**猛地提亮**，然后一直亮着。
##
## 时间轴（为什么看着像"冲击"）：
##   开炮 → 压黑   约 0.36s：屋里被点亮，这一下是给人看的；
##   全黑 2.40s   ：灯亮着但看不见 —— 无害，也**不回落**（不然睁眼就没效果了）；
##   睁眼那一拍   ：`_blackout_beat` 调 _hit_flash_down()，0.55s 缓出落回去。
##
## 用 delta 记而**不是**记绝对值：黑幕那 2.4 秒里万一别的演出动了灯
## （`_foe_hit_beat` 那一套就在隔壁），回落也只是把当初加的那点减掉，
## 不会把灯拉到别人的基准上、更不会把屋子弄成黑的。
func _hit_flash_up() -> void:
	if hit_flash_mul <= 1.0 and hit_flash_fill_mul <= 1.0:
		return
	_kill_hit_flash()
	var s := _spot.light_energy if _spot != null else 0.0
	var f := _fill.light_energy if _fill != null else 0.0
	var a := _ambient_env.ambient_light_energy if _ambient_env != null else 0.0
	_hit_flash_delta = Vector3(
		s * (hit_flash_mul - 1.0),
		f * (hit_flash_fill_mul - 1.0),
		a * (hit_flash_mul - 1.0))
	_hit_flash_armed = true
	var to := Vector3(s, f, a) + _hit_flash_delta
	if not anim or hit_flash_in <= 0.0:
		_set_lights(to.x, to.y, to.z)
		return
	_hit_flash_tw = create_tween()
	_hit_flash_tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hit_flash_tw.tween_method(
		func(w: float) -> void:
			_set_lights(lerpf(s, to.x, w), lerpf(f, to.y, w), lerpf(a, to.z, w)),
		0.0, 1.0, hit_flash_in)


## 黑幕睁眼那一拍：从**当前值**缓缓落回（当前值 − 当初加的）。
## 缓出用 SINE / EASE_IN_OUT —— 起手不突兀、收尾不硬切，正好接上"眼睛缓过来"。
func _hit_flash_down() -> void:
	_hit_flash_armed = false
	if _hit_flash_delta == Vector3.ZERO:
		return
	var s := _spot.light_energy if _spot != null else 0.0
	var f := _fill.light_energy if _fill != null else 0.0
	var a := _ambient_env.ambient_light_energy if _ambient_env != null else 0.0
	var to := Vector3(
		maxf(s - _hit_flash_delta.x, 0.0),
		maxf(f - _hit_flash_delta.y, 0.0),
		maxf(a - _hit_flash_delta.z, 0.0))
	_hit_flash_delta = Vector3.ZERO
	_kill_hit_flash()
	if not anim or hit_flash_out <= 0.0:
		_set_lights(to.x, to.y, to.z)
		return
	_hit_flash_tw = create_tween()
	_hit_flash_tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_hit_flash_tw.tween_method(
		func(w: float) -> void:
			_set_lights(lerpf(s, to.x, w), lerpf(f, to.y, w), lerpf(a, to.z, w)),
		0.0, 1.0, hit_flash_out)


## 收干净（新一局 / 中途被打断时用）：停 tween、清掉欠账。
## 不调 _set_lights —— 灯该是什么值由调用方（_apply_light_blend 等）决定。
func _kill_hit_flash() -> void:
	if _hit_flash_tw != null and _hit_flash_tw.is_valid():
		_hit_flash_tw.kill()
	_hit_flash_tw = null
	_hit_flash_armed = false
	_hit_flash_delta = Vector3.ZERO


# ---------------------------------------------------------------- 猫追光的响应层
#
# 这盏灯（Lights/CatSpot）是唯一一盏只照「对面那只」的灯，所以它也是唯一一个
# 能替那只猫**表态**的东西：炮响 → 闪；挨了 → 亮；被打飞 → 暗；爬起来 → 闪回来。
#
# 三层合成，一个出口：
#     亮度 = max(该有的亮度 × 乘法层, 提亮的绝对值)
#
# 为什么乘 + 取大，而不是像 `_hit_flash_*` 那样用 delta 记账：
#   · 这盏灯的基准随时会被 `_apply_light_blend` 改（入场往夜里走、外部 set_light_blend），
#     用比例存下来就永远是「相对该有的亮度」；
#   · 而「命中亮到 5」是玩家在编辑器里试出来的**绝对值**，只能当上限叠在上面 ——
#     黑幕里基准被改也不该让那一闪变弱。
# 两层互不覆盖：闪灯再狠也不会把屋子压暗，屋子再暗也不会把闪灯吃掉。

## 此刻这盏灯该是多少（给自检和调试直接读）。
func cat_energy_now() -> float:
	return maxf(_cat_base * _cat_mul, _cat_peak)


## 把三层算进灯里。**唯一**写 `_cat_spot.light_energy` 的地方。
func _apply_cat() -> void:
	if _cat_spot != null:
		_cat_spot.light_energy = cat_energy_now()


## 频闪一下：乘到 gain，tin 秒冲到顶、tout 秒落回 1.0。
##
## anim = false（自检 / 截图）时**停在顶上**、由 cat_restore_now() 收干净 ——
## 和 `_hit_flash_up` 同一个约定（不能因为「没动画」就把这一下吞掉，
## 那会让自检和实机看到两个不同的结果）。
func _cat_pulse(gain: float, tin: float, tout: float) -> void:
	if _cat_spot == null or gain <= 1.0:
		return
	_cat_kill_tween()
	if not anim or tin <= 0.0:
		_cat_mul = maxf(gain, 1.0)
		_apply_cat()
		return
	_cat_tw = create_tween()
	_cat_tw.tween_method(_set_cat_mul, 1.0, gain, tin)
	_cat_tw.tween_method(_set_cat_mul, gain, 1.0, tout)


## 被命中：亮到 cat_hit_energy（绝对值），然后**线性**落回。
##
## hold = true（玩家挨打那一路）：亮着**不落**，等 `_blackout_beat` 睁眼那一拍才落 ——
## 黑幕 2.40s 里观众什么都看不见，一进来就衰减等于白闪。
## 对面挨打那一路（hold = false）：当场就衰减，因为你看得见它被打飞。
func _cat_hit_flash(hold := false) -> void:
	if _cat_spot == null or cat_hit_energy <= 0.0:
		return
	_cat_kill_peak()
	_cat_peak = cat_hit_energy
	_cat_armed = hold
	_apply_cat()
	if not hold:
		_cat_flash_release()


## 提亮落回（线性，cat_hit_out 秒）。黑幕睁眼那一拍和 `_hit_flash_down` 同时调。
func _cat_flash_release() -> void:
	_cat_armed = false
	if _cat_peak <= 0.0:
		return
	if not anim or cat_hit_out <= 0.0:
		_cat_peak = 0.0
		_apply_cat()
		return
	_cat_peak_tw = create_tween()
	_cat_peak_tw.tween_method(_set_cat_peak, _cat_peak, 0.0, cat_hit_out) \
		.set_trans(Tween.TRANS_LINEAR)


## 对面被击飞 / 躺在地上：压到基准的 cat_down_dim（0.5 = 暗一倍）。
## 也顺手把「等睁眼」那面旗放下来 —— 它都飞了，提亮没有挂着的理由。
func _cat_down() -> void:
	_cat_armed = false
	_cat_to_mul(cat_down_dim, cat_down_fade)


## 它开始爬起来：频闪 n 下，**收在该有的亮度上**。
##
## 返回**真正占掉的时间**（秒），调用方拿它去减 getup_time
##（`_foe_hit_beat` 里那句 maxf(up_t - flashed, 0)），这样「坐稳前必然亮回来」
## 不是靠参数凑，而是算出来的。anim = false 时返回 0（时间根本没走）。
func _cat_strobe(up_t := -1.0) -> float:
	if _cat_spot == null:
		return 0.0
	var each := maxf(cat_up_strobe_t, 0.0)
	var n := cat_up_strobes
	if not anim or each <= 0.0 or n <= 0:
		_cat_to_mul(1.0, 0.0)
		return 0.0
	if up_t > 0.0:
		# 参数被调大也不许越过「坐稳」：按 up_t 的一半反算最多能闪几下。
		n = clampi(int(up_t * 0.5 / (each * 2.0)), 1, n)
	for _i in n:
		_cat_to_mul(cat_up_strobe_gain, each)
		await _tick(each)
		_cat_to_mul(cat_down_dim, each)
		await _tick(each)
	_cat_to_mul(1.0, each)             ## 最后一跳收在 1.0：闪完正好是常态
	await _tick(each)
	return each * (2.0 * float(n) + 1.0)


## 起身频闪一共占多久（秒，按当前参数）。
## **自检直接断言它 < getup_time 的一半** —— 那就是「坐稳之前必然回到该有亮度」。
func cat_strobe_time() -> float:
	return maxf(cat_up_strobe_t, 0.0) * (2.0 * float(cat_up_strobes) + 1.0)


## 一切归位：停 tween、清掉闪灯 / 提亮 / 压暗的欠账，回到「该有的亮度」。
## 换局（present_round_start）、中途被打断、自检收尾都走它。
## **不碰基准**（`_cat_base` 是 blend 的事）。
func cat_restore_now() -> void:
	_cat_kill_tween()
	_cat_kill_peak()
	_cat_mul = 1.0
	_cat_peak = 0.0
	_cat_armed = false
	_apply_cat()


func _cat_to_mul(target: float, t: float) -> void:
	_cat_kill_tween()
	if _cat_spot == null:
		return
	var dst := clampf(target, 0.0, 8.0)
	if not anim or t <= 0.0:
		_cat_mul = dst
		_apply_cat()
		return
	_cat_tw = create_tween()
	_cat_tw.tween_method(_set_cat_mul, _cat_mul, dst, t)


func _set_cat_mul(v: float) -> void:
	_cat_mul = v
	_apply_cat()


func _set_cat_peak(v: float) -> void:
	_cat_peak = v
	_apply_cat()


func _cat_kill_tween() -> void:
	if _cat_tw != null and _cat_tw.is_valid():
		_cat_tw.kill()
	_cat_tw = null


func _cat_kill_peak() -> void:
	if _cat_peak_tw != null and _cat_peak_tw.is_valid():
		_cat_peak_tw.kill()
	_cat_peak_tw = null


## 落账：写数字 + 让数字"被砸一下"（值由调用方算好，这里不判规则）。
func _ledger(side: int, hp: int) -> void:
	if _board == null:
		return
	print("[血] %s → %d" % ["你" if side == Rules.PLAYER else "猫", hp])   ## 排查「血越打越多」：谁写的、写的几
	_board.set_hp(side, hp)
	_board.pop_hp(side)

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


## 开炮那一拍**镜头**该看哪儿。
##
## 规则：看**被打的那个座位**（打谁看谁）。但有两个座位就是你自己：
##   · 它打你   → 「你的座位」= 你正坐着的地方，方向没有意义（CamRig 会判定太近、
##                直接不转头，于是镜头永远僵在原地 = 玩家说的「对焦位置错」）；
##   · 你打自己 → 同上。
## 这两种情况退一步看**炮口**（枪在哪就看哪）：它打你 = 一根枪管怼在脸上，
## 你打自己 = 低头看自己那台车。炮塔也没有（降级场景）才退回对面座位。
func fire_look_point(victim: int) -> Vector3:
	var pt := _aim_point_for(victim)
	if not _near_seat(pt):
		return pt
	if _turret != null:
		var m := _turret.muzzle_position()
		if not _near_seat(m):
			print("[3d] 对焦：目标座位就在自己身上 → 改成看炮口（%.2f, %.2f, %.2f）" % [m.x, m.y, m.z])
			return m
	return _aim_point_for(1 - victim)


## 这个点是不是「就在自己身上」（水平距离压过 CamRig 的近距阈值 → 转头无意义）。
func _near_seat(p: Vector3) -> bool:
	if _rig == null:
		return false
	var d := Vector2(p.x - _rig.global_position.x, p.z - _rig.global_position.z).length()
	return d < _rig.face_near_ignore

# ---------------------------------------------------------------- 卡位

## 一侧全部卡位的世界变换（牌面朝上）。坐标来自 HouseSlots —— 那是
## tools/dump_slots.gd 从场景里读出来的（用户手摆的方块），这里不自己算。
## 朝向必须和 HouseCards._slot_xf **同一张表**（house_slot_yaw.gd），
## 否则发牌落点和真正摆上去的牌会差一个角度，看着像"牌放歪了"。
## 这里的 yaw_of_far() 已经含「对面那排转 180° 朝猫」（FAR_FACE_DEG）；
## 长件的逐件夹角（YAW_CAP_DEG）只有知道 id 的 HouseCards._card_xf() 能算 ——
## 真落位的牌走的是那边，所以两边不会错开。
func slot_transforms(side: int) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var pts: Array = HouseSlots.NEAR if side == Rules.PLAYER else HouseSlots.FAR
	for i in pts.size():
		var yaw: float = HouseSlots.CARD_YAW_DEG
		yaw += HouseSlotYaw.yaw_of(i) if side == Rules.PLAYER else HouseSlotYaw.yaw_of_far(i)
		out.append(Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), pts[i]))
	return out

## 发牌：只有仓位（真正的发牌 / 点选在 HouseCards 里，那边还管猫的那排怎么飞过去）。
## 返回这次占用的几个仓位。
func present_deal(side: int, count: int) -> Array[Transform3D]:
	var slots := slot_transforms(side)
	var n := clampi(count, 0, slots.size())
	var out: Array[Transform3D] = []
	for i in n:
		out.append(slots[i])
		await _tick(deal_step)
	return out
