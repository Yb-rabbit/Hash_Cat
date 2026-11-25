class_name Rules
extends RefCounted
## 全局规则常量、枚举与随机源工厂。
## 纯静态、无状态，因此不需要 autoload，headless 测试可直接引用。
## 所有「可调参数」集中在此，便于 M5 验收时只调文案与诈术率。

# ---------------------------------------------------------------- 枚举

enum Suit { BLANK, LIVE }          # 0 虚弹 / 1 实弹
enum Target { ENEMY, SELF }        # 0 哈对方 / 1 哈自己
enum State { LOADING, TURN_START, ACTION_SELECT, RESOLVE, CHECK, ROUND_OVER }
enum Side { PLAYER, AI }

# ---------------------------------------------------------------- 数值

const HP_MAX := 3                  # 血量上限 / 每局初始血量
const CHAMBER_SIZE := 6            # 弹匣容量
const LIVE_COUNT := 2              # 每匣实弹数（约束：>=1 且 < CHAMBER_SIZE）
const MAX_ITEMS := 6               # 道具持有总数上限（A1′：全类型合计）
const RELOAD_MIN := 2              # 每次装填抽道具下限
const RELOAD_MAX := 3              # 每次装填抽道具上限

const PLAYER := 0
const AI := 1

# ---------------------------------------------------------------- 道具

const PEEK := "peek"               # 猫眼窥视
const CATNIP := "catnip"           # 猫薄荷
const LICK := "lick"               # 舔毛
const BOX := "box"                 # 纸箱扣

const ITEM_NAMES := {
	"peek": "猫眼窥视",
	"catnip": "猫薄荷",
	"lick": "舔毛",
	"box": "纸箱扣",
}

const ITEM_DESC := {
	"peek": "偷看当前这一发的真假（仅自己可见）",
	"catnip": "当前这一发作废弹飞（真弹也飞）",
	"lick": "回 1 血（上限 3）",
	"box": "对手跳过下回合，我方连开两枪",
}

## 玩家抽池：四种全开
const ITEM_POOL := [PEEK, CATNIP, LICK, BOX]
## AI 抽池：AI 透视弹序，窥视对它无收益（裁决 A5），剔除
const ITEM_POOL_AI := [CATNIP, LICK, BOX]

# ---------------------------------------------------------------- AI 参数

## 血量 → 允许「赌」的概率阈值（P = 剩余实弹 / 剩余总弹）
const GAMBLE_THRESHOLD := {3: 0.50, 2: 0.3334, 1: 0.0}
## 血量 → 诈术率（演出与真实意图相反的概率）
const BETRAY_RATE := {3: 0.30, 2: 0.25, 1: 0.15}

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

static func item_name(id: String) -> String:
	return ITEM_NAMES.get(id, id)

static func side_name(side: int) -> String:
	return "你" if side == PLAYER else "对面那只"