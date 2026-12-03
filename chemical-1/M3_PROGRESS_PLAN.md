# M3 游玩页布局 · 推进计划

> **目标稿**：`游玩页布局_目标_v7.png`（画布 **1152×648**，`project.godot` 的 `stretch/mode="canvas_items"`）。
> 原稿放在 `…/deepseek-harness/default-workspace/layout-mock/`；`scripts/ui/Layout.gd` 头注释引用的也是这一张。
>
> **本文来历**：由 `M3_待改清单_Cline.md`（旧参考稿）与四轮实装逐项核对后重写 ——
> M1 牌桌框 → M2 工具簇 3→5 格 → M3 手牌弧 → M5 状态栏三行 + 方向环 → M3 §2 席位卡。
> 旧稿的坐标只用于**定位问题**，实现值一律以本文 §1 / §2 为准；与旧稿冲突的地方见 §2「修订记录」，
> **不要照旧稿改回去**。
>
> **状态图例**：✅ 已落地 ｜ 🟡 部分 / 有缺口 ｜ ⬜ 未开工 ｜ ⏸ 待决策 ｜ ⛔ 受阻
> **最后更新**：2026-12-03（§3.7 收尾：按实机截图修卡内 `Control.size` 顺序 bug + 三条夹缝下限；全量 **62 套 / 62 通过**）

---

## 1. 进度总表

| § | 内容 | 状态 | 落点 |
|---|---|---|---|
| 0 | 不回退项：工具簇 5 格 / 手牌弧 / 日志已离右栏 / 操作按钮已离底部通栏 | ✅ | — |
| 1 | 桌面底板铺满 (16,68) 1120×398 + 内层虚线框 + 周期表网格 | ✅ | `ui/Layout.gd` `table_frame()` / `table_inner()` + `ui/TableInner.gd` |
| 2 | 席位卡（一个对手一张卡） | ✅ | `ui/Seats.gd` + `Layout.seat_*` |
| 3 | 牌库堆「三张互错 + 下方文字」 | 🟡 | `ui/TableArea.gd` `_update_table_decor()` |
| 4 | 日志抽屉（左下角，向上生长） | ✅ | `ui/SidePanels.gd` `_layout_log_panel()` |
| 5 | 操作按钮右侧竖列（2 列 × N 行，贴底 620） | ✅ | `ui/ActionPanel.gd` `_fit_action_panel()` |
| 6 | 中央区「上一手」：牌型大字 / 副标题 / 弃牌 chip | ✅ | `ui/TableArea.gd` + `Layout.table_text_rect()` / `table_sub_rect()` / `table_chip_rect()` |
| 7 | 出牌方向环（椭圆虚线 + 箭头，逆时针变橙） | ✅ | `ui/DirectionRing.gd` |
| 8 | 手牌弧形（只改 y） | ✅ | `ui/HandView.gd` `_hand_arc_offset()` |
| 9 | 状态栏三行去重 | ✅ | `ui/TableArea.gd` `_update_status_bar()` |
| 10 | 按钮文案差异（「重排 ⇅ / 音效」保留） | ✅ 不改 | 记录备查 |
| 11 | `InfoLabel` 的【特殊模式】/【补充规则】落点 | ✅ | `ui/TableArea.gd` `_build_mode_strip()` / `_update_mode_strip()` + `Layout.mode_strip_rect()` |
| 12 | 手牌宽排 / ±10° 旋转 | ⏸ | 见 §3.5 |
| 13 | 视觉打磨：席位围坐 / 方向环流动 / 上一手居中 / 徽章精简 | ✅ | 见 §3.6 |
| 14 | 席位卡**弧上等分 + 三档小卡** / 删 18 号中央大字 / 环降到 26°/s | ✅ | 见 §3.7 |

十三项里只剩 §3（牌库堆形态）是半截、§12 待拍板，其余全绿（§13 视觉打磨四项已收口）。

---

## 2. 修订记录（与旧稿 `M3_待改清单_Cline.md` 冲突处）

| # | 旧稿 | 现在的实现 | 为什么改 |
|---|---|---|---|
| R1 | 席位卡 44 / 596 双列；3~4 个 AI 加 y=200 第二行；5+ 压 168×78、步距 176 | **§3.7 起：卡心沿一道上凸弧等分** —— 1~3 张 180×86（两端顶 96 / 弧幅 24）、4 张 160×76（弧幅 34）、5~7 张 104×52（弧幅 46）；一行排开、不再有第二行、不再旋转 | 220×4 = 880 > 可用 808；第二行会被日志抽屉（44..312 × 186..466）整张盖掉；而「围坐感」靠**高度差**就够了，倾斜在 4px 余量的带里根本转不开 |
| R2 | 牌桌框（`TableFrame`）= v7 的整桌底板 | M1 只做到**桌面中心块** (324,290) 548×136；§3.1 已换成整桌底板 (16,68) 1120×398 | 两者不是一回事 —— M1 的断言写「框让开四邻」，§1 之后翻成「底板托住四邻」 |
| R3 | 方向环 rx 350 / ry 122，圆心 (576,282) | **§3.6-c 起 rx 243 / ry 52.5；§3.7 删大字后圆心 (567,343.5)**（330..866 的整桌环已废弃） | v7 的环是绕桌的装饰；我们的牌都落在中央 320..814 × 287..400，环只有框住「上一手」才读得出焦点（旧环让牌看上去浮在左上方） |
| R4 | 按钮格 118×42，y = 478 / 528 / 578 固定三行 | 格 118×45（触屏 48），列 x 890..1134，贴底 620、**向上生长** | 行数随出牌步骤流变化（3~6 行），固定三行会顶到牌桌 |
| R5 | 弧心 cx=418 + 半径 R=1600 反推 y | 比例抛物线 `offset(i,n) = LIFT·(2t−1)²`，`LIFT = 16`；x 仍由容器居中 | 不依赖像素：牌多到要叠卡（step 60）时弧照样对得上，也不需要 cx/R 两个常量 |
| R6 | 状态栏第二行保留「牌库 30」 | 牌库 / 手牌 / 桌面**全部**移出状态栏（三行只剩回合·阶段 / 牌权 / 方向） | 牌库堆卡背、手牌小标题、桌面大字各有一份，状态栏再抄就是三重重复 |
| R7 | 小卡槽 4 处硬编码（`TableArea` 241-250 / `CardMotion` 142 / `verify_hand_layout` 171 / `Level0Overlay` 第 2 步） | 全部走 `Layout.table_slot_rects()`；`CardMotion` 兜底也已改为读 Layout | 4 处硬编码 = 改一处忘三处，飞牌落点必偏 |
| R8 | 教程高亮第 1、2 步写死矩形 | 第 1 步读 `Layout.seat_band()`，手牌步读 `hand_focus_rect()` | 席位区一改，硬编码的框会框错位置**且不报错** |

---

## 3. 剩余工作（逐项：现状实测 → 目标 → 落点 → 风险）

### 3.1（§1）桌面底板铺满 —— ✅ 已落地（2026-12-01）

**原状**：`Layout.table_frame()` = (324, 290) 548×136，只有中心一小块淡色面板；
席位卡因此坐在框**外**的空白带上，与 v7「整张桌子托住席位卡 + 中央上一手」差得最远。

**实装值**：

```
table_frame()  → (16, 68) 1120×398      # 圆角 18 / 填充 #F4F8FD / 描边 #B8C6D6 1px / 无阴影
table_inner()  → (30, 82) 1092×370      # 1px 虚线 #C3D1E2（段 9 / 隔 8），ui/TableInner.gd 绘制
table_grid_x() → i = 1..7：x = 30 + i*136.5，y 82..452，1px #E7EEF8（8 等分）
table_content_rect() → (320, 290) 550×114    # 新增：教程第 2 步高亮用它
```

**与本节最初「目标」的差别**：

| 项 | 计划 | 实装 | 原因 |
|---|---|---|---|
| 底沿 | 470 | **466** | 466 = 「我的手牌:」顶 / 日志抽屉下沿 / 提示条下沿（四线合一）；470 会压到手牌小标题 |
| 网格 | 固定 150 步距 | **8 等分（136.5）** | 内框宽 1092 不是 150 的整数倍，定步距右端留 42px 窄条，像漏画一条线 |
| StyleBox | 另加 `table_board` kind | **直接改 `table_frame` 样式** | 只有一处引用，多一个 kind 就多一份要同步的描边/字色 |
| 教程高亮 | 自动跟随 | **改指 `table_content_rect()`** | 底板铺满后再圈 `table_frame()` 等于圈全屏，会把席位卡与抽屉一起框进去 |

**同时改掉的 6 处引用**（漏一处就错位，而且不会报错 —— 全部已改，回归已锁）：

1. `Layout.band_violations()`：4 条「牌桌框四邻」→「底板**包住**日志抽屉最高形态 / 提示条 /
   教程文本带 / 内层虚线框 / 逐张席位卡（n∈{1,4,5,7}）」+ 1 条「内容行落在内框之内」+ 网格 7 条等分断言。
   ⚠ 席位**带**不能直接拿来量：带从 62 起跑（上让状态栏），比底板顶 68 高 6px，量带必然假报警；
2. `table_title_rect()` / `table_text_rect()` / `table_slot_area()` / `deck_pile_rect()` 全部按新底板重算
   （内容行 290..404：左 320 让抽屉、右 870 让操作列，槽 320..814 + 牌库堆 826..870）；
   ⚠ `table_title_rect()` 已在 §3.2 删掉，内容行高度也随之为 287..426；
3. `UITheme` 的 `table_frame` 样式（圆角 8 → 18、去掉阴影，底板是一整张桌子不是一张卡）；
4. `Main.tscn` 的 `TableLabel` (320,290) 494×23 与 `CardInfoLabel` (320,426) 528×40；
5. `Level0Overlay` 第 2 步高亮改 `Layout.table_content_rect()`；
6. `Layout.gd` 顶部纵向带示意图 + 底板四边注释（每条边被谁钉死，改前先看邻居）。

**测试**：`verify_layout` 93 / `verify_table_area` 93 / `verify_direction_ring` 40 /
`verify_mode_strip` 46 / `verify_seats` 76 / `verify_tutorial_layout` 100 条全绿；全量 **62/62**。

### 3.2（§6）中央区「上一手」完整版 —— ✅ 已落地（2026-12-02）

**原状**：`TableLabel` (320,290) 494×23 一行 13px 小字 + 槽内 72×90 小卡居中；
缺「牌型大字 / 副标题 / 弃牌 chip」三件，而这三件正是 v7 中央区的主体。

**目标**（x 以 576 为轴；我们底板中心也是 576，值可直接用）：

| 元素 | 目标 | 数据来源 |
|---|---|---|
| 牌型大字 | 居中 y≈212，18 号橙 `#E67E22`；空桌显示「桌面: 空」14 号灰 | `CardPatterns.get_pattern_name()` |
| 上一手小卡 | 72×90，三张居中（步距 72） | `game_manager.table_cards`（面朝上的上一手） |
| 副标题 | 居中 y≈344，10 号灰：「上一手 · 人机 1 打出 · 3 张 · 族炸 · 接炸中」 | `table_player_index` + `table_cards` + 链状态 |
| 弃牌计数 chip | (534,362) 84×20，圆角 10，`弃牌 12` 9 号 | ⚠ 引擎侧没有弃牌堆，见下 |

**实装值**（纵向预算已经被 §3.1 的底板钉死在 287..426，139px）：

```
table_text_rect()  → (320, 287) 494×26      # 大字：18 号 + 牌型色，居中；空桌 18 号灰「桌面: 空」
table_slot_area()  → (320, 313) 494×90      # 小卡行：72×90，水平居中（中心 567，底板中心 576）
table_sub_rect()   → (320, 403) 494×23      # 副标题：10 号 #6B7280，居中，省略号截断
deck_pile_rect()   → (826, 328) 44×60       # 牌库堆：纵向对小卡行居中
table_chip_rect()  → (818, 390) 52×20       # 弃牌 chip：牌库堆正下方、右沿同 870
```

大字 / 副标题的**文案分工**（这是本节真正的改动，不只是字号）：

| 节点 | 文案 | 例 |
|---|---|---|
| `TableLabel`（大字，18 号） | 只有牌型名 | `桌面: 族炸` / `桌面: 单质` / `桌面: 空` |
| `TableSubLabel`（副标题，10 号） | 谁打出 · 几张 · 元素串 / 化学式（化合物名）· 免疫 ·（投票认定）· ⚠接炸中 | `人机 1 打出 · 3 张 · NaCl（氯化钠）· ⚠接炸中` |

**弃牌口径（实装后的版本）**：`GameManager.player_discard_and_pass()` 只 `remove_cards()` + 写日志，
牌面不保留 → 中央区画 `table_cards`（面朝上的上一手），弃牌**只给计数 chip，不画牌面**。

**与本节原计划的 4 处偏差**：

| # | 计划 | 实装 | 原因 |
|---|---|---|---|
| D1 | 大字 y≈212 / 副标题 y≈344（整屏坐标） | 大字 290..313、小卡 313..403、副标题 403..426 | v7 的 y 是「整桌底板还没有」时的坐标；§3.1 之后中央区只剩 290..426，`HINT_BOTTOM` 466 与教程带 284 把它上下夹死 |
| D2 | 大字 26 高 + 副标题 14 高（整块 290 起） | **26 + 90 + 23 = 139**，整块上移到 **287..426** | 实测：`Label` 的**初始**最小高度是 23（字体未解析时的默认字号），`Control.set_size` 当场被它钳住；字体解析完 18 号的真实最小高是 26（于是被撑到 26），10 号只有 14 —— 但 `Control` **只长不缩**，副标题永远停在 23（探针实测 `TableLabel size=26/min=26`、`TableSubLabel size=23/min=14`）。所以行高按 26 / 23 给、两处缝归零，整块从 290 上移 3px 到 287（教程文本底 284 下留 3px），底沿正好 426 |
| D3 | chip (534,362) 84×20 | **(818,390) 52×20** | 放中央会与副标题行（403..426）抢同一条 36px 的带；放牌库堆正下方、右沿对齐 870，7 张牌时槽位右沿正好 814、永远不会压卡 |
| D4 | 计数放 UI 层，**不改引擎** | **引擎加 `discard_count` 展示字段**（`init_game` 清零、3 处弃牌点 +1） | AI 达上限自动弃牌走 `player_pass()` 内部（`_ai_pick_discard`），**不经过任何 UI 回调**，纯 UI 计数会漏。已按红线处理：**不进 `_canonical_string()`**（`verify_table_area` 断言改它不影响 `state_hash`），但**进 `to_snapshot()`**（重连 / 中途加入要能显示这个数字，与 `turn_count` 同理） |

**退役的节点 / 函数**：`TableTitleLabel`（「桌面」四字小标题，§1 起就已 `visible=false`）与
`Layout.table_title_rect()` 一并删除 —— 它的位置和职责由 18 号大字接管；`verify_seats` 改成断言
`scene.table_title_label == null`，防止有人再建一个重复的小标题。

**必须跟着改的 5 处引用**（漏一处就错位，而且不会报错）：

1. `Layout`：`TABLE_TITLE_H` 保持 26、`TABLE_TITLE_GAP` 2→0、新增 `TABLE_SUB_H`(23) / `TABLE_SUB_GAP`(0) /
   `TABLE_CHIP_*`、`TABLE_CONTENT_TOP` 290→**287**；`table_content_rect()` 高度改到
   `table_sub_rect().end.y`（426），教程第 2 步的高亮框跟着变；
2. `band_violations()`：中央五块（大字 / 出牌槽 / 副标题 / 牌库堆 / chip）**互不相交** + 副标题与
   chip 不得压提示条顶（426）；chip 与副标题「y 相交但 x 不相交」这一条用 `intersects()` 精确判；
3. `Main.tscn` 的 `TableLabel`：13 号黑 → **18 号 #2B3D4F**、290..316 → **290..313**、加 `clip_text`；
4. `UITheme`：新增 `discard_chip`（白底 0.78 + 中性 1px 描边 + 圆角 10），不用按钮的深蓝底 —— 否则抢牌库堆的重心；
5. `TableArea`：`_set_table_text()` 固定写 18 号（防有人把 tscn 改回 13）、新增 `_set_table_sub_text()`、
   `_update_table_decor()` 里刷新 chip（0 张压暗 0.6）。

**测试**：`verify_table_area` 93 / `verify_layout` 93 / `verify_seats` 76 / `verify_vote_ui` 47 /
`verify_pattern_ambiguity` 57 条全绿；全量 **62/62**。新增断言覆盖：大字只写牌型名（不含「打出」）、
副标题含出牌者与张数、空桌清副标题、chip 跟着引擎计数、`discard_count` 不进 `state_hash` 但进快照、
chip 不吃点击 / 不叠牌库堆 / 不叠出牌槽。

**风险**：中。槽位 / `CardMotion` 落点 / 教程第 2 步三处已统一走 `Layout.table_slot_rects()`，
挪中央布局不会再散（这是 §12-1 提前还掉的债）。

### 3.3（§3）牌库堆形态

**现状**：内容行右侧 (826,329) 44×60 单张卡背，数字压在卡背上。
**目标**：3 张 64×82 互错 3px（起点 (56,318)）+「牌库 N」10 号字在下方 (88,412)。
**顺带**：给「状态栏不出现『牌库』字样」补一条断言（M5 已删，防回归）。
**风险**：低（纯绘制 + 一个数字）。

### 3.4（§11 / 原 M3 §2 遗留）`InfoLabel` 两行文案落点 —— ✅ 已落地

**问题**：`InfoLabel` 从 §2 起 `visible = false`，它最后两行从牌桌上彻底消失：

- `【特殊模式】<差异摘要>`（非标准局才有；状态栏只给模式名，不给「族炸无冷却 / 溢出化合物不免疫族炸」这种差异）；
- `【补充规则】有机物胜利 / 顺序牌型 / 卤族互化 / 元素限制`（**开了也看不到**，只能回开局页 / 帮助页）。

**实装**（与本节原建议的差别：位置从 (824,250) 312×28 挪到 **186**，高度 28 → **52**）：

| 项 | 实际值 |
|---|---|
| 几何 | `Layout.mode_strip_rect()` = (824, 186) 312×52 —— 上让警告 toast（底 178）8px、左沿与席位卡带右沿 / toast 左沿同线、右沿 1136、底 238（距内容行顶 290 / 操作面板顶下限 300 都还有余量；§3.1 之后它落在底板之内，由树序压在底板之上） |
| 为什么不是 250 / 28 高 | 250 会落在教程文本带（186..284）中线，且 28 只够一行；模式摘要「骷髅炸金服：族炸无冷却 · 溢出化合物不免疫族炸」有 30 字，296px 宽必须折两行，规则行还得占一行 → 3 行 = 52 |
| 内容 | `【特殊模式】<名字：差异 · 差异>` + `【补充规则】有机物·顺序·互化·元素限制+N`（短名 + 点号分隔，312px 只放得下 24 个 12 号汉字） |
| 显隐 | 标准局 + 四条规则全关 → 隐藏（零噪音）；**教程局一律隐藏**（教程文本带与窄条横向相交，判定条件与 `TutorialLabel` 同源） |
| 样式 | `UITheme` kind `mode_strip`；12 号 #525C6B、`max_lines_visible = 3`、`clip_text` |
| 刷新 | `TableArea._update_status_bar()` 第一行调 `_update_mode_strip()`（早退分支也会清掉） |

**不再动的东西**：`InfoLabel` 仍隐藏、仍写完整长文案（`verify_game_mode` 在读），4 行预算
`INFO_LABEL_MAX_LINES` 不变；窄条是新增的 `ModeStripPanel` / `ModeStripLabel`（`ContentLayer`，不吃点击）。

**回归**：`tests/verify_mode_strip.gd` **46 条**（几何 / 与教程带相交这一前提 / 节点层级 /
标准局隐藏 / 特殊模式 / 四条规则逐条叠加 / 两者并存两段 / 教程互斥 / `InfoLabel` 契约 / 幂等）。

### 3.5 ⏸ 待决策（先记录，不排期）

1. **手牌宽排**：v7 八张铺 85..751（步距 ≈81.5），我们 `CARD_STEP_MAX = 60` → 实际 160..676，
   且会触发紧凑牌面（重叠露出 < 72%）。放宽步距会让窄条更难读 —— 需要拍板。
2. **手牌 ±10° 旋转**（D3 的后续）：命中判定是轴对齐矩形（`base_pos` 被 7 处共用），
   旋转后热区会与视觉错位。建议维持横排。

### 3.6（§13）视觉打磨：围坐 / 流动 / 居中 / 指示精简 —— ✅ 已全部落地（2026-12-02）

**来历**：2026-12-02 看实机截图后提的四条反馈。四条都不是「功能缺失」，而是「信息对了、读法不对」——

| # | 反馈 | 诊断（代码层面） | 落点 | 状态 |
|---|---|---|---|---|
| a | 席位卡横排，不像围着桌子坐 | `seat_rects()` 把三张卡放在 y=82 同一条直线上；四条边只有三条有「人」（玩家自己在下方手牌带），卡也是直角，没有朝向 | 新增 `Layout.seat_poses()`（**`seat_rects()` 返回值语义不动**）+ `SEAT_ARC_LIFT` / `SEAT_TILT_DEG`；`Seats._build_card` 读 pose、`pivot_offset = size*0.5` | ✅ |
| b | 方向环不动，看不出往哪边走 | `DirectionRing` 只有 `refresh()`（方向变了才 `queue_redraw()`），没有任何逐帧钩子 → 静止 | `DirectionRing.tick(delta)` + `Layout.ring_dash_spans(..., phase_deg)`；`GameUI._process` 在环可见时调用 | ✅ |
| c | 上一手不在环中间 | 环是按「避抽屉 312 / 避操作列 890 / 避席位带 186 / 避提示条 426」反推的**整桌环**（330..866 × 190..374），与出牌行（320..814 × 313..403，中心 (567,358)）毫无几何关系 → 偏左 31、偏下 76 | `RING_CENTER (598,282) → (567,369.5)`、`RING_RX 268 → 243`、`RING_RY 92 → 52.5`；环 = **324..810 × 317..422** | ✅ |
| d | 席位卡右上角的 ❄ / ⏸ / ⚠ 突兀 | 3 个 20px **满饱和实心圆**，视觉重量超过卡内一切（名字 13 / 手牌数 11 / 牌背 26×33）；且 ❄⏸⚠ 是彩色 emoji 字形，`add_theme_color_override` 对它无效 → 颜色不由我们控制、跨平台还会变形 | 20px 圆底 → **无底 10px 彩色单字「冷 / 过 / 炸」**（橙 / 灰 / 红），`step 24 → 16`；`SeatBadge0..2` 从 Panel 换成 Label（**节点名不变**，`verify_seats` 现有 7 条 `.visible` 断言一行不用改） | ✅ |

**三条不变量（四项都不许破）**：

1. 几何仍只有 `Layout` 一处真源，`verify_layout` 的逐像素比对必须继续全绿；
2. 环 / 席位卡仍是**纯表现层**：只读 `direction_clockwise` / `players`，不写快照、不进 `state_hash`；
3. 287..426 的中央预算不动 —— 环变小之后**不许**为了「看起来更大」去动 `TABLE_CONTENT_TOP` 或副标题行高。

**a. 围坐（浅弧 + 内倾）—— ✅ 已落地（2026-12-02）**

```
SEAT_TOP_Y 82 → 78        # 给旋转后的 AABB 让 4px（110·sin2° ≈ 3.9）
SEAT_ARC_LIFT   = 6        # 中间那张抬起：y = base − lift·(1 − (2t−1)²)（带内只剩 14px 余量）
SEAT_TILT_DEG   = 2.0      # 左 +2° / 中 0° / 右 −2°
SEAT_COMPACT_TILT = 1.5    # 4~7 张的紧凑卡：只倾斜不抬升（底 150 外扩 2.2 → 落在 152 文案行的行距里）
seat_poses(n) → [{rect, rot_deg}]   # 新接口；seat_rects(n) 的返回值保持原样
```

- 旋转必须配 `pivot_offset = size * 0.5`，否则绕左上角跳位（卡会往右下「甩」半张卡）；
- 旋转后 AABB 垂直外扩 ≈ `w/2·sinθ + h/2·(1−cosθ)` = 110·0.0349 ≈ **3.9px**；带内余量只有 `186 − 68 − 104 = 14px`，
  所以取 **y = 78 / lift = 6**：两侧 AABB 底 185.9 < 186 ✓、中间 AABB 顶 68.1 > 68 ✓
  （lift 给到 10 中间卡的角就会探出底板 4px，别再加大）；
- 验收：3 人局三张卡呈浅弧、两侧微微内倾；5~7 人局第二行不越 186（既有约束不变）；
- 测试：`verify_seats` 新增 pose / pivot / rotation 共 17 条 + `y 82 → 78` 两条改值；
  `Layout.band_violations()` 用 `seat_aabb()` 判「斜卡在带内 / 板内」（`verify_layout` / `verify_table_area` 复验全绿）。

**实装值**：

```
Layout.SEAT_TOP_Y 82 → 78.0        # 旋转后 AABB 上下各外扩 2.9px，仍落在 68..186
Layout.SEAT_ARC_LIFT = 6.0         # 只有 2~3 张大卡的中间那张抬（1 张不排弧）
Layout.SEAT_TILT_DEG = 2.0         # 左 +2° / 中 0° / 右 −2°
Layout.SEAT_COMPACT_TILT = 1.5     # 4~7 张：只倾斜、不抬升（第一行顶 72 已贴底板）
Layout.seat_poses(n) → [{rect, rot_deg}]   # seat_rects(n) 一行未改
Layout.seat_aabb(rect, deg)        # 绕中心的旋转外包框，band_violations 用它判带内
Seats._build_card(pose)：pivot_offset = size · 0.5 → rotation_degrees = pose.rot_deg
verify_seats：84 → 103 条（新增 1b 围坐段 17 条 + 实况 rot / pivot 2 条）
```

**b. 流动 —— ✅ 已落地（2026-12-02）**

- `Layout.ring_dash_spans(count, ratio, phase_deg = 0.0)`：相位只加在 `a0` 上（默认 0 → 旧断言不破）；
- `DirectionRing.tick(delta)`：`_phase += delta * 55.0 * (cw ? +1 : −1)`（一圈 ≈ 6.5s）→ 重画 56 段虚线 + 10 个渐隐光点（主点 r 3.5、尾巴递减）+ 箭头亮度 `0.75 + 0.25·sin(_phase)`；
- `GameUI._process`：`if ui_ring.node != null and ui_ring.node.visible: ui_ring.tick(delta)` —— 教程期环本就 `visible=false`，自动不 tick；
- 逆时针 = 相位反向 + 橙色 → 方向一眼可辨；`direction_clockwise` 仍是唯一真源；
- 测试：`verify_direction_ring` 新增 tick 推进 / 回绕 / ccw 反向 / 隐藏不 tick 4~6 条；`verify_ui_perf` 帧预算复验（每帧多约 200 个图元）。

**实装值**：

```
DirectionRing.RING_FLOW_DEG_PER_SEC = 55.0   RING_DOT_COUNT = 10   RING_DOT_R = 3.5
			RING_DOT_FADE = 0.72             RING_TAIL_STEP_DEG = 7.0
			RING_ARROW_PULSE = 0.25          # 箭头亮度 0.75 .. 1.0 呼吸
tick(delta)：_phase = fposmod(_phase + delta × 55 × (cw ? +1 : −1), 360)
_on_draw：56 段虚线（带相位）+ 10 个渐隐光点（头 r 3.5 → 尾 r 1.4）+ 箭头按相位呼吸
GameUI._process：game_page.visible ∧ node.visible → ui_ring.tick(delta)
verify_direction_ring：45 → 59 条（45 → 55 是流动段；+4 条是「光点流向 = 虚线流向」的修复回归）
```

**c. 居中（把「整桌环」改成「上一手取景环」）—— ✅ 已落地（2026-12-02）**

| 量 | 现在 | 改成 | 理由 |
|---|---|---|---|
| `RING_CENTER` | (598, 282) | **(567, 369.5)** | 与出牌行 / 大字 / 副标题同一轴线（中心 567） |
| `RING_RX` | 268 | **243** | 环 324..810，包住出牌行 320..814（左右各让 4） |
| `RING_RY` | 92 | **52.5** | 环 317..422，包住出牌行 313..403 + 副标题 403..426（上下各让 4） |
| 语义 | `RING_LEFT_GAP 18` / `RING_RIGHT_GAP 24` | **`RING_SLOT_INSET = 4`** | 从「让开邻居」翻成「框住上一手」 |

- 不压提示条（422 < 426）✓、不碰席位带（317 > 186）✓、仍在底板内 ✓；
- 牌行中心 y = 358 vs 环心 369.5 → 差 11.5px（副标题占了环的下半），肉眼上牌正好在环内偏中；
- 7 张牌时出牌行填满 494px，会比环宽出 4px —— 这是「牌在环上」的正常遮挡（环画在 ContentLayer 之下），不视为违规；
- `band_violations()` 三条改写：环在底板内 / 环 = (出牌行 ∪ 副标题行) **内缩** `RING_SLOT_INSET` / 环不压提示条与席位带；
- 副作用：整桌环的「围桌」感减弱 → 由 a 的弧形席位 + b 的流动光点补；
- 测试：`verify_direction_ring` 几何段 4~6 条改值；`verify_layout` / `verify_table_area` 定向复验。

**实装值**：

```
RING_SLOT_INSET = 4.0    RING_RX = 243.0    RING_RY = 52.5
RING_CENTER = (567, 369.5)          # = 出牌行中心 x / 环 317..422 的中线
ring_rect() → (324, 317) 486×105    # = (出牌行 320..814 × 313..426) 内缩 4
band_violations：ring.is_equal_approx(slot.merge(sub).grow(-4)) + 圆心 x/y 自洽
				+ 环底 < 426 + 环顶 > 186
verify_direction_ring：40 → 45 条（几何段 3 条旧断言换成 8 条）
```

**d. 指示精简（席位卡徽章）—— ✅ 已落地（2026-12-02）**

```
SEAT_BADGE_SIZE 20 → 12      # 改为「字框」宽
SEAT_BADGE_FONT 12 → 10
SEAT_BADGE_STEP 24 → 16
SEAT_BADGE_FROM_RIGHT 36 → 8
SEAT_BADGE_TOP 8 → 6
BADGE_TEXTS ["❄","⏸","⚠"] → ["冷","过","炸"]      # 与 BADGE_COLORS 一一对应
```

- 为什么换字不换符号：① emoji 是彩色位图字形，`font_color` 覆盖不了 → 颜色不可控；② `⚠` 语义含糊（「接炸中」不是警告）；③ 全项目其余 UI 都是汉字；
- `UITheme` 删 3 个 `seat_badge_*` kind（唯一引用点就在 `Seats._build_card`），改由 `Seats.BADGE_COLORS` 提供字色；
- 徽章节点由 `Panel`（带 StyleBox 圆底）+ 子 `Label` → **单个 `Label`**，节点名仍是 `SeatBadge0/1/2`，右对齐；
- **本次不动**状态栏的 `牌权：玩家 1 ❄⏸`（深色底上的小符号观感不同），记为「emoji 口径统一」待办；
- 测试：`verify_seats` 现有 7 条 `.visible` 断言全部保留，新增 6 条（是 Label / 文案「冷」/ 无 StyleBox /
  字号 10 / 右对齐 / 旧 `SeatBadgeLabel0` 已退休）；本套 **76 → 84 条**。

**实装值**：

```
SEAT_BADGE_FROM_RIGHT = 8.0   SEAT_BADGE_TOP = 6.0
SEAT_BADGE_SIZE = 12.0        SEAT_BADGE_STEP = 16.0   SEAT_BADGE_FONT = 10
SeatBadge0..2 = Label（右对齐 / 字色 BADGE_COLORS / 无 StyleBox），节点名不变
UITheme：删 seat_badge_cooling / passed / chain 三个 kind（原地留一行注释说明去处）
```

**执行顺序**：d（最小、先定调）→ c（几何重排）→ b（动画）→ a（席位 pose，测试面最大）→ 文档收尾 + 全量 62 套。**✅ 四项已全部落地（四个 commit）**。

### 3.7 席位卡重排：弧上等分 + 删中央大字 + 环降速 —— ✅ 已落地（2026-12-02）

**来历**：§3.6-a 的「浅弧 6px + 内倾 2°」实机看着还是「一排贴在顶上的卡片」——
弧只有 6px（带里余量 14px 卡死）、倾斜 2° 根本读不出来。同时中央那行 18 号
「桌面: 空」在空桌时是一句废话，环下常驻的「提示: 可用牌型…」也在抢中央的空白。
于是推翻 §3.6-a 的姿态方案，改为「**弧上等分 + 小卡**」并清掉中央冗余文字。

| # | 改动 | 关键值 |
|---|---|---|
| 1 | 席位卡：**卡心沿上凸弧等分**，三档尺寸 | 1~3 人 180×86（两端顶 96 / 弧幅 24）；4 人 160×76（106 / 34）；5~7 人 104×52（130 / 46）；两端卡底 182 |
| 2 | **删掉倾斜** | `SEAT_ARC_LIFT / SEAT_TILT_DEG / SEAT_COMPACT_* / SEAT_THREE_X / seat_poses() / _seat_pose_of() / seat_aabb()` 全部退休；`Seats` 不再设 `pivot_offset` / `rotation_degrees` |
| 3 | 小卡收敛 | 5~7 人（s = 0.50）不画牌背堆；行动圆点 3px 下限；字号改走缓曲线 `lerp(0.80, 1.0, s)`（名字 13/12/12） |
| 3b | 卡内三条「夹缝」下限（截图后补） | 名字→手牌数行距 `SEAT_TEXT_MIN_ROW_H = 19`、手牌数行高 `SEAT_COUNT_INK_MIN = 16`、徽章行距 `SEAT_BADGE_STEP_MIN = 15`；牌背堆顶取 `max(56·s, 手牌数行底 + SEAT_PILE_MIN_GAP=3)` —— 4 人档（76 高）原来会「字压牌」 |
| 4 | **删 18 号大字** | `TableLabel` 节点 / `GameUI.table_label` / `TableArea._set_table_text()` / `_tween_table_label_reveal()` / `Layout.table_text_rect()` / `TABLE_TITLE_H` 一起退休；牌型名并入副标题首位 |
| 5 | 中央上移 26px | 出牌行 287..377、副标题 377..400、牌库堆 302..362、chip 364..384；环 291..396（圆心 y 343.5，rx/ry 不变） |
| 6 | 环降速 + 呼吸解耦 | `RING_FLOW_DEG_PER_SEC 55 → 26`（一圈 13.8s）；新增 `_elapsed` + `RING_ARROW_PERIOD = 3.4`，呼吸不再跟相位一起变慢 |
| 7 | 提示行「有话说才出场」 | `card_info_label` 默认 `visible = false`，只有 ⚠终止 / 观战 / 等待 / 交接 / 提示按钮这几类文案才显示；文本照写（15+ 份测试仍读 `.text`） |

**几何（唯一真源 `Layout.seat_rects(n)`）**：

```
u   = i / (n − 1)                         # 0（最左）.. 1（最右）
x   = 44 + u · (816 − 44 − w)             # 两端卡贴住 44 / 816
top = base − lift · (1 − (2u − 1)²)       # 两端 0、中间抬满（抛物线）
base = 186 − 4 − h                        # 两端卡底 182
n = 3  → x 44 / 340 / 636, top 96 / 72 / 96
n = 4  → x 44 / 248 / 452 / 656, top 106 / 76 / 76 / 106
n = 7  → x 44 / 155.3 / 266.7 / 378 / 489.3 / 600.7 / 712（步距 111.3、缝 7.3px）
```

- 为什么 5 张起压到 104：7 张要在 44..816（772px）里一行放完，104×7 = 728 只剩 44px 分 6 个缝；
  再宽就必然重叠（`band_violations` 现在直接断言「相邻两张不相交」）；
- 为什么不再倾斜：带里只有 4px 余量，一扫角就出底板；而弧靠「高度差」已经读得出来；
- `band_violations` 的席位段从 4 条 AABB 断言换成 2 条（**不重叠** + **在带内**），
  行数从「4 张大卡 + 2 行紧凑」收敛成「一行 1~7 张」；
- 中央删大字后 `band_violations` 同步删掉「大字底压出牌槽 / 大字右压牌库堆」两条。

**实机截图补记（2026-12-03，三处都只在卡压小时露出来）**：

1. **`Control.size` 必须在 `add_child()` 之后设**。原实现「先 `size` 再挂树」，`Label` 会被
   默认字号的最小尺寸 **16×23** 撑住（`Control` 只长不缩，之后的 `font_size` 覆盖缩不回来）：
   小卡徽章探出卡右沿 2px、大卡「手牌 8」压到牌背堆上。`Seats._build_card()` 全部改成
   「先挂树、再 position / size」（详见 `ARCHITECTURE.md`「`Control.size` 与 `add_child()` 的先后」）。
2. **牌背堆要让过手牌数行**：4 人档卡只有 76 高，`56·s` 摆出来的堆顶会顶到「手牌 8」的文字，
   堆顶改取 `max(56·s, 手牌数行底 + 3)`。
3. **行距下限按「墨高」而不是按缩放**：名字 13 号字墨高 18、小卡 12 号墨高 17，所以行距下限
   是 19（原 16 会让 12 号字两行贴住）；徽章 10 号字墨高 13，行距下限 15。

**验收**：3 人局三张卡呈明显弧线（中间高 24px）、7 人局一行排开不重叠；空桌中央一个字都没有；
打出一手牌时牌型名在副标题最前、整行按牌型上色；环缓慢流动（13.8s 一圈）且箭头呼吸保持 3.4s；
卡内文字 / 徽章不出卡沿、牌背堆不压字（4 / 7 张两种档位都量过）。

**测试**：`verify_seats` **103 → 139 条**（弧 24 条、小卡几何 5 条、退休断言 3 条，删掉 pose/AABB 段；
截图后追加「徽章列整列在卡内 + 行距 ≥ 字高」「牌背堆顶让过手牌数行」「8 人局 7 张卡落在弧上
且实况 Label 盒子不出卡沿」共 12 条）；
`verify_direction_ring` 59 → 62 条（降速 + 呼吸解耦 3 条）；
`verify_table_area` / `verify_hand_layout` / `verify_motion` / `verify_pattern_ambiguity` 的
`table_label` 断言全部改到 `table_sub_label`；全量 **62/62**。

---

## 4. 红线（不变）

1. 不动 `GameManager` 的规则 / AI / 联机判定；不给引擎加「弃牌堆」数组（会牵动 `state_hash` 与快照）。
   **唯一例外（§3.2 D4）**：`discard_count` 是一个**展示计数** —— 只在 `init_game` 清零 + 3 处弃牌点 +1，
   **不进 `_canonical_string()`**（`verify_table_area` 已锁），仅进 `to_snapshot()` 供重连 / 中途加入显示；
   想再加任何引擎字段，先回 §3.2 确认「不进指纹」这条还站得住。
2. 席位卡 / 桌面大字 / 副标题都是**表现层**，只读 `players` / `table_cards`，不写快照；
   弃牌 chip 只读 `get_discard_count()`，自己不记数（记了会与 AI 自动弃牌漏计对不上）。
3. 日志面板 × 第零关「规则提醒」的互斥必须保留（挪抽屉位置时最容易破）。
4. 几何只从 `Layout` 取；`Main.tscn` 的 offset 只是编辑器预览，`verify_layout` 会逐像素比对。
5. 每个里程碑一节 = 一个 commit；提交前跑全量 62 套。

---

## 5. 验收

```bat
%TEMP%\all.bat
:: 期望末行 RESULT: 62/62 PASSED

:: 定点
%TEMP%\gtm.bat tests/verify_layout.gd tests/verify_table_area.gd tests/verify_seats.gd tests/verify_mode_strip.gd tests/verify_tutorial_layout.gd tests/verify_hand_layout.gd tests/verify_motion.gd
```

**人工**（每次改动后至少走一遍）：

1. 3 人局：席位卡是 **3 张 180×86**（x 44 / 340 / 636），**中间那张高 24px**、整排呈一道上凸弧，
   卡不旋转；7 人局是一行 104×52、缝 7.3px，谁也不压谁；
2. 5~7 人局：小卡上不画牌背堆，只剩头像 / 名字 / 手牌数 / 徽章；
3. 第零关：6 步高亮框都框在对的东西上，规则提醒只有一个来源；
4. 打出一手族炸：中央只有「小卡行 + 副标题」（**没有大字**），副标题首位是牌型名、
   整行按牌型上色；牌库堆下面出现「弃牌 N」chip；方向反转时环与状态栏文字同时变橙、读「逆时针」，
   环缓慢流动（13.8s 一圈）；
5. 任意一条补充规则打开：§3.4 的窄条必须出现；关掉 → 消失。
6. 桌面底板：左右沿 16 / 1136 与手牌带、模式窄条同一条竖线，底沿 466 正好压在「我的手牌:」顶边；
   内层虚线与 7 条竖线等分、不穿过任何卡片（席位卡 / 抽屉 / 提示条 / 按钮都浮在板上）。

---

## 6. 建议执行顺序

| 顺序 | 任务 | 风险 | 产出 |
|---|---|---|---|
| 1 | 提交 M3 §2（席位卡） | 低 | 干净的里程碑节点 ✅ |
| 2 | §3.4 模式 / 补充规则窄条 | 低 | 止血「开了规则看不见」✅ |
| 3 | §3.1 桌面底板铺满 | 中高 | 观感最大跃升 ✅ |
| 4 | §3.2 中央「上一手」 | 中 | v7 中央区成型 ✅ |
| 5 | §3.6 视觉打磨：d 徽章 → c 居中 → b 流动 → a 围坐 | 低~中 | 四条观感反馈收口 ✅ |
| 6 | §3.3 牌库堆形态 | 低 | 细节收口 |
| 7 | §3.5 两个待决策项 | — | 需要拍板 |

---

## 7. 变更日志

| 日期 | 事项 |
|---|---|
| 2026-11-2x | M1 牌桌框 / M2 工具簇 3→5 / M3 手牌弧 / M5 状态栏三行 + 方向环 依次落地 |
| 2026-12-01 | M3 §2 席位卡落地：`ui/Seats.gd` + `Layout.seat_*`；`InfoLabel` / `TableTitleLabel` 退休；<br>牌桌文案搬进框内标题行；`CardMotion` 兜底与 `Level0Overlay` 改走 Layout；`verify_seats` 76 条；全量 61 套绿 |
| 2026-12-01 | 本文建立：把旧稿 `M3_待改清单_Cline.md` 与实际实现对齐，列出 8 条修订 + 5 项剩余工作 |
| 2026-12-01 | §3.4 落地：`Layout.mode_strip_rect()` (824,186) 312×52 + `TableArea._build/_update_mode_strip()` +<br>`UITheme` kind `mode_strip`；标准局零噪音、教程局隐藏（与 TutorialLabel 同源条件）；<br>`verify_mode_strip` 45 条 + `band_violations` 新增 6 条；全量 **62 套绿** |
| 2026-12-01 | §3.1 落地：`table_frame()` (324,290) 548×136 → **(16,68) 1120×398**（底沿 466 与手牌小标题 / 抽屉 / 提示条同线）；<br>新增 `ui/TableInner.gd`（内层虚线 + 8 等分网格）/ `Layout.table_inner()` / `table_grid_x()` / `table_content_rect()`；<br>`band_violations` 语义翻成「底板包住四邻」；`Level0Overlay` 第 2 步改框内容区；<br>`verify_layout` 93 / `verify_table_area` 93 / `verify_seats` 76 / `verify_tutorial_layout` 100 条全绿；全量 **62/62** |
| 2026-12-02 | §3.2 落地：中央区「上一手」完整版（18 号牌型大字 + 72×90 小卡行 + 10 号副标题 + 弃牌 chip），<br>内容行 **287..426**（26 + 90 + 23，零缝）；`discard_count` 按红线例外进引擎（不进 `state_hash`、只进快照）；<br>`verify_table_area` 93 / `verify_layout` 93 / `verify_seats` 76 / `verify_vote_ui` 47 条全绿；全量 **62/62** |
| 2026-12-02 | §3.6-d 落地：席位卡徽章 **20×20 实心圆 + ❄⏸⚠ → 无底 10 号单字「冷 / 过 / 炸」**（橙 / 灰 / 红）；<br>`SEAT_BADGE_*` 收成 8 / 6 / 12 / 16 / 10；`SeatBadge0..2` 由 Panel 换成 Label（节点名不变）；<br>`UITheme` 删 `seat_badge_cooling / passed / chain`；`verify_seats` **76 → 84 条**；全量 **62/62** |
| 2026-12-02 | §3.6-c 落地：方向环从整桌环 **330..866 × 190..374 → 取景环 324..810 × 317..422**（中心 (567,369.5)、rx 243 / ry 52.5）；<br>`RING_LEFT_GAP / RING_RIGHT_GAP` → `RING_SLOT_INSET = 4`；`band_violations` 三条改写（环 = 出牌行 ∪ 副标题内缩 4）；<br>`verify_direction_ring` **40 → 45 条**；全量 **62/62** |
| 2026-12-02 | §3.6-b 落地：方向环**会流动** —— `tick(delta)` 相位 55°/s（一圈 ≈6.5s，逆时针反向）+ 10 个渐隐光点 + 箭头亮度呼吸；<br>`Layout.ring_dash_spans()` 新增 `phase_deg`（默认 0，旧断言不动）；`GameUI._process` 仅在「游戏页 + 环」可见时调用；<br>`verify_direction_ring` **45 → 55 条**；全量 **62/62** |
| 2026-12-02 | §3.6-a 落地：席位卡**围坐** —— `Layout.seat_poses()`（中间抬 6 / 左 +2°、中 0°、右 −2°）+ `seat_aabb()`（绕中心旋转外包框）；<br>`SEAT_TOP_Y` **82 → 78**（给斜卡 AABB 让 4px，62..186 的带里余量恰好够）；`Seats._build_card` 改读 pose、`pivot_offset = size · 0.5`；4~7 张紧凑卡只倾斜 ±1.5° 不抬升；<br>`band_violations` 新增「旋转后 AABB 在带内 / 板内」四条；`verify_seats` **84 → 103 条**；全量 **62/62** |
| 2026-12-02 | §3.6-b 修复：光点头角原写 `head = _phase * dir`，把方向乘了两次 —— **逆时针时光点与虚线反向流动**。改为 `dot_head_deg() = _phase`、`dot_tail_deg(k) = _phase − dir·7·k`，流向只由相位符号决定；<br>`verify_direction_ring` **55 → 59 条**（顺 / 逆各两条流向断言）；全量 **62/62** |
| 2026-12-02 | §3.7 落地：席位卡改**弧上等分 + 三档小卡**（180×86 / 160×76 / 104×52，弧幅 24 / 34 / 46，两端卡底 182），`seat_poses / seat_aabb / SEAT_TILT_DEG / SEAT_COMPACT_*` 全部退休、卡不再旋转；<br>5~7 人不画牌背堆、字号改缓曲线；**删 18 号中央大字**（`TableLabel` / `table_text_rect()` / `TABLE_TITLE_H`），牌型名并入副标题；<br>中央上移 26px、环 317..422 → **291..396**；环速 **55 → 26°/s** 且呼吸按 `_elapsed` 独立 3.4s；提示行默认隐藏；<br>`verify_seats` **103 → 127 条**、`verify_direction_ring` **59 → 62 条**；全量 **62/62** |
| 2026-12-03 | §3.7 收尾（实机截图对照）：修 **`Control.size` 在 `add_child()` 之前设会被「默认字号」最小尺寸 16×23 撑住** —— 小卡徽章探出卡右沿 2px、「手牌 8」压到牌背堆；<br>`Seats._build_card()` 全部改成「先挂树、再 position / size」；卡内三条夹缝下限（行距 19 / 手牌数行高 16 / 徽章行距 15），牌背堆顶取 `max(56·s, 手牌数行底 + 3)`；<br>`verify_seats` **127 → 139 条**（徽章列在卡内 + 行距 ≥ 字高、牌背堆让过手牌数行、8 人局实况 7 张卡与 Label 盒子不出卡沿）；全量 **62/62** |
