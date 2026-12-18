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
  改桌上内容只准调 `CardsView.sync_hand(side, ids, layout)`（`fan` / `deal` / `hold` / `quiet`），
  玩家和猫走**同一条 diff + 同一份收牌动画**。
  `set_hand` / `fly_to_row` / `spread` / `consume` 只给测试和手工调试——
  流程里直接调它们会绕过 diff，重演「牌用了不消失 / 一闪一闪 / 双份重建」那套（2026-12-06 踩过）。
- **血量和道具一样只投影**：计分板上的数字永远等于 `Battle.hp`。
  改了血之后调 `HouseGame._sync_hp(pop)` —— diff 过的，没变化就一个字节都不写，
  所以可以随便当兜底调（`_present_turn` 每回合都调一次）。
  口香糖是唯一会改血的道具，它走 `present_gum`：低头 → **上下点头嚼**（`CamRig.nod`，只有俯仰
  一根轴；以前是震屏 + 滚转，玩家原话「看得头晕」）→ 切到计分板机位 → **数字这时才涨** → 回座位。
  回调在镜头到位之后，不许趁低头偷偷改（2026-12-06：牌收走了、血还是 1）。
  **第 3 局断缆之后**（`use_item` 返回 `healed = false`）：牌照吃、动作照做，但一点血都不涨 ——
  这时数字先跳一个**红色的半角「?」**再落回原数（`HouseScoreboard.hp_unknown`）。
  什么都不发生的话，玩家只会以为牌卡住了（2D 时代就是这么被误会的）。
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
  **灯的语义只许用亮度和颜色，动画里永远不许改 `scale`**（玩家原话：「灯被搞得一直动、看不懂」）。
  尺寸变化读不出任何信息，只会让人觉得灯在报错。
  **唯一的静态例外：`lamp_scale`**（`house_scoreboard._resolve()` 里摆一次，之后再也不动）。
  原因是 glb 的灯珠只有 **8 mm**：count 近景才 6~8 px、玩家主视角 4 px，数不出「第几发」，
  而且 OFF 全黑 = 8 个格位彻底隐形（2026-12-07 实测截图确认）。所以现在灯珠按
  `lamp_scale`（默认 2.5，上限 3.0 —— 24 mm 球在 26 mm 间距上会连成一条灯带）
  **绕 mesh 自己的 AABB 中心**静态放大，`lamp_off` 留 `energy_off` 一点琥珀微光让格位显形。
  判据：**「道具多大」是场景值（一次摆定），「灯在说什么」是亮度/颜色（才许动）**。
  `test_house3d` ⑪ 的断言仍然守着「演出开始之后，尺寸一格都不许变」。
  ⚠️ 缩放**不能写 `mi.scale`**：glb 里 8 颗灯的顶点是带偏移烘进 mesh 的（节点 translation 全是 0），
  直接缩放会连位置一起放大、8 颗全被甩到 CM_Root 外面去 —— 必须走 `_apply_lamp_scale()`。
  `lamp_private` / `lamps_glitch` 都**绝不写 `_lamp_state`**：
  `first_lit()` / `lit_count()` 一乱，下一发就会点亮错误的灯（就是「手套不能 lamp_off」那条）。
  对面用私知时：**镜头一动不动**（不转头、不换机位、不位移），只让整排灯「故障」一下
  （`lamps_glitch` 亮度随机乱跳），不给颜色、不给是哪一颗、不碰尺寸。
  替玩家做一个「低头看板子」的动作会让人晕 3D，而且画面上是读不出来的结果，
  只会变成挫败（「它知道了什么？我为什么看不见？」）。
- **大红叉是公开动作，不许切机位、也不许只演在灯上**：规则层 `use_item` 直接返回
  `{"ejected": true, "suit": ...}`（「弹出这一条并公开它是新鲜还是过期」），日志照写。
  演出走 `present_red_cross`：**盒子开一条缝 → 这一发抬起来滑出盒口 → 落下 → 合缝**，
  然后灯排那颗**先亮出真色、再熄灭**。全程**不切机位** —— 盒子在座位视野右下角、
  灯排在左边，两样都在主视角里；一转镜头就把「东西从盒子里出去」这个动作切碎了，
  而那正是它唯一要说的事。
  `HouseAmmo.eject_round()` 弹的永远是**最靠镜头那一颗**，盒子里依旧摆的是打乱的配比：
  **不许给它加「第 K 发」参数** —— 盒子本来就不知道顺序，点了名等于给玩家一条
  可以拿去算概率的**假**线索（2026-12-07 玩家明确否掉了「盒子有序账本」方案：
  「不要额外叠加其他含义了」）。盒子自己记 `_loaded / _popped`，演完那颗 `visible = false`
  —— **弹出去就是没了**，不是演完再偷偷放回去。
  三件事同时成立才算说清：盒子少一发 / 灯亮真色再灭 / 盖子合回去（`stage_lab` ⑱ 守着）。
  **灯灭一颗 = 盒子里少一颗**（2026-12 实机）：开炮那一发也要 `HouseAmmo.consume_round()`
  （静默，优先同色）从盒子拿走；`present_load` 里不演盒子的分支要 `set_rounds()` 对齐新弹匣。
  少拿一颗就会出现「打了几枪再开红叉 → 盒子比灯多几发」。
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
  **领牌这一拍三条入口（`_deal` / `_deal_refill` / `_await_hand_placed`）必须是同一套说法**：
  先 `present_handoff(PLAYER)` + `present_turn(PLAYER)` + `_turn_side = PLAYER`，再
  `interactive = true` —— 少一句就是「灯还亮在对面、你已经能拖新牌」（2026-12 实机）。
- **不许静默跳过一幕**。规则上真的没有东西可演（经典第 1 局空桌）也要演出来并说一句
  （`present_empty_table()` + `no_items` 台词）—— 桌上一片空、屏幕上一片静，玩家只会
  认为「道具没发出来」。但**同一幕只演一次就够**：第 1 局里 `_deal()` 会被叫好几次
  （开局 / 弹匣打空换弹后的 reloaded / 被救回来重打），运镜靠 `_empty_table_seen`
  挡成整场一次，台词靠 `HUD._once_said` —— **两条线必须一起挡**
  （2026-12-07 玩家报「道具第一回合重载时依然是空的」，就是运镜没挡、又低头看了一次）。
- **弹药盒（实体）默认在装填**里演，**回座位之后、不切镜头**（2026-12-07 玩家定的）：
  分堆 → 洗黄 → 落位 → **回座位** → 盒子在座位视野右下角自己开盖 / 摆 / 合盖。
  开关是 `HouseGame.ammo_box_in_load`（默认 `true`）。
  **为什么不切 CamAmmo 了**：落位逐颗本来就是「按第 1 发 … 第 N 发数一遍」，盒子要是
  演在别处（或干脆不演），落位就成了这一幕的最后一拍 —— 玩家原话是「灯变中性之后又按
  原来的顺序一一对应」，看起来像洗牌等于没洗。**落位后面必须还有东西把视线带走。**
  另一条路 `present_reload()`（切 CamAmmo、演完不回座位）保留着，只有
  `ammo_box_in_load = false` 时才走，届时由 `ammo_box_rounds`（1 / 0 / -1）决定演第几局；
  `_want_ammo_box()` 第一句 `if ammo_box_in_load: return false` 保证**不会演两遍**。
  座位视角里盒子在**右下角**（水平 34°、垂直 −23°，画面半角 43.5° / 28°）：在画里但贴边，
  觉得不够显眼就动 `Presenter.box_off_yaw / box_off_pitch`（负数 = 向右 / 向下）。
  **别拿 `rounds_started` 记「演过几次」** —— 它是自检/冒烟等「这一局开完了」的单调计数，
  换场归零会让 `test_house3d._wait_started(5)` 永远等不到；账本是 `_ammo_rounds_done`。
- **洗牌那一段目前只是整体变色，位置一颗都没动**：分堆是「前 fresh 颗蓝、接着 expired 颗红」
  从左往右，落位也是从左往右 —— 同一个顺序讲两遍。玩家暂时接受「有盒子带走视线」的版本；
  真要修就是三选一：落位乱序 / 分堆挪到右端（或交错）/ 落位一次性 `settle_lit()`。
  **别把 `lamps_glitch()` 用到装填里** —— 那是「对面用私知道具」的专属语言。
- **黄油已接上（2026-12-08）**：`Battle._after_check()` 返回的 `res["skipped"]` 就是「这一回合
  谁被跳过」，`HouseGame._after_shot()` 读它 → `HousePresenter.present_butter_melt()` 演「抖两下
  化掉」再补一句「被围住」。糊上去那一下走 `present_butter(skipped)`：**只多一个 `count` 机位**
  （和手套同一套语言，用完回座位），把 `butter_used.glb` 那片「抹开的黄油」挂到**被跳过那一方的
  血量数字**下面（`HouseScoreboard.hp_label()`）—— 第一人称看不到自己的脸，糊分数才是两边对称的
  那个位置。尺寸 0.12 m：正好「糊住下半截、上半截还认得出来」，盖死整个数字等于把公开信息吃掉。
  生命周期**由规则说了算**：`presenter.sync_butter(battle)` 按 `battle.skip_next[side]` 同步，
  调用点只有三处（`_sync_hp` 兜底 / `_play_load` 重装即解围 / `_round_over` 强制清）。
  **别在六七处演出里各写一遍「什么时候该清黄油」**（2D 的 `battle_ui._sync_butter` 就是这个道理）。
- **用掉时「桌上那张」怎么收：耳机 / 黄油必须走 `&"quiet"`**（`HouseGame.QUIET_CONSUME` +
  `_consume_layout()`）。这两件在演出里会**再出现一次同一个物体**（耳机贴镜 / 黄油糊分数），
  桌上那张再冲大 1.45× 就成了同一个东西「一小一大」（玩家原话）。
  `sync_hand` 的四种 layout：`fan` / `deal` / `hold` / **`quiet`（原地 + 不演使用态）**，
  其余五张照旧 `hold`（`test_house3d` ⑭ 守着「都停一拍才收走」）。
- **待办：纸巾** —— `+1 伤害` 在开炮那一刻读不出来。3D 里**不做** 2D 那种「一张纸一起丢过来」
  的手势（会挡视线、显得乱）。低成本替代（未做）：开炮那一拍多一次炮口闪光。
- **新增任何一幕，必须同时在 `tests/stage_lab.gd` 里加一段**（能单跑 `--only=n`、有属于它
  自己的断言）。`test_house3d` 是整串回归底线，`stage_lab` 是放大镜，两个都要绿。
- **「想看运镜」和「验运镜」是两件事**：`tools/preview_crane.gd`（窗口，`R` 重播 / 空格暂停 /
  `1/2/3` 切 3·5·10 秒 / `H` 幕 / `M` 通关↔判负）给人看；`stage_lab --stage=crane` 给机器验；
  `_shot_over_fake.gd --crane [--bare]` 只抓静帧（瞬移，不给运动）。**三者都别加 `--headless`
  看画面**：假渲染黑图，而且 headless 会把 `anim` 关掉 → 运镜变成硬切。
  详见 `争议.md` §28。


## 汇报口径

- 绿灯只报 2D 三套：`test_rules` / `test_main_scene` / `test_start_menu`。
- 3D 三套的数字不许出现在「进度」「全部通过」里。

## 变更纪律

- 只改用户点名的地方；「顺手优化」「顺手对齐文案」先问。
- 回退用 `git checkout -- <file>`；不往仓库里写临时脚本。
