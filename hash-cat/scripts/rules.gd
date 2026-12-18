class_name Rules
extends RefCounted
## 全局规则常量、枚举、道具表与使用说明文案。
## 纯静态、无状态，因此不需要 autoload，headless 测试可直接引用。
##
## 规则基线对齐《恶魔轮盘》（Buckshot Roulette）：
##   经典三局：首局生命 2、第二局 4、第三局 6；每次装填 2~8 条薄荷且必含新鲜与过期；
##   过期（实弹）扣 1 点、新鲜（空包弹）打自己 → 额外回合；
##   纸巾 = 手锯（下一枪 +1，打自己也加）；大红叉拒绝 = 啤酒（弹出当前并公开，回合不结束）；
##   三局全胜才算通关；第 1、2 局输掉会被救回来（除颤器还有电）重打这一局，
##   第 3 局缆线已断，输掉才结算、从头来；
##   道具第 1 局一张没有、第 2 局基础四张、第 3 局全开七张（基础四张 = 攻/看/守/控）；
##   第 3 局 6 格 = 4 正常 + 2 褪色电量：只剩这 2 格时除颤器缆线被剪断，
##   此后回血失效（口香糖还能嚼，但一点都回不上来）；**伤害照常 1 点**，不会一击必杀；
## 具体数值与曲线在 RunRules（classic / endless），本文件只留默认值与文案。

# ---------------------------------------------------------------- 枚举

enum Suit { FRESH, EXPIRED }        # 0 新鲜（空包弹） / 1 过期（实弹）
enum Target { ENEMY, SELF }         # 0 射对面 / 1 射自己
enum State { LOAD, TURN_START, ACTION_SELECT, RESOLVE, CHECK, ROUND_OVER }
enum Side { PLAYER, AI }

# ---------------------------------------------------------------- 数值

const ROUNDS := 3                   # 整场局数（经典三局制）
const HP_BY_ROUND := [2, 4, 6]      # 经典模式的默认血量曲线（首局固定 2，第 2/3 局 4 / 6）
const WINS_NEEDED := 3              # 三局全胜才算通关
const HP_DEFAULT := 2               # 单局夹具的兜底上限（Battle 直接 new 且不接规则时）
const HP_THIN := 2                  # 仅无尽：≤ 这个血量的轮次算「脆局」，双方各多抽 1 张道具
const HP_FADED := 2                 # 最后一局的最后 2 格是「褪色电量」：只剩这 2 格 = 缆线被剪断（回血失效，伤害照常 1 点）

const CHAMBER_MIN := 2              # 本次装填的薄荷数下限
const CHAMBER_MAX := 8              # 本次装填的薄荷数上限
const FRESH_MIN := 1                # 本次装填至少几条新鲜
const EXPIRED_MIN := 1              # 本次装填至少几条过期
const MAX_REDRAW := 32              # 不合格重抽次数上限，超过就强制修正

const WAREHOUSE_FRESH := 8          # 薄荷仓库：每局 8 新鲜 + 8 过期，抽光补池
const WAREHOUSE_EXPIRED := 8

const DAMAGE := 1                   # 一发过期薄荷的默认伤害
const TISSUE_BONUS := 1             # 纸巾（= 手锯）：下一枪伤害 +1，打自己也加

const ITEM_CAP := 8                 # 每个席位的道具格数（双方上限 8 张）
const DRAW_MIN := 2                 # 无尽每次装填各抽 2~4 张（经典走 RunRules 的固定 0 / 2 / 4）
const DRAW_MAX := 4

const HIDE_HP_AT := 0               # >0 时：最后一局起任一方生命 ≤ 该值就隐藏数字；0 = 关闭

const PLAYER := 0
const AI := 1

# ---------------------------------------------------------------- 道具

const TISSUE := "tissue"            # 纸巾
const GUM := "gum"                  # 风味口香糖
const BUTTER := "butter"            # 黄油
const GLOVES := "gloves"            # 手套
const RED_CROSS := "red_cross"      # 大红叉拒绝
const SAUSAGE := "sausage"          # 火腿肠
const HEADPHONES := "headphones"    # 耳机

## 道具堆：七种全开，双方共用同一个池（抽到即进自己的道具格）。
const ITEM_POOL := [TISSUE, GUM, BUTTER, GLOVES, RED_CROSS, SAUSAGE, HEADPHONES]

## 基础四张：攻（纸巾）/ 看（手套）/ 守（口香糖）/ 控（黄油）。
## 经典第 2 局、无尽第 1 轮只用这四张 —— 四个功能位各一张，够学会节奏。
const ITEM_BASE := [TISSUE, GLOVES, GUM, BUTTER]

## 按「认知难度」依次解锁的三张：弹出并公开 → 随机私知 → 翻转＋私知。
const ITEM_UNLOCK := [RED_CROSS, HEADPHONES, SAUSAGE]

## 手里同名道具最多几张：小池（4 张）里独立均匀抽很容易堆成一片纸巾。
const ITEM_SAME_CAP := 3

const ITEM_NAMES := {
	"tissue": "纸巾",
	"gum": "风味口香糖",
	"butter": "黄油",
	"gloves": "手套",
	"red_cross": "大红叉拒绝",
	"sausage": "火腿肠",
	"headphones": "耳机",
}

const ITEM_DESC := {
	"tissue": "下一枪伤害 +1（打自己也一样），开完枪失效",
	"gum": "回复 1 点生命（不超过本局上限）；第 3 局断缆后还能嚼，但一点都回不上来",
	"butter": "对方跳过整个回合；它真的行动过才能再围（重装即解围）",
	"gloves": "查看当前这一条是否过期（仅自己可见）",
	"red_cross": "弹出当前这一条并公开它是新鲜还是过期，回合不结束",
	"sausage": "转换当前薄荷的状态：新鲜 ↔ 过期",
	"headphones": "随机得知剩余某一条的真假（仅自己可见）",
}

const ITEM_FLAVOR := {
	"tissue": "擦掉证据，也擦不掉味道。",
	"gum": "嚼到没有甜味，伤口就当作好了。",
	"butter": "黄油叫你别走，却留不住你的心。",
	"gloves": "戴上就不算亲手摸过。",
	"red_cross": "拒绝也是一种回答。",
	"sausage": "掺了淀粉的东西，真假都说不准。",
	"headphones": "安静地流，挡住没人听见的心跳。",
}

## 使用说明面板的正文（独立显示，与战斗区完全解耦）。
const HELP_LINES := [
	"【经典】三局制：第 1 局生命 2，第 2 局 4，第 3 局 6；三局全胜才通关。第 1、2 局输了会被救回来、重打这一局；第 3 局缆线已断，输掉就结算从头。",
	"【断缆】第 3 局最后 2 格是褪色电量：只剩这 2 格缆线就被剪断 —— 回血从此失效（口香糖还能嚼，只是数字跳一下就落回原数）。伤害仍是 1 点，对方 6 点血一样要一发一发打。无尽没有这条。",
	"【无尽】首轮 3 点，之后每轮 ±1（夹在 2~5）；每两轮装填上限抬一档；生命 ≤2 的轮次双方各多抽 1 张牌；只有输才结束。",
	"【装填】每个新阶段抽 2~8 条薄荷，必含至少一条新鲜与一条过期；数量公开，顺序隐藏。",
	"【行动】对自己发射 / 对敌人发射：过期扣 1 点并换人，新鲜打自己可以继续行动。",
	"【弹尽】没人死就重新装填；无尽模式每次装填后由你先手。没用掉的薄荷不会留到下一阶段，道具会留着。",
	"【道具】第 1 局一张都不发（纯薄荷对射）；经典第 2 局各 2 张、第 3 局各 4 张，无尽每次 2~4 张；上限 8 张，用牌不消耗行动。",
	"【解锁】经典第 2 局、无尽第 1 轮只有四张：纸巾 / 手套 / 口香糖 / 黄油；之后按大红叉 → 耳机 → 火腿肠 解锁（无尽每轮加一张，第 4 轮全开）。",
	"【攻】纸巾：下一枪 +1（打自己也一样）；大红叉：弹出当前这一条并公开；火腿肠：翻转当前",
	"【守】口香糖：回 1 点生命（断缆后能嚼，但回不上来）；黄油：对方跳过整个回合；它真的行动过才能再围",
	"【看】手套：只看当前这一条真假（不会透视整排）；耳机：随机得知剩余某一条真假（两者都只有自己知道）",
	"【一键】空格 自射 · 回车 射敌 · 1~8 用牌 · H 说明 · L 日志 · R 重开 · 长按 Esc 回主界面",
]

# ---------------------------------------------------------------- AI 参数

## 生命 → 允许「赌」的概率阈值（P = 剩余过期 / 剩余总数）
const GAMBLE_THRESHOLD := {6: 0.50, 5: 0.45, 4: 0.40, 3: 0.3334, 2: 0.25, 1: 0.0}
## 生命 → 诈术率（演出与真实意图相反的概率）
const BETRAY_RATE := {6: 0.30, 5: 0.28, 4: 0.26, 3: 0.22, 2: 0.18, 1: 0.15}

# ---------------------------------------------------------------- 表情 key

const EM_COLD := "cold"            # 敷衍嘴硬
const EM_PRETEND := "pretend"      # 假装若无其事
const EM_ALERT := "alert"          # 攻击前摇
const EM_TSUNDERE := "tsundere"    # 别扭 / 用道具
const EM_EDGE := "edge"            # 绷紧 / 危险

const EMOTIONS := [EM_COLD, EM_PRETEND, EM_ALERT, EM_TSUNDERE, EM_EDGE]

# ---------------------------------------------------------------- 随机源

static func make_rng(p_seed: int = 0) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	if p_seed == 0:
		rng.randomize()
	else:
		rng.seed = p_seed
	return rng

# ---------------------------------------------------------------- 查询

## 第 round_index 局（1 起）的生命上限；越界时夹到区间内。
static func hp_max_for_round(round_index: int) -> int:
	var idx: int = clampi(round_index - 1, 0, HP_BY_ROUND.size() - 1)
	return int(HP_BY_ROUND[idx])

static func item_name(id: String) -> String:
	return ITEM_NAMES.get(id, id)

static func item_desc(id: String) -> String:
	return ITEM_DESC.get(id, "")

static func item_flavor(id: String) -> String:
	return ITEM_FLAVOR.get(id, "")

static func side_name(side: int) -> String:
	return "你" if side == PLAYER else "对面那只"

## 某一侧的「座位」在这盘的目标环里是哪一环。
##
## **Target 和 Side 都是 0/1，含义正好相反**：
##   Target { ENEMY = 0, SELF = 1 }   ← 目标环（屏幕上那个圈）
##   Side   { PLAYER = 0, AI = 1 }    ← 座位 / 血量 / 牌
## 混用就会出现两种错法，2026-12-06 两种都被报上来了：
##   打中对面 → 环锚在玩家座位（在相机背后 → is_position_behind 直接裁掉，屏幕什么都没有）
##   被猫打中 → 环炸在对面的椅子上
## 全场只准用这一个函数做转换，别在调用点再抄一遍。
static func ring_of(side: int) -> int:
	return Target.SELF if side == PLAYER else Target.ENEMY

## 日志专用短名：流水一行一件事，「对面那只」三个字太占地方，这里压到一个字。
static func side_tag(side: int) -> String:
	return "你" if side == PLAYER else "猫"

static func suit_name(suit: int) -> String:
	if suit == Suit.FRESH:
		return "新鲜"
	if suit == Suit.EXPIRED:
		return "过期"
	return "未知"

static func state_name(state: int) -> String:
	match state:
		State.LOAD: return "装填"
		State.TURN_START: return "回合开始"
		State.ACTION_SELECT: return "行动"
		State.RESOLVE: return "结算"
		State.CHECK: return "检查"
		State.ROUND_OVER: return "本局结束"
	return "未知"