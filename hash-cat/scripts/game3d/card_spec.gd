class_name CardSpec
extends Resource
## 一张道具的全部数据：牌面、目标、效果、演出。
## 新增道具 = 新建一个 data/cards/*.tres + 一行 CardDB.register()（或用 CardDB.load_all() 自动扫描）。
## 只写数据不写逻辑：效果由 effects.gd 的算子组合，执行在 battle3d.gd。

@export var id: String = ""
@export var label: String = ""            ## 牌面上唯一的文字，≤ 4 字
@export var category: String = "season"   ## season / info / interfere / body
@export var targets: Array = ["plate"]    ## plate / tail / self / opponent
@export var effects: Array = []           ## [{op: "set_content", content: "spicy"}, ...]
@export var anim_key: String = ""         ## 可空：空则走兜底演出（牌飞过去 + 目标脉冲 + 白汽）
@export var max_per_turn: int = 1         ## 同一张牌每回合最多用几张
@export var public_act: bool = true       ## 动作是否被对方看见（加料永远是公开动作）
@export_multiline var note: String = ""   ## 设计备注，不进游戏

func has_target(kind: String) -> bool:
	return targets.has(kind)

func ops() -> Array:
	var out: Array = []
	for eff in effects:
		if eff is Dictionary:
			out.append(str(eff.get("op", "")))
	return out

## 兜底演出：没有专属 anim_key 也能有可读反馈。
func resolved_anim() -> String:
	return anim_key if not anim_key.is_empty() else "default"
