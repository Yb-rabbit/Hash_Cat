class_name PotFlicker
extends Node
## 锅内点光：FastNoiseLite 驱动 light_energy，制造「汤在滚」的错觉。
## 目标能量可在状态切换时平滑靠近，避免与 MoodController 抢同一属性。

var light: OmniLight3D

var _base := 1.0
var _target := 1.0
var _amp := 0.22
var _speed := 0.9
var _noise := FastNoiseLite.new()
var _time := 0.0

func setup(p_light: OmniLight3D) -> void:
	light = p_light
	_noise.seed = 20261126
	_noise.frequency = 1.0
	if light != null:
		_base = light.light_energy
		_target = _base

func set_base_energy(energy: float, immediate := false) -> void:
	_target = energy
	if immediate:
		_base = energy
		if light != null:
			light.light_energy = energy

func set_flicker(amp: float, speed: float, immediate := false) -> void:
	_amp = amp
	_speed = speed
	if immediate and light != null:
		light.light_energy = _base

func _process(delta: float) -> void:
	if light == null:
		return
	_time += delta * _speed
	_base = lerp(_base, _target, 1.0 - exp(-delta * 5.0))
	var n := _noise.get_noise_1d(_time * 10.0)
	light.light_energy = maxf(0.0, _base * (1.0 + n * _amp))
