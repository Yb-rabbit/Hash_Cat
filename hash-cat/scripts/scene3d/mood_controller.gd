class_name MoodController
extends Node
## 三套灯光氛围 + 一套自查专用「只留锅光」。
## 只改参数，不生成节点；由 diorama.gd 注入引用后调用 apply()。
## 颜色瞬切、能量/雾密度 tween，避免与 PotFlicker 抢 light_energy。

const DURATION := 0.55

const MOODS := {
	"default": {
		"main_energy": 0.62, "main_color": "#FFB26B",
		"pot_energy": 0.35, "pot_color": "#FF6B35", "flicker_amp": 0.22, "flicker_speed": 0.90,
		"cat_energy": 1.55, "cat_color": "#A9C8FF",
		"ambient": 0.06, "fog": 0.035,
		"steam_alpha": 0.12, "steam_speed": 1.00,
		"neon_energy": 0.45, "neon_flicker": false,
		"lantern_energy": 0.22, "lantern_glow": 0.90, "neon_alpha": 1.00, "card_alpha": 1.00,
		"soup_color": "#D6301F", "soup_emission": 0.45,
		"emotion": "cold",
	},
	"debt": {
		"main_energy": 0.30, "main_color": "#FF9A5A",
		"pot_energy": 0.30, "pot_color": "#4CFF7A", "flicker_amp": 0.35, "flicker_speed": 3.20,
		"cat_energy": 2.00, "cat_color": "#FFFFFF",
		"ambient": 0.03, "fog": 0.075,
		"steam_alpha": 0.06, "steam_speed": 0.70,
		"neon_energy": 0.25, "neon_flicker": true,
		"lantern_energy": 0.06, "lantern_glow": 0.12, "neon_alpha": 1.00, "card_alpha": 1.00,
		"soup_color": "#3FCF6A", "soup_emission": 0.50,
		"emotion": "edge",
	},
	"sweet": {
		"main_energy": 0.72, "main_color": "#FFB0A0",
		"pot_energy": 0.30, "pot_color": "#FF8A3D", "flicker_amp": 0.16, "flicker_speed": 0.65,
		"cat_energy": 0.90, "cat_color": "#FFD6C2",
		"ambient": 0.20, "fog": 0.030,
		"steam_alpha": 0.14, "steam_speed": 1.30,
		"neon_energy": 0.55, "neon_flicker": false,
		"lantern_energy": 0.30, "lantern_glow": 1.15, "neon_alpha": 1.00, "card_alpha": 1.00,
		"soup_color": "#FF6B2A", "soup_emission": 0.55,
		"emotion": "pretend",
	},
	"focus": {
		"main_energy": 0.02, "main_color": "#6B5B4A",
		"pot_energy": 0.55, "pot_color": "#FF5A2A", "flicker_amp": 0.30, "flicker_speed": 1.30,
		"cat_energy": 0.03, "cat_color": "#8FA8C8",
		"ambient": 0.02, "fog": 0.050,
		"steam_alpha": 0.04, "steam_speed": 1.00,
		"neon_energy": 0.00, "neon_flicker": false,
		"lantern_energy": 0.00, "lantern_glow": 0.00, "neon_alpha": 0.00, "card_alpha": 0.12,
		"soup_color": "#FF3B18", "soup_emission": 0.60,
		"emotion": "cold",
	},
}

var current := "default"

var env: Environment
var main_light: OmniLight3D
var pot_light: OmniLight3D
var pot_flicker: PotFlicker
var cat_light: SpotLight3D
var neon_light: OmniLight3D
var neon_label: Label3D
var cat_rig: CatRig3D
var steam: Array[SteamEmitter] = []
var lanterns: Array[OmniLight3D] = []
var soup_mat: StandardMaterial3D
var lantern_mat: StandardMaterial3D
var card_labels: Array[Label3D] = []

var _tween: Tween
var _neon_base := 1.0
var _neon_phase := 0.0
var _neon_noise := FastNoiseLite.new()

func setup(refs: Dictionary) -> void:
	env = refs.get("env")
	main_light = refs.get("main")
	pot_light = refs.get("pot")
	pot_flicker = refs.get("pot_flicker")
	cat_light = refs.get("cat")
	neon_light = refs.get("neon")
	neon_label = refs.get("neon_label")
	cat_rig = refs.get("cat_rig")
	steam.clear()
	for s in refs.get("steam", []):
		if s is SteamEmitter:
			steam.append(s)
	lanterns.clear()
	for l in refs.get("lanterns", []):
		if l is OmniLight3D:
			lanterns.append(l)
	soup_mat = refs.get("soup")
	lantern_mat = refs.get("lantern")
	card_labels.clear()
	for label in refs.get("card_labels", []):
		if label is Label3D:
			card_labels.append(label)
	_neon_noise.seed = 20261126

func apply(key: String, immediate := false) -> void:
	if not MOODS.has(key):
		push_warning("未知氛围 key：%s，回落到 default" % key)
		key = "default"
	current = key
	var cfg: Dictionary = MOODS[key]

	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null

	main_light.light_color = Color(cfg.main_color)
	cat_light.light_color = Color(cfg.cat_color)
	pot_light.light_color = Color(cfg.pot_color)
	_neon_base = cfg.neon_energy

	if pot_flicker != null:
		pot_flicker.set_base_energy(cfg.pot_energy, immediate)
		pot_flicker.set_flicker(cfg.flicker_amp, cfg.flicker_speed, immediate)

	for s in steam:
		s.set_intensity(cfg.steam_alpha, cfg.steam_speed)

	if soup_mat != null:
		soup_mat.albedo_color = Color(cfg.soup_color)
		soup_mat.emission = Color(cfg.soup_color)
		soup_mat.emission_energy_multiplier = cfg.soup_emission

	for l in lanterns:
		l.light_energy = cfg.lantern_energy
	if lantern_mat != null:
		lantern_mat.emission_energy_multiplier = cfg.lantern_glow
	if neon_label != null:
		neon_label.modulate.a = cfg.neon_alpha
	for label in card_labels:
		label.modulate.a = cfg.card_alpha

	if cat_rig != null:
		cat_rig.set_emotion(cfg.emotion, immediate)

	if immediate:
		main_light.light_energy = cfg.main_energy
		pot_light.light_energy = cfg.pot_energy
		cat_light.light_energy = cfg.cat_energy
		neon_light.light_energy = cfg.neon_energy
		env.ambient_light_energy = cfg.ambient
		env.fog_density = cfg.fog
	else:
		_tween = create_tween().set_parallel(true)
		_tween.tween_property(main_light, "light_energy", cfg.main_energy, DURATION)
		_tween.tween_property(cat_light, "light_energy", cfg.cat_energy, DURATION)
		_tween.tween_property(neon_light, "light_energy", cfg.neon_energy, DURATION)
		_tween.tween_property(env, "ambient_light_energy", cfg.ambient, DURATION)
		_tween.tween_property(env, "fog_density", cfg.fog, DURATION)

func _process(delta: float) -> void:
	var cfg: Dictionary = MOODS[current]
	if not cfg.neon_flicker or neon_light == null:
		return
	_neon_phase += delta * 14.0
	var n := _neon_noise.get_noise_1d(_neon_phase)
	var k := clampf(0.5 + 0.6 * n, 0.08, 1.0)
	neon_light.light_energy = _neon_base * k
	if neon_label != null:
		neon_label.modulate.a = 0.30 + 0.70 * k
