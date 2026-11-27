class_name Effects
extends RefCounted
## 道具效果算子表：数据文件（data/cards/*.tres）只写 op 名，Battle3D 负责执行。
## 新增道具如果只用已有算子，不需要改这个文件；要加新算子时在这里登记 + 在 Battle3D._execute 里实现。
## 本文件不引用任何其它 game3d 类，避免循环依赖。

# ---------------------------------------------------------------- 盘面内容

const WATER := 0
const SPICY := 1

const CONTENT_TEXT := {0: "水", 1: "辣"}

# ---------------------------------------------------------------- 算子

const SET_CONTENT := "set_content"       ## {content: "spicy"|"water"} 覆盖当前盘并贴封条
const MARK_SEASONED := "mark_seasoned"   ## 只贴封条、不改结果（芥末 / 诈唬）
const REVEAL_BASE := "reveal_base"       ## 私知当前盘内容（掀锅盖）
const DISCARD_PLATE := "discard_plate"   ## 公开弃掉当前盘，不结算上火
const INSERT_PLATE := "insert_plate"     ## {source: "new"|"eaten"} 队尾插一张盘（new = 开罐扣碗，eaten = 回锅）
const SWAP_ORDER := "swap_order"         ## 当前盘与下一盘换位
const HEAT := "heat"                     ## {who: "self"|"opponent", delta: -1}
const SKIP_TURN := "skip_turn"           ## 对方跳过下一次投喂
const LEDGER := "ledger"                 ## {kind: "favor"|"grudge", n: 3} 只记玩家对猫的账
const DRAW := "draw"                     ## {n: 1}

const OP_NAMES := {
	"set_content": "改盘",
	"mark_seasoned": "贴条",
	"reveal_base": "偷看",
	"discard_plate": "撤盘",
	"insert_plate": "加盘",
	"swap_order": "换位",
	"heat": "上火",
	"skip_turn": "锁喉",
	"ledger": "记账",
	"draw": "抽牌",
}

static func content_value(name: String) -> int:
	return SPICY if name == "spicy" else WATER

static func content_text(value: int) -> String:
	return CONTENT_TEXT.get(value, "?")

static func op_text(op: String) -> String:
	return OP_NAMES.get(op, op)
