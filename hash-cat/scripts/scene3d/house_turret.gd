class_name HouseTurret
extends Node3D
## 桌上那台玩具坦克的炮台（偏航）与炮管（俯仰）。
##
## 偏航必须转 Tank_Turret，**不能转 Turret_Pivot**：
##   Turret_Pivot 的原点在 (0, 0.062, 0.0074)（车体中心），而炮塔挂在它下面
##   T=(-0.0945, 0, 0.1392) —— 离转轴 0.168m。绕它转 = 让炮塔划半径 0.168m 的圆弧，
##   90° 甩出 0.247m、180° 甩出 0.337m，整个炮塔飞离车体（实测过，别回退）。
##   Tank_Turret 自己的原点就在炮塔中心（离车体中心只差 8mm），绕它转才是原地转。
## 车体、履带、Turret_Pivot 一律不动（轮子不归这里管）。
##
## 这里只负责"炮口朝哪、开炮的后坐"，不判断打谁、打没打中。

## 偏航节点：Room/TANK_Root/Turret_Pivot/Tank_Turret（原点 = 炮塔中心，零位是 -80°）
@export var yaw_node: NodePath = ^"../Room/TANK_Root/Turret_Pivot/Tank_Turret"
## 俯仰枢轴：Room/TANK_Root/Turret_Pivot/Tank_Turret/Barrel_Pivot
@export var barrel_pivot: NodePath = ^"../Room/TANK_Root/Turret_Pivot/Tank_Turret/Barrel_Pivot"

@export_group("限位")
## 偏航范围（相对模型零位，度）。绕炮塔自己中心转，扫一圈也进不了车体，给到 ±170。
@export_range(10.0, 180.0, 1.0) var limit_yaw := 170.0
## 炮管抬起的上限（度）。
@export_range(0.0, 60.0, 1.0) var limit_pitch_up := 35.0
## 炮管压下的下限（度）。
@export_range(-60.0, 0.0, 1.0) var limit_pitch_down := -25.0

@export_group("后坐")
## 开炮时炮管往回缩多少（米）。
@export_range(0.0, 0.1, 0.001) var recoil := 0.018
## 缩回去用多久。
@export_range(0.01, 1.0, 0.01) var recoil_in := 0.05
## 弹回来用多久。
@export_range(0.01, 1.0, 0.01) var recoil_out := 0.22

var _turret: Node3D = null
var _barrel: Node3D = null
var _yaw_rest := 0.0
var _psi0 := 0.0                 ## 偏航为零时炮管的方位角（弧度，atan2(x, z)）
var _barrel_rest_pos := Vector3.ZERO


func _ready() -> void:
	_turret = get_node_or_null(yaw_node) as Node3D
	_barrel = get_node_or_null(barrel_pivot) as Node3D
	if _turret != null:
		_yaw_rest = _turret.rotation.y
	if _barrel != null:
		_barrel_rest_pos = _barrel.position
	_psi0 = _measure_barrel_yaw()


## 量出"零位"时炮管的方位角：炮管沿枢轴局部 -Z 生长，取它的世界朝向即可。
func _measure_barrel_yaw() -> float:
	if _barrel == null:
		return 0.0
	var dir: Vector3 = -_barrel.global_transform.basis.z
	return atan2(dir.x, dir.z)

func ready_to_aim() -> bool:
	return _turret != null and _barrel != null

# ---------------------------------------------------------------- 瞄准

## 把炮口对准世界坐标 target。偏航 / 俯仰分别夹到限位内。
func aim_at(target: Vector3) -> void:
	if not ready_to_aim():
		return
	var d: Vector3 = target - _turret.global_position
	var psi_target := atan2(d.x, d.z)
	var yaw := wrapf(psi_target - _psi0, -PI, PI)
	_set_yaw(yaw)
	var muzzle: Vector3 = _barrel.global_position
	var dd: Vector3 = target - muzzle
	var horiz := Vector2(dd.x, dd.z).length()
	_set_pitch(atan2(dd.y, horiz))

## 直接给角度（测试 / 调试用）。
func set_angles(yaw_rad: float, pitch_rad: float) -> void:
	_set_yaw(yaw_rad)
	_set_pitch(pitch_rad)

func yaw() -> float:
	return 0.0 if _turret == null else _turret.rotation.y

func pitch() -> float:
	return 0.0 if _barrel == null else _barrel.rotation.x

## 回到模型自带的零位（= 场景打开时看到的样子）。
func rest() -> void:
	if _turret != null:
		_turret.rotation.y = _yaw_rest
	if _barrel != null:
		_barrel.rotation.x = 0.0
		_barrel.position = _barrel_rest_pos

func _set_yaw(rad: float) -> void:
	var lim := deg_to_rad(limit_yaw)
	_turret.rotation.y = _yaw_rest + clampf(rad, -lim, lim)

func _set_pitch(rad: float) -> void:
	_barrel.rotation.x = clampf(rad, deg_to_rad(limit_pitch_down), deg_to_rad(limit_pitch_up))

# ---------------------------------------------------------------- 开炮

## 炮口的世界坐标（给火光 / 命中点用）。
func muzzle_position() -> Vector3:
	if _barrel == null:
		return global_position
	return _barrel.global_position - _barrel.global_transform.basis.z * 0.19

## 后坐：炮管往回缩再弹回来。anim = false 时瞬完（headless / 自检）。
func fire(anim := true) -> void:
	if _barrel == null:
		if anim:
			await get_tree().process_frame
		return
	if not anim:
		_barrel.position = _barrel_rest_pos
		await get_tree().process_frame
		return
	var tw := create_tween()
	tw.tween_property(_barrel, "position", _barrel_rest_pos + Vector3(0, 0, recoil), recoil_in)
	tw.tween_property(_barrel, "position", _barrel_rest_pos, recoil_out)
	await tw.finished
