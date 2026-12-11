extends Resource
## 火锅店预览的全部灯光 / 观感参数（只有数据，没有逻辑）
##
## 调光不用碰任何代码：
##   1. 在 Godot 的资源管理器里双击
##      res://scripts/scene3d/presets/night.tres
##   2. 检查器里逐项改（颜色点色块，角度单位是「度」，距离单位是米）
##   3. Ctrl+S 保存，重新运行 HotpotPreview.tscn 就能看到
##
## 脚本 scripts/scene3d/hotpot_preview.gd 只读取这份配置，不存任何灯光数值。
## 一个时刻 = presets/ 下的一份 .tres（default 游戏正常样式 / night 暗色时刻）；
## 换时刻：命令行 --preset=名字，或运行时按 P 循环切换。
##
## 参考图（HashCat_Hotpot_Preview_v5_Main.png）的目标亮度：
##   后墙上部 ≈ 62、墙面中段 ≈ 34、墙裙 ≈ 84、桌面 ≈ 103、地板 ≈ 11（0-255）
class_name HotpotLighting

# ================================================================ 1. 环境光与曝光
@export_group("1. 环境光与曝光")

## 背景色。视野里基本看不到（走廊尽头之外就是它），改成纯黑也不影响室内
@export var background_color: Color = Color("#2E2E33")

## 环境光颜色 —— 负责墙面 / 顶棚的「基础亮度」，也是整张图的地基色。
## 别填夜色（#2E2E33）：那样能量给到 0.45 墙面也才 11 级，整屋发黑。
@export var ambient_color: Color = Color("#8C8779")

## 环境光强度。参考图后墙整面约 62 级亮度；调大墙更亮、地板也会跟着亮
@export_range(0.0, 3.0, 0.01, "or_greater") var ambient_energy: float = 0.45

## 色调映射曝光。Blender 那边也是 AgX，1.0 = 基准；压高光就调小
@export_range(0.1, 3.0, 0.01, "or_greater") var exposure: float = 0.68

# ================================================================ 2. 主光：吊灯处朝下的聚光
@export_group("2. 主光（吊灯位置，朝下打）")

## 主光颜色。参考图是偏暖的钨丝灯色
@export var room_light_color: Color = Color("#FFE9C8")

## 主光强度。太大会把墙顶和桌面打过曝
@export_range(0.0, 60.0, 0.05, "or_greater") var room_light_energy: float = 3.2

## 照射距离（米）
@export_range(0.5, 40.0, 0.1, "or_greater") var room_light_range: float = 14.0

## 锥角（度）。55° 能盖住地面和墙脚，又不至于把整面墙顶都直射亮
@export_range(1.0, 89.0, 0.5) var room_light_angle: float = 55.0

## 锥体边缘衰减。<1 边缘更软（不会出现光圈硬边），>1 中心更集中
@export_range(0.05, 8.0, 0.05, "or_greater") var room_light_angle_atten: float = 0.35

## 是否投影。关掉就没有桌子影子（画面会发飘）
@export var room_light_shadow: bool = true

## 投影模糊程度。单一光源时给大一点，不然是硬边黑块
@export_range(0.0, 16.0, 0.1) var room_light_shadow_blur: float = 3.0

## 投影不透明度（0 = 影子全透）。别做到 1.0，桌下要能看出地砖
@export_range(0.0, 1.0, 0.01) var room_light_shadow_opacity: float = 0.75

# ================================================================ 3. 补光：抬地面
@export_group("3. 补光（抬地面 / 桌下，不投影）")

## 总开关。地砖反照率只有 0.077，关掉地板会黑成一片
@export var fill_enabled: bool = true

## 补光强度（补光只照地面，别给大，否则墙面会被抬白）
@export_range(0.0, 20.0, 0.05, "or_greater") var fill_energy: float = 0.8

## 照射距离（米）
@export_range(0.5, 40.0, 0.1, "or_greater") var fill_range: float = 9.0

## 锥角（度）
@export_range(1.0, 70.0, 0.5) var fill_angle: float = 75.0

## 锥体边缘衰减
@export_range(0.05, 8.0, 0.05, "or_greater") var fill_angle_atten: float = 0.5

## 补光的绝对高度（米）。天花板 3.2 m，吊灯灯泡 2.355 m
@export_range(0.5, 3.1, 0.05) var fill_height: float = 2.5

## 相对吊灯的水平偏移（米）。往相机这一侧挪，才不会把顶棚照亮
@export var fill_offset: Vector3 = Vector3(0.0, 0.0, 1.4)

# ================================================================ 4. 洗墙：后墙两盏
@export_group("4. 后墙洗墙（两盏，左右镜像）")

## 总开关。参考图后墙上方有两团自上而下的柔光；不想要就关掉
@export var wash_enabled: bool = true

## 洗墙光颜色
@export var wash_color: Color = Color("#FFF3E0")

## 洗墙强度。给到 14 会在墙上摊出两块死白，6~8 才是柔光柱
@export_range(0.0, 40.0, 0.05, "or_greater") var wash_energy: float = 6.0

## 照射距离（米）
@export_range(0.5, 20.0, 0.1, "or_greater") var wash_range: float = 6.0

## 锥角（度）。20° 光斑直径约 1.1 m，别摊成整面墙
@export_range(1.0, 89.0, 0.5) var wash_angle: float = 20.0

## 锥体边缘衰减。>1 中心集中、边缘收得快（光斑小而柔），<1 会糊成一片
@export_range(0.05, 8.0, 0.05, "or_greater") var wash_angle_atten: float = 2.2

## 两盏相对房间中线的横向偏移（米）。参考图光斑在 x ≈ ±1.1
@export_range(-4.0, 4.0, 0.05) var wash_x: float = 1.15

## 离后墙的进深（米）。越小越贴墙，越大越靠近吊灯（太大光斑会飘）
@export_range(0.0, 3.0, 0.05) var wash_inset: float = 0.7

## 离天花板向下的距离（米）。0.03 = 几乎贴住顶棚，顶棚才不发光
@export_range(0.0, 1.5, 0.01) var wash_drop: float = 0.03

## 光束方向（自动归一化）。(0, -0.86, -0.51) ≈ 往下 59°，贴着墙上部往下扫
@export var wash_dir: Vector3 = Vector3(0.0, -0.86, -0.51)

# ================================================================ 5. 后处理
@export_group("5. 后处理")

## 环境光遮蔽（接触阴影）。关掉墙角 / 桌脚会失去厚重感
@export var ssao_enabled: bool = true

## 遮蔽强度
@export_range(0.0, 4.0, 0.01, "or_greater") var ssao_intensity: float = 1.6

## 遮蔽半径（米）
@export_range(0.1, 4.0, 0.05) var ssao_radius: float = 0.9

## 辉光总开关。灯罩内壁是自发光的，辉光太强会糊成雾
@export var glow_enabled: bool = true

## 辉光强度
@export_range(0.0, 1.0, 0.01) var glow_intensity: float = 0.15

## 辉光起效阈值（HDR）。灯泡自发光是 30 倍，阈值过低会炸白
@export_range(0.0, 4.0, 0.01, "or_greater") var glow_hdr_threshold: float = 1.3

## 雾。房间只有 6×5 m，只用来压一点远处走廊
@export var fog_enabled: bool = true

## 雾色
@export var fog_color: Color = Color("#1A1A22")

## 雾浓度
@export_range(0.0, 0.1, 0.0005, "or_greater") var fog_density: float = 0.005

# ================================================================ 6. 反射
## 没有这一段时，金属 / 玻璃的间接反射 = 采样 background_color 那个纯色，
## 等于「一片均匀灰」—— 弹药盒、炮管、梯子、灯罩、窗玻璃全都没有反射细节。
## 这里给房间放一个 ReflectionProbe（只喂 specular，不增加任何漫反射亮度），
## 再开屏幕空间反射补动态细节。
@export_group("6. 反射（金属 / 玻璃的环境反射）")

## 反射探针总开关。关掉后金属会退回「只有直射高光 + 一片纯色」的样子
@export var reflect_enabled: bool = true

## 探针包围盒尺寸（米）。必须把整个房间包进去：地板 y=0 → 天花板顶 y=3.4。
## 早先给 6×3×6 时盒子上沿只到 2.6，天花板（3.2）落在盒子外面，拿不到反射。
@export var reflect_size: Vector3 = Vector3(6.4, 3.6, 5.6)

## 探针离天花板向下的距离（米）。天花板 3.2 m → 1.6 得到 y=1.6，
## 盒子正好 −0.2 … 3.4，地板和天花板都在里面。
@export_range(0.1, 3.0, 0.05) var reflect_drop: float = 1.6

## 室内模式：探针**只在包围盒内**生效（true），还是当成影响全场的光源（false）。
## 必须保持 true。实测（HOUSE3D 玩家机位，0-255 感知亮度，桌面 / 墙裙 / 上墙）：
##   true  → 116.3 / 123.5 / 103.2（与不放探针一致，只给盒内金属补反射）
##   false →  43.9 /  61.4 /  54.8（整屋按房间那张暗 cubemap 重算，像「灯全灭了」）
## 原因是 Godot 的 interior=false 会把这个探针变成「全场反射源」，
## 把环境光算出来的高亮 specular 整个换成房间自己的暗图。别翻。
@export var reflect_interior: bool = true

## 探针兜底位置（找不到 CEILING 时用）。x/z = 房间中线，y = 视高附近
@export var reflect_origin: Vector3 = Vector3(0.0, 1.3, 0.0)

## 探针捕捉时是否算阴影。开着反射里的明暗关系才正确，首帧多几毫秒
@export var reflect_shadows: bool = true

## 盒子边缘的过渡距离（米）。0 = 硬切，房间内看不到边界问题，1.0 足够
@export_range(0.0, 4.0, 0.05) var reflect_blend_distance: float = 1.0

## 屏幕空间反射。补探针拍不到的动态细节；关闭后只剩探针的静态反射
@export var ssr_enabled: bool = true

## SSR 最大步进数。越大越准也越贵，720p 给 48 够用
@export_range(8, 128, 1) var ssr_max_steps: int = 48

