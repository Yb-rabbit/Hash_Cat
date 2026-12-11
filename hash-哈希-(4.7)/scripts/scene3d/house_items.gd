extends RefCounted
## 道具在 3D 里长什么样 —— 现在只有 7 个临时色块，等真模型做好以后
## 在 MODELS 里填一行就整体换掉，别的文件一个字都不用改。
##
## 规矩：这里只回答「这个 id 长什么样」，不认识规则、不认识手牌、不认识位置。
##       Battle.items 里只有 id（"tissue" 之类），永远不知道颜色 / 模型。

## 真模型：id → PackedScene。做好了就填这里，填了优先于颜色。
##     "tissue": preload("res://assets/items/tissue.glb"),
## 注意：preload 是解析期解析的，路径写错 = 脚本直接编不过，所以先留空。
const MODELS := {
	"tissue": preload("res://assets/items/tissue.glb"),
	"gum": preload("res://assets/items/gum.glb"),
	"butter": preload("res://assets/items/butter.glb"),
	"gloves": preload("res://assets/items/gloves.glb"),
	"red_cross": preload("res://assets/items/red_cross.glb"),
	"sausage": preload("res://assets/items/sausage.glb"),
	"headphones": preload("res://assets/items/headphones.glb"),
}

## 使用态模型（用掉那一刻换的脸）。目前只有 butter（抹开的一片黄油）。
const USED_MODELS := {
	"butter": preload("res://assets/items/butter_used.glb"),
}

## 模型统一缩放（FIT_TO_MARKER=false 时它是唯一的全局倍数）。
## 语义：1.0 = 模型本身多大就多大。各件道具的尺寸已经烘进 glb（见 items_scale.py）。
## 尺寸来源开关：
##   true  = 按标记块归一化（老行为：所有道具一样大，MODEL_SCALE 无效）
##   false = 直接用模型本身的尺寸（MODEL_SCALE 只当兜底），每件真实体量
## 2026-12 按用户要求「各件按倍数放大、不用管格子」改为 false。
const FIT_TO_MARKER := false

const MODEL_SCALE := 1.0

## 贴合标记块时的微调（1.0 = 正好塞满；想让牌略小一点点就调它）。
const MODEL_FIT := 1.0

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

## 道具在屏幕上怎么写 —— **名称 / 一句用法**。改文案只改这张表。
const INFO := {
	"tissue":     ["纸巾",       "过期薄荷伤害+1"],
	"gum":        ["风味口香糖", "回一格血"],
	"butter":     ["黄油",       "对方下个回合将被跳过"],
	"gloves":     ["手套",       "看当前这发是什么薄荷"],
	"red_cross":  ["大红叉",     "将当前薄荷退出并公开"],
	"sausage":    ["火腿肠",     "改变当前薄荷的状态"],
	"headphones": ["耳机",       "听出剩余某条薄荷的状况"],
}

## 某个道具要显示的文案（认不出来 → 空数组）。
static func info_of(id: String) -> Array:
	return INFO.get(id, [])

## 色块的自发光能量。屋里的灯会往暗走，纯 albedo 的卡会糊成一片黑。
const EMISSION := 0.55


## 某种道具的主色（认不出来 → 中性灰）。
static func color_of(id: String) -> Color:
	return COLORS.get(id, UNKNOWN_COLOR)


## 这个 id 有没有真模型。
static func has_model(id: String) -> bool:
	return MODELS.get(id, null) != null


## 这个 id 有没有「使用态」模型（用掉那一瞬间换的样子）。
static func has_used_model(id: String) -> bool:
	return USED_MODELS.get(id, null) != null


## 造一个「使用态」节点；没登记就返回 null（调用方保持原行为）。
static func make_used_visual(id: String) -> Node3D:
	var packed := USED_MODELS.get(id, null) as PackedScene
	if packed == null:
		return null
	var inst := packed.instantiate()
	if inst is Node3D:
		return _prep_model(inst as Node3D)
	if inst != null:
		inst.free()
	return null


## 造一个「这个道具」的可视节点：有模型用模型，没有就按 size 造一块色块。
## size 由调用方给（来自你在场景里排的标记方块尺寸 × card_scale）——
## **模型和色块都按它来**：你把标记块拉大，牌跟着变大；把某个 glb 摆得再大，
## 出牌时也会被缩回格子大小（否则一手牌大小悬殊、互相压叠）。
static func make_visual(id: String, size: Vector3) -> Node3D:
	var packed := MODELS.get(id, null) as PackedScene
	if packed != null:
		var inst := packed.instantiate()
		if inst is Node3D:
			return _prep_model(inst as Node3D, size)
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



# ---------------------------------------------------------------- 真模型（glb 到位后用得上）

## 模型准备：**按调用方给的尺寸归一化** + 打开投影。
##
## 为什么必须按 size 归一化（这是「发牌看着乱」的真正原因）：
##   glb 是从 Blender 里手摆的，7 种模型原始尺寸彼此不等（实测 0.10~0.19 宽，
##   差 1.5~2.9 倍）。只乘一个固定 MODEL_SCALE 的后果是：
##   · 一手牌大小悬殊、粗细不一
##   · 比卡位大的牌子压到隔壁、越出格子
##   · fan_transforms 用 footprint_of() 算间距，间距也跟着错
##   而调用方（spread / fly_to_row / _make_card）本来就按「你摆的标记块 × card_scale」
##   量好了尺寸传进来 —— 那个数字才是唯一的尺寸来源。
##
## 归一化用 minf（等比缩到**塞得进**格子里）：长宽比和格子不一样时宁可窄一点，
## 也不许越界。aabb_of 只在 root 局部空间合并、不含 root.scale，所以可以当分母。
static func _prep_model(root: Node3D, size := Vector3.ZERO) -> Node3D:
	root.scale = Vector3.ONE * MODEL_SCALE
	if FIT_TO_MARKER and size.length() > 0.0:
		var box := aabb_of(root)
		if box.size.x > 0.0001 and box.size.z > 0.0001:
			var k := minf(size.x / box.size.x, size.z / box.size.z)
			root.scale = Vector3.ONE * (k * MODEL_FIT)
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi != null:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return root


## 这件东西在**它自己的**局部空间里的占地面积（x/z）。散牌间距用它。
## 拿不到就退回标记块的尺寸（和色块时代一样）。
static func footprint_of(root: Node3D) -> Vector2:
	if root == null:
		return Vector2(0.064, 0.089)
	var box := aabb_of(root)
	if box.size.length() <= 0.0:
		return Vector2(0.064, 0.089)
	var sc := root.scale
	return Vector2(absf(box.size.x * sc.x), absf(box.size.z * sc.z))


## 递归合并所有子 MeshInstance3D 的 AABB，并换算到 root 的局部空间。
##
## 为什么必须递归：glb 实例化出来的根是 Node3D（网格挂在子节点上）。
## 只认「root 自己是 MeshInstance3D」的话，模型化以后点击盒会退化成一个
## 固定的小方块 —— 看着有、点不着。
static func aabb_of(root: Node3D) -> AABB:
	if root == null:
		return AABB()
	var out := AABB()
	var first := true
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var xf := Transform3D.IDENTITY
		var cur: Node = mi
		while cur != null and cur != root:
			if cur is Node3D:
				xf = (cur as Node3D).transform * xf
			cur = cur.get_parent()
		var b: AABB = xf * mi.mesh.get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out