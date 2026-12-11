extends Node3D
## 道具试衣间：一张桌子 + 七件道具**全摆出来**，用来核对模型的大小 / 原点 / 朝向。
##
##     godot --path . res://scenes/ItemLab.tscn
##
## 为什么要有它：跑整局看模型要一分多钟，这里一开就能看。改完 glb 重开场景即可。
## 用的是**真实的卡位和卡尺寸**（HouseSlots / Cards3D 的标记块），所以在这儿看着合适，
## 到对局里就合适 —— 别在这个场景里单独调大小。

const CardView := preload("res://scripts/scene3d/house_cards.gd")

## 摆哪一侧：0 = 玩家侧（近、看得清），1 = 猫那侧（远）。
@export_enum("玩家侧", "猫那侧") var side := 0
## 相机看桌子哪一点 / 从哪看（米）。
@export var look_at := Vector3(0.0, 0.75, 0.0)
@export var cam_from := Vector3(0.0, 1.30, 1.22)


func _ready() -> void:
	_ensure_light()
	var cam := get_node_or_null("Cam") as Camera3D
	if cam != null:
		cam.position = cam_from
		cam.look_at(look_at)
		cam.make_current()
	var cv := get_node_or_null("CardsView")
	if cv == null:
		return
	cv.set("hide_markers", true)
	cv.set("interactive", false)
	cv.call("set_hand", side, CardView.ALL_ITEMS)
	print("[lab] 摆了 %d 件道具在%s" % [CardView.ALL_ITEMS.size(), "玩家侧" if side == 0 else "猫那侧"])


## 屋里得有灯，不然 glb 是黑的（HOUSE3D 那边是靠 Lights/WorldEnvironment，这里自建一份）。
func _ensure_light() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.06, 0.06, 0.07)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.75, 0.74, 0.72)
	e.ambient_light_energy = 1.1
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-58.0), deg_to_rad(-32.0), 0.0)
	sun.light_energy = 1.5
	sun.shadow_enabled = true
	add_child(sun)
