class_name MatchFlow
extends RefCounted
## 三局两胜流程：局分、局间重置、终局判定。
## 裁决 A1′：局间清空道具（装填时重抽 2~3 件）；每局玩家先手。

const WINS_NEEDED := 2

var rng: RandomNumberGenerator
var score: Array = [0, 0]
var round_index := 0
var battle: Battle
var over := false
var last_result: Dictionary = {}

func _init(p_rng: RandomNumberGenerator = null) -> void:
	rng = p_rng if p_rng != null else Rules.make_rng()

func start_match() -> void:
	score = [0, 0]
	round_index = 0
	over = false
	last_result = {}
	_start_round()

func _start_round() -> void:
	round_index += 1
	battle = Battle.new(rng)
	battle.start()   # 局间清空 → 装填时双方各抽 2~3 件

func on_round_ended(result: Dictionary) -> void:
	last_result = result
	score[result.winner] += 1
	over = score[Rules.PLAYER] >= WINS_NEEDED or score[Rules.AI] >= WINS_NEEDED

func next_round() -> bool:
	if over:
		return false
	_start_round()
	return true
