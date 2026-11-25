# 恶猫转盘（Hash_Cat）

Godot 4.7 纯脚本实现的双猫俄罗斯轮盘：一把 6 发装 2 发实弹的「哈气枪」，双方各 3 点血，
轮流选择「哈对方 / 哈自己」，三局两胜。AI 透视弹序，玩家只能靠读它的演出（文案 + 表情）反推真假。

美术全部是几何占位节点（Polygon2D / Label / ColorRect / Panel），**不使用图片、动画、音效、shader**；
唯一的外部资源是 `theme/cat_theme.tres` 里的 `SystemFont`（用于中文显示）。

## 运行

```powershell
# 用配置好的 Godot 可执行文件直接跑项目
& $env:GODOT_PATH --path .
```

或用 Godot 编辑器打开本目录，按 F5（主场景 `res://scenes/Main.tscn`）。

窗口 1280×720，`canvas_items` 拉伸。

## 规则速查

- 单局：血量 3，弹匣 6 发 / 实弹 2 发，位置随机；双方只看得到剩余数量，不知道顺序。
- 结算：实弹 → 中枪方 -1 且换人；虚弹 → 换人（哈自己则本方继续）。
- 弹匣打空无人死 → 原地重装，行动权按结算表结果保留。
- 血量 ≤ 0 → 该局结束；比分先到 2 → 终局。
- 道具（不消耗行动权，用完仍须开枪）：
  - 猫眼窥视：偷看当前弹（仅自己可见）
  - 猫薄荷：当前弹作废弹飞（真假不明）
  - 舔毛：回 1 血（上限 3）
  - 纸箱扣：对手跳过下回合
- 道具规则：每次装填双方各抽 2~3 件，跨局内重装累积，**总数上限 6**，超出丢弃；同名不能连续使用；
  局间（血量重置）清空后重抽。

## 目录结构

```
project.godot
theme/cat_theme.tres       # SystemFont 中文字体
scenes/Main.tscn           # 唯一场景，根节点挂 main.gd
scripts/
  rules.gd                 # 常量 / 枚举 / 随机源（纯静态，无节点）
  loader.gd                # 弹匣生成、道具抽取与超限丢弃
  battle.gd                # 单局状态机（RefCounted + 信号，零节点耦合）
  ai.gd                    # 血量-预算表决策
  tell.gd                  # 演出文案表 + 诈术替换
  match.gd                 # 三局两胜流程与局分
  main.gd                  # 流程编排（读文案停顿、AI 回合循环）
  ui/cat_view.gd           # 几何猫 + 5 种表情
  ui/battle_ui.gd          # 血条 / 弹匣 / 道具 2×3 / 遮罩
tests/test_rules.gd        # headless 规则自检
```

规则层（`rules/loader/battle/ai/tell/match`）不引用任何 Node，可脱离场景树单独测试。

## 测试

```powershell
# 规则自检（退出码 0 = 全绿）
& $env:GODOT_PATH --headless --path . --script res://tests/test_rules.gd

# 无头全流程冒烟：自动打两场 BO3（含结算遮罩、换局、重开），完成后自动退出
& $env:GODOT_PATH --headless --path . --autoplay
```

`tests/test_rules.gd` 覆盖：装填结构、四格结算表、局终优先级、局内重装行动权、
窥视/猫薄荷/纸箱扣、同名限制与道具上限、A1′ 累积与局间清空、AI 预算表边界、
诈术率抽样、1000 局自动对战不变量。

## 调参位置

- 数值（血量 / 弹匣 / 道具上限 / 抽池）：`scripts/rules.gd`
- AI 风险阈值 `GAMBLE_THRESHOLD`、诈术率 `BETRAY_RATE`：`scripts/rules.gd`
- 演出文案（5 表情 × 4 条）与意图映射：`scripts/tell.gd`

## 验收四问（≥2 成立即通过）

1. 笑了吗
2. 开枪前紧张吗
3. 在读演出还是只算数学
4. 残血时感到选择变少了吗
