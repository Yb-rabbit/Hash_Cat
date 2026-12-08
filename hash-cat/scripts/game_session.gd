extends RefCounted
## 跨场景的一点点状态：玩家在开始页选了哪个模式。
## 用 static var 就够了（Godot 4 静态变量随脚本常驻，换场景不丢），不必注册 autoload。
## 用法：`const GameSession = preload("res://scripts/game_session.gd")` 然后读写 `GameSession.mode`
##（故意不写 class_name：那样要靠编辑器的全局类缓存，headless / 新克隆上可能还没生成。）
## 对局入口（main.gd）的优先级：命令行 --endless / --classic > 这里 > 经典。

static var mode: int = RunRules.Kind.CLASSIC

## 入局编号：开场教程里玩家"报"的那个数（1~6）。
## 纯装饰 + 记号：教程铭牌、3D 醒来那句「#N」、结算终端都用它，**不参与任何规则**。
static var serial: int = 0

