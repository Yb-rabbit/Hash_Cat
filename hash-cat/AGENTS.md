# 恶猫转盘 · 协作约定（给 AI，也给未来的自己）

## 铁律：2D 验证通过之前，一个字都不许改进 3D

用户 2D 侧（道具实现 + 动画思路）亲自验证通过、并明确说出「2D 过了」之前，以下操作一律禁止，
即使是「顺手的小修」也不行：

- 改 `scripts/game3d/**`
- 改 `scripts/scene3d/**`（含 `presets/*.tres` 灯光预设）
- 改 `scenes/Table3D.tscn`、`scenes/Table3DGame.tscn`、`scenes/HotpotPreview.tscn`
- 改 `assets/hotpot/**`（v5 / v7_merged 模型与烘焙图）
- 跑 3D 自检（`test_scene3d` / `test_game3d` / `test_game3d_scene`），更不许把它们的数字当进度汇报
- 在 README 或任何文档里描述、改写 3D 现状

需要 3D 信息时只能**只读**：可以看、可以答问，不许落笔。

违例判定：`git status --porcelain -- scripts/game3d scripts/scene3d scenes assets/hotpot`
里出现上述任何路径即违规，立刻 `git checkout -- <file>` 退回，并在汇报里说明。

例外只有一种：**用户点名要求的具体范围**（例如 2026-12-04「把 Preview 做成 HOUSE3D、开始页模块化」）。
按点名范围动，动完立刻停，不顺手扩到别的 3D 文件。

## 当前身份（别搞错对象）

| 位置 | 身份 |
| --- | --- |
| `scenes/Main.tscn` + 2D 脚本 | 当前主线，唯一在推进的东西 |
| `scenes/HOUSE3D.tscn` | 用户在 Godot 里亲手摆的 3D 演出场景（房间 + 灯 + 相机 + Props + Director 状态机）。**改它之前只读**，除非用户点名 |
| `HotpotPreview.tscn` / `hotpot_preview.gd` / `hotpot_lighting.gd` / `presets/` | 旧的 3D 预览（自由飞行 / 数字键切机位 / 出图工具）。HOUSE3D 就是从它烘出来的，现在留作对照 |
| `scenes/menu/*.tscn` + `StartMenu.tscn` | 开始页三页各自一个文件（MainPage / ModePage / SettingsWindow / Pill），样式全在 `theme/start_menu.tres` 的类型变体里 |
| `Table3D.tscn` / `Table3DGame.tscn` / `scripts/game3d/**` | 废稿（旧火锅 + 猫）：**连读都不读**，不碰、不测、不汇报 |
| `F5` / `run/main_scene` | `StartMenu.tscn` → `Main.tscn`（2D），与 3D 无关 |

## 3D 场景的六条硬约定（写下来免得再踩）

- **`Room` 必须是 glb 的纯净实例**：不要把它变成「可编辑子节点」再 `pack()`——
  那样 Godot 会把整套材质/网格复制进 tscn（实测 113 KB + 一份 `MAT_Bulb` 副本），
  贴图从此跟 glb 脱钩。要 override 就在 tscn 里手写几行（见下）。
- 吊灯零件 `LAMP_BULB / LAMP_CAP / LAMP_CORD / LAMP_RIM / LAMP_SHADE / LAMP_SHADE_IN`
  在 HOUSE3D 里有 6 条手写 override `cast_shadow = 0`（它们是 `Room` 的子节点，只写这一个属性）。
  删了它们，灯罩会把主光整个罩住、整屋发暗一半。
- **桌面道具只投影规则层**：桌上有什么永远等于 `Battle.items[side]`。
  改桌上内容只准调 `CardsView.sync_hand(side, ids, layout)`（`fan` / `deal` / `hold`），
  玩家和猫走**同一条 diff + 同一份收牌动画**。
  `set_hand` / `fly_to_row` / `spread` / `consume` 只给测试和手工调试——
  流程里直接调它们会绕过 diff，重演「牌用了不消失 / 一闪一闪 / 双份重建」那套（2026-12-06 踩过）。
- **血量和道具一样只投影**：计分板上的数字永远等于 `Battle.hp`。
  改了血之后调 `HouseGame._sync_hp(pop)` —— diff 过的，没变化就一个字节都不写，
  所以可以随便当兜底调（`_present_turn` 每回合都调一次）。
  口香糖是唯一会改血的道具，它走 `present_gum`：低头 → 歪着头嚼 → 切到计分板机位 →
  **数字这时才涨** → 回座位。回调在镜头到位之后，不许趁低头偷偷改
  （2026-12-06：牌收走了、血还是 1，就是因为只接了道具没接血量）。
- **`Rules.Target` 和 `Rules.Side` 不许直传**：两套枚举都是 0/1，含义正好相反
  （`Target { ENEMY=0, SELF=1 }` 是屏幕上那个圈，`Side { PLAYER=0, AI=1 }` 是座位 / 血量 / 牌）。
  想从「哪一侧」得到「哪个目标环」，只准调 `Rules.ring_of(side)`，别在调用点再算一遍。
  直传的两种错法（2026-12-06 两种都被报上来了）：打中对面 → 白环锚在玩家座位、
  在相机背后被 `is_position_behind` 裁掉，屏幕上什么都没有；被猫打中 → 白环炸在对面的椅子上。
- **翻转 / 揭示类道具不许在公开通道给结果**：火腿肠是**双射**（新鲜↔过期一一对应），
  所以「翻完给你看结果」=「顺便告诉你原来是什么」= 白送一次手套。
  判定权在 `Battle`：`_flip_current()` 只在「翻之前就已经知道原值」
  （`knows_current[actor]` 且 `known_suit[actor]` 真的对得上）时才写新值，否则保持 -1。
  演出层只许读 `known_suit` / `known_pos`（规则层授权给你的那份），**不许调 `current_suit()` 现查**；
  不知道时演 `lamp_private(i, -1, …)` —— 中性白，一个颜色都不给。
  **灯的语义只许用亮度和颜色，永远不许改 `scale`**（玩家原话：「灯被搞得一直动、看不懂」）。
  尺寸变化读不出任何信息，只会让人觉得灯在报错；灯珠大小只属于场景里手摆的那个值，
  `house_scoreboard.gd` 的灯珠代码里一个 `.scale` 都不许出现（`test_house3d` ⑪ 有断言守着）。
  `lamp_private` / `lamps_glitch` 都**绝不写 `_lamp_state`**：
  `first_lit()` / `lit_count()` 一乱，下一发就会点亮错误的灯（就是「手套不能 lamp_off」那条）。
  对面用私知时：**镜头一动不动**（不转头、不换机位、不位移），只让整排灯「故障」一下
  （`lamps_glitch` 亮度随机乱跳），不给颜色、不给是哪一颗、不碰尺寸。
  替玩家做一个「低头看板子」的动作会让人晕 3D，而且画面上是读不出来的结果，
  只会变成挫败（「它知道了什么？我为什么看不见？」）。
- **牌的尺寸只有一个来源：标记块 × `card_scale`**。`house_items._prep_model()` 按传入的
  `size` 做归一化（`minf` 等比缩到塞得进格子）；`MODEL_SCALE` 只是「没给 size」时的兜底。
  glb 是手摆的，7 种原始尺寸差 1.5~2.9 倍（实测 0.10~0.19 宽），**只乘一个固定系数必炸**：
  一手牌大小悬殊、互相压叠、越出格子 —— 玩家说的「发牌看着乱」就是这个。
  另外：**`node.transform = xf` 会把 `scale` 抹成 1**（xf 是单位基），所有落位/抬手/飞行
  必须走 `house_cards._fit(node, xf)`；`test_house3d` / `stage_lab` 的 `deal_size` 有断言守着。
- **幕与幕之间必须互斥**。换局/重开要把上一局还在跑的协程作废，两个代际号都要 +1：
  `_gen`（本轮）和 `_deal_serial`（发牌）。只用 `_gen` 挡不住 —— `_wait_placed()` 是**轮询
  桌面状态**的，下一局 `_begin_round()` 的 `clear_all()` 会把中间那堆清空，上一局卡住的
  协程就被「假放行」，接着复位 `_dealing`/`_busy` 并往新一局的演出里插一次 `present_turn`
  （日志实录：第 2 局的「幕=发牌」「轮到你」打在第 3 局的「第 3 局开始」之后）。
- **不许静默跳过一幕**。规则上真的没有东西可演（经典第 1 局空桌）也要演出来并说一句
  （`present_empty_table()` + `no_items` 台词）—— 桌上一片空、屏幕上一片静，玩家只会
  认为「道具没发出来」。
- **新增任何一幕，必须同时在 `tests/stage_lab.gd` 里加一段**（能单跑 `--only=n`、有属于它
  自己的断言）。`test_house3d` 是整串回归底线，`stage_lab` 是放大镜，两个都要绿。


## 汇报口径

- 绿灯只报 2D 三套：`test_rules` / `test_main_scene` / `test_start_menu`。
- 3D 三套的数字不许出现在「进度」「全部通过」里。

## 变更纪律

- 只改用户点名的地方；「顺手优化」「顺手对齐文案」先问。
- 回退用 `git checkout -- <file>`；不往仓库里写临时脚本。
