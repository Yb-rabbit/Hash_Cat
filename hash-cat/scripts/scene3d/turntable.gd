class_name Turntable
extends Node3D
## 转盘：常时缓慢旋转（默认 9 秒/圈），主题 "turn" 的实体化。
## 用 Tween 循环实现；stop() 后可停在任意角度，供「转盘停位」表达行动权。

const DEFAULT_PERIOD := 9.0

var period := DEFAULT_PERIOD
var spinning := false

var _tween: Tween

func setup(p_period: float = DEFAULT_PERIOD) -> void:
	period = p_period

func _ready() -> void:
	resume()

## 每圈从 0 转到 TAU；循环重启时视觉上无缝。
func resume() -> void:
	if spinning:
		return
	spinning = true
	_tween = create_tween().set_loops()
	_tween.tween_property(self, "rotation:y", TAU, period).from(0.0)

func stop() -> void:
	spinning = false
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null

func is_spinning() -> bool:
	return spinning
