extends RefCounted
## 道具在 3D 里长什么样 —— 现在只有 7 个临时色块，等真模型做好以后
## 在 MODELS 里填一行就整体换掉，别的文件一个字都不用改。
##
## 规矩：这里只回答「这个 id 长什么样」，不认识规则、不认识手牌、不认识位置。
##       Battle.items 里只有 id（"tissue" 之类），永远不知道颜色 / 模型。

## 真模型：id → PackedScene。做好了就填这里，填了优先于颜色。
##     "tissue": preload("res://assets/items/tissue.glb"),
## 注意：preload 是解析期解析的，路径写错 = 脚本直接编不过，所以先留空。
const MODELS := {}

## 临时色块（红橙黄绿青蓝紫，对应 Rules.ITEM_POOL 的七种）。
## 只是为了让「我几张、猫几张、各是什么」在 3D 里一眼可读，会和真模型一起作废。
const COLORS := {
	"tissue": Color(0.90, 0.20, 0.18),        # 红
	"gum": Color(0.98, 0.55, 0.12),           # 橙
	"butter": Color(0.98, 0.85, 0.20),        # 黄
	"gloves": Color(0.28, 0.78, 0.34),        # 绿
	"red_cross": Color(0.20, 0.82, 0.85),     # 青
	"sausage": Color(0.25, 0.47, 0.95),       # 蓝
	"headphones": Color(0.62, 0.32, 0.90),    # 紫
}

## 认不出来的 id 给一块中性灰：看得见、但一眼知道「没登记」。
const UNKNOWN_COLOR := Color(0.62, 0.62, 0.66)

## 色块的自发光能量。屋里的灯会往暗走，纯 albedo 的卡会糊成一片黑。
const EMISSION := 0.55


## 某种道具的主色（认不出来 → 中性灰）。
static func color_of(id: String) -> Color:
	return COLORS.get(id, UNKNOWN_COLOR)


## 这个 id 有没有真模型。
static func has_model(id: String) -> bool:
	return MODELS.get(id, null) != null


## 造一个「这个道具」的可视节点：有模型用模型，没有就按 size 造一块色块。
## size 由调用方给（来自你在场景里排的标记方块尺寸），所以你把标记块拉大，
## 色块跟着变大，这里不用改。
static func make_visual(id: String, size: Vector3) -> Node3D:
	var packed := MODELS.get(id, null) as PackedScene
	if packed != null:
		var inst := packed.instantiate()
		if inst is Node3D:
			return inst as Node3D
		if inst != null:
			inst.free()
	# 临时色块：和标记方块同尺寸同原点，落在同一个槽位上。
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size if size.length() > 0.0 else Vector3(0.12, 0.002, 0.16)
	mi.mesh = box
	var mat := StandardMaterial3D.new()
	var c := color_of(id)
	mat.albedo_color = c.darkened(0.35)
	mat.roughness = 0.75
	mat.emission_enabled = true
	mat.emission = c
	mat.emission_energy_multiplier = EMISSION
	mi.material_override = mat
	return mi
