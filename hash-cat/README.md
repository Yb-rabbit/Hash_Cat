# 恶猫转盘（Hash_Cat）

Godot 4.7 纯脚本实现的双猫俄罗斯轮盘。**2D 版已升级到《恶魔轮盘》（Buckshot Roulette）基线**：
经典三局制（首局生命固定 2、第 2 局 4、第 3 局 6），外加一个**无尽模式**（首轮 3，之后 2~5 浮动）；
每次装填 2~8 条「薄荷」（新鲜 = 空包弹 / 过期 = 实弹），道具 **第 1 局一张不发 → 第 2 局四张 → 第 3 局七张**，
三局全胜才算通关。3D 版仍是独立的「火锅盘」玩法。

美术全部是几何占位节点（Polygon2D / Label / ColorRect / Panel），**不使用图片、动画、shader**；
外部资源是两个主题文件（`theme/cat_theme.tres` 的全局 `SystemFont`、`theme/start_menu.tres` 的开始页样式）、
一份音频总线布局（`audio/default_bus_layout.tres`：`Master ← Music / SFX`），以及 `audio/sfx/*.wav`。
**音效已经接上**（命中 / 空炮 / 装填 / 换弹 / 点击等，`AudioStreamPlayer` 走 `SFX` 总线，`tests/test_sfx.gd` 守着）；
**背景音乐还没做**，`Music` 总线就是给它留的位置。

## 运行

```powershell
# 跑项目（先进开始页）。.\tools\godot.ps1 是工程自带的启动器：
#   自动找 Godot（GODOT_PATH → PATH 里的 godot / godot4 → Windows 常见安装目录），
#   自动把 --path 指向工程根，其余参数原样透传。
# 所以不用配环境变量、不用 cd；想指定版本就 setx GODOT_PATH "<你的 Godot 可执行文件>"。
# Linux / macOS 用 ./tools/godot.sh，参数完全一样。
.\tools\godot.ps1
```

> 若 PowerShell 报「因为在此系统上禁止运行脚本」，改用 `tools\godot.cmd`（内部已 `-ExecutionPolicy Bypass`），
> 或先执行 `Set-ExecutionPolicy -Scope Process Bypass`。

或用 Godot 编辑器打开本目录，按 F5。**主场景是开始页 `res://scenes/StartMenu.tscn`**：
`开始游戏` → 匹配邀请页（接受 = 无尽 / 婉拒 = 经典）→ 进 2D 对局；`设置` 是盖在主页上的浮层；`退出` 直接关游戏。
3D 火锅盘那套仍要显式指定场景（见后文）。

窗口 1280×720（切回窗口模式时也恢复成这个尺寸并居中），`canvas_items` 拉伸。

画面模式由 `scripts/settings.gd` 的 `apply_display()` 负责：先请求全屏、**读回 `window_get_mode()` 确认**，
引擎不收（部分显卡 / 驱动组合会静默失败）就退成「无边框铺满」，保证窗口真的会变；
回窗口模式时显式恢复 1280×720 并居中（不这么做窗口会赖在左上角，看着像「按了没反应」）。

> **在编辑器里按 F5 且开着内嵌窗口（Game Embed）时，引擎只允许窗口模式** ——
> 日志里会出现 `Embedded window only supports Windowed mode.`，任何全屏请求都会被丢掉。
> 这时设置页底部那行小字会直接写明原因。验证全屏请独立运行（命令行 / 导出），不要用内嵌窗口。

## 开始页（`scenes/StartMenu.tscn`，外观归你们）

开始页是**纯场景资产，不是代码搭的**。一个场景装了**三层**，脚本只负责切 `visible`：

1. **主页面**：标题 + 副标题 + 三个竖排按钮 `开始游戏` / `设置` / `退出`；
2. **匹配邀请**：点「开始游戏」后才出现 —— 一张药片卡，`接受邀请` = 无尽、`婉拒` = 经典三局。
   这就是原版那颗「晕车药」的位置，只是换成"要不要接这份无尽匹配"；
3. **设置浮层**：点「设置」，盖在主页上的小窗 —— 画面（窗口化 / 全屏）+ 音乐 / 音效两条音量，
   底部一行小字回报真实状态（「当前：窗口 1280×720」「当前：全屏 2560×1600」，切不动时说明原因）。

- **你们改什么**
  - 文案与字号：`Layout/MainPage/Title`、`Tagline`、`Layout/ModePage/ModeTitle`、
	`InviteCard/InviteRow/InviteText`、`ModeHint`；想加署名 / 版权行就往对应 `VBox` 里再丢一个 `Label`；
  - 按钮尺寸：`StartButton` / `SettingsButton` / `QuitButton`（默认 320×72）、
	`ModeRow/AcceptCard` / `DeclineCard`（默认 300×72）、`MainPage` / `ModePage` 的 `separation`；
  - 药片：`InviteCard/InviteRow/Pill`（64×26 圆角条 + 中间那道 `Split` 刻痕），换图或调宽高都行；
  - 设置浮层：`SettingsWindow/Center/Panel` 的 `custom_minimum_size`（默认 560 宽）、行距、字号；
  - 背景：`Background` 是 `ColorRect`，换成 `TextureRect` 塞图或叠一层渐变都行；
  - 配色：`theme/start_menu.tres` —— 按钮 normal / hover / pressed / focus、浮层 `PanelContainer/styles/panel`、
	音量条 `HSlider/styles/*`。
- **哪些别动**
  - 三个容器名 `Layout/MainPage`、`Layout/ModePage`、`SettingsWindow` 与各按钮节点名。
	真要改名（或把 `Button` 换成 `TextureButton + VBox`），到根节点 Inspector 把对应引用重指一遍即可
	（脚本里 `FALLBACK_PATHS` 还有一层兜底），脚本本身不用改。
- **脚本只管连接**（`scripts/ui/start_menu.gd`，约 200 行，无任何视觉代码）
  - 三层切换、记模式（`scripts/game_session.gd` 的 `GameSession.mode`）、
	`change_scene_to_packed(game_scene)`、退出、设置的读写；
  - `go_to_game` 关掉时不切场景也不退出（测试 / 截图用）；`persist_settings` 关掉时不写玩家配置。
- **键位只有 `Esc`**（关设置 / 从邀请页退回主页）。其余靠 Godot 自带焦点导航：
  `↑↓` 或 `Tab` 切按钮，`Enter` / `Space` 按下 —— 焦点顺序就是容器里的节点顺序，不用写代码。
- **设置**在 `scripts/settings.gd`（`fullscreen` / `music` / `sfx`），存 `user://settings.cfg`
  （Windows 实际路径 `%APPDATA%\Godot\app_userdata\恶猫转盘\settings.cfg`），删掉即恢复默认，改一项立刻生效并记盘。
  - `apply_display()`：请求全屏 → 读回 `window_get_mode()` 确认 → 不认就降级「无边框铺满」（`last_mode = borderless`）；
	回窗口模式时显式 `window_set_size(1280×720)` + 屏幕居中，所以来回切一定能看出窗口在变。
  - 两个画面按钮共用 `ButtonGroup`（`allow_unpress = false`），永远只有一个亮着，不会两个都灰。
  - `Engine.is_embedded_in_editor()` 为真时（编辑器内嵌窗口）不去白试，设置页那行小字直接说清原因。
  - 窗口尺寸不再由 `project.godot` 的 `window_width_override` 钉死，一律交给 `apply_display()`。
  **音量现在调不出声音**：游戏里还没有任何 `AudioStreamPlayer`，两条总线只是先把通道接好，
  以后加音效时把 `AudioStreamPlayer.bus` 设成 `"Music"` 或 `"SFX"` 就自动受控。
- **模式粘住**：进对局之后 `R` 重开、「再来一场」都保持当前模式（无尽输了还是无尽）；要换模式就重开游戏。
- **改完看成品**：`.\tools\godot.ps1 --script res://tests/shot_demo.gd -- --noanim` →
  `shots/2d_start_menu.png`、`shots/2d_start_invite.png`、`shots/2d_start_settings.png`。
- `tests/test_start_menu.gd`（70 项）守着这份契约：三层节点在不在、`@export` 引用接没接上、
  点「开始游戏」不写模式、接受 / 婉拒记对模式、设置浮层开关、两个滑块真的改了对应总线音量、
  两个画面按钮共用 `ButtonGroup`（永远只有一个亮着）、headless 下 `apply_display()` 不发窗口命令、
  1280×720 与 1600×900 下按钮列仍居中且在画面内、`run/main_scene` 是否还是开始页。

## 2D 场景（升级版）：美味薄荷

`scenes/Main.tscn` 是对局场景（从开始页点进来就是它；也可以直接指定它跳过开始页）：

```powershell
.\tools\godot.ps1 res://scenes/Main.tscn

# 直接进无尽（跳过开始页；首轮 3 点生命，之后每轮 ±1 夹在 2~5，每三连胜问一次「继续 / 收手」，
# 继续 = 血量上限 +1（封顶 +2，最高 7），道具每两轮解锁一张）
.\tools\godot.ps1 res://scenes/Main.tscn -- --endless

# 显式指定经典（同样跳过开始页，自动化里用得上）
.\tools\godot.ps1 res://scenes/Main.tscn -- --classic
```

模式来源优先级：命令行 `--endless` / `--classic` > 开始页选的 > 经典。

- 顶栏只有三样：`第 1 / 3 局　比分`（无尽模式显示 `第 N 轮`）、中央行动 pill（你的回合 / 对方回合 / 本局结束）、右上「说明」。
- 对峙区：两只猫 + 各自血格（22px 方块，按本局生命上限重建，2~6 格都支持），中间一排 22px 圆点枪膛 + 一行 `剩 N`。
- 枪膛圆点：实心＝过期、空心＝新鲜、灰＝未知、金圈＝当前；已打出的降透明度，私知（手套 / 火腿肠 / 耳机）也会点亮。
- 行动区：左边你的牌、中间两颗按钮（**伤害数字直接写在按钮上**，纸巾加成后变 2）、右边它的牌；空格子直接不画。
- 结果只有一行 24px 大字，AI 台词一行灰字；**日志与使用说明默认收起**，按 `L` / `H` 打开。
- 演出（默认开，headless / `--autoplay` / `--shot` 下自动关）：
  **装填**先把「新鲜 / 过期」各自成堆逐颗亮出来（配比公开、顺序封住），**停 3 秒**让人看清，洗进枪膛后圆点再逐颗落位；
  **开枪**分四拍：先一个**准星**「咔」地锁到被瞄准那只猫身上（自射就锁自己；开枪方提亮、目标轻压暗），
  准星**一直留着**，接着**揭晓**当前那一条（放大转红 / 蓝，**停 3 秒**），然后一颗亮点从开枪方飞到目标、
  命中那一拍准星收走 + 命中处炸开白环 + 目标抖一下，最后被打掉的血格闪白缩没并飘出 `-1`
  （空包弹只飘灰色的「空」，不抖不闪红）；
  **大红叉**把那一条从枪膛里弹出去；**手套 / 火腿肠 / 耳机**只在自己这边点亮。
  演出期间按钮置灰；只有装填 / 用牌这种没有画面替代物的环节才写进 pill，开枪只把 pill 淡化、不改文案。
  停住的那一拍**按任意键或点屏幕立刻继续**（3 秒只是上限），启动参数 `--holdsec=<秒>` 可整体改这两处停留（`0` = 不停）。
  一次开枪的演出固定多花约 **0.65 秒**（准星 0.30 + 飞行 0.22 + 命中 0.18，掉血飘字与它并行），全程只读战局数据。

| 操作 | 键 |
| --- | --- |
| 开始页选模式 | `1` 经典 / `2` 无尽 / `Enter` 经典 |
| 对自己发射 | `空格` |
| 对敌人发射 | `回车` |
| 用第 1~8 张道具 | `1` ~ `8`（或点按钮） |
| 使用说明 | `H` |
| 日志 | `L` |
| 重开 | `R` |
| 回主界面 | 长按 `Esc`（按住 0.9 秒，提示下那条光条填满即退；短按无效、松开取消） |

> **3D 屋子（`HOUSE3D.tscn`）里同一个出口也在，但门槛是 2 秒**：同一个 `Esc` 在屋里还会被
> 演出层当「跳过这一停」吃掉一次，所以门槛拉高一档，按久了也不会把人踢出对局。
> 按住 0.3 秒后屏幕下方浮出「按住不放 · 回主界面」+ 一条光条，填满即回开场终端页；
> 松开就清零，短按等于什么都没发生。平时这两样都不画（屏幕上零文字）。

```powershell
# 冒烟：自动打完 2 场后 quit(0)
.\tools\godot.ps1 --headless res://scenes/Main.tscn --autoplay

# 截图（--helpopen / --logopen 打开对应面板；默认两者都收起）
.\tools\godot.ps1 res://scenes/Main.tscn -- --shot=./shots/2d_mint.png
.\tools\godot.ps1 res://scenes/Main.tscn -- --shot=./shots/2d_help.png --helpopen
.\tools\godot.ps1 res://scenes/Main.tscn -- --shot=./shots/2d_log.png --logopen

# 拍演出帧（--shotslow 打开动画，--shotdelay 从装填演出开始计时；1.2 秒正好在「停 3 秒」中间）
.\tools\godot.ps1 res://scenes/Main.tscn -- --shot=./shots/2d_load.png --shotslow --shotdelay=1.2 --seed=7
.\tools\godot.ps1 --script res://tests/shot_demo.gd -- --noanim   # 揭晓 / 弹出 / 落位各一张
```

## 3D 灰盒（独立场景）

按《哈希 · 场景氛围对照表（灰盒版）》搭的第二套表现层：深夜火锅摊、8 格静态托盘、对视的猫。
**它与 2D 流程完全独立**，所有几何体都在代码里生成，不引入图片 / 音频 / shader。
玩法场景会把它的调试键关掉（`diorama.debug_input = false`），单独跑时仍然可用。

```powershell
# 直接看 3D 灰盒
.\tools\godot.ps1 res://scenes/Table3D.tscn

# 截一张图后自动退出（路径任意；可加 --mood=debt|sweet|focus、--turn=1）
.\tools\godot.ps1 res://scenes/Table3D.tscn -- --shot=./shots/01_mood_default.png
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
.\tools\godot.ps1 res://scenes/HotpotPreview.tscn

# 截三张验收图后自动退出（窗口必须是正常大小，最小化窗口不渲染、截不出图）
.\tools\godot.ps1 res://scenes/HotpotPreview.tscn -- --shot=./shots/hotpot_main.png --still --cam=player
.\tools\godot.ps1 res://scenes/HotpotPreview.tscn -- --shot=./shots/hotpot_window.png --still --cam=window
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
.\tools\godot.ps1 --headless --script res://tools/make_cards.gd

# 玩法自检：道具表 / 装盘 / 上火 0-2-4 / 白赚回合 / 封条覆盖 / 私知 / 撤盘换位 / 200 局自动对局
.\tools\godot.ps1 --headless --script res://tests/test_game3d.gd
```

## 3D 可玩场景（P2：信息全部上桌，没有 HUD 数字）

把玩法层接到灰盒桌子上：`scenes/Table3DGame.tscn`（根节点挂 `table3d_game.gd`）里实例化
`Table3D.tscn`。**现在按 F5 跑的就是它**，2D 版用 `.\tools\godot.ps1 res://scenes/Main.tscn` 单独启动。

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
.\tools\godot.ps1 res://scenes/Table3DGame.tscn

# 截图：--demo 先打一张辣椒（封条 + 私知筹码）；--demo2 再开一罐加菜并点两颗上火
.\tools\godot.ps1 res://scenes/Table3DGame.tscn -- --shot=./shots/p2_tray.png --demo
.\tools\godot.ps1 res://scenes/Table3DGame.tscn -- --shot=./shots/p2_jar.png --demo2

# 可玩场景自检：托盘 / 封条 / 扣碗 / 私知筹码 / 空盘落地 / 出局 / 重开 / 猫的回合
.\tools\godot.ps1 --headless --script res://tests/test_game3d_scene.gd
```

分层：`battle3d.gd` 只算规则（零节点）；`props3d.gd` 把公开数字摆成实物；`tray3d.gd` 只管托盘几何与行动灯；
`presenter3d.gd` 把事件流翻成一条**串行**的节拍队列（上菜 0.55 / 揭晓 0.45 / 反应 0.45 / 入叠 0.40 …），
调用方 `play()` 之后不用等，也不会两段动画叠在一起；`table3d_game.gd` 只管输入与那几个按钮。

## 规则速查

### 经典三局（`RunRules.classic()`）

- 第 1 局生命上限 **固定 2**（原版第一局只够挨一发，逼你先读懂弹序）、第 2 局 **4**、第 3 局 **6**；每局玩家先手；
  三局全胜才算通关；**第 1、2 局输掉会被救回来**（原版除颤器还有电）—— 整场不结束、局分不记、重打这一局；
  第 3 局缆线已断，输掉才结算从头（无尽则是输一轮就回起点，没有救回这一说）。
- 道具池逐局放宽：第 1 局 **一张都没有**（空桌，纯薄荷对射）→ 第 2 局 **4 张**（纸巾 / 手套 / 口香糖 / 黄油）
  → 第 3 局 **7 张**（大红叉 / 耳机 / 火腿肠 一起上）。
- 对应地每次装填抽到的道具张数也是固定的 **0 / 2 / 4**：第 1 局 0 张、第 2 局各 2 张、第 3 局各 4 张。
- 「脆局多抽 1 张」只留在**无尽**模式（生命 ≤ 2 的轮次 2~4 → 3~5）；经典血量写死，不需要这条保险。
- **第 3 局断缆**（对齐原版 sudden death）：6 格 = **4 正常 + 2 褪色电量**。只剩那 2 格时除颤器
  缆线被剪断 —— 此后口香糖不再回血（**且不可恢复**），任何一发过期**不看剩几格、直接致命**。
  前两局没有缆线，无尽也没有（原版 Double or Nothing 同样没有）。

### 无尽模式（`RunRules.endless()`，启动加 `-- --endless`）

- 首轮 **3** 点，之后每轮 **±1**，夹在 **2~5**；2 血必定下一轮回 3（长期占比约 1/7，不会连着两轮薄血）。
- 装填量每两轮抬一档：2~8 → 3~9 → 4~10 → 5~12；道具池 4 → 5 → 6 → 7（第 7 轮全开）。
- **每次装填后由玩家先手**（明示的偏向，不藏着）；只有输才结束，遮罩记「撑到第 N 轮」。
- 双方永远同血、同池、同抽取数 —— 难度来自轮次，不来自数值不对等。

### 通用

- 装填：每个阶段开始时后手（猫）从薄荷仓库抽 **2~8** 条，必须同时含 ≥1 新鲜与 ≥1 过期，
  不符合就整组弃回重抽（上限 32 次后强制修正）；新鲜/过期数量公开、顺序隐藏。
- 行动：二选一，对自己发射 / 对敌人发射。
  - 过期（实弹）：中弹方扣 1 点并换人；被手锯加成后为 2 点（**打自己也一样**）。
  - 新鲜（空包弹）：打自己得到额外回合，打对面则换人。
  - 弹尽但无人死亡：重新装填，行动权按上一发结果（无尽模式例外：永远是玩家）。
- 生命 ≤ 0：该方「哈尽了」，本局结束。
- **断缆**（只限经典第 3 局）：掉到只剩最后 2 格褪色电量 → 缆线被剪断 → 回血失效、
  再挨一发过期**直接致命**（一发把剩下的血格全清空，UI 飘 `-2`）。
- 七张道具（每次装填双方各抽 —— 经典 0 / 2 / 4 张、无尽 2~4 张 —— 正面朝上，每席位上限 8 格；
  用牌不占行动权，手里有几张就能用几张；手里同名最多 3 张，免得小池抽成一片同名牌）：
  - 纸巾（= 手锯）：下一枪伤害 +1，**打自己也一样**，开完枪失效 —— 基础四张
  - 风味口香糖：回 1 点生命（不超过本局上限）；第 3 局断缆后失效，牌仍留在手里 —— 基础四张
  - 黄油：对方跳过整个回合（围住只到这个弹匣为止，重装即解围；它还没真的行动过就不能再围（防连围锁死））—— 基础四张
  - 手套：查看当前这一条是否过期（私知，只点亮这一条，不会透视整排）—— 基础四张
  - 大红叉拒绝（= 啤酒）：**弹出当前这一条并公开真假**，回合不结束 —— 经典第 3 局 / 无尽第 3 轮起
  - 耳机：随机得知剩余某一条的真假（私知）—— 经典第 3 局 / 无尽第 5 轮起
  - 火腿肠：翻转当前薄荷（新鲜 ↔ 过期），翻的人拿到私知 —— 经典第 3 局 / 无尽第 7 轮起

### 用牌标识（贴在猫身上的小记号）

用牌时在**该贴的那只猫**身上贴一枚记号，只做视觉提示，读写不到战局：

| 道具 | 样子 | 贴在哪 | 演出 | 留到什么时候 |
|---|---|---|---|---|
| 纸巾 | 白色竖条 | 自己猫头的右下角 | 从右边滑进来 | 常驻到开枪 |
| 手套 | 青蓝色六边形（描边） | 自己猫头正下方 | 从下方升起、把猫头托一下 | 演完就走 |
| 口香糖 | 浅绿色横条 | 与纸巾**同一个位置**（同时在时是个十字） | 弹一下，整只猫歪着头抖两下 | 常驻到开枪 |
| 黄油 | 黄色方块（**48×36**，带一道高光） | **飞过去**盖在对方猫的左上角耳朵上 | 一条抛物线飞完全程 + 匀速翻一整圈，落地压实再弹回原尺寸 | 围困消费时**抖两下压扁化掉**；重装解围则静默清掉 |
| 大红叉 | 白底圆 + 大红叉 | 与纸巾**同一个位置** | 拍下来 → 停一拍 → 淡出 | 演完就走 |
| 耳机 | 监听天线（斜杆 + 顶球 + 两道信号弧） | 自己猫头的右上方 | 升起来、顶球闪两下 | 演完就走 |

黄油是 **48×36**（原来 16×12 的三倍）：左耳三角在黄油那一段宽也就十几到二十几像素，黄油左右都超出去，
只留 10px 耳尖露在外头——一眼就能看出「对面那只耳朵上糊了东西」。

飞行是一条 `tween_method` 每帧算出来的**真抛物线**（水平匀速 + 竖直 `-ARC·4t(1-t)`），不是两段直线拼的折角；
自转匀速转满**一整圈**，所以落地那一刻的角度正好回到贴纸的 -20°，不会突然翻个个儿；
落地时飞行用的 `wad` 和贴纸是同一套画法、同尺寸同位置，同帧换装，看不出接缝。

开枪那一刻只收**开枪方自己**身上的记号（纸巾本来开完枪就失效）。黄油贴在对方身上，它的存亡跟着规则的
`skip_next` 走：围困被消费掉（对面那一回合真的跳完了）或者重装解围，那块才化掉 —— 所以玩家用黄油围住对面之后
自己再补一枪，对面耳朵上那块还会留在那儿，不会跟着这几枪一起蒸掉。

**黄油化掉是有演出的**：围困被消费的那一刻（对面那一回合真的跳完了），`Battle.skipped` 记下是谁被跳，
`main._after_skips()` 在开枪演出收尾、`_refresh()` **之前**演一遍「抖两下 → 压扁 → 淡出」，
再补一句「对面那只 被黄油围住，这一回合没了」。

这两处原本是坏的，修的时候踩到两个坑：

- **提示被覆盖**：`_begin_turn()` 里 `notice.emit("…被黄油围住…")` 是在 `request_shoot()` 内部同步发出的，
  紧跟其后就是开枪结果和 AI 的 tell，玩家一帧都看不到 —— 所以规则层现在只管记账（`skipped`），
  播报权收到 `main`。（3D 版一直是这么做的：`battle3d.gd` 用的 `events.append("skipped:%d")`。）
- **标记凭空消失**：`_sync_butter()` 是 `render()` 里的同步兜底，一发现 `skip_next` 变假就 `_drop_mark()` 秒删。
  现在 `play_butter_melt()` 先把节点从 `_marks` 摘走再演，兜底就抢不到它；`_sync_butter()` 本身没动，
  重装解围 / 重开这种「不需要演出」的路径照样静默清掉。

- **围困可以连发**（实测报上来的第二件事）：`used_this_turn` 这条「同名单回合 1 次」在跳过时被
  `_begin_turn()` 重置，`skip_next` 又刚被消费成假 —— 两道闸同时失效，玩家手里有 3 张黄油就能把对面
  锁到弹匣打空，一枪枪打死它却没给过一个回合。现在这条空转的规则**整条删掉**：六张牌各有天然上限
  （纸巾看 `sawed`、手套看 `knows_current`、耳机看剩余未知条数、大红叉吃弹匣、火腿肠翻两次等于没翻），
  黄油单独用 `buttered` 记账 —— **围过之后，要等它真的行动过才能再围**，跳过买到的那一个回合也不会被
  白送成「重新上一次手铐」。
大红叉的记号在 `play_eject` 之前亮，顺序正好是「这条我不要 → 那条被弹出去」。
火腿肠暂时不贴，`battle_ui.gd:_mark_spec()` 加一条字典就能补上（形状还多了 `cross` / `antenna` 两种画法）。
截图：`tests/shot_demo.gd` 会出 `shots/2d_marks.png`（六种记号全家福）、
`shots/2d_butter_fly.png`（飞行中）、`shots/2d_butter_stick.png`（贴到对面耳朵上）、
`shots/2d_log.png`（日志流水铺满 12 行，顺便验面板装得下）。

### 场景减法

为了让画面自己说话（也方便当 3D 版的视觉参考），删掉了纯说明书式的文字：
圆点图例、血格上的「2 / 4」、「你的牌 / 它的牌」标题都去掉了，枪膛那行只留「剩 N」，配比交给圆点数。
保留：局数比分、回合 pill、结果大字、演出文字、按钮上的伤害数字。

说明书式的东西一律只留一个入口：
- 早先两条 tooltip（「空格：过期会扣自己的血」「回车：过期就打掉对方 1 点（纸巾加成后 2 点）」）已经删掉；
- `说明 · H` / `日志 · L` / `知道了 · H` / `收起 · L` 的按键后缀收成「说明」「日志」「知道了」「收起」，键位只在说明面板里列一次；
- 开场播报不再喊「按 H 看规则」，屏幕上任何时候都不出现按键提示（长按 `Esc` 的提示只在按住时才浮出来）。

### 日志

按 `L` 打开的日志面板只记**决策流水**，一行一件事（12 行约 5 个回合）：

```
第 1 局 · 双方 2 点生命
装填 5 · 新鲜 3 / 过期 2
你用【手套】→ 过期
你 → 猫 · 过期 −1（猫 2/3）
猫用【纸巾】· 下一枪 2
猫 → 你 · 新鲜（空）
你用【黄油】
猫被黄油围住 · 跳过回合
```

画面中央那行大字是**演出文案**（“你抽出纸巾把枪管擦亮：下一枪 2 点伤害，打自己也一样”），
**只上屏幕、不进日志** —— 两者走两条信号（`Battle.notice` / `Battle.logged`），
合成一条就会让叙事句把流水淹成说明书（这是修过的一个真问题）。

对面用私知牌（手套 / 火腿肠 / 耳机）时日志写 `猫用【手套】（你看不见）`：
出了哪张牌是公开的（牌从可见的道具格拿出），看清楚什么不是。自己用则照写结果（`你用【手套】→ 过期`）。

抽牌、道具格满、道具的演出文案都不进日志 —— 道具格上直接看得见，不必再复述一遍。
装填那条流水由 `main._play_load()` 发（不是 `Battle._load()`）：首次装填发生在 `start()` 内部，
那时 UI 还没接上 `logged` 信号，写在规则层必丢。

### 布局

所有内容（连演出的临时节点：准星 / 子弹 / 白环 / 残影 / 飘字 / 薄荷堆 / 飞行黄油）都挂在 `BattleUI` 里的
一个 `Content` 根节点下，`LAYOUT_DY = 28` 就是「整套往下挪 28px」。给顶部留了口气，猫和标识的本地坐标一个都没动。

## 目录结构

```
project.godot
audio/default_bus_layout.tres # 音频总线：Master ← Music / SFX（现在还没有音频节点，先把通道留好）
theme/cat_theme.tres       # SystemFont 中文字体（全局）
theme/start_menu.tres      # 开始页样式（按钮四态 / 设置浮层面板 / 音量条）
scenes/StartMenu.tscn     # 旧版开始页（三层纯场景节点，外观归美术 / 策划；当前不是主场景）
scenes/menu/TerminalBoot.tscn # **当前 run/main_scene**：开场终端页（打字 + 三行菜单 + 角落的猫）
scenes/menu/CatWatch.tscn # 菜单猫：纯几何剪影（头身分离，只转头 / 眨眼 / 尾巴摆）
scenes/Main.tscn           # 2D 对局场景（独立），根节点挂 main.gd
scenes/Table3D.tscn        # 3D 灰盒场景（独立），根节点挂 diorama.gd
scenes/Table3DGame.tscn    # 3D 可玩场景 = Table3D + HUD
scenes/HotpotPreview.tscn  # Blender 火锅店 v5 的实时预览（独立，只读美术数据）
assets/hotpot/             # HashCat_Hotpot_v5.glb（152 节点 / 16 灯 / 4 相机 / 1 条运镜）
assets/items/              # 七件道具的 glb（tissue/gum/butter/gloves/red_cross/sausage/headphones，规格见该目录 README.md）
scripts/
  rules.gd                 # 常量 / 枚举 / 七张道具表（基础四张 + 解锁三张）/ 使用说明文案
  run_rules.gd             # 一场对局的规则：局数、血量曲线/游走、道具与装填阶梯、换弹先手
  loader.gd                # 薄荷装填 2~8（区间可换，校验 + 重抽）、道具抽取与超限丢弃
  battle.gd                # 单局状态机：生命、装填区间、道具池都由 RunRules 注入
  ai.gd                    # 生命-预算表决策 + 七张道具优先级
  tell.gd                  # 演出文案表 + 诈术替换
  match.gd                 # 轮次推进、局分、通关判定（经典三局 / 无尽）
  game_session.gd          # 跨场景的一点点状态：开始页选了哪个模式（static var）
  settings.gd              # 玩家设置：画面模式 + 音乐 / 音效音量（静态值 + user://settings.cfg 存取）
  main.gd                  # 流程编排（节拍、AI 回合循环、--autoplay/--endless/--seed/--shot）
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
  ui/cat_view.gd           # 几何猫 + 5 种表情（2D 对局用的那只）
  ui/cat_watch.gd          # 主页角落的猫：纯几何剪影，头绕颈点转 / 跟鼠标看 / 三行三个歪头 / 眨眼
  ui/battle_ui.gd          # 状态条 / 生命格 / 弹药条 / 道具 2×4×2 / 日志 / 使用说明 / 遮罩
  ui/start_menu.gd         # 开始页的连接层：三层切换 / 模式记账 / 设置 → 全屏与两条总线（无视觉代码）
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
tests/test_rules.gd        # headless 2D 规则自检
tests/test_main_scene.gd    # headless 2D 场景自检
tests/test_start_menu.gd    # headless 开始页自检（三层结构 / 连接 / 布局安全区 / 设置与总线）
tests/shot_demo.gd          # 2D 演出截图辅助（开始页三层 / 揭晓 / 弹出 / 装填分堆，不参与游戏）
tests/test_scene3d.gd      # headless 3D 灰盒结构自检
tests/test_game3d.gd       # headless 3D 玩法自检（P0）
tests/test_game3d_scene.gd # headless 3D 可玩场景自检（P1）
tests/test_house3d.gd      # headless HOUSE3D **流程**自检（局号初始化后收走 / 被救回来 / 结算幕 / 弹药盒竖立压扁不破盖 / 教学台词只第一局）
tests/test_auto_pilot.gd   # headless 代理自检（--auto3d 的决策层：纸巾 / 大红叉 / 信息牌 / 黄油 / 口香糖 的「用」与「不用」）
scripts/scene3d/auto_pilot.gd # --auto3d 的决策层（纯逻辑：打谁 + 这一回合用哪些道具；可整体换掉）
自动代理.md                # --auto3d 怎么用 / 它做什么 / 已知限制 / 怎么换掉（四条命令 + 决策表）
tools/shot_house3d.gd      # HOUSE3D 抓图（等到某一拍再拍：--when=board 局号初始化 / ammo 盒盖翻开 / contract 合同终端 / items 七件道具 / over 整场结算终端）
tools/_shot_over_fake.gd   # 结算幕**只验排版**：不真打一整场，直接把终端摆出来拍（加 --win 拍「恭喜」那屏）
shots/2d_mint.png          # 2D 场景截图（本地生成，--shot / --helpopen / --logopen；shots/ 被 gitignore）
shots/2d_load.png          # 装填演出：分堆亮出（--shotslow --shotdelay 生成）
shots/p2_tray.png          # 可玩场景截图（--shot --demo 生成）
shots/p2_nohud.png         # 关掉 2D 层后的验收图（--shot --demo2 --nohud 生成）
```

规则层（`rules/loader/battle/ai/tell/match`）与玩法层（`game3d/*`）都不引用任何 Node，
可脱离场景树单独测试。

## 测试

```powershell
# 2D 规则自检（203 项）
.\tools\godot.ps1 --headless --script res://tests/test_rules.gd

# 开始页自检（70 项：三层结构 / @export 引用 / 点按钮与 Esc / 设置浮层与两条总线 / 画面按钮互斥 / 布局安全区与缩放居中）
.\tools\godot.ps1 --headless --script res://tests/test_start_menu.gd

# 开场终端页自检（128 项：主场景指向 / 节点与 @export 接线 / 打字与跳过 / 窗体留白与上限 / 三行原地换文案 / 设置卡只动音量 / 菜单猫：不吃点击、跟菜单同一条时间线、三行三个歪头、头角夹紧、不越出窗体）
.\tools\godot.ps1 --headless --script res://tests/test_terminal_boot.gd

# 2D 场景自检（183 项：圆点枪膛 / 血格重建 / 空格不画 / 按钮伤害数字 / 界面不写操作说明 / 长按 Esc 回主界面（防误触 + 光条进度）/ pill / 日志流水与说明开合 / 局终遮罩 / 演出只读与输入锁 / 停留 3 秒与按键跳过 / 开火四拍 / 道具标识与黄油生命周期、化掉演出 / 开始页选无尽后的入口）
.\tools\godot.ps1 --headless --script res://tests/test_main_scene.gd

# 2D 无头全流程冒烟（自动打完两场后退出；不经过开始页）
.\tools\godot.ps1 --headless res://scenes/Main.tscn --autoplay

# 3D 灰盒结构自检
.\tools\godot.ps1 --headless --script res://tests/test_scene3d.gd

# 3D 玩法逻辑自检（P0）
.\tools\godot.ps1 --headless --script res://tests/test_game3d.gd

# 3D 可玩场景自检（P1）
.\tools\godot.ps1 --headless --script res://tests/test_game3d_scene.gd
```

2D 三套共 456 项检查，全部退出码 0 表示绿灯（3D 那几套与进度无关，纪律见 `AGENTS.md`）：
`test_rules` 203 / `test_main_scene` 183 / `test_start_menu` 70。

`tests/test_start_menu.gd` 覆盖：`StartMenu.tscn` 可加载、`run/main_scene` 仍指向它、根节点是 `Control`、
`Layout/MainPage`（标题 + `StartButton` / `SettingsButton` / `QuitButton`）、`Layout/ModePage`
（`InviteCard` 里的药片 `Pill`、`ModeHint`、`AcceptCard` / `DeclineCard`）、`SettingsWindow`
（`Backdrop` 遮罩 + `Panel`）都在（**改外观可以，删节点或改名会红**）、所有 `@export` 引用都接上了、
点「开始游戏」只换页**不写模式不发信号**、接受 → 无尽 / 婉拒 → 经典、
设置浮层开关与 Esc、全屏与窗口化按钮的状态、两个画面按钮共用 `ButtonGroup`（互斥、不允许两个都灭）、
headless 下 `apply_display()` 收手（`last_mode = headless`，不发窗口命令）、`window_width_override` 没再钉死窗口尺寸、
两个滑块真的改了 `Music` / `SFX` 总线音量（0 = 静音）、
设置能存盘再读回（用临时文件，不碰玩家配置）、点「退出」只发 `quit_requested` 不会真的退出测试、
1280×720 与 1600×900 下按钮列仍居中且在画面内。

`tests/test_rules.gd` 覆盖：装填 2~8 与「必含新鲜 + 过期」（含不合格重抽与兜底）、
规则层（经典首局固定 2 且遮罩预告不撒谎、无尽首轮 3 与 2~5 游走、2 血长期占比约 1/7、
道具阶梯 空/4/7 与无尽 4/5/6/7、解锁顺序、经典固定抽 0/2/4 与无尽脆局多抽 1 张、
空池抽牌不崩、同名最多 3 张、Battle 真的按规则取血量/池/装填/先手）、
四格射击结算与额外回合、弹尽重装行动权、纸巾（手锯）双向加伤且开枪后失效、大红叉（啤酒）弹出并公开、
手套私知只覆盖当前一条（大红叉弹出后立刻作废，AI 不会拿旧值决策）、其余道具的生效与禁用理由、
黄油围住只买一个回合（重装即解围，不会一张牌收两回合）、被围住时不能再围、
道具上限 8 与局间清空、**第 3 局断缆**（褪色电量阈值、口香糖被闸、一发致命、剪线只播一次、
不泄漏到第 2 局与无尽）、
AI 决策边界、诈术率抽样、三局全胜 / 前两局被救回来重打 / 第 3 局才真死、300 场自动对局不变量。

`tests/test_main_scene.gd` 覆盖：圆点数量与血格重建（首局固定 2）、局数标签、第 1 局双方空手（空桌）、
私知只点亮该亮的圆点（手套不透视整排、点亮的那条底色更亮并带同色外发光、耳机不点亮没报过的条）、
用牌标识（纸巾白竖条在右脸下、口香糖横条叠在同一点、手套六边形在正下方、黄油 48×36 飞过去盖住对方左耳、
大红叉白底红叉跟纸巾同点、耳机天线在猫头右上、演完回位、开枪清账时不残留节点）、
布局整体下移（猫的本地坐标不变、屏幕位置 = 本地 + LAYOUT_DY、顶栏离开画面顶边）、
连按重开 / 装填中途换短枪膛（圆点数组与 `_dot_count` 不脱节、旧的那轮落下自己作废）、
空格不画、按钮上的伤害数字随加伤变化、pill 文案、日志/说明默认收起与开合、点道具即生效、局终遮罩、通关与失败标题、
演出只读（枪膛 / 血量前后一致）、临时节点回收、圆点不留半截动画、演出期间重复点击只打出一发、pill 与按钮的演出锁、
分堆与揭晓各停 3 秒、`hold_sec = 0` 时不停、覆盖值真的生效、停留中按任意键立刻跳过、`anim` 关闭时停留只等一帧（headless 不被 3 秒拖慢）、
开火四拍（准星锁到目标身上 / 自射锁自己且不做额外亮度、命中那一拍准星收起、飞行与命中不改战局、
血格与猫的亮度/位置复原、临时节点全部回收、`anim` 关闭时只等一帧）、
开枪不改 pill 文案只淡化、血量 1 时「对自己」不再额外变红框、
开始页选过的模式能传进对局（选无尽 → 不限局数 / 首轮 3 点 / 顶栏说「第 1 轮」/ 没有断缆，`--endless` 仍然优先）。

## 调参位置

- 开始页外观（标题 / 三个按钮 / 药片邀请卡 / 设置浮层 / 背景 / 配色）：`scenes/StartMenu.tscn` + `theme/start_menu.tres`（编辑器里改，不用动代码）
- 开始页行为（Esc、切层、模式记账、切哪个场景、`go_to_game` / `persist_settings`）：`scripts/ui/start_menu.gd`
- 设置默认值与存取（默认音量 80、默认窗口化、`user://settings.cfg`）：`scripts/settings.gd`
- 音频通道（`Master ← Music / SFX`）：`audio/default_bus_layout.tres`（在编辑器的「音频」面板里也能改）
- 模式与曲线（经典三局 / 无尽、血量游走、道具阶梯、装填曲线、换弹先手）：`scripts/run_rules.gd`
- 数值（装填 2~8、上限 8、伤害与纸巾加成、无尽抽牌 2~4 与脆局阈值 `HP_THIN`、同名上限 `ITEM_SAME_CAP`、仓库配比、重抽上限）：`scripts/rules.gd`
  （经典的固定抽张数 0 / 2 / 4 在 `scripts/run_rules.gd` 的 `_classic_draw()`）
- 道具池分层（基础四张 `ITEM_BASE` / 解锁顺序 `ITEM_UNLOCK`）：`scripts/rules.gd`
- 七张道具的名称 / 效果 / 风味 / 使用说明正文：`scripts/rules.gd` 的 `ITEM_NAMES` / `ITEM_DESC` / `ITEM_FLAVOR` / `HELP_LINES`
- AI 风险阈值 `GAMBLE_THRESHOLD`、诈术率 `BETRAY_RATE`：`scripts/rules.gd`
- 演出文案（5 表情 × 4 条）与意图映射：`scripts/tell.gd`

## 验收四问（≥2 成立即通过）

1. 笑了吗
2. 开枪前紧张吗
3. 在读演出还是只算数学
4. 残血时感到选择变少了吗
