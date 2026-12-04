extends Resource
class_name ShotState
## 一条「演出镜头」：用哪台相机、播哪段动画、停多久。
##
## 全部在 Inspector 里改，加镜头不用碰代码：
##   HOUSE3D → Director → shots 数组 → 「新建 ShotState」 → 把相机拖进 camera，
##   填 id / anim / hold 即可。id 就是游戏逻辑里 director.play(&"id") 用的名字。

## 状态名（唯一）。游戏那边调 play(&"player") 就用这个名字。
@export var id: StringName = &""

## 这个状态启用的相机：写相对 Director 的路径，例如 ../Cameras/CamOpponent
## （Node 引用不能存在 Resource 里，所以用路径；Inspector 里点字段右边的小图标能直接挑节点。）
@export var camera_path: NodePath = ^""

## Director 下 AnimationPlayer 里要播的动画名（留空 = 不播，只切相机）。
@export var anim: StringName = &""

## 动画播完（或没有动画）之后停留多少秒；0 = 立刻结束。
@export_range(0.0, 10.0, 0.01, "or_greater") var hold: float = 0.0

## 从上一台机位**连续移动**到这里用多久（秒）。-1 = 用 Director 的 blend_time（默认 0.7）；
## 0 = 硬切（只在真的需要冲击时才填 0，比如最后一击）。
@export_range(-1.0, 3.0, 0.01, "or_greater") var blend: float = -1.0
