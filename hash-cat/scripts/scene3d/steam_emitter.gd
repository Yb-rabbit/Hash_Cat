class_name SteamEmitter
extends GPUParticles3D
## 蒸汽：白色半透明 billboard 粒子，缓慢上升。
## 柔边贴图由 GradientTexture2D 在代码里生成 —— 不引入任何图片素材。

var puff_size := 0.24
var base_alpha := 0.30
var particle_material: StandardMaterial3D

func setup(p_puff_size := 0.24, p_amount := 40, p_lifetime := 2.6) -> void:
	puff_size = p_puff_size
	amount = p_amount
	lifetime = p_lifetime

func _ready() -> void:
	if draw_pass_1 == null:
		_configure()

func _configure() -> void:
	local_coords = false
	preprocess = 0.6
	visibility_aabb = AABB(Vector3(-0.8, -0.3, -0.8), Vector3(1.6, 2.4, 1.6))

	var quad := QuadMesh.new()
	quad.size = Vector2(puff_size, puff_size)
	particle_material = _make_material()
	quad.material = particle_material
	draw_pass_1 = quad

	process_material = _make_process_material()
	emitting = true

func _make_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _make_soft_dot()
	mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	mat.disable_receive_shadows = true
	return mat

func _make_process_material() -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.14
	pm.direction = Vector3.UP
	pm.spread = 25.0
	pm.initial_velocity_min = 0.06
	pm.initial_velocity_max = 0.14
	pm.gravity = Vector3(0.0, 0.03, 0.0)
	pm.scale_min = 0.5
	pm.scale_max = 1.3
	pm.color = Color(1.0, 1.0, 1.0, 1.0)
	pm.color_ramp = _make_fade_ramp()
	pm.lifetime_randomness = 0.35
	return pm

## 径向渐变：中间实、边缘透明，避免出现「白方块」。
static func _make_soft_dot() -> GradientTexture2D:
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0.95))
	grad.add_point(0.45, Color(1, 1, 1, 0.35))
	grad.set_color(grad.get_point_count() - 1, Color(1, 1, 1, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 64
	tex.height = 64
	return tex

## 生命期内淡入淡出。
static func _make_fade_ramp() -> GradientTexture1D:
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0.0))
	grad.add_point(0.28, Color(1, 1, 1, 1.0))
	grad.add_point(0.62, Color(1, 1, 1, 0.75))
	grad.set_color(grad.get_point_count() - 1, Color(1, 1, 1, 0.0))
	var tex := GradientTexture1D.new()
	tex.gradient = grad
	tex.width = 128
	return tex

## 氛围切换：alpha 控制浓淡，speed 控制上升快慢（乖巧态更旺）。
func set_intensity(alpha: float, speed := 1.0) -> void:
	base_alpha = alpha
	if particle_material != null:
		particle_material.albedo_color = Color(1.0, 1.0, 1.0, clampf(alpha, 0.0, 1.0))
	speed_scale = speed
