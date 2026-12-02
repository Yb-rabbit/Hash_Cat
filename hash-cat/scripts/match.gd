class_name MatchFlow
extends RefCounted
## 一场对局的流程：轮次推进、局分、通关判定。
## 具体数值（局数、血量、道具阶梯）全由 RunRules 提供：
##   经典三局 = RunRules.classic()：2/3 · 4 · 6，三局全胜，输一局即失败；
##   无尽     = RunRules.endless()：首轮 3，之后 2~5 游走，只有输才结束。

var rng: RandomNumberGenerator
var rules: RunRules
var score: Array = [0, 0]
var round_index := 0
var battle: Battle
var over := false               ## 整场结束
var cleared := false            ## 通关（无尽模式永远为 false）
var failed := false             ## 输掉任意一局
var last_result: Dictionary = {}

func _init(p_rng: RandomNumberGenerator = null, p_rules: RunRules = null) -> void:
	rng = p_rng if p_rng != null else Rules.make_rng()
	rules = p_rules if p_rules != null else RunRules.classic()

func start_match() -> void:
	score = [0, 0]
	round_index = 0
	over = false
	cleared = false
	failed = false
	last_result = {}
	rules.begin_run(rng)      ## 经典在这里把三局血量排好，无尽只定首轮
	_start_round()

func _start_round() -> void:
	round_index += 1
	battle = Battle.new(rng)
	battle.setup(rules, round_index)
	battle.start()   ## 局间清空道具、生命按规则回满、双方重新装填

## 本局生命上限（经典 2/3、4、6；无尽 2~5）。
func hp_max() -> int:
	return rules.hp_for_round(maxi(1, round_index), rng)

## 下一局血量预告：经典给准确数字（开局就排好了），无尽给 -1（走势未定）。
func next_hp_preview() -> int:
	return rules.next_hp_preview(round_index)

## 局 / 轮：无尽模式说「轮」。
func round_word() -> String:
	return "轮" if rules.rounds < 0 else "局"

func on_round_ended(result: Dictionary) -> void:
	last_result = result
	var winner: int = int(result.get("winner", Rules.AI))
	score[winner] += 1
	if winner == Rules.AI:
		failed = true
		over = true
		return
	if rules.wins_needed > 0 and int(score[Rules.PLAYER]) >= rules.wins_needed:
		cleared = true
		over = true
		return
	if rules.rounds > 0 and round_index >= rules.rounds:
		over = true
		cleared = false

func next_round() -> bool:
	if over:
		return false
	_start_round()
	return true