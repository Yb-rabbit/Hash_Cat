extends Node3D
## 对面椅子上的哈希猫：默认循环播 Idle，被打扰时播一遍 Hiss 再回 Idle。
##
## 场景 .tscn 不用改 —— 运行时挂上就行（两个场景都用它）：
##   HotpotPreview（F6 预览）：G = 手动哈气，T = idle/hiss 循环切换，U/I = 倒地 / 起身，C = 嚼口香糖
##   HOUSE3D（正式局）：点它的牌 → hiss()；挨实弹 → fall_down()（不死就自己 get_up()）；
##                      你挨实弹坐回座位 → hiss() 当嘲讽；回合收摊 → use_beat()「找道具」；
##                      谁用口香糖 → chew()（头小幅上下摆，和瞄准/探身的层叠加）
##
## 用法：
##   var cat := CAT.new()          # CAT = preload("res://scripts/scene3d/cat_actor.gd")
##   add_child(cat)                # _ready 自己找坐垫 → 落座 → 播 Idle
##   cat.hiss()                    # 播一遍哈气，播完自动回 Idle
##                                 # 正在哈时再调 = 什么都不做（返回 false）——
##                                 # 重播会把片段拽回第 0 帧，见 争议.md 三十
##   cat.play_idle()               # 强行回 Idle
##
## 模型：assets/cat/HashCat_VoxelCat_v1.glb
##   5 个网格 + CAT_ROOT 的「分件刚体」动画（没有骨骼），带两个片段：
##     Idle  3.04 s 循环：呼吸（身体/全身微胀）+ 头微点 + 尾巴左右摆 + 耳朵抖
##     Hiss  2.63 s 一遍：全身膨胀 + 双耳后压（既有的「哈气」）
##   两个片段都把 6 个节点的 T/R/S 全写了（自包含），所以播哪个都不会散架。
##
## 「看向桌上那张道具」是**脚本**做的，不是烘焙片段 —— 因为目标位置只有运行时才知道。
## 分两层，谁也不抢谁的属性：
##   身体层 = 动 _model 自己的 T/R（片段里没有它的轨道），转身 + 前倾 + 前后微移
##   头部层 = 在 CAT_HEAD 上面插一个 HeadPivot：片段写头的**孩子**（耳/身/尾），脚本写枢轴
## 插枢轴的两个必要动作：
##   · 头的位移通道归零（(0, 3.08, 0) 这段位移改由枢轴承担，否则会算两遍）
##   · CAT_HEAD 那 9 条轨道路径里插入 HeadPivot 一层
## 两者都写成**幂等**（Animation 是共享资源，第二只猫进来会再执行一遍）。

const MODEL: PackedScene = preload("res://assets/cat/HashCat_VoxelCat_v1.glb")
const IDLE := "Idle"
const HISS := "Hiss"
const HEAD := "CAT_HEAD"
const HEAD_PIVOT := "HeadPivot"

@export_group("落座")
## 坐垫节点名（房间 glb 里那张「对面」的椅子）。
@export var seat_node := "CHAIR_A_DEALER_SEAT"
## 模型脸朝 -Z，椅子朝 +Z（玩家那侧），默认转 180° 对着玩家。
@export_range(-180.0, 180.0, 1.0) var yaw_offset := 180.0
## 坐高（米）。0 = 用模型自带尺寸（1.163 m）。
## 椅子坐垫面 0.455 m，0.806 = 原尺寸（0.62）再放大 1.3 倍。
## 模型原点在脚底，所以缩放不会改变落脚点（脚永远精确落在坐垫顶面）。
@export_range(0.0, 2.0, 0.01) var target_height := 0.806
## 坐垫顶面再往上抬多少（米），免得屁股陷进椅子。
@export_range(-0.05, 0.2, 0.005) var seat_lift := 0.0
## 坐垫中心再挪多少（米，世界坐标）。放大后要是和桌沿 / 椅背打架，只调这一个值。
@export var seat_offset := Vector3.ZERO

@export_group("看向 / 探身")
## 身体（整只猫）最多转多少度，剩下的交给头。
@export_range(0.0, 60.0, 1.0) var body_yaw := 20.0
## 身体前倾最多多少度（绕着脚底转，所以尾巴会略抬）。
@export_range(0.0, 30.0, 0.5) var body_pitch := 8.0
## 头最多再转多少度（在身体之外叠加）。
@export_range(0.0, 60.0, 1.0) var head_yaw := 22.0
## 头最多低 / 抬多少度。
@export_range(0.0, 45.0, 0.5) var head_pitch := 18.0
## 探身时往前 / 往下挪多少（都是身高的比例，放大后幅度跟着变大）。
@export_range(0.0, 0.3, 0.005) var lean_forward := 0.045
@export_range(0.0, 0.3, 0.005) var lean_down := 0.010
## 扫视时每一跳用多久、对准用多久、回位用多久（秒）。
@export_range(0.05, 2.0, 0.01) var scan_step := 0.34
@export_range(0.05, 2.0, 0.01) var focus_time := 0.42
@export_range(0.0, 2.0, 0.01) var hold_time := 0.26
@export_range(0.05, 2.0, 0.01) var recoil_time := 0.50

@export_group("入场")
## 从桌面下方钻出来：起始点比坐姿低多少米。**0 = 不要入场**，一进来就坐好。
## 为什么 0.95 够用：坐姿头顶 1.289 m、桌面 0.75 m，玩家坐定后视线越过桌沿的切线
## 在猫那一排大约 y = 0.58 —— 掉 0.95 之后头顶只剩 0.34 m，整只躲在桌沿后面。
@export_range(0.0, 2.0, 0.01) var entrance_drop := 0.95
## 起始点朝桌子（玩家那一侧）偏多少米，落定时归零 ——
## 看起来是「从桌子底下钻出来」，而不是原地往上升。
@export_range(0.0, 0.5, 0.01) var entrance_toward := 0.12
## 钻上来用多久、过冲回正用多久（秒）。TRANS_BACK 自带一点过冲 = 跳上椅子的落定感。
@export_range(0.1, 3.0, 0.01) var entrance_rise := 0.55
@export_range(0.0, 2.0, 0.01) var entrance_settle := 0.34
## 冒头时抬头多少度：藏着 −peek（缩着）→ 冒出 +peek/2（探头）→ 落定 0（平视）。
@export_range(0.0, 40.0, 0.5) var entrance_peek := 14.0
## 比「玩家镜头落定」早多少秒坐稳（只影响 house_game 算出来的 delay）。
@export_range(0.0, 1.0, 0.01) var entrance_early := 0.15

@export_group("开场（东墙柜子边 → 桌子底下）")
## 开场时猫站在哪儿（**世界坐标**，脚踩地面 y=0）。
## 默认 = 东墙博古架 BGJ_SHELF（x 2.37~2.71 / z -0.45~1.33）正前方的地砖上，
## 离柜面 0.32 m、离桌子东沿（x=1.02）1 m 出头 —— 门外机位 fov 45.7° 看不到这一角。
@export var entrance_from := Vector3(2.05, 0.0, 0.45)
## 跑动路径的**弯点**（世界坐标，y 不用给）：先绕到桌子东北角外侧，再一头扎进桌底。
## 为什么不能直线过去：桌子 x 到 1.02、桌腿在四角，直线跑会穿过桌面和桌腿。
@export var entrance_via := Vector3(1.32, 0.0, -0.60)
## 点进门后先在柜子边站多久才起跑（秒）。1.1 ≈ 玩家镜头刚推近、看得见屋子的时候。
## 给 0 就是原来那样「点下去立刻跑」—— 你会觉得它抢跑、一进门就没了。
@export_range(0.0, 3.0, 0.01) var entrance_hold := 1.10
## 从柜子边跑进桌子底下用多久（秒）。必须 <= 入场总时长 - entrance_hold，
## 否则会撞上「钻出来」那一段。2.1 ≈ 蹦三步，1.3 是一阵风。
@export_range(0.1, 4.0, 0.01) var entrance_run := 2.10
## 跑动时每一步弹起多高（米）。0 = 贴地滑过去。碎步蹦跳 = 0.08~0.12。
@export_range(0.0, 0.5, 0.01) var entrance_hop := 0.10
## 站在柜子边时额外转多少度（相对坐姿）。-75 = 面朝屋子中间、稍微偏玩家那一侧。
@export_range(-180.0, 180.0, 1.0) var entrance_face := -75.0

@export_group("受击倒地")
## 挨了实弹**倒下去**多少度（绕身体中部转，不是绕脚底）。
## 倒向不在这儿 —— 由炮弹来向算（`_fall_dir`）；这里只管「倒多狠」。
@export_range(0.0, 120.0, 0.5) var fall_roll := 78.0
## 砸中那一瞬头往后仰多少度（正 = 仰头）。
## 和玩家挨打时镜头 `impact_pitch` 后仰 + 两眼一黑是同一件事，只是它这儿看得见。
@export_range(0.0, 60.0, 0.5) var fall_head_deg := 20.0
## 倒地后身体最低点离地砖多高（米）。0.03 ≈ 贴着瓷砖；给 0 会让侧边插进地面。
## ⚠️ 这是**世界米**，不是身高的比例 —— 内部会按模型缩放折算成 `_body_xf` 的局部单位。
@export_range(0.0, 0.6, 0.005) var fall_ground := 0.03
## 被砸飞多远（米，顺炮弹来向）。0.55 只是「滑开」；0.9 才读得出是被打飞 ——
## 落点会离开椅子，砸到椅子外那块地砖上。
@export_range(0.0, 2.0, 0.01) var fall_fly := 0.90
## 飞行途中最高的那一下抬多少米（抛物线）。0 = 贴地滑过去。
@export_range(0.0, 0.8, 0.01) var fall_lift := 0.16
## 水平飞出用多大的「初速」。这是个幂次：1 = 匀速平移（飞起来像滑冰），
## 2.6 ≈ 前 1/3 的时间就走完七成路程、落地前在减速 —— 被踹出去的那种重量感。
## 调大 = 起步更猛、尾巴更拖；调小 = 越飞越平。**垂直方向不受它影响**（落地照样在下砸）。
@export_range(1.0, 6.0, 0.1) var fall_pow := 2.6
## 砸到地砖弹起多高（相对 `fall_lift` 的比例）。原先是写死的 0.14 —— 太小，
## 0.112 秒的弹跳读不出「落地」这一下。0.26 才看得出体重砸下去又弹起来。
@export_range(0.0, 1.0, 0.01) var fall_bounce := 0.26
## 横向权重：把来向里的「左右分量」放大几倍再归一化。
## 1 = 严格顺来向；但那样航线会从椅子靠背上擦过去（靠背 x[-0.20,0.20] z[-1.36,-1.31]，
## 猫半宽 ≈0.19）。2.0 ≈ 只轻擦一点；2.5 才能完全从靠背旁边让开（方向会偏约 30°）。
@export_range(0.0, 4.0, 0.1) var fall_side := 2.0
## 旋转枢轴在身高的百分之多少（0.45 ≈ 肚子）。绕脚底转会把整只猫甩出椅子。
@export_range(0.0, 1.0, 0.01) var fall_pivot := 0.45
## 从挨打到砸到地上用多久（秒）。分四拍：头一仰 / 飞出去 / 弹起 / 压实。
## 0.62 是「一快一慢」里的那个快 —— 0.7 那版飞得匀速，读起来像被推着滑出去的。
@export_range(0.05, 2.0, 0.01) var fall_time := 0.62
## 自己爬起来**一共**用多久（秒）。被人一炮打趴下再缓过来，别给太快 ——
## 0.7 那种「一条 tween 直接弹回去」看着像被打了一拳又没事人一样。
## 落点现在飞出 0.9m 远了，1.75 才配得上「爬回来」这段距离。
@export_range(0.2, 4.0, 0.01) var getup_time := 1.75
## 这 1.5 秒里最后多少秒用来「坐实」：细微下沉 → 抬回，和入场落定（entrance_settle）同一个手法。
## 剩下的就是「撑起来」—— 分两段：先翻回一半（在地上有重量），再坐直（BACK 带一点重心不稳）。
@export_range(0.0, 1.0, 0.01) var getup_settle := 0.34

@export_group("空包害怕")
## 含胸多少度（身体前倾）。**只给一点点** —— 这是绕模型原点（脚底）转的，
## 给到 16° 就是整只猫像杆子往前栽、头顶前移 0.22m 探出椅面，跟 Idle 的直立完全不接。
## 真正读得出"缩"的是下面的 flinch_sink（蹲下去）。9° ≈ 前进 0.13m，被后缩抵消一半后刚好还收在椅面内。
@export_range(0.0, 45.0, 0.5) var flinch_deg := 9.0
## 往下蹲多少（世界米）。**这才是"缩"的主戏**：整只猫矮下去 10cm（约身高的 1/8），
## 玩家在对面座位看过来也一眼读得出它想钻到椅子缝里。
@export_range(0.0, 0.3, 0.005) var flinch_sink := 0.10
## 往后缩多少（世界米）。它是往后躲，不是往前扑。0.07 会让身体探出椅面，0.06 刚好收在椅面内。
@export_range(0.0, 0.3, 0.005) var flinch_back := 0.06
## 侧头多少度（`_head_rot` 的偏航）。**"躲"的主戏**：把脸扭开、不对视，然后就不敢动了。
## 【为什么不左右摆】偏航**往返振荡**在人眼里读作"甩头 / 摇头" = 不屑、挑衅，而且振荡对称、
## 平均回正中，看着像甩完若无其事。单向扭到底再停住，才读作"扭开脸不敢看" ——
## 这是同一个自由度的两种解读，区别只在**有没有回摆**。
## 【算过才定的 34°】头的宽度 0.4m，绕颈转 34° 时头边横移 `0.4·sin34° ≈ 0.22m`
## （800px 宽下约 46px），一眼看得出转开了；同时还剩 2/3 侧脸，不至于"看不见它在怕"。
## 符号决定往哪边扭：负 = 往它左侧。抓帧看着像"探头看桌子"就取反。
@export_range(-60.0, 60.0, 1.0) var flinch_turn := -34.0
## 侧头时埋头多少度（正值 = 埋头，函数里取负写进俯仰）。15° 让视线往下躲 ——
## 再深就开始只剩个头顶（顶面全露 = "低头认错"），读不出"把脸扭到一边"。
@export_range(0.0, 40.0, 0.5) var flinch_dip := 15.0
## 侧头时脖子跟着歪多少（相对 flinch_turn 的比例）。猫侧头时颈子是歪的 ——
## 光偏航只是"投影变窄"（纯色方块头没有五官可参照，34° 在 80px 的头宽上只差 14px），
## 歪颈让头顶面倾斜、耳朵朝一边倒，才一眼读出"头歪过去了"。
@export_range(0.0, 1.0, 0.05) var flinch_tilt := 0.45
## 从缩起来到完全松开用多久（秒）。分段 0.11 缩 / 0.57 冻住不动 / 0.32 松。
@export_range(0.2, 3.0, 0.01) var flinch_time := 1.05

@export_group("嚼口香糖")
## 头上下摆动的幅度（度，正 = 抬头一次）。**加在瞄准角度上**，不覆盖 ——
## 所以它和 use_beat 的探身、recoil 的缩回同时跑也不会打架。
@export_range(0.5, 20.0, 0.5) var chew_amp := 6.0
## 身体跟着头轻微起伏的幅度（相对头的比例）。0 = 只有头动，0.35 = 6° 的头带 2.1° 的身子。
## 同样是**加法层**（加到身体层的俯仰上），不抢 _look_rot / _fall_rot 的所有权。
@export_range(0.0, 1.0, 0.01) var chew_body := 0.35
## 每秒嚼几下。2.2 ≈ 一秒两下半，读着像含着糖；过 3 就开始像打瞌睡点头了。
@export_range(0.2, 8.0, 0.1) var chew_hz := 2.2
## 嚼多久（秒）。尾段线性衰减，自己回到 0，不留半截姿势。
@export_range(0.1, 4.0, 0.01) var chew_time := 1.10
## 摆动的中间位比静止低多少度（负 = 略低头）。0 = 纯点头，-1.5 = 「低头含着糖在嚼」。
@export_range(-10.0, 10.0, 0.5) var chew_bias := -1.5

@export_group("调试")
## 开着就能用键盘手动试：G = 哈气，T = idle/hiss 循环，L = 扫视，K = 用道具，
## U = 倒地，I = 起身，C = 嚼口香糖。
@export var debug_keys := false
## 一进来就播 Idle。
@export var autoplay := true

var anim: AnimationPlayer = null
var _model: Node3D = null
var _hissing := false
var _loop_hiss := false

## 静止姿态（落座 + 缩放之后记下来）。身体层的所有偏移都相对它。
var _rest_xf := Transform3D.IDENTITY
## 落座时的基准偏航（弧度）。瞄准算出来的是「总偏航」，减掉它才是身体该转的增量。
var _base_yaw_r := 0.0
## 头部枢轴（插在 CAT_HEAD 上面）。装失败 = 只剩整体动作。
var _head_pivot: Node3D = null
var _head_ok := false
## 脖子锚点：模型路径 → 头在局部空间的静止高度（= 枢轴该摆在哪儿）。
## **必须跨实例记**。轨道路径被改写成 CAT_ROOT/HeadPivot/CAT_HEAD 之后，这份 Animation
## 是 PackedScene 里的共享资源；同一进程第二次进屋（Esc 回主界面再进 / 预览切正式局）
## 时新节点树里还没有 HeadPivot → seek(0) 解析不到那条路径（Godot 静默跳过）→
## head.position 停在 glb 的静态值 (0,0,0)，枢轴跟着沉到脚底，猫会以「无头」的样子出现。
static var _neck_anchors := {}
## 身体层 / 头部层当前偏转。x = 俯仰、y = 偏航（度）。
var _look_rot := Vector3.ZERO
var _look_ofs := Vector3.ZERO
var _head_rot := Vector3.ZERO
## 正在跑的注视 tween（被打断时 kill）。
var _look_tw: Tween = null

## 入场层：挪的是**这个 Cat 节点自己**，不碰 _rest_xf ——
## 所以和朝向 / 探身 / glb 片段三层互不干扰（那三层写的是 _model 和 HeadPivot）。
var _entering := false
var _enter_tw: Tween = null
## 入场时额外叠在头上的俯仰（度，正 = 抬头）。和 _head_rot 相加后一起写给枢轴。
var _head_peek := 0.0
## 「从柜子边跑进桌底」那条 tween —— 和「钻出来」那条分开存，两条互不打断。
var _run_tw: Tween = null
## 落座那一刻模型脚底的世界位置。把「世界地面点」换算成 Cat 局部坐标要靠它。
var _seat_world := Vector3.ZERO

## 倒地层：和 _look_rot / _look_ofs **相加**后一起写给 _model（谁也不会覆盖谁）。
var _fall_rot := Vector3.ZERO      ## 度
var _fall_ofs := Vector3.ZERO      ## 米（模型局部）
var _fall_tw: Tween = null
var _down := false

## 嚼口香糖层：只有俯仰（度），和 _head_rot / _head_peek **相加**后写给枢轴。
## 单独存一套值和 tween，就是为了让 use_beat / recoil 能同时跑（谁也不覆盖谁）。
var _chew_deg := 0.0
var _chew_dur := 1.0
var _chew_tick := -1
var _chew_tw: Tween = null


func _ready() -> void:
	_spawn()


# ---------------------------------------------------------------- 生成 / 落座

func _spawn() -> void:
	_model = MODEL.instantiate() as Node3D
	if _model == null:
		push_error("[cat] 模型载不进来：%s" % MODEL.resource_path)
		return
	_model.name = "VoxelCat"
	add_child(_model)

	anim = _model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim == null:
		push_error("[cat] glb 里没有 AnimationPlayer")
		return
	# glTF 导进来的片段默认不循环（Godot 只给名字带 -loop 的自动循环），这里自己定。
	var idle_anim := anim.get_animation(IDLE)
	if idle_anim != null:
		idle_anim.loop_mode = Animation.LOOP_LINEAR
	var hiss_anim := anim.get_animation(HISS)
	if hiss_anim != null:
		hiss_anim.loop_mode = Animation.LOOP_NONE
	for n in [IDLE, HISS]:
		if not anim.has_animation(n):
			push_warning("[cat] 片段缺失 %s（实际有：%s）" % [n, ", ".join(anim.get_animation_list())])

	# 片段播完自己收账：`_hissing` 以前**只置不清**（播完了它还是 true），
	# 于是谁也别想拿它查重 —— 而 hiss() 的闸就是 is_hissing()。见 争议.md 三十。
	if not anim.animation_finished.is_connected(_on_anim_finished):
		anim.animation_finished.connect(_on_anim_finished)

	# glb 里各部件的位移/旋转/缩放全写在动画通道里（导出器丢了静态 TRS），
	# 所以必须先套上 Idle 的第 0 帧，量到的才是真猫；否则量到的是散架状态。
	## 第二次进屋时这几条轨道路径早已被改写成 CAT_ROOT/HeadPivot/…，而枢轴此刻还没装，
	## AnimationMixer 会刷一串 "couldn't resolve track" —— 不用管，也**不能**在这儿提前装
	## 枢轴：装两次会插出 CAT_ROOT/HeadPivot/HeadPivot/CAT_HEAD 两层，头直接飞出画面。
	## 下面 _install_head_pivot 末尾的 stop + play 会把缓存重建一遍，子部件随之回位
	## （实测包围盒仍是 1.187，缩放 0.679）。
	if anim.has_animation(IDLE):
		anim.play(IDLE)
		anim.seek(0.0, true)

	# 头部枢轴要在「量尺寸」之前装好：它只改层级不改姿势，
	# 所以下面那行包围盒必须和装之前一模一样 —— 对不上就是装错了。
	_install_head_pivot()

	_fit_size()
	_place_on_seat()
	# 记下静止姿态：身体层的转身 / 前倾 / 探身都是相对它算的。
	_rest_xf = _model.transform
	_base_yaw_r = _model.rotation.y
	_seat_world = _model.global_position          ## 开场「站到地面某点」要把世界坐标换算成局部坐标
	if autoplay:
		play_idle()
	print("[cat] 落座 %s  目标高 %.3f m  基准偏航 %.0f°  片段 %s" % [
		_model.global_position, target_height, yaw_offset, ", ".join(anim.get_animation_list())])


## 按 target_height 等比缩放模型（0 = 不缩放）。模型的脚在自身原点，所以缩放不影响落座。
func _fit_size() -> void:
	if target_height <= 0.0:
		return
	var box := _aabb_of(_model)
	if box.size.y <= 0.0001:
		return
	var k := target_height / box.size.y
	_model.scale = _model.scale * k
	print("[cat] 模型原始包围盒 %s → 高 %.3f m，缩放 x%.3f" % [box.size, box.size.y, k])


## 把模型的脚放到坐垫顶面中点，并转向玩家那侧。
func _place_on_seat() -> void:
	var seat := _find_seat()
	if seat == null:
		push_warning("[cat] 找不到坐垫 %s，先放在原点" % seat_node)
		return
	var box: AABB = seat.global_transform * seat.get_aabb()
	var top := box.position.y + box.size.y
	var mid := box.get_center()
	# 模型原点在脚底 → 缩放(1.3×)不影响落点，脚永远精确落在坐垫顶面。
	# 真要挪位置只动 seat_offset，别去改这里的算法。
	_model.global_position = Vector3(mid.x, top + seat_lift, mid.z) + seat_offset
	_model.rotation.y = deg_to_rad(yaw_offset)
	print("[cat] 坐垫 %s 顶面 y=%.3f 尺寸 %s 中心=%s" % [seat.name, top, box.size, mid])


## 先看当前场景（HOUSE3D / HotpotPreview），再退回父节点 —— 猫挂在哪一层都能找到房间。
func _find_seat() -> MeshInstance3D:
	var roots: Array[Node] = []
	if get_tree() != null and get_tree().current_scene != null:
		roots.append(get_tree().current_scene)
	if get_parent() != null:
		roots.append(get_parent())
	for r in roots:
		var n := r.find_child(seat_node, true, false)
		if n is MeshInstance3D:
			return n as MeshInstance3D
	return null


## root 子树里所有网格的合并包围盒（用 root 自己的局部空间，含各子节点变换）。
func _aabb_of(root: Node3D) -> AABB:
	var inv := root.global_transform.affine_inverse()
	var out := AABB()
	var first := true
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var b: AABB = (inv * mi.global_transform) * mi.get_aabb()
		if first:
			out = b
			first = false
		else:
			out = out.merge(b)
	return out


# ---------------------------------------------------------------- 头部枢轴（能单独转头的前提）

## 在 CAT_HEAD 上面插一层 HeadPivot，把片段里头的位移归零、轨道路径改写。
##
## 为什么非得这么绕（前三种都试过才走到这一步）：
##   · 直接 Tween CAT_HEAD → AnimationPlayer 每帧覆盖，白改
##   · 只把头挂到新父级下 → 片段写的 position 是「相对父级」的 (0, 3.08, 0)，
##                          枢轴一上移到 3.08，这段位移就被算两遍，头直接飞出去
##   · 干脆烘一条新片段   → 目标位置只有运行时才知道（AI 抽到哪张牌），烘不出来
## 所以：枢轴接管位移，头自己的 position 归零 —— 世界位置一个像素都不变。
##
## 全程幂等：Animation 是 PackedScene 里的共享资源，第二只猫会再执行一遍。
func _install_head_pivot() -> void:
	var head := _model.find_child(HEAD, true, false) as Node3D
	if head == null:
		push_warning("[cat] 找不到 %s：只能整体动，头不会单独转" % HEAD)
		return
	var parent := head.get_parent() as Node3D
	if parent == null:
		return
	# 已经装过（头就挂在 HeadPivot 下面）：再来一次会插出
	# CAT_ROOT/HeadPivot/HeadPivot/CAT_HEAD 两层，头直接飞出画面。
	if parent.name == HEAD_PIVOT:
		_head_pivot = parent
		return

	# 1) 枢轴落在头的锚点上（= 脖子的高度），父级 = 头原来的父级
	var key := MODEL.resource_path
	var pivot := parent.get_node_or_null(HEAD_PIVOT) as Node3D
	if pivot == null:
		## 第一次：seek(0) 刚把头的位移写进来，读它；之后一律用记下来的值 ——
		## 第二次进屋时 head.position 已经是 (0,0,0)（轨道解析不到，见 _neck_anchors）。
		if not _neck_anchors.has(key):
			_neck_anchors[key] = head.position
		pivot = Node3D.new()
		pivot.name = HEAD_PIVOT
		pivot.position = _neck_anchors[key]
		parent.add_child(pivot)
	_head_pivot = pivot

	# 2) 头挂到枢轴下：rotation / scale 原样保留（片段还要写它们），位移交给枢轴
	if head.get_parent() != pivot:
		head.reparent(pivot, false)
	head.position = Vector3.ZERO

	# 3) 改写片段：头的位移归零 + 头部那 9 条轨道路径插一层 HeadPivot
	var parent_path := String(_model.get_path_to(parent))            # 形如 "CAT_ROOT"
	var clip_head := parent_path + "/" + HEAD                        # "CAT_ROOT/CAT_HEAD"
	var clip_under := parent_path + "/" + HEAD_PIVOT + "/" + HEAD
	_head_ok = _rewrite_head_tracks(clip_head, clip_under)
	print("[cat] 头部枢轴 %s → %s  锚点%s 轨道%s" % [
		parent_path, clip_under, _neck_anchors.get(key, Vector3.ZERO),
		"就绪" if _head_ok else "校验失败（退回整体动）"])
	## 补一次 seek。被改写成 HeadPivot/... 的那几条轨道（头的旋转/缩放 + 两只耳朵 +
	## 尾巴），在「第二次进屋」时会撞上这个顺序：_spawn 的 seek 那一刻新树里还没有
	## 枢轴 → 解析不到 → 子部件停在 glb 的静态位置，包围盒跟着量矮（实测 1.055 vs
	## 1.187 m）。枢轴现在装好了，重写一遍让它们回位，_fit_size 才量得准。
	if anim.has_animation(IDLE):
		anim.stop()             ## 光 seek 不会重建轨道缓存，得 stop + play 再来一遍
		anim.play(IDLE)
		anim.seek(0.0, true)


func _rewrite_head_tracks(clip_head: String, clip_under: String) -> bool:
	for nm in [IDLE, HISS]:
		var a := anim.get_animation(nm)
		if a == null:
			continue
		for i in a.get_track_count():
			var ty := a.track_get_type(i)
			if ty == Animation.TYPE_ANIMATION:
				continue                    # 片段里套片段（这模型没有），别当节点路径处理
			var p := String(a.track_get_path(i))
			if p != clip_head and not p.begins_with(clip_head + "/"):
				continue
			# 头自己的位移：全部归零（这段位移现在由枢轴承担）
			if p == clip_head and ty == Animation.TYPE_POSITION_3D:
				for k in a.track_get_key_count(i):
					a.track_set_key_value(i, k, Vector3.ZERO)
			# 路径穿过枢轴：头的旋转/缩放 + 两只耳朵的全部通道
			if not p.begins_with(clip_under):
				a.track_set_path(i, NodePath(clip_under + p.substr(clip_head.length())))
	# 校验：每条路径都得还能解析到真实节点。解析不到 = 头部动画静默失效，宁可报错。
	var bad := 0
	for nm in [IDLE, HISS]:
		var a := anim.get_animation(nm)
		if a == null:
			continue
		for i in a.get_track_count():
			if a.track_get_type(i) == Animation.TYPE_ANIMATION:
				continue
			if _model.get_node_or_null(a.track_get_path(i)) == null:
				bad += 1
				push_error("[cat] 轨道解析不到节点：%s / %s" % [nm, a.track_get_path(i)])
	return bad == 0


# ---------------------------------------------------------------- 看向 / 探身（脚本层）

## 每帧把「身体层 + 头部层」的偏移叠到静止姿态上。
## 全零时直接返回 —— 平时（只有 Idle）一帧的开销就是几次比较。
func _process(_delta: float) -> void:
	if _model == null:
		return
	var fallen := _fall_rot != Vector3.ZERO or _fall_ofs != Vector3.ZERO
	if _look_rot == Vector3.ZERO and _look_ofs == Vector3.ZERO and _head_rot == Vector3.ZERO \
			and is_zero_approx(_head_peek) and is_zero_approx(_chew_deg) and not fallen:
		return
	# 身体层：相对静止姿态再加一层「先俯仰、后偏航」（YXZ）；位移在模型局部（-Z = 往前）。
	# 倒地层是**加**上来的（不是覆盖）：躺在地上时就算还在瞄准也互不打架。
	# 嚼口香糖也让身子跟着点一下（chew_body 是相对头的比例）—— 同样是加法，不是另一条 tween。
	var chew_bob := Vector3(_chew_deg * chew_body, 0.0, 0.0)
	_model.transform = _rest_xf * _body_xf(
		_look_rot + _fall_rot + chew_bob, _look_ofs + _fall_ofs, fallen)
	if _head_pivot != null and _head_ok:
		# 入场时的「探头」也走这一层：和瞄准的头部角度直接相加，谁也不覆盖谁。
		# 嚼口香糖是第三层，同样只做加法 —— 三个来源同时跑，头也不会跳。
		_head_pivot.rotation = _rad3(_head_rot + Vector3(_head_peek + _chew_deg, 0.0, 0.0))


## 身体层的变换。倒地时旋转轴心要抬到肚子高度 —— 绕脚底转 78° 等于把整只猫
## 连脚带身子甩出椅子；绕肚子转才是「侧身栽下去」。
func _body_xf(deg: Vector3, ofs: Vector3, fallen: bool) -> Transform3D:
	var rot := _euler_basis(deg)
	if not fallen:
		return Transform3D(rot, ofs)
	var p := Vector3(0.0, _height() * fall_pivot, 0.0)
	return Transform3D(rot, p - rot * p + ofs)      ## T(p) · R · T(-p) 再叠位移


## 世界米 → 模型局部单位。`_body_xf` 的位移和枢轴都活在模型局部空间，
## 出来还要再过一次 _rest_xf（含等比缩放），所以想挪 1 米得先除回去。
func _local_m(metres: float) -> float:
	if _model == null:
		return metres
	var k := _model.scale.x
	return metres / k if absf(k) > 0.0001 else metres


## deg_to_rad 只吃 float，Vector3 得自己逐分量转。
static func _rad3(deg: Vector3) -> Vector3:
	return Vector3(deg_to_rad(deg.x), deg_to_rad(deg.y), deg_to_rad(deg.z))


static func _euler_basis(deg: Vector3) -> Basis:
	return Basis.from_euler(_rad3(deg))


## 把「看向世界里某点」拆成身体 + 头两层，返回 {body_rot, ofs, head_rot}（度 / 米）。
##
## 模型脸朝 -Z（实测：尾巴 CAT_TAIL 在局部 z=+1.15）。算出来的是**总偏航**，
## 减掉落座基准才是身体该转的增量；身体有上限，剩下的才轮到头 ——
## 远处的牌不会把整只猫拧成麻花，小幅的则两头一起动，读着自然。
func _aim(point: Vector3, lean: bool) -> Dictionary:
	var eye := _model.global_position + Vector3.UP * _eye_height()
	var to := point - eye
	var par := _model.get_parent() as Node3D
	if par != null:
		to = par.global_transform.basis.inverse() * to     # 转到父级坐标系（通常就是世界）
	var horiz := maxf(Vector2(to.x, to.z).length(), 0.001)
	var yaw_want := wrapf(atan2(-to.x, -to.z) - _base_yaw_r, -PI, PI)
	var pitch_want := atan2(to.y, horiz)                    # 抬头为正

	var by := clampf(yaw_want, -deg_to_rad(body_yaw), deg_to_rad(body_yaw))
	var bp := clampf(pitch_want, -deg_to_rad(body_pitch), deg_to_rad(body_pitch))
	var hy := clampf(yaw_want - by, -deg_to_rad(head_yaw), deg_to_rad(head_yaw))
	var hp := clampf(pitch_want - bp, -deg_to_rad(head_pitch), deg_to_rad(head_pitch))

	var ofs := Vector3.ZERO
	if lean:
		var h := _height()
		ofs = Vector3(0.0, -lean_down * h, -lean_forward * h)
	return {
		"body_rot": Vector3(rad_to_deg(bp), rad_to_deg(by), 0.0),
		"ofs": ofs,
		"head_rot": Vector3(rad_to_deg(hp), rad_to_deg(hy), 0.0),
	}


## 猫现在多高（米）。target_height = 0 时用模型自带高度。
func _height() -> float:
	if target_height > 0.0:
		return target_height
	var box := _aabb_of(_model)
	return box.size.y if box.size.y > 0.0001 else 1.163


## 眼睛大约在多高（模型局部）：头在 3.08 / 4.15 的局部高度 ≈ 身高的 78%。
func _eye_height() -> float:
	return _height() * 0.78


## 看向世界坐标 point（t 秒内，默认 focus_time）。lean = 同时探身。
func look_at_point(point: Vector3, lean := true, t := -1.0) -> Tween:
	var m := _aim(point, lean)
	print("[cat] 对准 %s → 身体 %s° / 头 %s°  探身 %s" % [point, m["body_rot"], m["head_rot"], m["ofs"]])
	var dur := t if t >= 0.0 else focus_time
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "_look_rot", m["body_rot"], dur)
	tw.parallel().tween_property(self, "_look_ofs", m["ofs"], dur)
	tw.parallel().tween_property(self, "_head_rot", m["head_rot"], dur)
	_look_tw = tw
	return tw


## 一蹦一蹦地扫过一组点（"寻找"那一拍，不探身）。
## 最后一个点要不要探身由 final_lean 决定（一般配合 look_at_point 用）。
func look_around(points: Array, final_lean := false) -> Tween:
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	var first := true
	for i in points.size():
		var p: Vector3 = points[i]
		var last := i == points.size() - 1
		var m := _aim(p, final_lean and last)
		if not first:
			tw.tween_interval(scan_step * 0.18)     # 每一跳之间停一小下，看得出"在看"
		tw.tween_property(self, "_look_rot", m["body_rot"], scan_step)
		tw.parallel().tween_property(self, "_head_rot", m["head_rot"], scan_step)
		if final_lean and last:
			tw.parallel().tween_property(self, "_look_ofs", m["ofs"], scan_step)
		first = false
	_look_tw = tw
	return tw


## 完整的一拍：扫 → 定 + 探身 → 停住。**返回的 Tween 跑完 = 「确定用这张」的那一刻**。
##
## 为什么返回 Tween 而不是写成协程：上层是 `_cat.call("use_beat", ...)` 动态调用的，
## await 一个「由 call() 返回的协程」依赖运行时调度；await 一个 Tween 的 finished 信号
## 则是普通信号，任何调用方式都成立。
func use_beat(points: Array, target: Vector3) -> Tween:
	_kill_tween()
	var hit := _aim(target, true)
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	var first := true
	for i in points.size():
		var p: Vector3 = points[i]
		var m := _aim(p, false)
		if not first:
			tw.tween_interval(scan_step * 0.18)     # 每跳之间停一小下，看得出"在看"
		tw.tween_property(self, "_look_rot", m["body_rot"], scan_step)
		tw.parallel().tween_property(self, "_head_rot", m["head_rot"], scan_step)
		first = false
	# 最后一段：对准目标 + 探身
	print("[cat] 对准 %s → 身体 %s° / 头 %s°  探身 %s" % [target, hit["body_rot"], hit["head_rot"], hit["ofs"]])
	tw.tween_property(self, "_look_rot", hit["body_rot"], focus_time)
	tw.parallel().tween_property(self, "_look_ofs", hit["ofs"], focus_time)
	tw.parallel().tween_property(self, "_head_rot", hit["head_rot"], focus_time)
	if hold_time > 0.0:
		tw.tween_interval(hold_time)
	_look_tw = tw
	return tw


## 缩回静止姿态（用完道具）。
func recoil() -> Tween:
	_kill_tween()
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "_look_rot", Vector3.ZERO, recoil_time)
	tw.parallel().tween_property(self, "_look_ofs", Vector3.ZERO, recoil_time)
	tw.parallel().tween_property(self, "_head_rot", Vector3.ZERO, recoil_time)
	tw.tween_callback(_settle_rest)
	_look_tw = tw
	return tw


## 立刻回静止（哈气 / 重开 / 任何要打断的时候）：不留半截姿势。
## 倒地状态也一起清掉 —— 静躺着的猫被「复位」时必须站起来，不能留个半倒的斜姿。
func reset_look() -> void:
	_kill_tween()
	_kill_fall()
	_chew_kill()          ## 嘴里也停下：哈气 / 倒地 / 下一局复位时不能还在嚼
	_look_rot = Vector3.ZERO
	_look_ofs = Vector3.ZERO
	_head_rot = Vector3.ZERO
	_fall_rot = Vector3.ZERO
	_fall_ofs = Vector3.ZERO
	_down = false
	_settle_rest()


func _settle_rest() -> void:
	if _model != null:
		_model.transform = _rest_xf
	if _head_pivot != null and _head_ok:
		# 嚼口香糖是叠加层：这里也得把它带上，否则 recoil 收尾那一下会把头摆回零。
		_head_pivot.rotation = _rad3(Vector3(_head_peek + _chew_deg, 0.0, 0.0))


func _kill_tween() -> void:
	if _look_tw != null and _look_tw.is_valid():
		_look_tw.kill()
	_look_tw = null


# ---------------------------------------------------------------- 嚼口香糖（叠加层）

## 小小地上下点几下头：像含着口香糖在嚼。
##
## **为什么不直接 tween _head_rot**：那三个属性归 use_beat / recoil 所有 ——
## AI 用口香糖时它刚「找 → 定 → 探」完，recoil 的 tween 正在把姿势缩回去；
## 要是嚼也去写 _head_rot，两条 tween 会互相抢，谁都被拉回零点、姿势卡在半路。
## 所以单开一层 _chew_deg 只做加法：探身照常缩回，点头照样叠在上面。
##
## t > 0 时用 t 当总时长（演出层拿它和震屏 gum_shake_t 对齐），否则用 chew_time。
func chew(t := -1.0) -> Tween:
	if _model == null:
		return null
	_chew_kill()
	_chew_dur = t if t > 0.0 else chew_time
	_chew_tick = -1
	var tw := create_tween()
	tw.tween_method(_chew_step, 0.0, 1.0, _chew_dur)
	tw.tween_callback(_chew_stop)
	_chew_tw = tw
	print("[cat] 嚼口香糖（点头 %.1f° × %.1fHz × %.2fs）" % [chew_amp, chew_hz, _chew_dur])
	return tw


## u = 0..1 的进度 → 这一刻该叠多少度。sin 给上下摆，(1 - u) 让尾段自己收住。
func _chew_step(u: float) -> void:
	var sec := u * _chew_dur
	_chew_deg = (chew_bias + sin(sec * TAU * chew_hz) * chew_amp) * (1.0 - u)
	# 均匀打 8 行（不是按周期）：能看到「-1.5 → +2.0 → -1.5 → +1.0 …」的上下起伏，
	# 才叫「上下摆」而不是「抖一下」。（按周期打点会撞上 sin 过零点，全是接近 0 的值。）
	var tick := int(u * 8.0)
	if tick != _chew_tick:
		_chew_tick = tick
		print("[cat] 嚼 %+.1f°" % _chew_deg)


func _chew_stop() -> void:
	_chew_deg = 0.0
	_chew_tw = null


## 立刻住口（被打断 / 复位）。tween 杀掉，角度精确归零 —— 不留半截低头。
func _chew_kill() -> void:
	if _chew_tw != null and _chew_tw.is_valid():
		_chew_tw.kill()
	_chew_tw = null
	_chew_deg = 0.0


# ---------------------------------------------------------------- 受击倒地

## 被实弹打中：头往后一仰 → **顺着炮弹来向被砸飞**（抛物线）→ 砸到地砖上 → **保持**。
##
## 起不起来由调用方决定：非致命一发等灯亮回来前调 get_up()；致命一发就让它一直躺着
## （下一局开场的 stand_up() 才会把它扶起来）。
##
## from = 炮弹来处（世界坐标，正式局给炮口位置）。不给（Vector3.INF）就按「往它右手边
## 栽」兜底 —— 预览 / --cat=hit 没有坦克可问时走这条，观感 = 旧版侧倒。
##
## 为什么方向要按来向算：坦克在猫**左前方**，炮弹把它往**右后方**推。以前写死「绕 Z 轴
## 正转 78°」（永远往 -X 侧倒），看着像被侧面来的东西蹭了一下，跟炮口位置对不上。
func fall_down(t := -1.0, from := Vector3.INF) -> Tween:
	if _model == null or _down:
		return null
	reset_look()                    ## 先把探身 / 瞄准 / 旧倒地收干净，再倒（不然两种旋转叠成怪姿势）
	_down = true
	var dur := t if t >= 0.0 else fall_time
	# 世界位移 → 模型局部：`_rest_xf.basis` 含等比缩放，逆过去顺带把「米」折算成局部单位
	# （和 _local_m() 等价，但一次就能换算整条向量）。
	var b := _rest_xf.basis
	var dir_p := _fall_dir(from)                                  ## 父空间·水平·单位向量
	var dl := (b.orthonormalized().inverse() * dir_p)             ## 同一个方向，模型局部
	dl.y = 0.0
	dl = dl.normalized()
	# 倒向 → 欧拉角：`_body_xf` 用的是 Basis.from_euler（YXZ，y=0 时等价 Rx·Rz），
	# 按下面的解算出来头顶 +Y 正好落在 dl 上 —— 倒到哪个方向都不会歪。
	var th := deg_to_rad(clampf(fall_roll, 0.0, 89.0))
	var rot_end := Vector3(
		rad_to_deg(atan(tan(th) * dl.z)),
		0.0,
		rad_to_deg(-asin(clampf(sin(th) * dl.x, -1.0, 1.0))))
	var fly_l := b.inverse() * (dir_p * fall_fly)                 ## 水平飞出量（局部）
	var drop_y := (b.inverse() * Vector3(0.0, _seat_world.y - fall_ground, 0.0)).y
	var lift_y := (b.inverse() * Vector3(0.0, fall_lift, 0.0)).y
	var tw := create_tween()
	# ① 砸中脑袋（前 9%）：头猛地往后一仰 —— 玩家挨打时镜头后仰 + 两眼一黑的那个看得见版。
	# 0.056s 转 20° ≈ 357°/s。之前给 0.084s（238°/s）读起来是"慢慢抬头"。
	tw.tween_property(self, "_head_rot", Vector3(fall_head_deg, 0.0, 0.0), dur * 0.09) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(self, "_fall_rot", rot_end * 0.14, dur * 0.09) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	# ② 被砸飞（52%）：顺来向甩出去 + 抛物线（先抬 lift 再落 drop），同时翻倒。
	# 水平速度曲线由 _fly_step 里的 fall_pow 管 —— 这条 tween 本身别加缓动，
	# 否则两重缓动叠起来会把起步的猛劲又抹平。
	tw.tween_method(_fly_step.bind(fly_l, drop_y, lift_y), 0.0, 1.0, dur * 0.52)
	tw.parallel().tween_property(self, "_fall_rot", rot_end, dur * 0.52) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(self, "_head_rot", Vector3.ZERO, dur * 0.52)
	# ③ 砸到地砖（后 39%）：弹起来一点 → 再压实 —— 体重砸下去的那一下。
	# 弹起量原先写死 lift*0.14 且只有 0.056s，什么都看不出来；0.099s 抬到 lift*0.26，
	# 再 0.143s 用 BOUNCE 压实（自带几下余振），落地才有了"砸"的重量。
	tw.tween_property(self, "_fall_ofs:y", -drop_y + lift_y * fall_bounce, dur * 0.16) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "_fall_ofs:y", -drop_y, dur * 0.23) \
		.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	_fall_tw = tw
	print("[cat] 被砸飞（来向 %s → 倒 %.0f° / 飞 %.2fm / 弹起 %.2fm / 身体离地 %.2fm）" % [
		Vector2(snappedf(dir_p.x, 0.01), snappedf(dir_p.z, 0.01)),
		fall_roll, fall_fly, fall_lift, fall_ground])
	return tw


## u = 0..1 的飞行进度 → 这一帧身体该在哪。
##
## **水平**走 `1-(1-u)^fall_pow` 的形状：u=1/3 时已经飞了七成路程，落地前在减速 ——
## 这才是「被踹出去」；之前直接拿 u 乘是**匀速平移**（恒定 2.1 m/s），读起来像滑冰。
## **垂直**仍按 u 线性叠 `sin(u·π)`：落地那一瞬曲线导数是 -π，还在**往下砸**，
## 这一下是砸地感的来源，后面的 TRANS_BOUNCE 只是把「弹一下再压实」补上。
func _fly_step(u: float, fly_l: Vector3, drop_y: float, lift_y: float) -> void:
	var h := 1.0 - pow(1.0 - u, fall_pow)
	_fall_ofs = fly_l * h + Vector3(0.0, -drop_y * u + lift_y * sin(u * PI), 0.0)


## 炮弹来处 → 「它该往哪边砸」（父空间的水平单位向量）。
##
## 坦克在猫左前（世界 +X, +Z）⇒ 结果约 (-0.78, 0, -0.62)：往它右后方砸。
## 横向分量按 `fall_side` 放大 —— 纯顺来向的话航线会从椅子靠背上擦过去
## （靠背 x[-0.20,0.20] z[-1.36,-1.31]，猫半宽 ≈0.19）。
## from 非法时兜底 (-1, 0, 0) = 旧版「往 -X 侧倒」，预览没坦克可问时观感不变。
func _fall_dir(from: Vector3) -> Vector3:
	var d := Vector3(-1.0, 0.0, 0.0)
	if from.is_finite():
		var v := Vector3((_seat_world.x - from.x) * fall_side, 0.0, _seat_world.z - from.z)
		if v.length_squared() > 1e-4:
			d = v.normalized()
	var par := get_parent() as Node3D
	if par != null:
		d = par.global_transform.basis.orthonormalized().inverse() * d
	return d.normalized()


## 自己爬起来（非致命的一发，灯亮回来之前调）。
##
## 节奏照抄入场那段「钻出来 → 坐实」：被打趴下的猫不会一骨碌就蹦起来。
##   ① 翻回一半 —— 先在地上把身子撑起来，最吃力、也最有重量的一下
##   ② 坐直     —— BACK/EASE_OUT：一下坐回去会冲过一点再回正（重心不稳）
##   ③ 坐实     —— 细微下沉 2 cm 再抬回，和入场落定同一个手法
func get_up(t := -1.0) -> Tween:
	if _model == null or not _down:
		return null
	_kill_fall()
	_down = false
	var total := t if t >= 0.0 else getup_time
	var settle := clampf(getup_settle, 0.0, total * 0.5)   ## 坐实别超过一半，不然就没时间撑起来了
	var rise := maxf(total - settle, 0.05)
	## 目标按**当前值**算一半：就算它刚倒到一半就被扶起来，也是「先还回一半、再坐直」。
	var rot_half := _fall_rot * 0.45
	var ofs_half := _fall_ofs * 0.5
	var tw := create_tween()
	# ① 翻回一半：SINE/EASE_OUT = 使劲、然后慢慢停住（不是匀速平移）
	tw.tween_property(self, "_fall_rot", rot_half, rise * 0.45) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(self, "_fall_ofs", ofs_half, rise * 0.45) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	# ② 坐直：BACK 自带一点过冲 —— 撑起来时重心晃一下，正好
	tw.tween_property(self, "_fall_rot", Vector3.ZERO, rise * 0.55) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(self, "_fall_ofs", Vector3.ZERO, rise * 0.55) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	# ③ 坐实：细微下沉再抬起来（体重压下去的那一下）
	if settle > 0.0:
		var half := settle * 0.5
		tw.tween_property(self, "_fall_ofs:y", -_local_m(0.02), half) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.tween_property(self, "_fall_ofs:y", 0.0, half) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(_settle_rest)
	_fall_tw = tw
	print("[cat] 爬起来（撑 %.2fs + 坐实 %.2fs）" % [rise, settle])
	return tw


## 它现在是不是躺着（house_game 用它决定「回合收摊时还挑不挑牌」）。
func is_down() -> bool:
	return _down


## 保证「站着、坐好、没有残留姿势」。每一局开场前调一次：
## 上一局它可能是躺着结束的（最终场输掉那一局尤其），别把躺姿带进新的一局。
##
## hiss_after：爬起来之后**哈一口气**（重整旗鼓）—— 猫的「复活」就是这个，纯视觉，
## 没有任何音效。**必须等 get_up() 的 tween 演完**再 hiss()：Hiss 是从站姿开始的，
## 半蹲着播会把猫瞬间拉直（视觉跳变）。
func stand_up(hiss_after := false) -> void:
	if _down:
		var tw := get_up()
		if tw != null and hiss_after:
			await tw.finished
			hiss()
		return
	reset_look()          # 本来站着：只清姿势（第一局进屋别乱哈）


func _kill_fall() -> void:
	if _fall_tw != null and _fall_tw.is_valid():
		_fall_tw.kill()
	_fall_tw = null


# ---------------------------------------------------------------- 空包害怕

## 空包打空：**没伤到它**，但它不知道 —— 猛一缩 + 把脸扭开，然后冻住不敢动，最后慢慢松开。
##
## 为什么不复用 fall_down：空包在规则里不算命中（`present_fire` 的 else 分支），
## 它要是照着掉血/倒地就假了。这里只是一层表情，走 _look_rot / _look_ofs / _head_rot ——
## 和 recoil() 同一层，所以开头 _kill_tween()：和「用完道具缩回去」不会互相抢。
##
## 【早期版本为什么废掉】「缩 + 左右摆头 ×3 + 抬头偷瞄」抓帧出来**不像害怕，像挑衅**：
##   · 偏航来回摆 → 人眼读作"甩头 / 摇头"（不屑），而且振荡对称、平均回正中，
##                  看着像"甩了两下头，若无其事"
##   · 收尾抬头 +8° → **正面**看着你，对视就是挑衅；猫害怕只会把脸转开
## 现在只剩一个方向：扭开脸 → 冻住 → 松开。害怕的猫是被冻住的，不是摇头的。
func flinch() -> Tween:
	if _model == null or _down:
		return null
	_kill_tween()
	var total := maxf(flinch_time, 0.2)
	var duck_t := total * 0.11                      ## 猛缩 + 侧头
	var freeze := total * 0.57                      ## 冻住不动
	var relax := total * 0.32                       ## 慢慢松开
	# 缩 = **蹲下去**：往下压为主（flinch_sink），含胸只给 9°。
	# 【为什么不靠角度做大】`_body_xf` 在 fallen = false 时**不给枢轴补偿**，也就是绕模型
	# 原点（脚底）转 —— 给 16° 就是整只猫像杆子往前栽：头顶前移 0.22m、头探到餐桌边缘
	# 上方、身体右角探出椅面（抓帧 `f0.62` 就是这个），跟 Idle 的直立姿态完全不接。
	var body := Vector3(-flinch_deg, 0.0, 0.0)
	var down := Vector3(0.0, -_local_m(flinch_sink), _local_m(flinch_back))
	# 侧头 = 偏航（扭开脸）+ 埋头（视线往下躲）+ 歪颈（猫侧头的标志性姿态）。
	var hide := Vector3(-flinch_dip, flinch_turn, flinch_turn * flinch_tilt)
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "_look_rot", body, duck_t)
	tw.parallel().tween_property(self, "_look_ofs", down, duck_t)
	tw.parallel().tween_property(self, "_head_rot", hide, duck_t)
	# 冻住：这两层**一个像素都不动**。底下 Idle 动画照常在跑（耳朵 / 尾巴 / 呼吸 ——
	# 头的旋转和耳朵轨道都被挪到 HeadPivot 下面，不受 _head_rot 影响），
	# 所以不是整只猫定死，是"扭开脸缩着、不敢动" —— 猫被吓到就是这个样子。
	tw.tween_interval(freeze)
	# 松开：头和身体一起回正，精确归到 _rest_xf（不留半截姿势）。
	tw.tween_property(self, "_look_rot", Vector3.ZERO, relax) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.parallel().tween_property(self, "_look_ofs", Vector3.ZERO, relax)
	tw.parallel().tween_property(self, "_head_rot", Vector3.ZERO, relax)
	tw.tween_callback(_settle_rest)
	_look_tw = tw
	print("[cat] 空包打空 → 侧头躲起来（缩 %.2fm / 侧头 %.0f° / 埋头 %.0f°）" % [
		flinch_sink, flinch_turn, flinch_dip])
	return tw


# ---------------------------------------------------------------- 入场（从桌子下方钻出来）

## 开场：站到东墙柜子旁边（脚踩地面），等玩家点「进门」。
## **必须在第一帧画出来之前调用**（house_game 在 _ready 里连着调），否则会看见它先在椅子上闪一下。
## 没调用过 = 不演这一套，猫一进来就坐好（预览在没给 --cat=enter 时就是这样）。
func prepare_entrance() -> void:
	if entrance_drop <= 0.0:
		return
	_kill_entrance()
	position = _ground_point(entrance_from)
	_look_rot = Vector3(0.0, entrance_face, 0.0)     ## 面朝屋子中间（走身体层，不碰朝向基线）
	_head_peek = 0.0
	_entering = true
	print("[cat] 开场站到柜子边 局部%s / 世界%s，等玩家进门" % [position, entrance_from])


## 世界坐标里的「地面点」→ Cat 节点的局部坐标。
## 等价于 (x, 0, z) 减去坐姿时脚底的世界位置（父节点 HOUSE3D 在原点，所以只差这一截）。
func _ground_point(p: Vector3) -> Vector3:
	var d := Vector3(p.x, 0.0, p.z) - _seat_world
	var par := get_parent() as Node3D
	if par != null:
		d = par.global_transform.basis.inverse() * d
	return d


## 按两段路径（柜子边 → 桌角外侧 → 桌底）算路径上某一点的位置。
## u = 0..1：前 55% 在地面上蹦着跑，后 45% 一边前移一边沉到桌底 ——
## 下沉那一段已经在桌面底下了，玩家座位那侧看不见，所以「钻地」不会露馅。
func _run_point(p0: Vector3, p1: Vector3, p2: Vector3, u: float) -> Vector3:
	var seg := 0.55
	if u <= seg:
		var w := u / seg
		var a := p0.lerp(p1, w)
		a.y += absf(sin(w * PI * 2.0)) * entrance_hop      ## 两下碎步（落点 = 地面，不浮空）
		return a
	var w := (u - seg) / (1.0 - seg)
	return p1.lerp(p2, w)


## 玩家点进门那一刻起跑：从柜子边蹿到桌子底下。**不 await** ——
## 它和「钻出来」是两条独立的 tween（各存各的，互不打断）。
## 起跑前先站 entrance_hold 秒：0 是原来那样「点下去就跑」，1.1 是等玩家镜头推近、
## 看得见屋子了才窜出去 —— 「进门之后它才开始钻」靠的就是这一下。
func _run_under() -> void:
	_run_kill()
	var p0 := position                                        ## 现在就在柜子边
	var p1 := _ground_point(entrance_via)                     ## 桌角外侧（脚踩地面）
	var p2 := Vector3(0.0, -entrance_drop, entrance_toward)    ## 原来那个「桌下」藏点
	var tw := create_tween()
	if entrance_hold > 0.0:
		tw.tween_interval(entrance_hold)                      ## ① 站着：让玩家先看见它
	tw.tween_method(func(u: float) -> void: position = _run_point(p0, p1, p2, u),
		0.0, 1.0, entrance_run)
	## 跑的时候把脖子缩起来、身子转回正前方 —— 一头扎进桌底时正好是「蜷在下面」的姿势
	## （parallel 跟在上面那一 step 上，所以自动也是站完之后才开始缩）
	if _head_pivot != null and _head_ok and entrance_peek > 0.0:
		tw.parallel().tween_property(self, "_head_peek", -entrance_peek, entrance_run * 0.7) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(self, "_look_rot:y", 0.0, entrance_run * 0.45) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_run_tw = tw
	print("[cat] 从柜子边跑进桌子底下（站 %.2fs + 跑 %.2fs）" % [entrance_hold, entrance_run])


func _run_kill() -> void:
	if _run_tw != null and _run_tw.is_valid():
		_run_tw.kill()
	_run_tw = null


## 钻出来 → 坐稳。返回 Tween（和 use_beat 同一个套路：不管上层是直接调还是 call()，
## await 它的 finished 都成立）。
## delay 是「从玩家点进门算起，还要等多久才升上来」—— house_game 用它把收尾压在玩家镜头落定的那一帧。
## 起跑那一段（entrance_hold + entrance_run 秒）必须整个落在 delay 里面；
## 不够就等跑完再升 —— 两条 tween 同时写 position 会一闪一闪地飞。
func play_entrance(delay := 0.0) -> Tween:
	if not _entering:
		return null
	_kill_entrance()
	var start := entrance_hold + entrance_run        ## 站 + 跑，跑完它已经在桌底了
	var running := delay >= start
	if running:
		_run_under()                                 ## 0 → start：先站着，再跑进桌底
	else:
		## 空档比「站 + 跑」还短（预览里手给的 delay 很小）：别让两条 tween 抢 position，直接到位。
		position = Vector3(0.0, -entrance_drop, entrance_toward)
		_head_peek = -entrance_peek if (_head_pivot != null and _head_ok) else 0.0
	var tw := create_tween()
	## 升起来的时刻 = delay（玩家镜头落定前 entrance_early 秒坐稳），**但绝不能早于跑完**：
	## 跑动那条 tween 也在写 position，两条同一帧写就会一闪一闪地飞。
	## （跑 2.1 + 站 1.1 = 3.2，delay 才 4.91 —— 扣掉 start 只剩 1.71，之前就是这么飞起来的。）
	var wait := maxf(delay, start) if running else maxf(delay, 0.0)
	if wait > 0.0:
		tw.tween_interval(wait)
	# 1) 钻上来：CUBIC/EASE_OUT = 起步快、落下来时自己减速，不留过冲
	#    （BACK 试过：0.95 m 的 10% = 9.5 cm 会冲过坐姿再弹回来，看着像穿模）。
	tw.tween_property(self, "position", Vector3.ZERO, entrance_rise) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	# 2) 头跟着抬起来：藏着时低着，冒出时探头（+peek/2），落定时再摆平。
	if not is_zero_approx(_head_peek):
		tw.parallel().tween_property(self, "_head_peek", entrance_peek * 0.5, entrance_rise) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	# 3) 坐实：细微下沉再抬起来（体重落下来的那一下），同时把头摆平。
	if entrance_settle > 0.0:
		var half := entrance_settle * 0.5
		tw.tween_property(self, "position:y", -0.02, half).set_trans(Tween.TRANS_SINE) \
			.set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(self, "_head_peek", 0.0, entrance_settle) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.tween_property(self, "position:y", 0.0, half).set_trans(Tween.TRANS_SINE) \
			.set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(_entrance_done)
	_enter_tw = tw
	print("[cat] 钻出来（等 %.2fs 起升；升 %.2fs + 落定 %.2fs）" % [
		wait, entrance_rise, entrance_settle])
	return tw


## 入场演完了吗。没调用过 prepare_entrance 也算 true（一进来就是坐好的）。
func is_seated() -> bool:
	return not _entering


func _entrance_done() -> void:
	# 用精确值收尾：tween 最后可能留浮点残差，坐姿必须是干净的静止姿态。
	position = Vector3.ZERO
	_look_rot = Vector3.ZERO
	_head_peek = 0.0
	_entering = false
	_enter_tw = null
	_settle_rest()
	print("[cat] 坐稳（入场结束）")


func _kill_entrance() -> void:
	if _enter_tw != null and _enter_tw.is_valid():
		_enter_tw.kill()
	_enter_tw = null
	_run_kill()


# ---------------------------------------------------------------- 播

func play_idle() -> void:
	if anim == null or not anim.has_animation(IDLE):
		return
	_loop_hiss = false
	_hissing = false
	anim.play(IDLE)


## 现在正在哈气吗（Hiss 片段正在播）。`hiss()` 靠它查重 —— 见那里的注释。
## 看的是播放器的真实状态，不是 `_hissing` 那个标记（标记要靠 _on_anim_finished 收账）。
func is_hissing() -> bool:
	return anim != null and anim.current_animation == HISS and anim.is_playing()


## 片段播完 → `_hissing` 落回 false（挂线在 _setup 里，见那一处的注释）。
func _on_anim_finished(name: StringName) -> void:
	if name == HISS:
		_hissing = false


## 哈一口气。**返回 false = 这一下没演**（已经在哈 / 正躺着 / 没这个片段）——
## 调用方据此决定配不配音（house_game._on_cat_annoyed）。
##
## ⚠️ 不许无条件重播：`anim.play(HISS)` 会把片段**拽回第 0 帧**，而 Hiss 全长 2.63 s。
##   玩家连点对面那排牌时，以前每一句 play() 都把它按回开头 —— 现象是「一直在哈气，
##   但那只猫永远停在开头鼓起来那一下」：看着像动画坏了，其实一次都没播完过。
##   同一次连点还会把 2.66 s 的 receive_foe 叠五六条（Sfx.MIN_GAP 只有 0.04 s）。
##   两条都靠这里的 false 收口，见 争议.md 三十。
func hiss() -> bool:
	if anim == null or not anim.has_animation(HISS):
		return false
	# 躺在地上时 Hiss 会把它从躺姿里**直接拽起来**（视觉跳变）。
	# 复活走 stand_up(true)：先爬起来、站稳、再哈 —— 两条路不能混。
	if _down:
		return false
	if not _loop_hiss and is_hissing():
		return false
	_hissing = true
	reset_look()          # 正在探身时被点牌：先回静止，不留半截姿势
	var a := anim.get_animation(HISS)
	if a != null:
		a.loop_mode = Animation.LOOP_LINEAR if _loop_hiss else Animation.LOOP_NONE
	anim.play(HISS)
	if not _loop_hiss:
		anim.queue(IDLE)          # 哈完自己回 Idle
	return true


## 调试用：idle ↔ hiss 无限循环切换，方便对着看两段动画。
func toggle_loop_hiss() -> void:
	if anim == null:
		return
	_loop_hiss = not _loop_hiss
	if _loop_hiss:
		hiss()
		print("[cat] 循环哈气")
	else:
		play_idle()
		print("[cat] 回 Idle")


func _unhandled_input(event: InputEvent) -> void:
	if not debug_keys:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_G:
				hiss()
			KEY_T:
				toggle_loop_hiss()
			KEY_L:
				debug_scan()
			KEY_K:
				debug_use()
			KEY_U:
				fall_down()
			KEY_I:
				get_up()
			KEY_C:
				chew()
			_:
				return
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- 调试

## 在猫自己那排道具的位置上造三个点（和 HOUSE3D 的 Cards/AiSlots 是同一个位置关系：
## 正前方 0.73 m、**高 0.27 m**、左右各 0.30 m）。
## 注意是往上：桌沿（0.751）比坐垫（0.483）高，牌在猫的胸口高度，不在脚下。
func debug_points() -> Array:
	var fwd := _model.global_transform.basis * Vector3(0, 0, -1)    # 模型脸朝 -Z
	fwd = Vector3(fwd.x, 0.0, fwd.z).normalized()
	var side := Vector3(fwd.z, 0.0, -fwd.x)                          # 右手方向
	var base := _model.global_position + fwd * 0.73 + Vector3.UP * 0.27
	return [base - side * 0.30, base + side * 0.30, base]


func debug_scan() -> void:
	reset_look()
	look_around(debug_points(), false)
	print("[cat] 扫视（L）")


func debug_use() -> void:
	var pts := debug_points()
	var target: Vector3 = pts[pts.size() - 1]
	var beat := use_beat(pts, target)
	await beat.finished
	await get_tree().create_timer(0.9).timeout
	recoil()
	print("[cat] 用道具一拍（K）跑完")
