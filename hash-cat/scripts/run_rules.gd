class_name RunRules
extends RefCounted
## 一场对局的规则配置：局数、血量序列、道具阶梯、装填曲线、换弹先手。
##
## 经典三局 = classic()（对齐《恶魔轮盘》：生命 2 · 4 · 6、道具 空 → 4 → 7）；
## 无尽       = endless()（首轮 3、之后 ±1 游走夹在 2~5、封顶 5 保住压力）；
## 断缆       = 经典第 3 局最后的 2 格「褪色电量」：掉到这里回血失效（伤害照常 1 点）；
## 以后新的玩法（例如自定义难度）都从这层派生，Battle / MatchFlow 只认这份配置。
##
## 这里全是纯数据 + 纯函数，随机源注入，headless 测试可以直接断言。

enum Kind { CLASSIC, ENDLESS }

const HP_ENDLESS_FIRST := 3          ## 无尽首轮血量（开场不至于被 2 血暴死）
const HP_ENDLESS_CAP := 5            ## 无尽血量封顶：再高就只是拖长，压力反而被稀释
const HP_ENDLESS_FLOOR := 2          ## 无尽血量下限
const HP_CLASSIC_FIRST := 2          ## 经典首局固定 2 点（原版第 1 局只够挨一发，逼你先读懂弹序）
const HP_CLASSIC_TAIL := [4, 6]      ## 经典的 2、3 局

## 中断线：无尽「继续」累加的血量加成（每三连胜 +1，封顶 HP_BONUS_MAX）。
const HP_BONUS_MAX := 2              ## 上限 5 → 7：再高就只是拖长，压力反而被稀释

var kind: int = Kind.CLASSIC
var rounds: int = 3                  ## -1 = 不限局数（无尽）
var wins_needed: int = 3             ## 0 = 没有「通关」这回事
var reload_first: int = -1           ## -1 = 沿用上一发结果；0/1 = 每次装填后固定由某方先手
## 无尽「继续」累加的血量加成：每三连胜问一次「继续 / 收手」，继续就 +1（封顶 2）。
## 经典永远用不到（经典的血量序列开局就排死了）。
var hp_bonus: int = 0

var _hp_seq: Array[int] = []         ## 已经定下来的每轮血量（经典开局就把三局全排好）

# ---------------------------------------------------------------- 生命周期

## 开一场：经典一次把三局血量排好（遮罩里的「下一局上限」才有得说），无尽只定首轮。
## 两套预设的血量都是确定值，rng 暂时只作签名占位（以后自定义难度可能要用）。
func begin_run(_rng: RandomNumberGenerator) -> void:
	_hp_seq.clear()
	if kind == Kind.ENDLESS:
		_hp_seq.append(HP_ENDLESS_FIRST)
		return
	_hp_seq.append(HP_CLASSIC_FIRST)
	for cap in HP_CLASSIC_TAIL:
		_hp_seq.append(int(cap))

# ---------------------------------------------------------------- 血量

## 第 i 轮（1 起）的生命上限。无尽模式下超出已生成范围就现场推进一轮。
## rng 为空时按确定值推进（方便没有随机源的断言）。
func hp_for_round(i: int, rng: RandomNumberGenerator = null) -> int:
	var want: int = maxi(1, i)
	if _hp_seq.is_empty():
		## 没走 begin_run 就直接问（例如测试里 setup 一个临时对局）：当作刚开局
		_hp_seq.append(HP_ENDLESS_FIRST if kind == Kind.ENDLESS else Rules.HP_BY_ROUND[0])
	while _hp_seq.size() < want:
		if kind == Kind.ENDLESS:
			_hp_seq.append(_walk_hp(int(_hp_seq[_hp_seq.size() - 1]), rng))
		else:
			_hp_seq.append(Rules.hp_max_for_round(_hp_seq.size() + 1))
	return int(_hp_seq[want - 1])

## 已经定下来的血量序列（测试与 UI 用）。
func hp_sequence() -> Array[int]:
	return _hp_seq.duplicate()

## 无尽游走：2 血必定回升 3（2 只作「低谷瞬间」，不会连着两轮）；
## 其余情况 ±1，夹在 2~5 —— 5 血也有 50% 回落，压力不会随轮次衰减。
## 「继续」加码后上界抬高（5 → 6 → 7），低谷与回升规则不变。
func _walk_hp(cur: int, rng: RandomNumberGenerator) -> int:
	if cur <= HP_ENDLESS_FLOOR:
		return HP_ENDLESS_FIRST
	var go_up := true if rng == null else rng.randf() < 0.5
	var nxt: int = cur + (1 if go_up else -1)
	return clampi(nxt, HP_ENDLESS_FLOOR, HP_ENDLESS_CAP + hp_bonus)

## 无尽「继续」：血量上限 +1（封顶 HP_BONUS_MAX）。下一轮 hp_for_round() 立刻生效 ——
## 只影响**还没生成**的那几轮（无尽本来就只排到当前轮）。
func bump_hp() -> void:
	if kind == Kind.ENDLESS:
		hp_bonus = mini(hp_bonus + 1, HP_BONUS_MAX)

## 下一局血量预告：经典能准确预告（开局已排好），无尽返回 -1（走势未定）。
func next_hp_preview(current_round: int) -> int:
	if kind == Kind.ENDLESS:
		return -1
	var nxt: int = current_round + 1
	if rounds > 0 and nxt > rounds:
		return -1
	return hp_for_round(nxt)

# ---------------------------------------------------------------- 道具阶梯

## 本局道具池：4 张基础（攻 / 看 / 守 / 控）+ 按轮次解锁（大红叉 → 耳机 → 火腿肠）。
## 经典：空 → 4 → 7（第 1 局桌上一张道具都没有，先用薄荷分胜负）；
## 无尽：4 → 5 → 6 → 7，每两轮加一张，第 7 轮起全开。
func items_for_round(i: int) -> Array:
	var r: int = maxi(1, i)
	if kind == Kind.ENDLESS:
		var extra: int = clampi((r - 1) >> 1, 0, Rules.ITEM_UNLOCK.size())   ## `>> 1` 取半：`/ 2` 会被报 INTEGER_DIVISION
		return Rules.ITEM_BASE + Rules.ITEM_UNLOCK.slice(0, extra)
	if r <= 1:
		return []                                  ## 第 1 局：空桌
	var unlock: int = 3 if r >= 3 else 0            ## 第 2 局只放基础四张，第 3 局全开
	return Rules.ITEM_BASE + Rules.ITEM_UNLOCK.slice(0, unlock)

## 每次装填各抽几张。
## 经典：0 / 2 / 4（第 1 局空手 —— 原版就是纯薄荷对射）；
## 无尽：2~4，且 ≤ HP_THIN 的薄血局各多抽 1 张（薄血不该只剩祈祷）。
func draw_min(i: int, hp_max: int) -> int:
	if kind == Kind.CLASSIC:
		return _classic_draw(i)
	return Rules.DRAW_MIN + (1 if hp_max <= Rules.HP_THIN else 0)

func draw_max(i: int, hp_max: int) -> int:
	if kind == Kind.CLASSIC:
		return _classic_draw(i)
	return Rules.DRAW_MAX + (1 if hp_max <= Rules.HP_THIN else 0)

## 经典的固定抽张数：第 1 局不给、第 2 局 2 张、第 3 局 4 张。
func _classic_draw(i: int) -> int:
	return [0, 2, 4][clampi(i - 1, 0, 2)]

# ---------------------------------------------------------------- 断缆

## 断缆线：某一轮只剩「褪色电量」时除颤器缆线就被剪断，回血失效（伤害照常 1 点）。
## 经典最后一局 = 2 格（原版 4 正常 + 2 褪色）；前两局没有缆线。
## 无尽（Double or Nothing）原版也没有这一条，返回 0。
func cable_cut_at(i: int) -> int:
	if kind == Kind.ENDLESS:
		return 0
	## 只有「最后一局」有缆线：经典 rounds = 3，第 4 局不存在，不能顺着外推。
	if rounds > 0 and maxi(1, i) == rounds:
		return Rules.HP_FADED
	return 0

# ---------------------------------------------------------------- 装填曲线

## 经典固定 2~8；无尽每两轮抬一次：2~8 → 3~9 → 4~10 → 5~12。
func chamber_min(i: int) -> int:
	if kind != Kind.ENDLESS:
		return Rules.CHAMBER_MIN
	return Rules.CHAMBER_MIN + clampi((maxi(1, i) - 1) >> 1, 0, 3)

func chamber_max(i: int) -> int:
	if kind != Kind.ENDLESS:
		return Rules.CHAMBER_MAX
	var bump: int = [0, 1, 2, 4][clampi((maxi(1, i) - 1) >> 1, 0, 3)]
	return Rules.CHAMBER_MAX + bump

# ---------------------------------------------------------------- 预设

static func classic() -> RunRules:
	var r := RunRules.new()
	r.kind = Kind.CLASSIC
	r.rounds = Rules.ROUNDS
	r.wins_needed = Rules.WINS_NEEDED
	r.reload_first = -1
	return r

static func endless() -> RunRules:
	var r := RunRules.new()
	r.kind = Kind.ENDLESS
	r.rounds = -1
	r.wins_needed = 0
	r.reload_first = Rules.PLAYER      ## 明示偏向玩家：每次装填后你先手（规则说明里写清）
	return r
