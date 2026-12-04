extends RefCounted
## 自动生成，别手改（手改会被下一次 dump 覆盖）。
##
## 改位置的正规做法：在编辑器里拖 scenes/Cards3D.tscn 的方块 → 存场景 → 跑
##     godot --headless --path . --script res://tools/dump_slots.gd
##
## 这里是 3D 侧卡位的唯一真相：别的脚本不许自己算卡位坐标。
## 用法： const HouseSlots := preload("res://scripts/scene3d/house_slots.gd")

## 牌面绕 Y 轴转角（度）。牌面贴图做出来以后，如果字是躺倒的或反的，改这个数。
const CARD_YAW_DEG := 0.0

## 玩家侧（近端 +Z）八格，下标 = 第几个道具位。
const NEAR := [
	Vector3(-0.1210, 0.7510, 0.3940),
	Vector3(-0.0450, 0.7510, 0.3940),
	Vector3(0.0310, 0.7510, 0.3940),
	Vector3(0.1070, 0.7510, 0.3940),
	Vector3(0.1830, 0.7510, 0.3940),
	Vector3(0.2590, 0.7510, 0.3940),
	Vector3(0.3350, 0.7510, 0.3940),
	Vector3(0.4110, 0.7510, 0.3940),
]

## 对手侧（远端 -Z）八格。
const FAR := [
	Vector3(-0.1210, 0.7510, -0.3940),
	Vector3(-0.0450, 0.7510, -0.3940),
	Vector3(0.0310, 0.7510, -0.3940),
	Vector3(0.1070, 0.7510, -0.3940),
	Vector3(0.1830, 0.7510, -0.3940),
	Vector3(0.2590, 0.7510, -0.3940),
	Vector3(0.3350, 0.7510, -0.3940),
	Vector3(0.4110, 0.7510, -0.3940),
]
