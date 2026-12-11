class_name MatchFlow
extends RefCounted
## 一场对局的流程：轮次推进、局分、通关判定。
## 具体数值（局数、血量、道具阶梯）全由 RunRules 提供：
##   经典三局 = RunRules.classic()：2 · 4 · 6，三局全胜才算通关；
##              但**第 1、2 局输掉不是死** —— 除颤器还有电，被救回来（revived）重打这一局；
##              第 3 局缆线已断，输掉才结算、从头来（原版 sudden death）。
##   无尽     = RunRules.endless()：首轮 3，之后 2~5 游走，**输一轮就一笔勾销回起点**
##              （原版翻倍或继续：输了 restart completely，看起来什么都没发生）。

var rng: RandomNumberGenerator
var rules: RunRules
var score: Array = [0, 0]
var round_index := 0
var battle: Battle
var over := false               ## 整场结束
var cleared := false            ## 通关（无尽模式永远为 false）
var failed := false             ## 真死：整场判负
var revived := false            ## 这一局输了但被救回来：等着重打同一局（局分不算）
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
	revived = false
	last_result = {}
	rules.begin_run(rng)      ## 经典在这里把三局血量排好，无尽只定首轮
	_start_round()

func _start_round() -> void:
	round_index += 1
	_new_battle()

## 重打本局（被救回来）：**局号不动**，血量上限也不动 —— 经典的血量序列开局就排好了，
## 重抽一个 Battle 只是把这一局从头再打一遍。
func _restart_round() -> void:
	revived = false
	_new_battle()

func _new_battle() -> void:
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

## 这一局输了还能被救回来吗：只有经典、且还没打到最后一局。
## 无尽（rounds < 0）= 输一轮就回起点；经典第 3 局 = 缆线已断，真死。
func can_revive() -> bool:
	return rules.rounds > 0 and round_index < rules.rounds

## 一局结束 —— **唯一判生死的地方**（2D 的 main.gd 和 3D 的 house_game 都只调它）：
##   · 经典第 1、2 局输掉 → revived = true：整场不结束、**局分也不记**，等 next_round() 重打；
##   · 其余输掉           → 真死，整场判负；
##   · 三局全胜           → 通关。
func on_round_ended(result: Dictionary) -> void:
	last_result = result
	var winner: int = int(result.get("winner", Rules.AI))
	if winner == Rules.AI and can_revive():
		revived = true
		return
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

## 开下一局；上一局是被救回来的，就是**重打同一局**（局号不变）。
func next_round() -> bool:
	if over:
		return false
	if revived:
		_restart_round()
		return true
	_start_round()
	return true