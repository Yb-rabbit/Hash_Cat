class_name Ledger3D
extends RefCounted
## 猫的情绪账本：恩 − 怨，带迟滞阈值。
## 只负责数值与心情档，不参与任何结算；心情只影响 AI 倾向与灯光外显。
## 账本跨小局保留（重装不清零）。

const NORMAL := "normal"
const FERAL := "feral"      ## 疯批：更爱夹辣、更爱锁喉
const GOOD := "good"        ## 乖巧：让棋（更愿意自己吃）

const FERAL_ENTER := -4     ## 怨领先 4 进入疯批
const FERAL_EXIT := -2      ## 回到 -2 以上退出疯批
const GOOD_ENTER := 2       ## 恩领先 2 进入乖巧
const GOOD_EXIT := 0        ## 掉到 0 以下退出乖巧

const FAVOR := "favor"
const GRUDGE := "grudge"

var favor := 0
var grudge := 0
var mood := NORMAL

func reset() -> void:
	favor = 0
	grudge = 0
	mood = NORMAL

func value() -> int:
	return favor - grudge

func add(kind: String, n: int) -> void:
	if kind == FAVOR:
		favor += max(0, n)
	elif kind == GRUDGE:
		grudge += max(0, n)
	_refresh()

## 只按「猫对你的账」变化；心情切换带迟滞，避免来回横跳。
func _refresh() -> void:
	var e := value()
	match mood:
		FERAL:
			if e >= FERAL_EXIT:
				mood = GOOD if e >= GOOD_ENTER else NORMAL
		GOOD:
			if e <= GOOD_EXIT:
				mood = FERAL if e <= FERAL_ENTER else NORMAL
		_:
			if e <= FERAL_ENTER:
				mood = FERAL
			elif e >= GOOD_ENTER:
				mood = GOOD

func label() -> String:
	match mood:
		FERAL:
			return "疯批"
		GOOD:
			return "乖巧"
		_:
			return "正常"
