extends RefCounted
## 道具格「随手摆」的偏转角 —— 每侧 8 格各自的朝向（绕 Y，度）。
##
## 为什么单独一个文件、不塞进 house_slots.gd：
##   house_slots.gd 是 tools/dump_slots.gd 从场景里 dump 出来的（手改会被下一次
##   dump 覆盖）。卡位**坐标**要跟着你在编辑器里拖的方块走，但**朝向**是设计参数，
##   两者来源不同，别混在一个生成文件里。
##
## 为什么按「格子」而不是按「牌」：
##   `_slot_xf()` 还被悬停发光框用（house_cards.gd 的 _update_glow —— 那一刻格子里
##   是空的，没有 id 可算）。按格子给角度，牌和发光框就永远同一个朝向，不会错开。
##   副作用是「同一格换一张牌，角度不变」，读作「这个位置摆得随意」，正是想要的。
##
## 幅度：中间散牌的模板 PILE_YAW_DEG 是 ±21°，这里收到 ±14°。
##   格子间距只有 0.135 m，而道具是真实体量（FIT_TO_MARKER=false，最宽 0.19 m），
##   转太多会在邻格上压出明显的边。嫌死板就把下面这排整体乘 1.4，嫌挤就乘 0.7。
##
## ⚠️ 只绕 Y：耳机 / 大红叉的 glb 本身是平躺着的（导入姿态，一直没管），
##   绕竖轴转不会把它们转倒，只是「摆歪了一点」。「立起来」那一笔在
##   HouseCards._play_used_pose 里（用掉的那一下拧一下）。

const SLOT_YAW_DEG := [-11.0, 6.0, -14.0, 9.0, -5.0, 13.0, -8.0, 4.0]

## 对手那侧整排再偏一点点：看着不像同一个人摆的（它坐在对面，手是反的）。
const FAR_EXTRA_DEG := 3.0


## 玩家侧第 slot 格绕 Y 转多少度（叠加在 HouseSlots.CARD_YAW_DEG 之上）。
static func yaw_of(slot: int) -> float:
	if slot < 0 or slot >= SLOT_YAW_DEG.size():
		return 0.0
	return SLOT_YAW_DEG[slot]


## 对手侧第 slot 格绕 Y 转多少度。
static func yaw_of_far(slot: int) -> float:
	return yaw_of(slot) + FAR_EXTRA_DEG
