# 道具模型（往这里丢 glb，代码不用改）

一个道具一个文件，**文件名 = 规则层的 id**（别改名：存档 / 测试 / 台词全用它）。
目前还没有真模型，桌上显示的是色块（`house_items.gd` 的 `COLORS`）。

| 文件 | id | 中文 | 规则作用 |
|---|---|---|---|
| `tissue.glb` | `tissue` | 纸巾 | 下一枪伤害 +1（打自己也加） |
| `gum.glb` | `gum` | 风味口香糖 | 回 1 血 |
| `butter.glb` | `butter` | 黄油 | 对方整个回合被跳过 |
| `gloves.glb` | `gloves` | 手套 | 看当前这发真假（只有你知道） |
| `red_cross.glb` | `red_cross` | 大红叉 | 弹出当前这一发 |
| `sausage.glb` | `sausage` | 火腿肠 | 新鲜翻成过期 |
| `headphones.glb` | `headphones` | 耳机 | 揭示剩余某一条 |

## 尺寸（按桌面槽位实测，超了会和邻格打架）

```
槽位间距 x = 0.135 m      现在的色块 = 0.064 × 0.089 m
单件上限：宽 ≤ 0.11、深 ≤ 0.15
推荐：    宽 0.05~0.09、深 0.05~0.12、高 0.03~0.08
```

- 特别小的（口香糖、大红叉）**连底座一起做成 ≥ 0.05 宽**，不然远看是一个点
- 高度 ≤ 0.08：相机在桌上 0.34 m 处俯视，太高的会挡住自己后面的格

## 原点 / 朝向 / 材质

- **原点 = 底面中心**（物件和桌面的接触点放在 (0,0,0)）→ 代码加一个 lift 就落到桌上，不陷不悬
- **+Z 朝桌子远端**（猫在 −Z），也就是「正面」朝玩家
- **给一点自发光**（emission 0.3~0.5）或把 albedo 提亮：屋里灯会被压到 0.5 倍，纯 albedo 会糊黑
- glb 里只要网格 + 材质，**别带相机 / 灯光 / 动画 / 骨骼**

## 丢进来之后

在 `scripts/scene3d/house_items.gd` 的 `MODELS` 里加一行（填了优先于色块）：

```gdscript
const MODELS := {
	"tissue": preload("res://assets/items/tissue.glb"),
}
```

尺寸不对就调 `MODEL_SCALE`（统一乘一个系数，别回去改模型）。

## 一次看全部七件

```
godot --path . res://scenes/HOUSE3D.tscn -- --debug-items --auto-entry
```

（`--auto3d` 会自己签约，`--skip-contract` 直接跳过合同）
