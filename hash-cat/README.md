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

或用 Godot 编辑器打开本目录，按 F5（主场景是 3D 可玩场景 `res://scenes/Table3DGame.tscn`）。

窗口 1280×720，`canvas_items` 拉伸。

## 3D 灰盒（独立场景）

按《哈希 · 场景氛围对照表（灰盒版）》搭的第二套表现层：深夜火锅摊、8 格静态托盘、对视的猫。
**它与 2D 流程完全独立**，所有几何体都在代码里生成，不引入图片 / 音频 / shader。
玩法场景会把它的调试键关掉（`diorama.debug_input = false`），单独跑时仍然可用。

```powershell
# 直接看 3D 灰盒
& $env:GODOT_PATH --path . res://scenes/Table3D.tscn

# 截一张图后自动退出（路径任意；可加 --mood=debt|sweet|focus、--turn=1）
& $env:GODOT_PATH --path . res://scenes/Table3D.tscn -- --shot=./shots/01_mood_default.png
```

运行时按键：`1` 默认 / `2` 疯批（同时触发 `account_recorded`）/ `3` 乖巧 / `4` 只留锅光 /
`C` 猫特写 / `空格` 辣菜揭晓 / `X` 水菜揭晓。

## Blender 场景预览（独立场景，美术验收用）

把 Blender 里那间火锅店（`HashCat_Hotpot_Scene_v5.blend`：西墙开窗 + 米黄墙面）整体导成
`assets/hotpot/HashCat_Hotpot_v5.glb`，在 Godot 里实时走一遍看比例和颜色。
**只读美术数据，不参与任何玩法逻辑**；场景里的 4 台相机和那条 5.2 s 运镜都来自 Blender 原文件。

材质是**烘焙贴图**：Blender 里 8 个材质的反照率是噪波 / 砖墙节点驱动的，glTF 带不走节点图，
所以导出脚本（Blender 项目里的 `HashCat_Hotpot_v5_bake_export_glb.py`）把它们各烘成一张图集，
Godot 侧直接用 glb 自带的材质，不再补平色。灯光相反：glb **不带灯**，脚本在这里放**一盏球光**
（吊灯灯泡的位置），投影柔化，四角自然压暗。

```powershell
# 打开预览场景（F6）
& $env:GODOT_PATH --path . res://scenes/HotpotPreview.tscn

# 截三张验收图后自动退出（窗口必须是正常大小，最小化窗口不渲染、截不出图）
& $env:GODOT_PATH --path . res://scenes/HotpotPreview.tscn -- --shot=./shots/hotpot_main.png --still --cam=player
& $env:GODOT_PATH --path . res://scenes/HotpotPreview.tscn -- --shot=./shots/hotpot_window.png --still --cam=window
```

运行时按键：`右键拖动` 转头 / `WASD` 平移 / `Q E` 升降 / `Shift` 加速 / `滚轮` 变焦 /
`C` 飞行↔步行切换（步行有碰撞，撞墙会被挡住） /
`1` 主构图 `2` 门口 `3` 俯瞰 `4` 西窗 `5` 运镜起点 / `F` 播放 Blender 里的相机运镜 / `H` 提示条。

CLI：`--cam=player|entry|overview|window`、`--frame=N`（取运镜第 N 帧的机位）、
`--energy=` `--ambient=` `--exposure=`（现场调光，默认值见 `hotpot_preview.gd` 顶部常量）。

> 三个坑已经踩平了，改之前先看注释：
> ① glTF 只能带贴图或平色，程序化材质必须烘（`HashCat_Hotpot_v5_bake_export_glb.py`）；
> ② Godot 4.7 读不了 Blender 存的 JPEG，烘焙图一律存 **PNG**；
> ③ 那盏球光**不能放在天花板**——正上方就是吊灯灯罩（`LAMP_SHADE` 半径 0.36 m），会被整个挡住，
> 所以取 `LAMP_BULB` 的位置 `(0, 2.355, 0)`。另外 `CAM_Player` 的静止位姿是运镜起点（走廊），
> 主构图要 `seek(59/24)` 取。
> 详细参数对照见 Blender 项目里的 `HashCat_Hotpot_BlenderToGodot_参数对照表.md` §11。

## 3D 玩法层：恶猫转盘（P0 逻辑）

与上面的 2D 轮盘是两套玩法，共用同一张桌子；P0 只落**纯逻辑**（`scripts/game3d/`，零节点引用）。

- 装 6 盘：每轮从 3 / 4 / 5 里随机抽辣数，**比例公开、顺序隐藏**；水盘是解辣位。
- 加热：辣 +2、水 −1，上限 4 → 满 4 出局，一局定胜负（无计时、无 BO3）。
- 回合：**调味**（可用 0~N 张牌，不占行动）→ **投喂**（自己吃 / 夹给它，唯一占行动的操作）。
- 自己吃到水 → 额外回合；6 盘吃完 → 自动重装并各抽 1 张。
- 调味盖「黑黄封条」：封条公开、内容私知；同一盘最多 1 张封条。
- 空盘只做证据：**吃掉的**盘子进受方空盘叠（谁吃几个数得清），**撤掉的**盘子直接被端走、不进叠。
- 加菜 = 从锅后两只罐（本局固定 1 辣 1 水）取一只扣碗插队尾，最多 2 次；辣数因此只是一个**有界区间**：
  只加 1 只扣碗是 `[辣, 辣+1]`，加满 2 只则精确（必是 1 辣 1 水）。
- 回锅 = 挑一只已吃盘放回队尾，**辣/水对双方公开**（吃过就是公开信息），绝不再「变回未知」；
  盘数、辣数、水数三者始终守恒（`invariant_ok()`）。
- 情绪账本：`E = 恩 − 怨`，`E ≤ −4` 进疯批、`E ≥ −2` 退出；`E ≥ +2` 进乖巧、`E ≤ 0` 退出（迟滞）。

道具全部数据驱动：`data/cards/*.tres` 描述牌面 + 目标 + 效果算子 + 演出 key，状态机不认识具体牌名。
新增一张道具 = 加一个 `.tres`（或一行 `CardDB.register()`），不用改 `battle3d.gd`；
只有要加**新效果**时才动 `effects.gd` + `Battle3D._execute()`。

```powershell
# 重新生成内置 11 张道具（源表在 tools/make_cards.gd 的 BUILTIN）
& $env:GODOT_PATH --headless --path . --script res://tools/make_cards.gd

# 玩法自检：道具表 / 装盘 / 上火 0-2-4 / 白赚回合 / 封条覆盖 / 私知 / 撤盘换位 / 200 局自动对局
& $env:GODOT_PATH --headless --path . --script res://tests/test_game3d.gd
```

## 3D 可玩场景（P2：信息全部上桌，没有 HUD 数字）

把玩法层接到灰盒桌子上：`scenes/Table3DGame.tscn`（根节点挂 `table3d_game.gd`）里实例化
`Table3D.tscn`。**现在按 F5 跑的就是它**，2D 版用 `--path . res://scenes/Main.tscn` 单独启动。

托盘是**静态**的：8 个凹位一字排开，从**左到右**就是队列顺序（前 6 格是这一弹匣，最后 2 格留给加菜）。
金环套住的那一格 = 下一盘要吃的；靠近你这一侧的那盏小铜灯亮着 = 该你动筷，灯挪到对面 = 猫在动筷。

桌上没有任何说明文字，所有信息都是能被数出来的实物：

| 信息 | 桌上的东西 |
| --- | --- |
| 这一盘要吃了 | 托盘上的**金环** + 前沿的**小铜灯** |
| 动过手（封条） | 盘面一条**黑黄胶带** |
| 加菜来的未知盘 | 一只**倒扣的碗**盖住盘子（起菜时抬起来） |
| 你自己知道的内容 | 盘沿上的**小辣椒**（辣）/ **水珠**（水） |
| 还剩几辣 / 几水 | 锅左边**辣签筒**、右边**水签筒**里立着的签子根数 |
| 还能加几次菜 | 锅后两只**加菜罐**：盖子躺着 = 这只开过了 |
| 双方上火 | 左右各一只**上火碟**，碟里几颗辣珠 = 上了几分火（4 格） |
| 双方吃了几盘 | 左右各一叠**空盘**，一只一只数得清 |

HUD 只剩「能点的地方」：手牌按钮、`自己吃 / 夹给它`、出错时的一行提示、结束横幅。

| 操作 | 键 |
| --- | --- |
| 自己吃 | `空格` |
| 夹给它 | `回车` |
| 用第 1~4 张手牌 | `1` ~ `4`（或点按钮） |
| 重开 | `R` |

```powershell
# 直接进玩法（等价于 F5）
& $env:GODOT_PATH --path . res://scenes/Table3DGame.tscn

# 截图：--demo 先打一张辣椒（封条 + 私知筹码）；--demo2 再开一罐加菜并点两颗上火
& $env:GODOT_PATH --path . res://scenes/Table3DGame.tscn -- --shot=./shots/p2_tray.png --demo
& $env:GODOT_PATH --path . res://scenes/Table3DGame.tscn -- --shot=./shots/p2_jar.png --demo2

# 可玩场景自检：托盘 / 封条 / 扣碗 / 私知筹码 / 空盘落地 / 出局 / 重开 / 猫的回合
& $env:GODOT_PATH --headless --path . --script res://tests/test_game3d_scene.gd
```

分层：`battle3d.gd` 只算规则（零节点）；`props3d.gd` 把公开数字摆成实物；`tray3d.gd` 只管托盘几何与行动灯；
`presenter3d.gd` 把事件流翻成一条**串行**的节拍队列（上菜 0.55 / 揭晓 0.45 / 反应 0.45 / 入叠 0.40 …），
调用方 `play()` 之后不用等，也不会两段动画叠在一起；`table3d_game.gd` 只管输入与那几个按钮。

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
scenes/Main.tscn           # 2D 主场景（独立），根节点挂 main.gd
scenes/Table3D.tscn        # 3D 灰盒场景（独立），根节点挂 diorama.gd
scenes/Table3DGame.tscn    # 3D 可玩场景（run/main_scene）= Table3D + HUD
scenes/HotpotPreview.tscn  # Blender 火锅店 v5 的实时预览（独立，只读美术数据）
assets/hotpot/             # HashCat_Hotpot_v5.glb（152 节点 / 16 灯 / 4 相机 / 1 条运镜）
scripts/
  rules.gd                 # 常量 / 枚举 / 随机源（纯静态，无节点）
  loader.gd                # 弹匣生成、道具抽取与超限丢弃
  battle.gd                # 单局状态机（RefCounted + 信号，零节点耦合）
  ai.gd                    # 血量-预算表决策
  tell.gd                  # 演出文案表 + 诈术替换
  match.gd                 # 三局两胜流程与局分
  main.gd                  # 流程编排（读文案停顿、AI 回合循环）
  scene3d/diorama.gd       # 3D 总装：桌 / 锅 / 静态托盘 / 猫 / 灯 / 截图 CLI
  scene3d/cat_rig_3d.gd    # 几何猫 + 与 CatView 同一套表情 key
  scene3d/mood_controller.gd # 默认 / 疯批 / 乖巧 / 只留锅光
  scene3d/tray3d.gd        # 静态托盘：8 格凹位 / 金环 / 行动灯
  scene3d/props3d.gd       # 公开账本实物：辣水筒 / 加菜罐 / 上火碟
  scene3d/turntable.gd     # 旧的转盘（P2 起玩法不再用，保留给灰盒实验）
  scene3d/pot_flicker.gd   # 锅光噪声闪烁
  scene3d/steam_emitter.gd # 代码生成柔边贴图的蒸汽
  scene3d/plate_stack.gd   # 空盘叠（公开证据）
  scene3d/hotpot_preview.gd # Blender v5 场景预览：环境 / 材质修正 / 自由飞行 / 运镜回放
  ui/cat_view.gd           # 几何猫 + 5 种表情
  ui/battle_ui.gd          # 血条 / 弹匣 / 道具 2×3 / 遮罩
  game3d/effects.gd        # 效果算子表（set_content / mark_seasoned / insert_plate …）
  game3d/card_spec.gd      # 一张道具的数据（Resource）
  game3d/card_db.gd        # 注册表：register / load_all / get_card / can_apply
  game3d/battle3d.gd       # 3D 玩法状态机（6 盘 / 上火 / 封条 / 投喂）
  game3d/ledger3d.gd       # 情绪账本 E = 恩 − 怨（带迟滞）
  game3d/ai3d.gd           # 只看公开信息的恶猫决策
  game3d/presenter3d.gd    # 事件流 → 3D 节拍（封条 / 扣碗 / 私知筹码 / 飞盘入叠）
  game3d/table3d_game.gd   # 可玩场景：输入 + 按钮条 + 猫的回合循环
data/cards/*.tres          # 11 张内置道具（由 tools/make_cards.gd 生成）
tools/make_cards.gd        # 内置道具源表 → .tres
tests/test_rules.gd        # headless 规则自检
tests/test_scene3d.gd      # headless 3D 灰盒结构自检
tests/test_game3d.gd       # headless 3D 玩法自检（P0）
tests/test_game3d_scene.gd # headless 3D 可玩场景自检（P1）
shots/p2_tray.png          # 可玩场景截图（--shot --demo 生成）
shots/p2_nohud.png         # 关掉 2D 层后的验收图（--shot --demo2 --nohud 生成）
```

规则层（`rules/loader/battle/ai/tell/match`）与玩法层（`game3d/*`）都不引用任何 Node，
可脱离场景树单独测试。

## 测试

```powershell
# 规则自检（退出码 0 = 全绿）
& $env:GODOT_PATH --headless --path . --script res://tests/test_rules.gd

# 无头全流程冒烟：自动打两场 BO3（含结算遮罩、换局、重开），完成后自动退出
# 主场景已是 3D 玩法，2D 冒烟要显式指定场景
& $env:GODOT_PATH --headless --path . res://scenes/Main.tscn --autoplay

# 3D 灰盒结构自检（尺度 / 同材质盘子 / 表情 / 三套灯光 / 揭晓）
& $env:GODOT_PATH --headless --path . --script res://tests/test_scene3d.gd

# 3D 玩法逻辑自检（P0）
& $env:GODOT_PATH --headless --path . --script res://tests/test_game3d.gd

# 3D 可玩场景自检（P1：HUD / 手牌 / 封条 / 私知 / 出局 / 重开 / 猫的回合 / 打完整局）
& $env:GODOT_PATH --headless --path . --script res://tests/test_game3d_scene.gd
```

四套脚本共 254 项检查，全部退出码 0 表示绿灯：
`test_rules` 76 / `test_scene3d` 60 / `test_game3d` 88 / `test_game3d_scene` 30。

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
