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

## 3D 场景的五条硬约定（写下来免得再踩）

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


## 汇报口径

- 绿灯只报 2D 三套：`test_rules` / `test_main_scene` / `test_start_menu`。
- 3D 三套的数字不许出现在「进度」「全部通过」里。

## 变更纪律

- 只改用户点名的地方；「顺手优化」「顺手对齐文案」先问。
- 回退用 `git checkout -- <file>`；不往仓库里写临时脚本。
