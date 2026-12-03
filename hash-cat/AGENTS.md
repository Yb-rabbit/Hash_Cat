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

## 当前身份（别搞错对象）

| 位置 | 身份 |
| --- | --- |
| `scenes/Main.tscn` + 2D 脚本 | 当前主线，唯一在推进的东西 |
| `HotpotPreview.tscn` / `hotpot_preview.gd` / `hotpot_lighting.gd` / `presets/` | 用户正在做的 3D 场景（v7 合并版，灯光已抽成资源）。3D 动画还没加，**不是 AI 的活** |
| `Table3D.tscn` / `Table3DGame.tscn` / `scripts/game3d/**` | 废稿（旧火锅 + 猫）：不碰、不测、不汇报 |
| `F5` / `run/main_scene` | `StartMenu.tscn` → `Main.tscn`（2D），与 3D 无关 |

## 汇报口径

- 绿灯只报 2D 三套：`test_rules` / `test_main_scene` / `test_start_menu`。
- 3D 三套的数字不许出现在「进度」「全部通过」里。

## 变更纪律

- 只改用户点名的地方；「顺手优化」「顺手对齐文案」先问。
- 回退用 `git checkout -- <file>`；不往仓库里写临时脚本。
