# 化学碰撞 — 程序架构与实现文档

> **版本**: 15.7  
> **日期**: 2026-12-08  
> **引擎**: Godot 4.x / GDScript

---

## 目录

1. [项目概览](#1-项目概览)
2. [文件结构](#2-文件结构)
3. [数据层 - CardData.gd](#3-数据层---carddatagd)
4. [数据层 - CardDatabase.gd](#4-数据层---carddatabasegd)
5. [逻辑层 - 牌型计算](#5-逻辑层---牌型计算cardpatternsgd--compoundsolvergd)
6. [逻辑层 - GameManager.gd](#6-逻辑层---gamemanagergd)
7. [逻辑层 - 辅助模块](#7-逻辑层---辅助模块)
8. [表现层 - GameUI.gd](#8-表现层---gameuigd)
9. [场景结构 - Main.tscn](#9-场景结构---maintscn)
10. [数据流](#10-数据流)
11. [关键算法](#11-关键算法)
12. [触屏档案（A1/B/C/A6-1）](#12-触屏档案a1bc)

---

## 1. 项目概览

"化学碰撞"是一款以元素周期表为主题的多人卡牌对战游戏。项目按 **MVC 分层**组织：

```
┌─────────────────────────────────────────┐
│                      表现层              │
│  Main.tscn  GameUI.gd（门面 + 转发层）   │
│  scripts/ui · pages · game · tutorial    │
│  scripts/net（联机接线）                  │
├─────────────────────────────────────────┤
│                      逻辑层              │
│  GameManager.gd   →  规则引擎 & 牌权轮转  │
│  CardPatterns.gd  →  牌型判定 & 比大小   │
│  CompoundSolver.gd → 化合物配平 & 命名   │
│  AIPlayer.gd      →  AI 出牌策略        │
│  PlayerManager.gd →  人数规划 & 玩家     │
│  GameLogger.gd    →  信息记录           │
├─────────────────────────────────────────┤
│                      数据层              │
│  CardData.gd      →  卡牌属性定义       │
│  CardDatabase.gd  →  牌库生成 & 洗牌    │
└─────────────────────────────────────────┘
```

---

## 2. 文件结构

```
chemical-1/
├── project.godot                      ← 引擎配置
├── Main.tscn                          ← 6 页场景
├── audio/sfx/                         ← 8 个程序合成音效（16-bit PCM / 48 kHz / 单声道，共 166 KB；D25）
├── scripts/
│   ├── GameUI.gd                      ← 门面：状态/常量/装配/_refresh_ui 编排/全部同名转发（2189 行）
│   ├── CardData.gd                    ← 数据模型：13属性+16族常量+序列化
│   ├── CardDatabase.gd                ← 牌库：29种元素(卤族10/高8/主6/副4)=182张
│   ├── PlayerManager.gd               ← 人数规划：PlayerInfo类/玩家创建/发牌/手牌上限
│   ├── GameLogger.gd                  ← 信息记录：统一日志模块
│   ├── CardPatterns.gd                ← 牌型计算：detect_pattern/族炸/顺序/比大小
│   ├── CompoundSolver.gd              ← 化合物形成：配平/IUPAC命名/有机物识别
│   ├── GameManager.gd                 ← 规则引擎：play_cards/牌权/接炸/上限弃牌
│   ├── GameModes.gd                   ← 对局模式表：模式 → 规则开关（纯数据 + 静态查询）
│   ├── AIPlayer.gd                    ← AI决策：plan() 只读意图 + auto_play() 单机落子
│   ├── TutorialController.gd          ← 教程状态机：关卡初始化/预设手牌/进度检查
│   ├── HelpContent.gd                 ← 帮助中心内容：3 Tab 卡片数据（静态）
│   ├── HintAdvisor.gd                 ← 提示：只读候选 + validate_play 交叉验证
│   ├── ui/                            ← 15 个 UI 模块（RefCounted，只持 _ui 回引；见 §8.0）
│   │   ├── UITheme / TouchMetrics / Toast / PageRouter / CardMotion
│   │   ├── HandView / TableArea / SidePanels / ActionPanel / ToolRow / VoteUI
│   │   ├── Layout（几何真源：纵向带 / 席位卡 / 牌桌框 / 手牌带，纯函数，测试可直 preload）
│   │   ├── Seats（§2 席位卡：一个对手一张，只读 + 签名缓存）
│   │   ├── DirectionRing（§7 出牌方向环：椭圆虚线 + 箭头，纯 _draw）
│   │   └── Sfx（音频层：总线 / 播放器池 / 音量静音 / 事件音效，D25）
│   ├── pages/                         ← PageChrome / StartPage / SuppRulesPage / ModePage / AudioPage
│   │                                    HelpPage / EndPage / TutorialPage / RoomPage
│   ├── game/                          ← GameFlow（开局/结果/步骤重置）/ HintFlow（提示）
│   ├── tutorial/                      ← Level0Overlay（第零关 Phase1~3）
│   └── net/                           ← NetSession / ActionRouter / OnlineUI / NetProtocol
│                                        NetTransport / ENetTransport / LoopbackTransport
│                                        VoteBox（D22 质疑投票纯逻辑）
├── tools/
│   ├── run_tests.gd                   ← 测试运行器（逐个子进程，拿真实退出码）
│   ├── move_funcs.gd                  ← 搬运工具（切片时整段搬方法）
│   ├── gen_facade_list.gd             ← 生成 verify_ui_facade 的方法清单
│   └── unprefix_siblings.gd           ← 搬完还原「同模块兄弟方法」的调用前缀
├── tests/                             ← 58 套 verify_*.gd + net_smoke.gd（多进程真机联机冒烟）
├── CHEMICAL_COLLISION_GAME.md         ← 游戏设计文档
├── GAMEPLAY_RULES.md                  ← 玩法规则文档
├── ARCHITECTURE.md                    ← 本文档
├── AUDIO_SFX.md                       ← 音频层实现说明（D25）
├── COLORING_DOCUMENTATION.md          ← 元素着色文档
├── COMPOUND_MECHANISM_COMPARISON.md   ← 化合物机制对比
├── M3_PROGRESS_PLAN.md                ← M3 游玩页布局台账（**已结项 2026-12-06**：§1 十六项全绿 + R1~R9 修订记录 + §3.10 收口修复）
└── AI_PLAYER_AUDIT.md                ← AI与玩家逻辑对照审计
```

### 功能划分概览

| 功能维度 | 模块 | 说明 |
|---------|------|------|
| **UI** | GameUI.gd（门面）+ `scripts/ui/*` + `scripts/pages/*` | 页面切换、牌面渲染、出牌步骤流、着色；模块约定见 §8.0 |
| **牌型计算** | CardPatterns.gd + CompoundSolver.gd | 纯静态函数：牌型检测、化合物配平、命名、比大小 |
| **牌的使用和打出** | GameManager.gd | 出牌合法性校验、桌面状态、回合轮转 |
| **信息记录** | GameLogger.gd | 统一日志写入/缓存/获取 |
| **人数规划** | PlayerManager.gd | 玩家创建、发牌、手牌上限计算 |
| **AI决策** | AIPlayer.gd | AI 出牌策略（独立于 UI） |
| **对局模式** | GameModes.gd（表）+ GameManager.gd（判定点） | 模式 → 规则开关；引擎只问开关，加模式只改表 |
| **教程控制** | TutorialController.gd | 教程关卡状态机、预设手牌、进度检查 |
| **数据层** | CardData.gd + CardDatabase.gd | 卡牌数据结构、牌库生成与洗牌 |


---

## 3. 数据层 - CardData.gd

**职责**: 定义单张化学元素卡牌的数据结构。

### 模块结构

| 模块 | 行号 | 说明 |
|------|------|------|
| 族常量（16个）| L7-22 | IA~VIII + 稀有气体 |
| 元素类型常量 | L24-28 | 金属/非金属/准金属/稀有气体 |
| 单质形态常量 | L30-34 | 固体/液体/气体/人造 |
| 属性字段（13个）| L38-50 | symbol, name_cn, atomic_number, group... |
| 构造函数 | L54-68 | 13参数初始化 |
| 显示方法 | L72-84 | get_display_name(), get_full_info() |
| 逻辑判断 | L87-102 | is_same_group(), can_bond_with() |
| 序列化 | L105-139 | to_dict(), from_dict() |

---

## 4. 数据层 - CardDatabase.gd

**职责**: 牌库生成（182张）与 Fisher-Yates 洗牌。

### 张数分级

| 常量 | 元素 | 张数 |
|------|------|------|
| HALOGEN_SYMBOLS | F, Cl, Br, I | 10 |
| HIGH_COUNT_SYMBOLS | H, O, S | 8 |
| SUBGROUP_SYMBOLS | Cr~Zn (7种) | 4 |
| 其余主族 (15种) | — | 6 |

### 模块结构

| 模块 | 行号 | 说明 |
|------|------|------|
| 张数常量 | L9-16 | 四级张数定义 |
| 元素数据 | L19-54 | 29种元素原始数据（13字段/元素）|
| 牌库生成 | L60-79 | generate_deck() 按 sym 动态计算 copies |
| 洗牌与抽牌 | L83-106 | Fisher-Yates shuffle, draw_card, draw_cards |
| 查询 | L110-111 | get_remaining_count() |

---

## 5. 逻辑层 - 牌型计算（CardPatterns.gd + CompoundSolver.gd）

**职责**: 牌型判定、化合物配平、命名、比大小。所有方法均为 `static`，无状态、可独立测试。

### 5.1 CardPatterns.gd（牌型计算核心）

**职责**: 牌型枚举、牌型检测、族炸/顺序检测、比大小。

```gdscript
CardPatterns.detect_pattern(cards, skip_clan_bomb=false):
  1. 1张 → ELEMENT
  2. 2张同元素 & H/N/O/F/Cl → ELEMENT (X₂)
  3. !skip_clan_bomb & 同族≥2不同元素 → CLAN_BOMB
  4. ≥3张连续原子序数 → SEQUENCE
  5. is_organic() → ORGANIC
  6. is_compound() → COMPOUND
  7. 否则 → -1
```

| 模块 | 说明 |
|------|------|
| CardPattern 枚举 + DIATOMIC_SYMBOLS | 牌型定义与双原子分子元素集 |
| detect_pattern / _is_same_element | 牌型检测总入口 |
| _is_sequence / _is_clan_bomb | 顺序 / 族炸检测 |
| compare_cards / _compare_by_total_atomic | 比大小（族炸>有机物>化合物>单质）；**牌型可显式传入**（`pattern_a/pattern_b`，默认 -1 = 按牌面检测），出牌校验 / 桌面显示 / 提示一律传 `table_pattern`，避免「同一批牌既是族炸又能配成化合物」时的误判。**族炸之间先比张数**（多者大），同张数才比原子序数和（小 = 大）—— 旧实现 `if a.size() >= 3: return 1` 违反反对称性，谁后出谁赢（§12.9 P15-C）|
| get_pattern_name / get_element_display | 牌型中文名 / 单质显示 |

### 5.2 CompoundSolver.gd（化合物形成模块）

**职责**: 化合物检测、化合价配平、IUPAC 命名、有机物识别。**后续扩展只需修改此文件**。

| 模块 | 说明 |
|------|------|
| 命名常量表 | OXYANION_MAP / OXYACID_FORMULAS / ACID_SALT_ANIONS / VARIABLE_METAL_CN_NAMES / NONMETAL_CN_NAMES / **SPECIAL_NAMES**（数据表驱动）|
| is_compound | 化合物合法性检测 =「默认配平成功 或 统一价态搜索可配平 或 混合价态搜索可配平」，都要求电负性有序 |
| _assign_valences | **唯一价态分配入口**：默认配平（金属 + 准金属取最高正价 / 非金属取最低负价 / 无金属时提升 H 与酸中心原子）；既无正价又无负价的元素**直接返回 `{}`**（绝不允许静默丢弃，否则化学式会凭空少一个元素）；显式化合价走同一函数校验（int = 每张同价，Array = 每张各一价）。产出 `formula`（带系数，显示）/ `formula_base`（不带系数，命名）/ `formula_key`（ASCII 最简比，查表）/ `coefficient` / `peroxy` / `mixed` / `ratio_ok` —— **三口径不可混用** |
| _valence_plan_of / _plan_is_mixed / _entry_charge | **化合价表达式规范化**（v4）：`int → [v,v,…]`、`Array → 降序规范化`；长度 ≠ 张数 / 含 0 / 同元素跨正负 → `[]`（非法）。`entry.charge` = 该元素全部副本的净电荷（混合价下 `count × valence` 不再成立，电荷平衡只认它）|
| _search_valences / _valence_domains / _dfs_valences / _valence_assignment_ok | 默认配平失败时的**统一价态**搜索：2~3 种元素、按实际张数电荷平衡、正价元素电负性 ≤ 负价元素（NCl₃/BCl₃/ClF 由此识别，NCl/BrN/IN 被排除）。**价域（v4）**：金属 / 准金属取全部正价并降序（高价优先 → 主流解先命中，Fe₂O₃ 仍是 +3、FeO 自动退 +2），非金属保持数据顺序 |
| _search_mixed_valences / _search_mixed_signs / _dfs_mixed_valences / _solve_last_valence / _valence_combos / _mixed_charge_reachable / _multiset_count | **混合价态搜索**（v4，Fe₃O₄）：同元素各副本可取不同价、必须同号；前 n-1 元素枚举多重集组合，末元素用有界 DP 反解；组合数 > `MIXED_NODE_CAP`(5000) 直接判无解（联机不卡帧）|
| get_valence_pairs / get_uniform_valence_pairs / get_mixed_valence_pairs / _cv_from_formula | AI / 提示共用的价态出口：默认配平 → 统一搜索 → 混合搜索（统一解永远优先）；面板用 `get_uniform…` 判断要不要显示「混合价态自动配平」入口 |
| get_compound_formula | 配平 + 化学式生成（`ratio_ok=false` 即视为打不出）。化学式按**最简整数比**约分、系数写前面：`2Na+2Br` → `2NaBr`、`4H+2O` → `2H₂O`；过氧根例外（O 取 −1 时按 `count(O)/2` 约分，否则 `H₂O₂` 会被 gcd 约成 `HO`）|
| get_formula_atom_count | **单分子原子数**（溢出判定口径 B′）：`cards.size() / coefficient`，配不出式子时退化 gcd。`2Na+2Br` → 2、`P₂O₅` → 7、`H₂O₂` → 4 |
| get_compound_name / _try_get_oxy_name | IUPAC 命名（含氧酸/含氧酸盐/酸式盐）；先查 `SPECIAL_NAMES`（按 `formula_key`，只影响显示），混合价态查不到表就只显示化学式。多元化合物 fallback 用 `formula_base`（否则名字会带上系数 `2NaBr`）|

| is_organic / get_organic_name | 有机物识别与命名（CH4/C2H6/C3H8 及单一卤代物）|
| _to_subscript / _gcd | 化学式下标渲染 / 配平辅助 |

**扩展点**（数据表驱动，修改数据即扩展能力）：
- 新增含氧酸 → `OXYANION_MAP` 加条目
- 新增有机物 → `is_organic()` / `get_organic_name()` 扩展匹配分支
- 新增变价金属命名 → `VARIABLE_METAL_CN_NAMES` 加条目

### 5.3 依赖方向

```
CardPatterns.detect_pattern()  → 判断 COMPOUND/ORGANIC 时调用
		↓（单向，无环）
CompoundSolver.is_compound() / is_organic()
```

---

## 6. 逻辑层 - GameManager.gd

**职责**: 回合管理、出牌校验、族炸接炸链、顺序牌型约束（`sequence_constraint_target`：只作用于被指定的那名玩家）、上限弃牌（牌的使用和打出）。玩家信息已拆至 PlayerManager，日志已拆至 GameLogger。

### PlayerInfo 玩家信息类（已拆至 PlayerManager.gd）

```
PlayerManager.PlayerInfo
属性: player_name, hand, is_ai, has_passed, clan_bomb_cooling, hand_manual_order
方法: get_hand_count(), add_card(), remove_cards(),
	  sort_hand_by_atomic_number(force := false), move_card(from_idx, to_idx)
```

> **手牌顺序的唯一真源是 `hand` 数组本身**，界面每次都照抄数组顺序，不存第二套顺序。
> - `sort_hand_by_atomic_number()`：`hand_manual_order` 为 true 时直接返回 —— 抽牌、
>   出牌、换人触发的所有自动排序都不会打回玩家的手动排列；`force=true` 只给工具行第 1 格「重排 ⇅」用，
>   排完即把标志复位为 false（回到自动模式）。
> - `move_card(from, to)`：拖拽落库的唯一入口，`remove_at` + `insert`，成功即进入手动模式；
>   越界 / 原地不动返回 false，调用方据此跳过整排重绘。

### 核心变量

| 变量 | 说明 |
|------|------|
| clan_bomb_chain_active | 族炸接炸链激活 |
| clan_bomb_owner | 接炸链引爆者索引 |
| clan_bomb_disabled | 禁用族炸（第一关） |
| tutorial_level | 0=自由模式, 1=第一关, 2=第二关 |
| tutorial_step | 当前教程步骤 |
| turn_count | 本局累计换手次数（`next_turn()` 每次推进 +1，`init_game` / `init_tutorial` 归零）；结束页「总回合」的唯一来源 |
| compound_immune | 溢出化合物免疫族炸（按 `get_formula_atom_count(cards) >= 玩家数` 判，见 §12.9） |
| last_understood_valences | 引擎自己补搜出来的价（`_evaluate_play` 写入）；非空时 `play_cards()` 用它覆盖 `table_custom_valences`，让桌面按真实价显示过氧根等解 |
| organic_rules_enabled | 补充规则：有机物胜利（开始页 `OrganicCheckBox` 写入） |
| sequence_rules_enabled | 补充规则：顺序牌型（开始页 `SequenceCheckBox` 写入） |
| halogen_exchange_allowed | 补充规则：允许卤族互化（默认 `false`；只放开 COMPOUND，族炸始终合法） |
| element_limit_enabled | 补充规则：元素限制（默认 `false`；`true` 时牌库 = 前 20 号 + `allowed_extra_elements`） |
| allowed_extra_elements | 元素限制额外放行的符号（如 `["Fe","Cu"]`；关闭限制时忽略） |
| table_custom_valences | 桌面化合物实际化合价（play_cards 出牌时保存，渲染化学式/排序/化合价显示用）。值可以是 int（每张同价）或 Array（混合价态，如 `{"Fe":[3,3,2],"O":-2}`，长度 = 该元素张数）|
| sequence_constraint | 顺序牌指定牌型（`CardPattern.Pattern`；`-1` = 未指定）|
| sequence_constraint_active | 约束是否生效（`set_sequence_constraint()` 置 true；只有被指定的玩家结算后才置 false）|
| sequence_constraint_target | 被指定的座位号（`-1` = 无目标）。`set_sequence_constraint()` 取「**反转方向**上的下一名」（顺序牌在 `play_cards()` 里已先反转方向），并跳过手牌为空的玩家；`play_cards()` 只在 `player_index == sequence_constraint_target` 时校验，别人出牌 / 族炸 / 接炸链结束 / 跳过都不解除 |
| _get_hand_limit() | min(players×4, 18) |

### 核心函数流程

```
init_game(total, ai) → bool   （牌库 = generate_deck(get_allowed_symbols())，元素限制时只含前 20 号 + 勾选扩展）
validate_play(idx, cards, cv, intended) → int   （**只读**：只判定不改局面，UI / 提示 / AI 预检用）
auto_play_preview(idx, cards) → Dictionary        （**只读**：先出后验的预览 {code, pattern, custom_valences, reason}）
auto_play(idx, cards) → int                       （先出后验：候选 有机→单质→化合物→顺序→族炸，首个合法才落子）
_evaluate_play(idx, cards, cv, intended) → int  （唯一规则源：0 合法 / 1 合法且是顺序 / 负数非法）
  ├─ 元素限制：开关开启且含越界元素 → -8（is_element_allowed 兜底）
  ├─ detect_pattern → 族炸/非族炸判定（结果写进 last_evaluated_pattern）
  ├─ 化合物 + 开关关闭 + 含≥2种卤素 → -7（卤族互化，is_halogen_mix）
  ├─ 顺序约束：仅 idx == sequence_constraint_target 时校验，牌型不符 → -6
  ├─ 族炸：冷却 / 免疫 / 接炸比较 → -3 / -4 / -2
  ├─ 非族炸：牌型匹配 → 比大小 → -4 / -2
  └─ 化合物：式子为空 或 ratio_ok=false → -1（假化合物拦截，原因写进 last_reject_reason）
play_cards(idx, cards, cv) → int   （先 _evaluate_play，<0 直接返回，通过后才落子）
  ├─ 移牌 + 写 table_*（含 table_custom_valences）→ 溢出化合物免疫
  ├─ 族炸：冷却置位 + 接炸链 + 牌权移交 → next_turn()
  │        └─ 若 idx 正是 target 且约束为「族炸」→ 视为完成，清约束
  ├─ 顺序：反转方向 + 清旧约束 → 返回 1（UI 弹「指定牌型」）
  └─ 其余：解除冷却 / 清约束 / 判定胜负 → next_turn()
player_pass(idx) → 上限检查 → 抽牌 → next_turn()
  └─ idx == target 时：罚抽 2 张并结束约束（达上限先弃 1 张）
player_discard_and_pass(idx, card) → 上限弃牌（target 额外罚抽 2 张并结束约束）
set_sequence_constraint(p) → target = 反转方向上的下一名（跳过空手牌）+ 日志 + next_turn()
player_fail_sequence_constraint(idx) → 罚抽 2 张 + has_passed + 清约束 + next_turn()
next_turn() → 族炸链? _intercept_next()（按当前方向挨个问）: 找下一位未pass玩家（同方向）
_init_tutorial(level) → 预设手牌 + 教程步骤初始化（含顺序约束三字段复位）
_check_tutorial_progress(pattern, human) → 进度检查
```

## 7. 逻辑层 - 辅助模块

### 7.1 PlayerManager.gd（人数规划）

**职责**: 玩家数量规划 / PlayerInfo 玩家信息类 / 发牌 / 手牌上限。

| 模块 | 说明 |
|------|------|
| MIN/MAX_PLAYERS / INITIAL_HAND_SIZE | 人数与初始手牌常量 |
| PlayerInfo 类 | player_name/hand/is_ai/has_passed/clan_bomb_cooling |
| create_players / validate_player_count | 玩家创建与配置校验 |
| deal_initial_hands | 初始发牌 |
| get_hand_limit | min(玩家数×4, 18) |

### 7.2 GameLogger.gd（信息记录）

**职责**: 统一游戏日志的写入、缓存与获取。规则层只调 `add_log`，UI 层通过 `flush_logs` 消费。

### 7.3 AIPlayer.gd（AI 决策）

**职责**: AI 自动出牌策略（族炸/化合物/双原子分子/单质/跳过），与 UI 解耦。

```gdscript
AIPlayer.plan(game_manager, seat) -> Dictionary          # 只读：返回一笔「意图」，不改任何状态
  {}                                                     # 无法决定（无对局 / 座位非法 / 不是 AI / 已结束）
  {"type": "play", "uids": [...], "valences": {...}, "pattern": n}
  {"type": "pass"} / {"type": "sequence_skip"} / {"type": "sequence_pick", "pattern": n}

plan 内部分派（_plan_* 全部只读）：
  ├─ 第0关（phase>=1）：族炸链中→pass；否则 _plan_level0（每回合只出 1 张单质，手牌≤1 就 pass）
  ├─ 族炸链中：冷却→pass / 否则 _plan_clan_bomb
  └─ 常规 _plan_regular：接顺序（仅桌面是顺序时才出顺序，不主动出）
		├─ 族炸（同族≥2张）
		├─ 化合物配对 O(n²)（`halogen_exchange_allowed` 关闭时跳过纯卤素对；价态取 get_valence_pairs）
		├─ 化合物多分子（L4a：2 元素按最简比凑牌，`AI_RATIO_COMPOUND`）
		├─ 双原子分子配对
		├─ 单质单张
		└─ 全败 → {"type": "pass"}

AIPlayer.auto_play(game_manager, ui_refresh)             # 单机入口：plan() + _execute_local()，签名与旧版一致
AIPlayer._execute_local(game_manager, p)                 # 单机落子：play_cards / player_pass，不写 event_log
```

> **为什么先出「计划」再落子**：主机要把 AI 的动作变成**可广播的意图**。直接落子在联机里
> 等于「主机自己改局面」，客人重放不出来 → 立刻分叉。所以决策抽成只读 `plan()`：
> 单机 `auto_play()` = `plan()` + `_execute_local()`，联机由 `NetSession.host_step_ai()` 复用
> 同一条 `make_intent → 裁决 → 广播` 链（见 MULTIPLAYER_TASKS.md Step 2）。
> 判定一律走 `validate_play()`（与 `play_cards()` 共用 `_evaluate_play`）：
> 预检通过 ⇒ 落子必然返回同一个码，逐步等价由 `tests/verify_ai_plan.gd`（156 项）盯着。

> **第0关刻意放水（见 §12.8）**：第0关 AI 不抽牌（`ai_no_draw`），老策略「化合物对(2 张)→双原子→单质」
> 4 个回合就能清空 8 张手牌，新手常在只出 2~3 张牌时就看到「本局结束」。现在 `_plan_level0()`
> 每回合只出 1 张单质，且 `get_hand_count() <= 1` 时直接跳过 —— 玩家必然是获胜方。

> 化合物化合价**不再由 AI 自算**（旧实现「正价取 max / 负价取 min」已删），统一调用
> `CompoundSolver.get_valence_pairs()` —— 与提示按钮同一个取价出口；人类面板仍列
> `common_valence` 全价，但三条路径最终都由 `play_cards()` 的 `_assign_valences` 裁决，
> 因此 AI 不会提出引擎拒绝的假化合物（NCl / BrN / IN）。
>
> **覆盖差异（已知，非 bug）**：AI 的化合物只枚举「2 元素」配对 ——
> 混合价态（Fe₃O₄＝3Fe+4O）与 3+ 元素化合物（H₂SO₄）只有人类能打。
> 混合价态走人类面板顶部的「混合价态自动配平」按钮（`_mixed_valence_for_selection()`）。
> L4a（§12.9）让 AI 能一次出多个分子（2Na+2Br → 2NaBr），但仍限 2 元素。


### 7.4 TutorialController.gd（教程控制）

**职责**: 教程关卡状态机、预设手牌、引导文本生成、进度检查（从 GameManager 解耦）。

| 模块 | 说明 |
|------|------|
| init_tutorial | 关卡1/2预设手牌、第0关牌库与AI手牌 |
| check_tutorial_progress | 出牌后进度判定与步骤推进 |
| _update_tutorial_guidance | 关卡1/2引导文本 |
| _update_tutorial_level0_guidance | 第0关引导文本 |

### 7.5 （已删除）TutorialUI.gd

> Slice 5 删除了这个死文件：教程的全部文案早已搬进 `TutorialController.gd`（关卡 1/2 与第零关引导）
> 和 `pages/TutorialPage.gd`（教学引导页三张关卡卡），全项目零引用。
> 现在只剩 §7.4 的 `TutorialController.gd` 一处真源。

---

## 8. 表现层 - GameUI.gd

**职责**: 门面 + 状态持有者 —— 常量/字段/装配、`_refresh_ui()` 编排、`_process` 分发，以及给全项目
100+ 处调用点与 49 套测试留的**同名转发**。真正的实现按功能拆在 `scripts/ui · pages · game ·
tutorial · net` 的 22 个模块里（AI 策略更早拆到了 `AIPlayer.gd`）。

### 8.0 UI 分层与刷新约定（门面 + 模块）

> 逐片台账（每片改了什么、踩过哪些坑、每个 commit）在 `UI_LAYER_REFACTOR.md`；
> 本节只写**后续任何 UI 改动都必须遵守的约定**，违反其中一条，要么测试红，要么状态分叉。

#### 铁律

| # | 约束 | 为什么 |
|---|---|---|
| 1 | **状态只留 root**：模块不持有 `selected_indices` / `hand_buttons` / `step_mode` / `table_card_buttons` 等字段的副本 | 测试会**直接写** `scene.selected_indices = [...]`；副本一旦存在就有两个真源，双方不同步 |
| 2 | **模块只持有一个 `_ui` 回引**；`create_tween()` / `get_tree()` / `queue_redraw()` / `add_child()` 一律走 `_ui.` | 模块是 `RefCounted`，没有这些方法；tween / 定时器必须挂在 root 上，否则换页即泄漏 |
| 3 | **常量可下沉，root 必须留 `const X := ModScript.X` 别名**，root 里不写字面量 | 测试直读 `scene.CARD_W` / `scene.CARD_H`；两处写字面量迟早改一处忘一处 |
| 4 | **不加 `class_name`**，一律 `preload` + `const`；模块 `extends RefCounted`，构造函数固定 `_init(ui)` | 沿用工程风格；`_init` 在 root 的 `_init` 里调用（早于 `_ready` 与子节点 `_ready`，转发目标必须已存在） |
| 5 | **不改测试**：任何「必须改 `tests/*.gd` 才能过」的改动都算方案错了，回退重做 | 62 套测试是验收基线；改测试等于把尺子改短 |
| 6 | **「闸门 + 复位」的副作用，复位必须写在所有分支都会走到的位置**；跨手 / 跨帧的副作用优先按 `turn_count` 这类令牌判定，而不是裸布尔 | Slice 2b 的手牌复用路径提前 `return`，把 `ai_triggered = false` 留在重建分支里 → 第一台 AI 打完、人类手牌没变化 → 第二台 AI 永远排不上定时器，单机对局第一手之后必卡（49 套测试全绿也照样发生，见 §8.0 刷新约定末条）。同类事故第二次出现在**引擎侧**：`_finish_clan_bomb_chain()`（族炸接炸链终局）换手却没 `turn_count += 1` → 令牌原地不动 → 单机停在「无人接炸！」后永不续局（见 §8.0 AI 排程末条） |

#### 模块表（`_init()` 里的 29 个 `ui_*` 实例）

| 模块 | 文件 | 行数 | 职责 |
|---|---|---|---|
| root | `scripts/GameUI.gd` | 2319 | 门面：常量/字段/装配/`_refresh_ui`/`_process`/`_unhandled_input`/全部同名转发 |
| theme | `ui/UITheme.gd` | 149 | 视觉常量、`panel_style(kind)`、`card_color()`（含 StyleBox 缓存） |
| touch | `ui/TouchMetrics.gd` | 270 | 触屏档判定/几何与字号取值/运行时开关（`--touch-ui`） |
| toast | `ui/Toast.gd` | 90 | 右栏信息 / 警告 toast |
| router | `ui/PageRouter.gd` | 140 | `_show_*_page` / 页面淡入（切页音）/ 返回路由 |
| motion | `ui/CardMotion.gd` | 215 | 幽灵牌飞行 / 小卡入场 / 发牌淡入（出牌 / 抽牌 / 弃牌音） |
| hand | `ui/HandView.gd` | 1551 | 手牌渲染 / 重叠布局 + **弧形（M3）** / 悬停状态机 / 命中 / 拖拽重排 / 价态面板 / **AI 排程** / **手牌小标题张数（M5）** |
| seats | `ui/Seats.gd` | 347 | **席位卡（§2）**：一个对手一张卡（头像 / 名字 / 手牌数 / 牌背堆 / 三枚状态徽章（无底单字）/ 行动圆点），签名缓存、只读渲染；<br>卡位取自 `Layout.seat_rects(n, around)`：§3.8 起 1~7 个人机**三面围坐**（左右两列各两席 + 顶排 1~3 席，8 人局满座 7 张 = 侧 4 张大卡 + 顶 3 张小卡），8 人机以上才走 §3.7 的**弧上等分**；教程文本在场时（右席无落点）整体回退到弧位 |
| ring | `ui/DirectionRing.gd` | 208 | **方向环（M5/§7）**：椭圆虚线 + 两个箭头，纯 `_draw`，逆时针整环变橙；<br>§3.8 起语义是**桌面**（桌沿 316..818 × 186..402，圆心 (567,294)、rx 251 / ry 108，四条边各钉一个邻居），一手牌摆在桌面下半；<br>§3.6-b 起**会流动**（`tick(delta)` 推 26°/s ≈ 一圈 13.8s，10 个渐隐光点 + 箭头呼吸；§3.7 把 55°/s 降下来，呼吸改成按 `_elapsed` 独立计时的 3.4s 周期，不再跟着相位一起变慢） |
| tool | `ui/ToolRow.gd` | 183 | 五按钮（重排 ⇅ / 音效 / 提示 / 帮助 / 退出）样式与几何归一 + `SfxBtn` 创建与同步 |
| table | `ui/TableArea.gd` | 445 | **三行状态栏（M5/§9：回合·阶段 / 牌权 / 出牌方向）** + 桌面文案（含「（投票认定）」标记）+ 牌桌框 / 桌面小卡槽 |
| side | `ui/SidePanels.gd` | 352 | 牌库堆 / 日志面板 / 规则提醒 / 「重排 ⇅」（`HandReorderBtn`） |
| action | `ui/ActionPanel.gd` | 527 | 操作面板 + 出牌步骤流按钮（配不平时转「质疑投票」） |
| hint | `game/HintFlow.gd` | 99 | 提示按钮 → `HintAdvisor` → 自动选牌 + 说明 |
| flow | `game/GameFlow.gd` | 519 | 开局 / 交互回调 / 结果处理 / 步骤重置 / AI 定时器落地 |
| page | `pages/PageChrome.gd` | 249 | 页面通用零件：渐变底 / 水印 / 装饰牌 / 按钮三件套 / 入场动画 |
| start | `pages/StartPage.gd` | 412 | 开始页（标题 / 设置卡 / 按钮区 / 内联提示） |
| supp | `pages/SuppRulesPage.gd` | 295 | 补充规则小页（4 张规则卡 / 元素池 / 勾选摘要） |
| mode | `pages/ModePage.gd` | 155 | 对局模式小页（候选卡按 `GameModes.ORDER` 生成 / 单选 / 摘要回写） |
| help | `pages/HelpPage.gd` | 499 | 帮助中心（3 Tab 懒加载 / 卡片 / 图鉴小卡） |
| end | `pages/EndPage.gd` | 257 | 结算页（结算卡 / 统计块 / 按钮去向 / 淡入） |
| tut | `pages/TutorialPage.gd` | 177 | 教学引导页（三张关卡卡 / 进出路由 / 错峰入场） |
| level0 | `tutorial/Level0Overlay.gd` | 532 | 第零关 Phase1~3（高亮框 / 引导按钮 / 规则提醒） |
| online | `net/OnlineUI.gd` | 382 | 联机接线：会话装配 / 座位视角 / 权威事件回调（含事件音）/ 投票三信号转发 / 每帧推进 |
| room | `pages/RoomPage.gd` | 662 | 房间页（建房 / 加入 / 座位表 / 开局闸门 / 收尾） |
| vote | `ui/VoteUI.gd` | 352 | 化合物质疑投票遮罩（只读快照：牌面 / 票型分母 / 倒计时 / 两个按钮） |
| sfx | `ui/Sfx.gd` | 450 | 音频层（D25）：三条总线 / 9 个播放器 / 音量与静音 / 持久化 / 事件音效 |
| audio | `pages/AudioPage.gd` | 207 | 音效小页（D25）：静音开关 / 两条推子 / 试听 / 入口文案同步 |
| fx | `ui/ScreenFx.gd` | 126 | 屏幕级反馈（出牌反馈 §E1）：族炸**整页位移**（衰减正弦 6px / 260ms，只写 `game_page.position`，抖完归零）+ 移动端短振 45ms；`--no-shake` 整体关掉 |
| reveal | `ui/VictoryReveal.gd` | 340 | 胜利揭晓 + 名次榜（出牌反馈 §E4）：结束页上压一层 `VictoryReveal`（`z_index 60`）→ 压暗 → 榜单卡弹入 → 逐行错峰落位 → 停留后淡出隐形；名次是纯函数 `build_ranking(gm)`；按 GameManager 实例去重，一局只播一次；`--no-reveal` 整体关掉 |

> 行数是 2026-11-18 的快照，只用于判断「这次改动是不是搬对了地方」，不是契约。

#### `_process` 唯一钩子

root 是**整棵 UI 树里唯一**有 `_process`/`_physics_process` 的节点（模块是 `RefCounted`，没有帧回调）。
需要每帧做的事只在这里分发：

```gdscript
func _process(delta: float) -> void:
	_update_net(delta)        # → net/OnlineUI：poll 会话（收包/超时）+ 主机节流推进 AI 座位
	_update_hand_drag()       # → ui/HandView：拖拽重排（轮询 mouse position，不用 gui_input）
	if _drag_active:
		return                # 拖拽期间不跑悬停状态机，否则牌会随鼠标反复抬起/落下抖动
	_update_hand_hover()      # → ui/HandView：悬停抬牌 + 信息栏
```

- 单机时 `net_session == null`，`_update_net()` 立刻返回，等于不存在。
- 新模块**不许**自己起 `_process` / 常驻 `Timer`：要每帧做事就回到这里加一行转发，
  否则「谁在每帧跑」会散落在 21 个文件里，掉帧时无法定位。
- root 还独占 `_unhandled_input`：目前只有一件事 —— `M` 键切换静音（D25）。
  用 `_unhandled_input` 而不是 `_input`，`LineEdit` / `SpinBox` 抢焦点时不会误触发。

#### 刷新约定（`_refresh_ui()` 是全量刷新的唯一入口）

```gdscript
_refresh_ui()                     # 出牌 / 跳过 / 弃牌 / 联机 state_applied / 换人 / 教程推进 都调它
  ├─ note_turn(game_manager)      # 回合音（D25）：令牌没变就不响，见 AUDIO_SFX.md §4.2
  ├─ _update_info_label()         # 牌权状态
  ├─ _update_table_label()        # 桌面文案 + 桌面小卡（内容签名复用）
  ├─ _update_status_bar()         # 顶部状态栏（当前玩家/手牌/牌库/桌面）
  ├─ _update_log_label()          # 日志
  ├─ _update_action_panel()       # 操作面板（按清单复用）
  ├─ _update_hand_buttons()       # 手牌（按签名复用）
  ├─ _update_card_info_label()    # 信息栏（提示文本 / 可用牌型）
  ├─ _update_deck_count()         # 牌库计数
  ├─ _update_tutorial_label()     # 教程引导
  └─ _level0_update_rule_tips()   # 第零关规则提醒
```

- 每个 `_update_*` 必须**幂等**、可重复调用；它们不知道「为什么刷新」，只按当前局面重画。
- 高频路径已改成「先比内容，再决定要不要重建」（Slice 2b / 6）：
  - 手牌：按 `(uid, 选中态)` 签名复用按钮，只改几何与样式；
  - 操作面板：按「文案 + 回调 `Callable`」逐项比对，同则只翻 `disabled`；
  - 桌面小卡：按 `牌型 + 每张 (symbol, uid)` 签名复用，同则只重摆槽位、不重播入场动画。
- **「内容没变」≠「什么都不做」**：依赖别的控件高度的坐标必须重算 ——
  桌面小卡的 `slot_y` 跟着「桌面: …」换行涨落，所以复用路径仍要重摆位置。
- **复用判定要跳过 `queue_free` 待删的旧节点**：同一帧 `clear` 后重建时它们还在子节点列表里，
  当成「不匹配」会退化成「每帧重建两次」（`_action_panel_rows()` 数行数也是同一口径）。
- **回调不同必须重建**：文案相同但动作变了（换行动者、`跳过` ↔ `弃牌跳过(上限)`），
  复用会让点击执行上一批的动作。签名里因此必须带 Callable（`_ap_btn_bound_to()`）。
- **自建面板不参与复用**：`step_mode == 2`（化合价面板）由 `HandView._update_valence_buttons()` 自建，
  共享的复用逻辑只需负责「别把上一批当可复用」。
- **AI 排程只有一处决策点**：`HandView._update_ai_schedule()`，复用分支与重建分支末尾都会调它（0 个别的调用点）。
  - 非 AI 回合 / 联机（`net_session != null`）→ `ai_triggered = false`、`ai_armed_turn = -1`、`ai_armed_actor = -1`；
  - AI 回合且令牌 `(ai_armed_turn, ai_armed_actor)` 与当前 `(gm.turn_count, 行动者 instance_id)` 不一致
	→ 置 `ai_triggered = true`、记下令牌，并起 **1.5s** 定时器；
  - 定时器到点（`GameFlow._ai_auto_play()`，联机直接 return）→ 先把 `ai_triggered` 还成 `false`，
	再由 `auto_play()` 内部那次 `_refresh_ui()` 为下一家重新排程。
  令牌是**双键**：回合号 `gm.turn_count` + 行动者 `get_instance_id()`（存 `ai_armed_actor`），任一变化都重新排程。
  单看回合号是不够的：引擎只要漏一次 `turn_count += 1`（实测：`_finish_clan_bomb_chain()` 族炸接炸链终局），
  第二台 AI 就永远等不到新令牌 → 单机停在「无人接炸！」卡死；双键下漏 `+1` 只是少一层「一手一号」保护。
  四条换手路径都会推进 `turn_count`：`next_turn()` / `_intercept_next()` / `_start_new_round()` /
  `_finish_clan_bomb_chain()`（`set_sequence_constraint()` 也走 `next_turn`），所以正常情况「一手一号」，
  同一手里刷新多少次都只排一个定时器，也不会出现「第二家排不上」。
  回归：`tests/verify_ai_chain.gd`（真 1.5s 定时器连跑两轮 + 复用路径记账 + D 段族炸接炸链终局 8 项）。
- **界面文案统一叫「人机」**（2026-11-19 全局重命名）：代号侧仍是 AI（`AIPlayer.gd` / `ai_count` / `is_ai` /
  `ai_armed_*`），玩家看得见的字符串（座位名「人机 %d」、`(人机)` 标签、`人机人数`、「人机托管」等）
  一律用「人机」；改文案时两边都要过一遍 `tests/`（`verify_room_page.gd` 直接断言座位卡文案）。

### 页面管理

| 页面节点 | 说明 |
|----------|------|
| StartPage | 开始页（P6：**全部子节点代码生成** + 渐变带/水印/装饰牌/错峰淡入） |
| TutorialPage | 教学引导页（P8：**全部子节点代码生成** —— 标题块 + 3 张 720×104 关卡卡 + 返回，整卡即按钮） |
| HelpPage | 帮助中心（P5：单页 + 3 Tab + 滚动 + 卡片，**全部代码生成**） |
| ~~HelpPage_Rules / _Cards / _Supp~~ | P6 已从 Main.tscn 整段删除（P5 的文案校对备份完成使命） |
| GamePage | 游戏主界面（牌面+操作） |
| EndPage | 结束页（P8：**全部子节点代码生成** —— 结算卡 + 顶部状态条 + 3 统计块 + 按钮组） |

**页面淡入**（P3）：根节点下有一个常驻同色底 `PageBackdrop`（`#E6F0FA`、`z_index = -100`、首个子节点、
`MOUSE_FILTER_IGNORE`），由 `_ensure_page_backdrop()` 在 `_ready` 里幂等创建（必须早于任何淡入）。
跨页切换调用 `_fade_in_page(page)`：先把**其余页**的 `modulate.a` 复位为 1，再把目标页
`modulate.a` 从 0 补间到 1（220ms `TRANS_QUAD / EASE_OUT`，全局单例 `_page_fade_tween`，重复调用先 `kill()`）。

| 约束 | 原因 |
|---|---|
| `visible` 仍**同步**设置，不延迟隐藏旧页 | 真正的交叉淡化必须延迟隐藏旧页，而 `_on_help_back()` 会**同步**读 `*.visible` 判断返回到哪一页，延迟隐藏会引入竞态 |
| 常驻同色底必须在根节点、且先于所有页面绘制 | 淡入瞬间 alpha=0，露出的必须是同色背景，否则会闪出窗口清屏色（深灰） |
| 帮助页内部 tab（规则 / 图鉴 / 补充）不淡入 | 同层即时切换更自然，每次点标签闪一下反而劣化。P5 后这条由「切 Tab 只改 Scroll `visible`」结构性保证（`_set_help_tab` 不碰 `_fade_in_page`），`verify_motion` / `verify_help_page` 各有一条断言锁死 |

### 结束页 / 教学引导页（P8：与开始页同一套画风）

**动机**：结束页是 4 个 Label + 1 个默认灰按钮、教学页是 11 个散落的 Label/Button，与 P6 重做后的开始页
（渐变带 + 水印 + 装饰牌 + 白卡）完全脱节。

| 复用零件 | 作用 |
|---|---|
| `_page_backdrop(page, bg_name, marks, cards)` | 同色底 + 45° 渐变带 + 元素水印 + 倾斜装饰牌，两页一行接入 |
| `_page_primary_btn` / `_page_secondary_btn` / `_page_ghost_btn` | 按钮三件套（蓝底 / 白底蓝边 / 透明），开始页的 `_start_make_*` 已是其薄壳 |
| `_animate_page_intro(page, order)` / `_page_deco_float(page)` | 子节点错峰淡入 + 装饰牌浮动（不碰页面级 `modulate`） |

**结束页**：`EndCard` 640×420 @ (256,114)，结构 = 顶部 6px 状态条 + 标题 + 描述 + 分隔线 +
3 个统计块（总回合 / 剩余牌库 / 剩余手牌）+ 按钮组（返回主页或返回关卡 / 再来一局或再试一次 / 教学引导）。

| 状态 | 判定 | 状态条 | 标题 |
|---|---|---|---|
| 玩家获胜 | `winner_index` 指向非 AI | `START_C_ACCENT` 主题蓝 | 胜利！ |
| AI 获胜 | `winner_index` 指向 AI | `START_C_SUB` 深灰 | 本局结束 |
| 中途退出 | 自定义文案「游戏已退出」 | `END_C_NEUTRAL` 中性灰 | 游戏已退出 |
| 初始化失败 | 其它自定义文案 | `END_C_WARN` 警示红 | 透传文案 |

**教学引导页**：标题块（40 / 16 / 72×4 强调条）+ 3 张 720×104 关卡卡 + 返回。
关卡卡整卡就是一个 `Button`（`Tutorial0Btn/1Btn/2Btn` 名字不变，`_setup_pages` 的 `pressed.connect` 零改动），
hover 只改描边 / 阴影 / 「开始 →」颜色 —— 720 宽做 1.05 缩放会顶到装饰牌。

| 约束 | 原因 |
|---|---|
| 骨架只在 `_build_end_page()` / `_build_tutorial_page()` 建一次，`_fill_end_page()` 只填数据 | `_show_end_page()` 被 `_refresh_ui()` 反复调用，重建会丢焦点并抖动 |
| 页面级 `modulate` 归 `_fade_in_page` 独占 | `verify_motion` 锁死页面淡入语义；入场动画只动子节点 |
| `_animate_page_intro` 的目标 y 记在节点 meta `intro_base_y` | 反复进入时若拿「当前 position」当目标，上次动画没播完会累积 +14 偏移 |
| `_show_end_page()` 无条件收起 `TutorialPage` | `TutorialPage` 在 `Main.tscn` 里排在 `EndPage` 之后，漏关会整块盖住结算卡 |

### 帮助中心（P5：单页 + 3 Tab + 滚动 + 卡片）

**动机**：原 3 个独立帮助页（`Main.tscn:404-616`）用 4 栏横排 + 11/12px 字号 + 空格对齐，
新手读不动；且按钮坐标三页各不相同（返回按钮位置逐页漂移）。

**结构**（`_build_help_page()` 一次性生成，`Main.tscn` 零改动）：

```
HelpPage (Control, full rect, visible=false)
├ HelpBg        ColorRect #E6F0FA（与 PAGE_BG_COLOR 同色）
├ HelpHeader    ColorRect #2C3E50, h=56
│  ├ Label "帮助中心" 20px 白字
│  └ HelpBackBtn  _mkb("← 返回游戏") 132×36，锚右
├ HelpTabBar    ColorRect 白色, y=56, h=48 + 底部 1px 分隔线
│  └ HelpTabRow HBox ×3 HelpTab{0,1,2}（180×40，选中=白底 3px 蓝下划线 + 蓝字 17px）
└ HelpScroll{0,1,2}  ScrollContainer y=116, 左右 24, 底 16（横向滚动禁用）
   └ HelpBody{0,1,2}  VBoxContainer（separation 16）
```

**设计约束**：

| 约束 | 原因 |
|---|---|
| 每个 Tab 一个独立 `ScrollContainer` | 切换只改 `visible`，三个 Tab 各自保留滚动位置，不会互相顶到顶部 |
| 懒加载（`_help_filled`） | 开局不建 20+ 卡片；`_on_show_help()` / `_open_help_at_tab()` 首次进入才调 `_fill_help_tab()` |
| `_set_help_tab()` 不调 `_fade_in_page()` | `verify_motion.gd:101` 断言切 Tab 不新建淡入补间 |
| 方法名 `_on_help_show_cards/supp/rules` 保持不变 | `verify_motion.gd:99` 直接调用；内部改为 `_open_help_at_tab(1/2/0)` |
| 卡片高度按内容自适应，行内两列由 `GridContainer` 拉平 | 不做固定高度，避免中文长句被裁 |
| 图鉴 29 张迷你卡用 `GridContainer(columns=7)` | 1152 宽下每列约 148px，5 行；`size_flags_horizontal = EXPAND_FILL` 让卡宽随列宽自适应 |

**文案与数据**：全部在 `scripts/HelpContent.gd`（`extends RefCounted`，纯静态数据，零 UI 依赖），
行格式 `{"k", "t"}`：

| k | 渲染 | 字色 / 字号 |
|---|---|---|
| `sub` | 卡内小标题 | `#2C3E50` / 15px |
| `p` | 正文 | `#2B3340` / 14px |
| `li` | 条目（自动加「· 」） | `#2B3340` / 14px，缩进 4 |
| `ex` | 示例 / 化学式 | `#6B7280` / 13px，缩进 14 |
| `warn` | 警示（自动加「⚠ 」） | `#C0392B` / 14px，缩进 4 |
| `gap` | 8px 空白 | — |
| `demo` | 一行迷你卡（图鉴「看三张典型牌」） | 96×124 |

`get_element_cards()` / `get_total_cards()` / `get_element_copies(sym)` 从 `CardDatabase.get_element_data()`
派生，**牌库数字只有一个来源**：29 种 / 182 张（卤族 ×10、H·O·S ×8、主族 ×6、副族 ×4）。
旧文案里的「28 种 / 172 张」已修正，`verify_help_page` 断言文案中不再出现这两个数字。

**图鉴符号色**：`_help_symbol_color(card)` 在原 `_get_card_color()` 之上做一次兜底 ——
亮度 > 0.90（稀有气体的 `(0.95,0.95,0.95)`）统一 `darkened(0.5)`，
否则白底卡面上的 He / Ne / Ar 几乎不可见。


### 提示按钮（P6：自动选最优组合 + 解释）

`HintButton` 是 `toggle_mode` 按钮，但点下去**不再只是显示一句话**，而是直接把一组「现在就能打出去」的牌选好：

```
点击 → HintAdvisor.suggest(game_manager)
	 → {indices, pattern, valence, organic, label, text}
	 → selected_indices = indices
	 → 化合物：compound_selections = valence，step_mode = 2（面板直接是「确认打出」）
	   其余：step_mode = 1（面板是「作为单质 / 合成化合物 / 族炸 / 顺序打出」）
	 → _hint_text 写进 CardInfoLabel
```

| 模块 | 职责 |
|---|---|
| `scripts/HintAdvisor.gd`（全 `static`，**只读**） | `suggest()` / `is_playable()` / `compound_valence_for()`；候选覆盖单质、双原子、族炸、顺序、有机物、2/3 元素化合物（卤族互化关闭时不生成纯卤素化合物候选） |
| `GameUI._apply_hint()` | 把建议落到 `selected_indices` / `compound_selections` / `step_mode`，并 `_update_hand_buttons()` |
| `GameUI._clear_hint()` | 清空 `_hint_text` 并 `hint_button.set_pressed_no_signal(false)` |
| `_update_card_info_label()` | `_hint_text` 非空时优先显示；`_hint_owner` / `_hint_hand_size` 变化即作废回默认「可用牌型」 |

**铁律**：提示必须与引擎**同一条规则**。P13 之后这条铁律由代码结构保证 ——
`HintAdvisor._check()` 不再手抄一遍条件，而是直接调用 `GameManager.validate_play()`
（`GameManager._evaluate_play()` 是唯一真相），所以「提示说能打、点了却被拒」在结构上不可能再发生。
历史坑（仍由测试锁着）：**桌面是化合物时，有机物也会被判 `-4`（牌型不匹配）**，
以及 **`pattern == COMPOUND` 且开关关闭时纯卤素组合返回 `-7`（卤族互化）**。
`tests/verify_hint.gd` 对每条建议都用「全新 GameManager + 同样参数」再跑一次
`play_cards` 做交叉验证（返回必须 ≥ 0）；`tests/verify_halogen.gd` 专门锁死 F+Cl 只能建议族炸；
`tests/verify_validate_play.gd` 锁死 `validate_play` 与 `play_cards` 返回码一致且只读。


作废时机：`_on_card_clicked`（玩家自己动牌）、`_on_back`、`_step_reset`（出牌后/新一局）、
以及局面变化（换人 / 手牌数变化）。返回时 `selected_indices` 仍保留（原行为，方便换牌型重出）。


### 手牌渲染

`_build_card_button()` — 95×118px 白底圆角牌面（字号层级：符号 28 / 中文名 14 / 化合价 13 / 族 11 / 序数 12 / 质量 9）：
- 左上：原子序数 | 右上：族 | 中上：元素符号(着色) | 中：中文名 | 中下：化合价(±标注) | 左下：相对原子质量
- **字号要在 `_apply_card_compact()` 里再写一遍**：只改 `_build_card_button()` 会在下次重排时被覆盖；
  紧凑牌面用 符号 21 / 中文名 12（左对齐，保证露出的窄条可读）
- **化合价文本必须按可用宽度收缩**：`card.common_valence` 最多 5 个价（Cl = `-1 +1 +3 +5 +7`），
  实测 13px 下 85px（正好等于整张卡宽）、触屏 15px 达 98px、紧凑档 label 只有 44 宽 ——
  而 `Label` 默认**不裁剪**，文字会直接画到卡片右边界之外（多价元素卡面溢出）。
  `_fit_card_valence()` 分级收缩：**全价 → 去空格 → 字距降 1 档（13→12 / 触屏 15→14）
  → 只留首末价（回原字号）**，末档 `clip_text = true` 兜底；实测文本宽写进 `meta("fit_w")`，
  档位写进 `meta("val_mode")`（`full` / `tight` / `pair` / `clip`），圆底价态 chip 与测试直接复用。
  **P14-A 起不再有「…」也不再降到 10px**（真机截图判为「不美观」）：卡面显示的价数可变、字号不变，
  完整价表在悬停信息栏（`_card_summary_text`）、化合价面板逐价按钮、帮助页图鉴。
  帮助页图鉴（迷你卡 96 宽）走同一套 `_format_valence_pair()`，不再各维护一份裁剪规则。
- `Label.size` 会被字体最小高度撑大，但字形仍自顶部绘制 —— 判断是否压字要按**字号**算，不要按 `size` 算

布局 `_layout_hand_cards()`：一行居中；张数超过"不重叠容量"后按
`step = min(CARD_STEP_MAX=60, (可用宽 - 牌宽) / (n-1))` 压缩重叠，
重叠露出不足 72% 时切换紧凑牌面（内容左对齐，保证左侧窄条可读）。
纵向再叠一道「中间高、两边低」的浅弧，每张牌再按「离正中多远」往外转一点（M3 扇形，见下节）；
弧只动 y、扇只转牌，x 的步长与居中原样复用，只额外让出 `_hand_fan_overhang(n).x`（8° 时 7.75px）
的留白，两端的角才不会被 `HandContainer` 裁掉。

### 手牌弧形 + 扇形（M3：y 下沉 + 微转）

手牌不是一条直排，而是一把握在手里的扇：正中那张停在基准行
`base_y = HAND_H(158) − CARD_H(118) − HOVER_LIFT(20) = 20`，越往两侧越往下沉、也越往外翘，
最外侧下沉满 `HAND_ARC_LIFT = 12`、转满 `HAND_FAN_MAX_DEG = 8°`（左负右正）。

| 项 | 值 / 实现 | 为什么 |
|----|-----------|--------|
| 开关 | `HAND_ARC_ENABLED = true` / `HAND_FAN_ENABLED = true`（`GameUI` 常量，与 `CARD_W/CARD_H/HOVER_LIFT` 同一节） | 两个开关各自可关：关掉即退回「一条直排」，几何与 M2 逐像素一致，对照 / 回滚不用改布局代码 |
| 下沉量 | `offset(i, n) = HAND_ARC_LIFT · (2t − 1)²`，`t = i / (n − 1)` | 二次曲线两端斜率最大、正中最平，读起来就是一道自然的弧；三角波会在正中露出折角 |
| 扇形角度 | `_hand_fan_deg(i, n)`：`off = i − (n − 1)/2`，`deg = clamp(off × HAND_FAN_DEG_PER_CARD(2°), ±HAND_FAN_MAX_DEG(8°))` | 左边逆时针翘、右边顺时针翘（Godot 正角 = 顺时针），合起来才是一把握在手里的扇；每张 2° 是「看得出是扇、又不至于让符号歪到难读」的上限 |
| 旋转外包框 | `_hand_fan_overhang(n)`：绕中心转 θ 的 w×h 矩形，半宽 `(w·cosθ + h·sinθ)/2`、半高 `(w·sinθ + h·cosθ)/2`，各减 `w/2`、`h/2` 即每边多出来的像素；95×118 @8° → x 7.75 / y 6.04 | 解析值，不靠试数；横向留白进 `start_x` 与 `avail`，两端的角不会被容器裁掉 |
| 下沉只动 y | x 的步长 / 居中原样复用 `_layout_hand_cards()`，弧不参与 | 弧只认「下标比例」不认像素：牌多到要叠卡（step 60 / 47）时弧照样对得上 |
| 两边下沉（**不是**中间上抬） | 正中 = 基准行，两侧往下走 | 手牌带上沿只剩 `HOVER_LIFT(20)` 的悬停余量：正中上抬后那张牌一悬停就顶出带外（y < 0）。往下沉则悬停余量一分不动 |
| 上限 12 | `HAND_ARC_LIFT(12) + 6.04 ≤ 手牌带空档 = HAND_H(158) − CARD_H(118) − HOVER_LIFT(20) = 20` | 带底原有 20px 空档是唯一余量：16 时 16 + 6.04 = 22.04 直接出带，12 仍留 2px；最外侧牌底 + 转出来的角都落在 648 画布内 |
| n ≤ 2 不起弧不转 | `offset` / `deg` 恒 0 | 两张牌硬弯硬转只会看起来像错位，不是「弧」也不是「扇」 |
| 旋转中心 | `_layout_hand_cards()` 里先写 `pivot_offset = (CARD_W/2, CARD_H/2)` 再写 `rotation_degrees` | pivot 缺省在左上角；顺序反了（先转再设 pivot）等于绕左上角甩出去，牌会整张飞出牌位 |
| 悬停转正 | `_tween_card_rot()`：悬停 → 0°、落下 → `meta("fan_deg")`；`HOVER_ANIM_MS = 80ms` 与位移 / 缩放同拍，`_kill_rot_tween()` 单独收 | 目标角度读 meta 而不是重算下标：拖拽重排后 `hand_idx` 已变，重算会把牌转到别人的角度。三通道同一时长才是一次动作，分两拍就成了「先转正、再抬起来」 |
| 旋转命中 | `_card_local_point(mp, btn)` 把鼠标点按「这张牌静止时的中心」逆旋回未旋转坐标系，`_card_rect_has(btn, mp, rect)` 空矩形一律不命中、`abs(deg) < 0.01` 直接返回原点；`_hover_hit_index` / `_hover_hit_index_padded`（外扩在局部系里 grow）/ `_hit_card_at` / `_update_hover_at` 四处共用 | 8° 时两端「看到的牌」与「判到的牌」差 7.7px（正好是 `ov.x`），中间窄缝还会两张互抢；改成多边形 / SAT 会把「滞回（核心条带）」与「超判（base ∪ 抬起）」两层语义一起推倒，逆旋只换点的坐标系、rect 一个数都不用动 |
| 拖拽幽灵 | `_make_drag_ghost()` 复制源牌后显式 `rotation_degrees = 0` | `duplicate()` 会把 ±8° 一起带过来，歪着跟手像卡在牌缝里；摆正后 position 回到轴对齐语义，`_drag_grab = 鼠标 − base_pos` 就是真正的抓点偏移 |
| 入场 | `_animate_new_hand_cards()` 的平行补间多一条 `rotation_degrees: 0 → meta("fan_deg")`（同一 `TRANS_CUBIC/EASE_OUT` + 同一 stagger）；`_snap_card_position()` 收尾钉回 `meta("fan_deg")`（悬停那张跳过） | 不带角度通道，牌就是「歪着从天上掉下来」。收尾不钉，补间被重排 / 悬停掐断就停在 0°~8° 中间 |
| 落点真源 | `meta("base_pos") = (x, base_y + offset)`；`btn.position.y = base_pos.y − 选中上浮` | 命中 / 拖拽 / 悬停 / 发牌入场全读 `base_pos`，弧自动跟着走，不存第二套坐标（角度同理只存 `meta("fan_deg")`） |
| 拖拽指示线 | 顶端 `_hand_base_y()`（= 最高那张的牌顶），高度 `CARD_H + _hand_arc_lift(n) + _hand_fan_overhang(n).y` | 不补这两段高度，矮的 / 转出来的那一侧会露在指示线外 |
| 悬停 / 缩放 | 一律相对 `base_pos` 加减 | 正中那张悬停 = `base_y − 20 = 0`，正好贴住带顶不出界（与 M2 平排同值） |

实现：`ui/HandView.gd` 的 `_hand_arc_offset(i, n)` / `_hand_arc_lift(n)` / `_hand_fan_deg(i, n)` /
`_hand_fan_overhang(n)` / `_card_local_point(mp, btn)` / `_card_rect_has(btn, mp, rect)` /
`_tween_card_rot(btn, deg)` / `_kill_rot_tween(btn)`（纯函数、命中工具、角度补间，`GameUI` 全部留同名转发给测试）；
入场的两条旋转通道落在 `ui/CardMotion.gd` 的 `_animate_new_hand_cards()` / `_snap_card_position()`。
回归：`tests/verify_hand_layout.gd::_test_arc`（纯函数性质 / 真实布局在手牌带内 / 悬停不出带顶 / x 不受影响 /
指示线罩住整排）、`::_test_fan`（18 条：角度对称 / 封顶 / n ≤ 2 不转 / pivot 居中 / 外包框等于实测 AABB /
两端的角不出画布 / 悬停转正 / 落下回角度）、`::_test_fan_hit`（12 条：牌心是不动点 / 0° 恒等 /
真画到的角判给自己而轴对齐矩形判不到 7.7px / 外包框里的空白不抢命中 / 空矩形哨兵 / 5×5 采样正逆互逆 /
核心条带不串位 / 幽灵摆正 / 收尾钉角度），以及 `verify_layout` 的「弧形 + 扇形最低那张牌底不出画布」
「弧形下沉 + 旋转外扩 ≤ 带底空档」与 `verify_touch_ui` 的「牌外 5px 探针跟着旋」（缓冲区在牌自己的坐标系里 grow）。

### 手牌重排（拖拽 + 「重排 ⇅」按钮）

玩家可以拖动任意一张手牌换位置。**顺序的唯一真源是 `PlayerInfo.hand` 数组**，
界面每次重建都照抄数组顺序，不存在第二套「显示顺序」。

| 环节 | 实现 | 关键点 |
|------|------|--------|
| 起手判定 | `_process → _update_hand_drag()` 轮询。桌面单档：位移 `DRAG_THRESHOLD = 6px` 即拖拽。触屏**两档**：`TOUCH_DRAG_ARM_MOVE = 10px` 起拖跟手、`TOUCH_DRAG_THRESHOLD = 24px` 才算确认重排（松手位移 <24px 回退成点选） | 不接 `gui_input`：`accept_event()` 只挡得住「传给别的控件」的事件，挡不住同一个 Button 自己补发的 `pressed`，拖完会顺带把牌选中 |
| 拖拽视觉 | 原位牌 `modulate.a = 0.28`；半透明幽灵牌（`duplicate()`，`mouse_filter = IGNORE`）+ 3px 主题蓝插入线，均挂 `hand_container`，`z = Z_DRAG(30)`。触屏软启动用 0.55 / 0.9（差一档就回退成点选，一步淡到底会闪） | 与 A1 幽灵牌动画同一约定：独立节点、不改容器布局时序；重建前 `_cancel_drag()` 一律回收 |
| 落点 | 鼠标 x 落在某张牌中点左侧 → 插入该牌之前；全在右侧 → 末尾（`_insert_slot_at` / `_slot_x`，用 `base_pos` 静止坐标） | 用静止坐标而不是当前 `position`，否则落下补间未走完时指示线会漂 |
| 落库 | `PlayerInfo.move_card(from, to)` = `remove_at` + `insert`，成功即 `hand_manual_order = true`；`to = slot - 1 if slot > from` | 越界 / 原地不动返回 false → 不重绘；松手在容器外（`in_zone == false`）丢弃本次拖拽 |
| 自动排序失效 | `sort_hand_by_atomic_number()` 在 `hand_manual_order` 为 true 时直接返回 | `GameManager`（抽牌后）与 `TutorialController` 的既有调用点无需改动，自动全部跳过 |
| 恢复按序 | 工具行第 1 格「重排 ⇅」（`_reorder_btn`，常驻可见、手动模式之外**置灰**）→ `sort_hand_by_atomic_number(true)` | `force=true` 是唯一能打断手动顺序的入口，排完标志复位回自动模式；M2 起按钮不再显隐（否则整簇会左右平移 84px），`disabled` 才是「现在没得按」的表达 |
| 禁用场景 | `_can_reorder_hand()`：教程关（`tutorial_level > 0` 或 `tutorial_level0_phase > 0`，含第零关练习阶段）/ `step_mode` 非 0、3 / 非玩家回合 / 页面不可见 | 教程引导高亮框按固定坐标绘制，拖牌会让提示错位 |
| 落地提示 | 拖成功（`move_card` 返回 true）时写 `_reorder_tip = "已切换为手动排列，点『重排 ⇅』可恢复自动排序"`，由信息栏消费一次 | 文案必须与工具行第 1 格的按钮名逐字一致（M2 改名后这里曾残留旧名「按序 ⇅」） |

**坑：`selected_indices` 是索引，顺序一变就全部失效。**
选中的牌必须按「卡片对象」跟踪，而对象只能从**上一帧按钮的 `card` meta** 拿到
（数据层数组此刻可能已被 `move_card` / 抽牌后的排序改过，旧索引取 `hand[i]` 会取到别的牌）：

```
_build_card_button()      → btn.set_meta("card", card)
_update_hand_buttons()    → ① _selected_cards(cp)：遍历 selected_indices，用 hand_buttons[i].get_meta("card")
							取对象（必须抢在 hand_buttons.clear() 之前！）
						  ② sort_hand_by_atomic_number()
						  ③ _remap_selection(cp, cards)：cp.hand.find(card) 重新算出索引
```

提示文本同理：`_hint_owner` + `_hint_hand_size` 之外再加 `_hint_order_sig`（顺序签名），
玩家重排后提示立即作废，避免「提示的牌」和「高亮的牌」对不上。
回归测试：`tests/verify_hand_reorder.gd`（48 项，其中「自动排列回归锁」保证默认行为不变）。

**触屏为什么要两档**：旧实现「长按 300ms + 位移 24px」才起拖，真机上是
「按住后牌一动不动（最多 300ms 无反馈）→ 松手时若没走满 24px，那次 `pressed` 又被
`_drag_suppress_click` 吞掉」= 点了没反应。现在把判定拆成两段：10px 立即起拖跟手
（`_update_hand_drag`），松手时用**本次按下的累计最大位移** `_drag_max_move` 判断 ——
≥24px 才落库重排，<24px 走 `_apply_card_selection()` 回退成点选（与 Button 的
`_on_card_clicked` 共用同一条选中路径）。起拖门槛（10）< 回退门槛（24）是必须保持的不等式，
`verify_touch_ui` 直接断言 `_drag_arm_threshold() < _drag_threshold()`。

### 悬停交互（防抖动状态机）

悬停效果 = 上浮 20px + 置顶 + 高亮边框 + 下方信息栏显示详情。关键约束：

| 机制 | 实现 | 为什么必须这样 |
|------|------|----------------|
| 判定几何固定 | `_card_hover_rect()` = 静止位置 ∪ 抬起位置 `{base-(0,20), 115×138}`，只用 `base_pos` 算；M3 起这三个 rect **仍是轴对齐的**，扇形转过的牌由 `_card_rect_has()` 先把点逆旋回静止坐标系再比（见「手牌弧形 + 扇形」的「旋转命中」行） | 若命中区随"抬起"变化，会出现 抬起→让出底部20px→移出→落回→再进入 的自激抖动 |
| 不用引擎信号 | 不连 `mouse_entered/mouse_exited`，改由 `_process → _update_hand_hover()` 轮询 | 引擎 pick 结果会随 `position`/`z_index` 变化翻转 |
| 重叠归属 | 命中重叠时取索引最大（最上层）；但鼠标仍在当前牌"核心区"`_card_core_rect()` 内则保持 | 重叠窄条处两张牌互相抢 hover，表现为抽搐 |
| 抬起牌优先 | 已抬起的牌以 `z=20` 压住相邻牌，`_card_raised_rect()`（= 静止位置上方 20px 的绘制矩形）命中时直接保持，不再走静态规则 | 否则指针明明在抬起牌画出来的区域里，静态规则却判给被压住的后一张 → 沿顶栏滑过时逐张乱跳 |
| 分级切换延迟 | 命中某张牌 `HOVER_SWITCH_DELAY_MS = 60ms`；仍在容器内但不在任何牌上（牌列下方）`HOVER_LEAVE_DELAY_MS = 140ms` | 60ms 跟手；140ms 让底边轻微抖动不落牌。旧的固定 110ms 对核心区也生效，显得迟钝 |
| 顶边容错 | `_hover_keep_above()`：抬起牌顶边与容器顶边重合，越界 14px（`HOVER_EXIT_GRACE`）内仍算在牌上 | 贴边滑过时不再「越界 1px 就落牌、回来再等延迟」 |
| 升降动画 | `_tween_card_y()`：`HOVER_ANIM_MS = 80ms`、`TRANS_CUBIC/EASE_OUT`；`z_index` 仍立即切换；每张牌只保留一个 tween，`_layout_hand_cards()` 重排前先 kill | 位置瞬移是「生硬」的主因；重排不 kill 会把牌拉回旧坐标 |
| 缩放（A2） | `_tween_card_scale()`：悬停 `HAND_HOVER_SCALE = 1.06` / 选中 `HAND_SELECT_SCALE = 1.04` / 常态 1.0，`HAND_SCALE_MS = 120ms`；pivot 在 `_layout_hand_cards()` 里居中 | 只抬 20px 在整排里仍不够跳；而 `scale` **不参与** `_card_hover_rect()` 命中计算，所以放大不会引发自激遮挡抖动（与按钮 `_attach_btn_motion` 同一套思路） |
| 样式同源 | `_apply_hover()` 同时改 `position / z_index / scale` 与 **normal / hover / pressed 三个主题项**（三者指向同一 StyleBox） | 引擎 `hover` 态是第二套判定；未覆盖时会回退到默认深色主题（`bg=(0.225,0.225,0.225,0.6)`）——鼠标一停到牌上，整张牌就被盖成半透明深灰 |

- 状态字段：`_hover_idx`（当前抬起）/ `_hover_pending_idx`（待稳定目标）/ `_hover_pending_at`（时间戳）
- 按钮 meta：`base_pos` / `hand_idx` / `sb_normal` / `sb_hover` / `hover_tween`（位移补间）/ `scale_tween`（缩放补间）
  —— **两个 meta 键必须分开**：重排只 kill 位移补间，缩放会在下一帧自己收敛到目标档
- `_layout_hand_cards()` 里会话式地重设 `btn.scale`（悬停牌保持 1.06、选中 1.04、其余 1.0），
  否则重排会把正在悬停的牌「压扁」回 1.0，而 `_hover_idx` 没变、状态机不会重新触发
- `_update_hover_at(mp)` 是可注入鼠标位置的核心判定，自动化测试据此验证防抖；
  `_on_hand_card_hover(btn, bool)` 保留为公共入口（测试与外部直接调用）
- headless 环境（自动化测试）跳过 `_process` 轮询，避免 `(0,0)` 误触发
- 测试等待补间**不能**用固定 `create_timer`（headless 下单帧可能就超过等待时长，补间一步未走）；
  `_wait_hover_anim()` 轮询 `hover_tween.is_running()` 直到全部结束

### 卡牌状态样式（选中 / 悬停 / 焦点）

**唯一来源**：所有 `StyleBoxFlat`（手牌四态 / 桌面小卡 / 操作按钮 / toast）都由
`_make_panel_style(kind)` 产出，`_style_base()` 统一填底色、描边宽度、圆角、阴影。
调用点只允许 `duplicate()` 后改 `bg_color` / `border_color`（hover / pressed / disabled），
**禁止再手写** `border_width_*` / `corner_radius_*` / `shadow_*` —— 这三类数值一旦分散，
就会出现"同样的牌圆角 6/8 混用、有的有投影有的没有"。

| kind | 圆角 | 描边 | 阴影 | 用途 |
|---|---|---|---|---|
| `card` / `card_selected` / `card_hover` / `card_hover_selected` | 8 | 1px 中性 / 2px 橙金 / 2px 蓝 / 2px 深橙 | 3px | 手牌四态 |
| `mini_card` / `mini_card_hover` | 8 | 1px 中性 / 1px 蓝 | 无（密度高） | 桌面小卡 |
| `button` | **6** | 1px 蓝灰 + 内边距 10/6 | 3px | 操作面板 / 顺序指定弹窗 / 工具行 |
| `toast_warning` / `toast_info` | 10 | 2px 警告红 / 2px 橙 | 3px | 右栏警告 toast / 第零关提示框 |
| `log_panel` | 10 | 1px 中性 | 3px | 右下日志底板（白 62% 半透明） |
| `valence_chip` | 5 | 无 | 无 | 卡面价态圆底（极浅暖底 `#FAEDED`，宽度随实测文字宽） |

**按钮圆角单独一档（`BUTTON_RADIUS = 6`）**：按钮比卡牌小得多（32~58 高），
同为 8px 时弧长占比过大、看起来「像药丸」，视觉上反而比卡牌更圆；
6px 让「卡牌 8 / 按钮 6 / 面板 10 / chip 5」形成一档递进。
`verify_tool_buttons` 与 `verify_hand_layout` 都断言 `== BUTTON_RADIUS`，
`verify_hand_layout` 另加一条 `BUTTON_RADIUS < CARD_RADIUS` 的回归锁。

`_build_card_button()` 为每张牌生成样式并**显式覆盖 Button 的全部状态项**：

| 状态 | 未选中 | 已选中 |
|------|--------|--------|
| `normal` | 白底 `#F8F9FC` + 1px 浅灰边 + 轻投影(3px) | 浅黄 `#FFFFD1` + 2px 橙金边 |
| `hover`（抬起时） | 浅蓝 `#E6EDFA` + 2px 蓝边 | 深一档浅黄 `#FFFAB8` + 2px 深橙边 |
| `pressed` | 与 `normal` 同源 | 与 `normal` 同源 |
| `focus` | `StyleBoxEmpty`（无框） | 同左 |

- **三者必须同源**：`hover` / `pressed` 都指向当前 `normal` 的**同一个 StyleBox 对象**。引擎无论
  认为鼠标是否悬停，绘制结果都完全一致 → 判定仍只由状态机负责，视觉上也不会出现第二个闪烁源。
- **必须显式覆盖**：Godot 默认（深色）主题的 `hover` 是 `bg=(0.225,0.225,0.225,0.6)` 半透明深灰、
  `focus` 是 `bg=(1,1,1,0.75)` 白罩。漏掉任何一项，真实鼠标悬停/点击后都会糊在牌面上
  —— 这正是"选中后卡牌发黑"的根因（自动化截图直接调 `_apply_hover` 绕过了引擎 hover 态，所以没暴露）。
- **选中牌的悬停保留黄色系**（只加深、换深橙边），否则悬停的浅蓝会把"已选中"的浅黄整个盖掉，
  用户看不出哪张被选了。

### 按钮交互（`_mkb`：缩放 + 悬停发光，P3）

操作面板与弹窗按钮统一由 `_mkb(text, cb, dis)` 产出，并接上缩放补间：

| 项 | 实现 |
|---|---|
| 缩放 | 悬停 1.05、按下 0.96，90ms `TRANS_CUBIC`；`pivot_offset` 居中，由 `_attach_btn_motion()` 统一接线（先取 `size`，树外 size 为 0 时回落 `custom_minimum_size`，随后 `resized` 跟随实际 size） |
| 发光 | 悬停 StyleBox 用 `shadow_color = (0.35, 0.55, 0.85, 0.55)` + `shadow_size = 6` + `offset = 0` 模拟光晕（`StyleBoxFlat` 没有真发光，只能靠外扩阴影） |
| 单补间 | 每按钮只保留一个补间（meta `btn_scale_tween`，起新动画前先 `kill()`），与手牌 `hover_tween` 同一约束 |
| 不自激 | 缩放只向外扩，不会把指针挤出原边界 → `mouse_entered / mouse_exited` 不会反复翻转 |
| 禁用 | `disabled` 直接早退，不缩放也不发光（避免暗示可点击） |

> 手牌按钮**不走** `_mkb()`：它由 `_build_card_button()` 生成，悬停由 `_process` 轮询状态机驱动，
> 不能接 `mouse_entered / mouse_exited`（会自激，见上一节）。

### 化合价面板（`_update_valence_buttons()`，P14-B）

选牌 → `step_mode = 2` 后，操作面板按「元素 → 价」逐层给按钮。P14-B 之前，玩家选完价点
「确认打出」，被拒只看得到一句「非法出牌！」—— 因为 `-1`（配不平 / 多带一张）不写
`last_reject_reason`，界面也从不显示总电荷。

| 要素 | 实现 | 为什么 |
|---|---|---|
| 总电荷 `Σ` | `_selection_charge_sum()`：Σ(每张牌的所选价)。=0 → 绿字「Σ = 0（已配平 ✓）」，否则红字「Σ = −1（需 0）」 | Σ 是玩家唯一能自查的量；截图里 H,H,C,N 被拒正是因为 2×(−1)+4+(−3) = −1 |
| 一键配平 | `_uniform_valence_for_selection()` → `CompoundSolver.get_uniform_valence_pairs()` + `ratio_ok` 复核 → 「自动配平 ▶」（`_on_confirm_auto_valence` → `_play_selected_compound`） | 不让玩家猜价。统一解优先、混合解（Fe₃O₄）仍走 `_mixed_valence_for_selection()`，两者互斥 |
| 不打扰 | 已选完且 Σ=0 时不显示「自动配平」 | 多一颗按钮就多一次犹豫 |
| 拒绝原因 | `GameManager._compound_reject_reason()`：有 cv 时按张数累加 → 「化合价配不平：Σ = −1（需 0）」；cv 为空 → 「这组牌配不出任何已知化合物的化学式」；`detect_pattern = -1` 与「牌型与意图不符」也各有原因 | 规则只有一份，解释跟着同一次判定走，UI 不再自己复读 |
| 3+ 元素提示 | `_on_confirm_compound()` 不再要求「每种各 1 张」，只认 Σ = 0；配不平时逐项点名 `H-1×2 + C+4×1 + N-3×1 → Σ = −1（需 0）` | 「仅支持 2 元素化合物」没说清是哪一条不满足；放开多张后 2×H + S + 4×O 也能直接出 H₂SO₄ |
| UI 侧不再拦 | 3+ 元素配不平也允许点「确认打出」，由引擎给原因（`_handle_result(-1)` 拼上 `last_reject_reason`） | 界面判断与引擎判断分叉 → 「提示说能打、点了被拒」（P13 的老病） |

`Σ` 的 `tooltip` 写明定义（Σ(张数 × 所选价)），`Label.name = "ValenceSumLabel"` 便于测试直接取。
`tests/verify_valence_panel.gd`（19 条）锁死：Σ 数值与配色 / H×2 提示 / 拒绝原因文本 / 自动配平真能打出 / 配平时不显示该按钮。

### 先出后验「直接出牌 ⚡」（P14-C）

老流程是三步：`出牌(选牌型)` → 单质 / 化合物 / 顺序 / 族炸 → （化合物还要逐元素选价）。
新手常在「该选哪一种」卡住，选错就是一句「非法出牌！」。P14-C 在 `step_mode == 0` 加了一条
**先出后验**的路径：玩家只负责选牌，牌型交给引擎挑。

| 项 | 实现 |
|---|---|
| 入口 | `_mkb("直接出牌 ⚡", _on_auto_play, selected_indices.is_empty())`，与旧的 `出牌(选牌型)` **并存**（教程文案不用改） |
| 引擎 | `GameManager.auto_play(idx, cards)`：`auto_play_preview` 逐条 `validate_play` 预检，第一个合法候选才 `play_cards` |
| 候选顺序 | 有机物 → 单质 → 化合物（统一价 → 混合价）→ 顺序（需开规则）→ 族炸。化合物排在族炸/顺序前：同族元素常也能配成化合物（N+P、B+P），那才是有化学意义的打法 |
| 失败（P14-E 修） | 不做界面预判，但原因必须按「这组牌本来是什么」报，见下表 |
| 只读 | `auto_play_preview()` 只写诊断字段，测试 / 埋点随便调 |

**全败时的原因优先级**（`auto_play_preview()`，P14-E）：

| 序 | 取哪条 | 典型输出 |
|---|---|---|
| 1 | `detect_pattern(cards, false, false)` 认定的**真实牌型**那条候选 | 桌面 `F(9)` + 手牌 `O(8)` →「牌不够大！ / 原子序数和 8 大于桌面 1（数值越小牌越大）」 |
| 2 | 化合物候选（`COMPOUND`，统一价或混合价） | `H+H+C+N` →「这组牌配不出任何已知化合物的化学式（原子比例不匹配）」；配得出化学式但价配不平则给「化合价配不平：Σ = −1（需 0）」 |
| 3 | 按真实牌型再 `validate_play(…, {}, actual)` 复核一次（真实牌型没有对应候选时，如顺序规则关掉的 26/27/28） | 该次 `intended_pattern == detect`，**绝不会**再吐出「牌型不一致」 |
| 4 | 兜底：第一条候选（有机物 / 单质）的原因 | 「这组牌不构成任何合法牌型（…）」 |

老实现取的是**最后一个**候选（族炸）的原因，于是 `F` 桌面 + `S` 手牌这种「只是牌不够大」被报成
「所选牌型与这组牌的实际牌型不一致」—— 玩家走「直接出牌」时根本没选过牌型，这句话毫无意义。

`tests/verify_auto_play.gd`（41 条）锁死优先级（CH₄→有机物 / H₂→单质 / Na+Cl→化合物 / N+P→化合物优先于族炸 /
Li+Na→族炸 / Fe+Co+Ni→顺序）、预览只读与幂等、被拒时手牌不变且原因非空、**被拒原因按真实牌型报**
（含「牌不够大 / 原子序数和」且不含「不一致」；界面层点按钮后 `CardInfoLabel` 同步），以及界面入口真能出牌。

### 游戏页工具按钮（重排 ⇅ / 音效 / 提示 / 帮助 / 退出，P11 → M2）

这一行最初只有三颗（提示 / 帮助 / 退出），它们是 `GamePage` 里**唯一点名存在**的原生 `Button`
（`Main.tscn` 只给了 `text`），一直没人接管主题，于是画的是引擎默认主题（灰底 / 4px 圆角 /
无描边 / 无阴影），与页面其余部分两套语言。P11 起由 `GameUI.gd` §八之四接管；M2 按目标稿 v7
把这一簇从 **3 格扩到 5 格**：`重排 ⇅` 归队（原先是簇左边单飞的「按序 ⇅」）+ 新增 `音效` 开关。

| 函数 | 职责 |
|---|---|
| `_style_game_tool_buttons()` | `_setup_pages()` 尾部调用：先按常量排几何（`[button, width]` 表），再逐颗上样式 |
| `_style_tool_btn(b, is_toggle, danger)` | 单颗按钮的 6 个状态项全覆盖；`is_toggle` → 开态蓝实底，`danger` → 暖红悬停/按下 |
| `_attach_btn_motion(b)` | 从 `_mkb()` 尾部抽出的公共接线（pivot 居中 + `resized` 校正 + hover/press 缩放） |
| `_ensure_sfx_button()` | M2：惰性建 `SfxBtn`（幂等），toggle + `focus_mode = NONE`，挂 `ContentLayer` |
| `_sync_sfx_button()` | M2：`Sfx._muted` → 按钮的按下态，**唯一同步点**（`set_pressed_no_signal` 回写，避免自触发） |

| 状态 | 取值 |
|---|---|
| `normal` | `_make_panel_style("button")`：`#2C3E50` + 1px `#668CB2` + 6 圆角（`BUTTON_RADIUS`）+ 3px 软投影 |
| `hover` | `#455F80` + 亮蓝边 + 6px 蓝光晕（与 `_mkb` 同参）；`danger` 档（退出游戏）改 `BORDER_WARN` 暖红 |
| `pressed` | `#1F2B3B`；`is_toggle` 档（显示提示）改主题蓝 `#2D7AB3` —— 这就是 **toggle 开态** |
| `hover_pressed` | `is_toggle` 档：主题蓝 `lightened(0.12)` + 8px 蓝光晕 |
| `disabled` | 同色 35% 透明 |
| `focus` | `StyleBoxEmpty`（否则点击后跳出默认白焦点环） |

几何由常量**推导**而非写死：`TOOL_BTN_TOP/H/GAP/RIGHT` + 五档宽度 →
`TOOL_ROW_LEFT`、`REORDER_BTN_LEFT`（= 簇左界）、`SFX_BTN_LEFT`、`TOOL_ROW_HL_*`（教程高亮框）。

| 槽位 | 节点 | 建立者 | 宽度 | x 区间（桌面档） |
|---|---|---|---|---|
| 1 | `重排 ⇅`（`HandReorderBtn`） | `SidePanels._build_hand_reorder_button()`（`_mkb`） | `TOOL_BTN_W_REORDER` 76 | 700..776 |
| 2 | `音效`（`SfxBtn`） | `ToolRow._ensure_sfx_button()`（M2 新建） | `TOOL_BTN_W_SFX` 64 | 784..848 |
| 3 | `显示提示`（`hint_button`，toggle） | `Main.tscn` | `TOOL_BTN_W_HINT` 108 | 856..964 |
| 4 | `帮助`（`help_btn`） | `Main.tscn` | `TOOL_BTN_W_HELP` 72 | 972..1044 |
| 5 | `退出游戏`（`quit_button`，danger） | `Main.tscn` | `TOOL_BTN_W_QUIT` 84 | 1052..1136 |

**T0 起这一行搬进了顶部状态栏**（目标稿 v7）：`TOOL_BTN_TOP=12` / `H=36` / `GAP=8`，
右界 `TOOL_BTN_RIGHT=1136`（画布右侧留 16px）。**M2 起簇左界 856 → 700**：
`1136 − (76+64+108+72+84 + 8×4) = 700` —— 右三颗的 x（856 / 972 / 1052）一分未变，
只有簇向左长了两格，所以这是一次「只往左加宽」的改动，右侧与状态栏右沿的留白完全不动。
状态栏文字（`status_bar_label`）宽度同步收到 **676**（`x 16..692`，与簇之间留 8px），
并开 `OVERRUN_TRIM_ELLIPSIS`，压不到簇。676 不是拍的：最坏一条状态栏文案
（`▶ 玩家1 (人机)❄⏸ 手牌 8/8 ｜ 牌库 92 ｜ 桌面: 电脑玩家2 打出 化合物 ｜ 模式 族炸混战`）
在 16 号字下实测正好 676px —— 再窄就得上省略号，再宽就压到「重排 ⇅」上。
原先 y=558 那一行整行让给了手牌带（`HAND_TOP=490`，牌面 510..644 —— 正中 510..628、两侧按弧形下沉 ≤16，悬停上浮 20 仍在带内）。

> **格子宽度是量出来的，不是估的**：`button` 样式的左右 `content_margin` 各 10 →
> 按钮最小宽 = 文字宽 + 20。实测 14 / 16 / 18 号字下「重排 ⇅」= 66 / 73 / 79、
> 「音效」= 48 / 52 / 56。触屏档字号 +2（16 号）取 73 / 52 → 定 76 / 64（各留 3 / 12px 余量）。
> 这里有个坑：`_style_tool_btn` 给触屏档的字号是 `_touch_fs(14, +4)` = 18 号（旧值），
> 18 号的「重排 ⇅」要 79px > 76 的单元格，Button 会被最小宽反推、**顶着下一格**。
> 所以这一簇的字号增量统一收窄到 **+2**，与 76 / 64 的单元格宽自洽。
>
> **「重排 ⇅」从「显隐」改成「置灰」**：它现在是固定第 1 格，若按手动排列模式显隐，
> 一出现 / 一消失整簇就要左右平移 84px（玩家的肌肉记忆全废）。改为常驻可见 +
> `disabled = not (手牌是本人的 && 手动排列 && 可重排)`：灰掉的正是「现在没得按」的那一半，
> 位置一动不动。`_update_hand_reorder_button()` 只改 `disabled`，`verify_hand_reorder` 三条断言
> （初始 / 拖乱后 / 恢复后）跟着改成查 `disabled`。
>
> **「音效」的语义是「按下 = 有声」**（与 `Sfx._muted` 相反，与「显示提示」蓝实底 = 正在提示同语言），
> 三个入口（游戏页按钮 / `M` 键 / 开始页设置卡）都只在 `AudioPage._sync_audio_page()` 收口 ——
> 那里**先**调 `_sync_sfx_button()` **再**判 `page() == null` 提前返回，否则「从没打开过音频页」
> 的这局里，按钮会永远停在旧状态（`verify_tool_buttons._test_sfx_toggle()` 走完
> 按钮 → M 键 → 按钮 的闭环）。另外 `user://settings.cfg` 跨运行持久，测试开局先归一到「有声」，
> 收尾也停在「有声」，不把脏状态留给下一次。

> 搬进状态栏后必须注意**叠放顺序**：深色底条 `StatusBar` 是 `ContentLayer` 里的 ColorRect
> （与该层同 z、靠树序压住静态节点），按钮若留在 GamePage 静态树里就会被整条盖住，还点不到
> （底条 `mouse_filter` 是 STOP）。所以 `_style_game_tool_buttons()` 末尾把五颗按钮
> `reparent` 到 `ContentLayer` 末尾（`_ensure_tool_buttons_on_top()`，逐颗 `move_child(-1)`，
> 幂等）；`verify_tool_buttons._test_render_order()` 断言「同层 + 树序在底条之后 + 本体 STOP」，
> `_test_entry_chain()` 另外补一条「重排 ⇅ 也在 ContentLayer」—— 它由 `SidePanels` 建，
> 是这一簇里唯一可能漏搬的一颗。

> 为什么 6 个状态项都要覆盖：Godot 的 `hover` / `pressed` / `disabled` / `focus` 是**独立主题项**，
> 只改 `normal` 时真实鼠标一停上去就会掉回默认深灰主题（同一坑在 `_build_card_button()` 也踩过）。
> 另外「toggle 开着 + 悬停」走的是 `get_draw_mode() == DRAW_HOVER_PRESSED(4)`，
> 只覆盖 `pressed` 会在移入时闪一帧深蓝灰。

### 层级与浮层（Content / Overlay / Toast）

Godot 的 `CanvasItem` 排序是 **`z_index` 优先于树顺序**。`GamePage` 下的静态节点全在 z=0，
运行时新增的浮层若也留 z=0，就会被任何抬高 z 的节点穿透 —— 历史 bug：悬停手牌 z=100 /
选中手牌 z=50 直接跑到「顺序指定」弹窗与警告框之上（表现为弹窗被牌"打洞"、警告框被手牌
半遮半掩），而且弹窗遮罩的 `mouse_filter=STOP` 也拦不住它们（点得到牌）。

统一约定（`GameUI.gd` 顶部常量）：

| 层 | z_index | 承载内容 | 挂载方式 |
|---|---|---|---|
| `ContentLayer` | `Z_CONTENT = 0` | 顶部状态栏、桌面小卡、第零关规则提醒 | `_layer(0)` |
| 手牌（`HandContainer` 内） | 选中 `Z_HAND_SELECTED = 10` / 悬停 `Z_HAND_HOVER = 20` | 只在手牌内部相对置顶 | `_layout_hand_cards()` / `_apply_hover()` |
| `OverlayLayer` | `Z_SCRIM = 100` | 全屏遮罩 + 模态弹窗（第零关引导、顺序指定弹窗） | `_layer(1)` |
| `ToastLayer` | `Z_TOAST = 110` | 警告 toast / 引导提示（`_show_center_warning`、`_level0_make_tip_box`） | `_layer(2)` |

- 警告 toast 固定落在右栏上部空白格 `WARNING_TOAST_RECT = (824,62,312,116)`（见「视觉规范工厂」），
  `LogLabel` 从 y=300 起、`TutorialLabel` 从 y=186 起、席位卡带右沿 824（`Layout.seat_band()`）
  → 不与任何静态节点相交。
  `_show_center_warning()` 单例复用同一个 `Panel`：连续报错只更新文本并用 `_warning_seq` 作废旧计时器，
  不会叠框也不会被上一条提前熄灭；`_init_game()` / `_on_start_tutorial()` 调 `_hide_warning_toast()` 清场。

- **`InfoLabel` 只放常驻状态**（P14-E）：节点是 `(20,62)-(480,150)`，14px 字正好 4 行。
  §2 起这块位置改成席位卡（`SeatLayer`），`InfoLabel` 的文本仍在写但 `visible = false` ——
  保留是为了让 `verify_game_mode` 继续读它做数据断言；详见「席位卡」节。因此
  - `_show_info()` **不再**把消息拼在 `_format_player_status()` 后面；
  - 引擎侧兜底：绑定时设 `max_lines_visible = INFO_LABEL_MAX_LINES`(4) + `clip_text = true`；
  - 一次性消息的唯一出口是右栏 toast；拒绝原因另外写进 `CardInfoLabel`（804×48，两行放得下），
	toast 2.5 秒消失后玩家仍看得到，下次刷新自动回到「提示: 可用牌型…」。

- 三个层由 `_ensure_layers()` 幂等创建（`_setup_pages()` 内调用），都是 `GamePage` 的直接子节点、
  全屏 anchor、`mouse_filter = IGNORE`（层自身不拦截，事件仍落到子节点）。
- **席位卡不是浮层**：`SeatLayer` 也是 `GamePage` 的直接子节点，但插在 `TableFrame` /
  `DirectionRing` 之后、`ContentLayer` 之前（z 仍为 0），用树序压住环的虚线、同时被抽屉盖住。
- **新增运行时浮层必须挂进对应层**，不要直接 `game_page.add_child()`；手牌 z 只允许 0 / 10 / 20，
  且必须小于 `Z_SCRIM`，否则会重现穿透。
- 回归测试：`tests/verify_hand_layout.gd → _test_layers()` 断言层 z 序、层铺满、
  顺序弹窗落在 `OverlayLayer`、警告框落在 `ToastLayer`。

### 桌面区（小卡 + 牌型文字）

`_update_table_label()` 每次都**整块重建**桌面小卡（先 `queue_free` 旧的再 `_build_mini_card_button()`
逐张新建），因为桌面小卡的化合价 / 排序都要按化合物化学式实时重算。因此动效必须解决两个问题：

| 问题 | 处理 |
|---|---|
| AI 每次行动都会走 `_refresh_ui` → 整块重建 → 小卡每帧重播入场会一直闪 | 内容签名 `_table_sig = "牌型|符号+uid,…"`：签名不变就不播入场（`replay` 标志） |
| 小卡位置是布局真值（测试与「桌面小卡槽」断言都按 `position` 算） | 入场只动 `scale`（0.9 → 1.0）与 `modulate:a`（0 → 1），**一个像素都不动 position**；多张按 `MINI_CARD_IN_STAGGER = 40ms` 依次入场 |
| 「桌面: …」换字容易被当成误刷 | `_set_table_text()` 文本变化时从 `a=0.15` 淡入（`TABLE_REVEAL_MS = 180ms`）；文本未变不重播 |
| 玩家要读完整句才知道打了什么牌型 | `_table_type_color()` 按牌型上色：单质深灰蓝 / 化合物深绿 / 族炸深红 / 有机物琥珀 / 顺序深紫 |

- 补间 meta：小卡 `mini_in_tween`、桌面文字 `reveal_tween`（都先 kill 旧的再建新的，避免叠加）
- 回归测试：`verify_motion.gd → _test_hand_and_table_motion()` 锁死「入场不动 position」「文本未变不重播」「三种牌型色互相可区分」

### 出牌 / 弃牌 / 抽牌动效（A3）

三处都靠「幽灵牌」（`_make_fly_ghost()`）：**原按钮会被 `_refresh_ui()` 整块重建
（`remove_child` + `queue_free`）**，任何「移动原按钮」的写法都会在半路凭空消失。
幽灵牌是 `duplicate()` 出来的副本，挂在 `ContentLayer`（不随 `hand_container` 重建销毁），
坐标统一用 `global_position`，跨容器也一致。

| 场景 | 实现 | 关键点 |
|---|---|---|
| 出牌 | `_capture_play_fly_in()` 抢在 `_step_reset()` / `_refresh_ui()` 之前拍下被选中手牌的幽灵牌（并把原位 `visible = false`）；`_replay_play_fly_in()` 在刷新后让它们飞向桌面小卡 | 与小卡**按卡片对象配对**（化合物的小卡会按化学式重排，下标对不上）；终点 `PLAY_FLY_SCALE = 0.76`（95×118 → 72×90）；末 40% 才淡出，前段看清是哪张 |
| 弃牌 | `_fly_discarded_card()`：向上抬 `DISCARD_FLY_LIFT = 46px` 后淡出 | 同样抢在 `player_discard_and_pass()` / 重建之前；弃牌是「牌离开手牌」，没有落点，所以只做抬起 |
| 抽牌 / 发牌 | `_animate_new_hand_cards()`：按卡片对象比对 `_hand_seen_cards`，只对新出现的牌做 `modulate:a` 0→1 淡入 | 开局 8 张全部「新出现」→ 自带一次发牌入场；**只动 alpha**，`scale` 归悬停 / 选中缩放补间管（两边同时改会互相拉扯） |

- 补间 meta：幽灵牌 `fly_tween`、新牌 `deal_in_tween`；幽灵牌播完 `queue_free()` 自清理
- 已知缺口：**弃牌 → 牌库堆的飞行**没做（牌库没有可视节点，只有一个文字计数）；
  AI 出牌走 `AIPlayer.auto_play(gm, _refresh_ui)`，不经过 `_handle_result()`，
  所以 AI 出牌只有桌面小卡入场，没有手牌飞入
- 回归测试：`verify_motion.gd → _test_play_and_discard_motion()`（发牌淡入 / 同批不重播 /
  幽灵牌挂 ContentLayer + `mouse_filter=IGNORE` + `z=Z_DRAG` / 播完自释放 / 弃牌向上抬起）

### 桌面底板（M3 §1：整张桌子 / 内层虚线 / 周期表网格）

牌桌区（y 62..470）以前只有三样东西：`InfoLabel` 玩家链、`TableLabel` 一行「桌面: …」、
以及飘在 (20,186) 的一排小卡 —— 没有边界、牌库没有可视节点，小卡还和日志抽屉抢地。
M1 先把「桌」画了出来（中心一小块 548×136 的面板），M3 §1 把它升级成**铺满牌桌带的
整张桌子**：席位卡、日志抽屉、提示条、操作按钮全部浮在它上面。几何仍由
`scripts/ui/Layout.gd` 独家给出：

| 元素 | 节点 | rect | 由谁摆 |
|---|---|---|---|
| 桌面底板 | `TableFrame`（Panel，`_make_panel_style("table_frame")`） | (16,68) 1120×398 | `Layout.table_frame()` |
| 内层虚线 + 网格 | `TableInner`（Control + `draw` 信号，挂 `TableFrame` 之内） | (30,82) 1092×370 | `Layout.table_inner()` / `Layout.table_grid_x()` |
| 出牌槽 | `table_card_buttons`（72×90 Button） | (320,287) 494×90，按张数居中一行 | `Layout.table_slot_rects(n)` |
| 副标题 | `TableSubLabel`（Label 10px，居中，省略号截断；§3.7 起牌型名排在首位） | (320,377) 494×23 | `Layout.table_sub_rect()` |
| 牌库堆 | `DeckPile`（Panel，透明外包框 `deck_pile_stack`）+ `DeckPileBack0..2`（三张卡背，`deck_pile` 样式，后两张 modulate 0.82） | (820,296) 50×66（前牌 (826,302) 44×60） | `Layout.deck_pile_rect()` / `deck_pile_layer_rect(i)` |
| 「牌库 N」 | `DeckPileLabel`（Label 10px 居中，与 chip 同列同宽） | (818,364) 52×16 | `Layout.deck_pile_text_rect()` |
| 弃牌 chip | `DiscardChip`（Panel，`_make_panel_style("discard_chip")`）+ `DiscardChipLabel` | (818,382) 52×20 | `Layout.table_chip_rect()` |

- **牌库堆是三叠（M3 §3.3）**：三张 44×60 卡背各往右下错 `TABLE_PILE_STEP = 3`，外包框
  50×66 只往**左上**长 —— 前牌仍是 (826,302) 44×60，出牌槽右端 814 与前牌的 y 都没动
  （`TABLE_PILE_GAP` 12 → 6 与 `TABLE_PILE_W` 44 → 50 相抵，`table_slot_area()` 宽度恒为 494）。
  剩余张数从卡背上的 16 号白字改成堆下方的「牌库 150」（10 号，与 chip 同列同宽）——
  44 宽的卡背放不下四位数。抽空时外包框与「牌库 N」一起压暗到 0.45；`table_content_rect()`
  的底也因此从 400 放到 402，把 chip 那一行包进「中央内容」。
  踩坑记录：`Control.size` 必须在 `add_child()` **之后**再设一次，否则会被默认字号的最小尺寸
  53×23 撑住（与 §3.7 席位卡同一条）。

- **18px 牌型大字已删除（M3 §3.7）**：`TableLabel` 节点、`GameUI.table_label` 字段、
  `TableArea._set_table_text()` / `_tween_table_label_reveal()`、`Layout.table_text_rect()`
  一起退休。空桌本来就不需要中央有任何字；有牌时**牌型名并入副标题首位**
  （`单质 · 人机 2 打出 · 1 张 · Li`），整行按牌型上色。
  连带效果：中央内容从 313..426 上移到 287..400；§3.8 又把方向环放大成**桌沿**
  （316..818 × 186..402，环顶直接钉在席位卡带底 186 上）—— 中间不再有任何字抢视线。
  回归锁：`verify_seats` / `verify_table_area` 都断言 `find_child("TableLabel") == null`。
- **原来的「桌面」四字小标题更早就没了（M3 §3.2）**：`TableTitleLabel` 与
  `Layout.table_title_rect()` 都不在，`verify_seats` 断言整棵树里没有这个节点。
- **副标题是唯一的文字出口（§3.7）**：牌型名 / 谁打出 / 几张 / 元素串 / 化学式（化合物名）/
  免疫 /（投票认定）/ ⚠接炸中 全部落在这一行，用 ` · ` 分隔；`_set_table_sub_text(txt, pat)`
  换字时淡入、并按牌型上色（空桌 / 单质回到灰 `TABLE_SUB_COLOR`）。
  `verify_vote_ui` 的「（投票认定）」断言、`verify_pattern_ambiguity` 的牌型断言都改读它。
- **中央内容为什么挤在 287..400**：底板的上半段被席位卡带（62..186）和教程文本带
  （186..284）占着，横向左让日志抽屉（右沿 312，+8 → 320）、右让操作面板列（左沿 890，
  −20 → 870）。于是小卡行 320..814（287..377）、副标题 377..400、牌库堆 826..870
  （chip 在它正下方、右沿同 870）；小卡行在槽内居中 → 行中心 567，与底板中心 576 差 9px
  （牌库堆在右端吃掉了对称，宁可偏 9px 也不压抽屉）。
  **副标题为什么给 23 而不是 14**：`Label` 的**初始**最小高度是 23（字体还没解析时的默认字号），
  `Control.set_size` 在那一刻就被它钳住，而 `Control` **只长不缩** —— 行高必须按 23 给。
- **四条边各被一件事钉死**（改任何一条之前先看邻居）：上 68 = 状态栏底 60 + 8；
  下 466 = 「我的手牌:」顶 / 日志抽屉下沿 / 提示条下沿（四条线合一，底板绝不越过它）；
  左 16 = 手牌带左沿；右 1136 = 警告 toast / 模式窄条右沿（画布 1152 内缩 16）。
  高度 398 = 内缩 14 + 内容（标题行 23 + 1 + 小卡 90）+ 底部留白 —— 底板不是「刚好包住
  内容」的框，而是先把整条牌桌带铺满，内容再挑一条空行落进去。
- **语义翻转：从「让开四邻」到「托住四邻」**。M1 的框在中心，四条断言写的是「框不与
  日志抽屉 / 提示条 / 操作列 / 教程文本相交」；§1 之后这些节点都坐在板上，于是
  `Layout.band_violations()` 改成断言「底板**包住**日志抽屉最高形态 / 提示条 / 教程文本带 /
  内层虚线框 / 每张席位卡（n ∈ 1..7 逐个量卡，不量席位带 —— 席位带从 62 起跑，
  上让状态栏，比底板高 6px，量带会假报警）」，另外锁「左 16 = `HAND_LEFT`、
  右 1136 = `MODE_STRIP_RIGHT`、顶 > 状态栏、底 ≤ 手牌小标题」。谁能盖住谁改由树序负责。
- **内层虚线 + 周期表网格**（`scripts/ui/TableInner.gd`，与 `DirectionRing` 同一套写法：
  一个 Control + `draw` 信号，纯装饰、`mouse_filter = IGNORE`）：内框 = 底板内缩 14，
  顶 82 正好与席位卡大卡顶齐平、右端 1122 让开操作列、底 452 让开提示条；虚线 1px
  `#C3D1E2` 按「画 9 停 8」切；网格 = 内框 **8 等分**的 7 条竖线 1px `#E7EEF8`（步距 136.5）。
  为什么是「等分」而不是固定 150 步距：内框宽 1092 不是 150 的整数倍，定步距会在右端
  留一条 42px 窄条，看上去像漏画了一条线。
- **树序也是几何**：`TableFrame` 必须是 `GamePage` 的第 1 个子节点（`GameBackground` 之后）。
  它是「桌面」，要压在所有静态文字与 ContentLayer 小卡**之下**；挂进 ContentLayer 末尾
  会盖住教程文本，挂到 GamePage 末尾会盖住状态栏 —— 纯 rect 断言查不出「被兄弟盖住」，
  所以 `verify_table_area._test_draw_order()` 直接比较 `get_index()`。
  另：`mouse_filter = IGNORE`，底色块绝不能吃手牌 / 按钮的点击。
- 牌库堆是**可视节点**：`_update_table_decor()` 每帧只改一个数字（`db.get_remaining_count()`），
  抽空时把卡背压暗到 0.45 透明度；`_refresh_ui()` 里紧跟 `_update_table_label()` 调用。
  它和状态栏的「牌库 N」是同一份数据，只是把「还剩多少」画成了实体牌堆。
- **弃牌 chip（§3.2）**：`GameManager` 只往日志里写「弃置 X」，牌面不保留，所以中央区只画
  `table_cards`（面朝上的上一手），弃牌**只给一个数字**（`DiscardChip`，0 张时压暗 0.6）。
  数字来自引擎的 `discard_count` 展示字段而不是 UI 自数 —— AI 达上限自动弃牌走
  `player_pass()` 内部的 `_ai_pick_discard()`，**不经过任何 UI 回调**，纯前端计数会漏。
  红线上必须守住两条：它**不进 `_canonical_string()`**（`verify_table_area` 断言改它不影响
  `state_hash`），仅**进 `to_snapshot()`**（重连 / 中途加入要能显示，与 `turn_count` 同理）。
- 出牌槽纯函数：`table_slot_step(n)` / `table_slot_rects(n)` —— 牌少时 80px 间距、
  牌多时压缩到刚好排满 `table_slot_area()`（494 宽，8 张时间距 60），始终整行居中。
  这同时修掉一条隐藏 bug：旧槽位 `(20,186) 580×90` 与日志抽屉 `(44,186) 268×280` 重叠，
  抽屉一展开就吃掉最左那张小卡。
- 教程第 2 步的高亮框改用 `Layout.table_content_rect()` (320,287) 550×113：底板铺满后
  再圈「整块牌桌」等于圈全屏，会把席位卡和日志抽屉一起框进去；高度跟着小卡行 + 副标题
  两块走（§3.7 起底沿到 400，上面那 26px 大字行已删除）。
- 明确不做：**弃牌堆牌面**（引擎侧没有「弃牌堆」数组，只有 §3.2 的 `discard_count` 展示计数，
  不保留牌面、不参与判定）；座位/牌权分布改由 §2 的席位卡承担，不再靠 `InfoLabel` 的玩家链文字。
- 回归：`tests/verify_table_area.gd`（119 条）+ `tests/verify_layout.gd`（96 条，含
  「底板包住四邻 / 内框在内 / 网格 7 条等分 / 逐张席位卡在内」）。

### 席位卡（M3 §2：一个对手一张卡）

牌桌区上半段（62..186）原来是一行 14px 的玩家链文字（`InfoLabel`），四个人机时挤成
四段逗号分隔的长句，读不出「谁还有几张牌、轮到谁」。§2 把它换成**一人一张卡**：

| 元素 | 位置（标定基准 220×104，运行时按 `seat_scale` 缩放） | 数据来源 |
|---|---|---|
| 头像圆 + 「AI」 | 圆心 (34,52)，r=20 | 固定（本地玩家不出卡） |
| 名字 | (62,12) 13px | `player_name` |
| 手牌数「手牌 N」 | (62,34) 11px | `get_hand_count()` |
| 一小摞牌背（4 张，步进 13） | 从 (62,56) 起，单张 26×33 | 纯装饰，暗示「还有牌」 |
| 状态徽章（右上竖排单字） | 框 12×12（小卡 10，实际框高由 10 号字最小高 13 决定）、右沿留 8，从上往下每档 16（小卡压到 15 的下限） | 「冷」`clan_bomb_cooling` / 「过」`has_passed` / 「炸」接炸主人（**无底色**，字色见 `Seats.BADGE_COLORS`；§3.6 前是 20×20 实心圆 + ❄⏸⚠，emoji 的 `font_color` 覆盖不了且比卡内任何元素都重） |
| 行动圆点（右下 r=5） | (202,78) | `current_player_index == seat` |

- **几何单源**：卡位只来自 `Layout.seat_rects(n, around)`（n = 人机数），卡内只来自
  `Layout.seat_metrics(rect)`；**卡不旋转**（§3.6-a 的 ±2° 内倾已退休 —— 带里只有 4px
  余量，一转就出底板，而且斜 2° 本来也读不出来）。
- **两套排法（§3.8）**，同一个入口：
  - `around = true`（1~7 个人机、且教程文本不在场）→ **三面围坐**：左右两列各两席
	（下排 / 上排）+ 顶排 1~3 席，所有卡都踩在桌沿上、关于 x = 567 严格镜像：

	| 位置 | 哪些 n 用到 | rect | 尺寸 |
	|---|---|---|---|
	| 左下 / 右下 | 除 n = 1 都有 | 80..260 / 874..1054 × 244..330 | 180×86 |
	| 左上 / 右上 | 5 / 6 / 7 | 80..260 / 874..1054 × 96..182 | 180×86 |
	| 顶中（单张） | 1 / 3 / 5 | 477..657 × 96..182 | 180×86 |
	| 顶排两张 | 4 / 6 | 329..509 + 625..805 × 96..182（缝 `SEAT_TOP_PAIR_GAP = 116`） | 180×86 |
	| 顶排三张 | 7（满座） | 319..423 + 515..619 + 711..815 × 130..182（缝 `SEAT_TOP_TRIO_GAP = 92`） | 104×52 |

	出牌顺序 = 槽位序：左下 → 左上 → 顶（一张 / 两张 / 三张，从左到右）→ 右上 → 右下，
	以 (567,294) 为极点看就是**极角严格递减（顺时针）**。`band_violations()` 逐条锁：
	槽位单一真源（每张卡必须等于某个 `*_rect()` 的产物）/ 尺寸档 / 两两不叠 / 镜像 /
	极角单调 / 只在桌面底板内 / 顶带卡底一律 182。

	`SIDE_SEAT_GAP = 56` 是「侧席内沿距环极点」的硬值：右席必须让开牌库堆 826..870 与
	弃牌 chip，所以右内沿下限 874，左右对称即得左内沿 260。下排纵向 244..330 =
	模式窄条底 238 + 6 起、到 330（在 `ACTION_TOP_MIN` 300 与真实最高操作面板顶 348 之间；
	`band_violations` 用 `ACTION_TOP_REAL = 348` 断言）；上排纵向 96..182 =
	席位带底 186 − 4 − 86，与顶排卡底同一条线。
  - **为什么只到 7（`SEAT_AROUND_MAX`）**：8 人局 = 玩家 + 7 个人机，已经是满座。
	侧边每条只有 234 高（96..330），只塞得下 2 张 86 高的卡（3 张要 86×3 + 2×12 = 282）；
	顶排三张 180 并排要 540 + 两个缝，而带里真正能用的只有 260..874（614）—— 缝只剩 37
	还贴死两侧上排席。所以满座把**顶排压成小卡**：104×3 + 2×92 = 496，卡底仍钉在 182 上。
	再多人机（不会出现）由 `seat_rects()` 的 `n ≤ SEAT_AROUND_MAX` 判断退回弧位，
	张数永远等于人机数，一个座位都不丢。
  - 已知取舍（都是**瞬态或既有**，不改几何）：右上席 874..1054 × 96..182 与警告 toast
	（824..1136 × 62..178）在 toast 弹出的那几秒重叠；左下席与展开的日志抽屉重叠
	（§3.8 之前就有，抽屉在 `ContentLayer` 里、画在卡之上）。
  - `around = false`（教程期回退，以及 8 人机以上）→ §3.7 的**弧上等分**：
	卡心沿一道上凸弧等分，弧幅由卡高决定（卡越小、上下余量越大、弧越明显）：
	- 1~3 张：180×86，两端顶 96、中间顶 72（弧幅 `SEAT_ARC_BIG = 24`）；
	  x = 44 + u·(772 − 180)，u = i/(n−1) → 3 张时 44 / 340 / 636（卡心 134 / 430 / 726）；
	- 4 张：160×76，两端 106、中间 76（`SEAT_ARC_MID = 34`）；
	- 5~7 张：104×52，两端 130、中间 84（`SEAT_ARC_SMALL = 46`）；
	  x 步距 111.3、缝只有 7.3px —— 7 张 × 104 = 728 已是 772px 里的硬上限；
	- 三档的**两端**卡底都是 182（= 带底 186 − 4），中间的沿弧抬起：一排人「外侧低、中间高」；
	- 1 张时居中（x = 340）、不抬（没有「一排」可以排弧）；n = 2 时弧幅自然为 0。
- **为什么教程期要回退**：`TutorialLabel` 占着右栏上部 620..1125 × 186..284，正好盖在右席上，
  而右席无处可挪（右是画布边、下是牌库堆）。判据与 `DirectionRing.refresh()` 的
  `tutorial_busy` 完全一致（`visible` 且有字），同一块区域只留一个信息源。
  **排法进签名**（`"|around"` / `"|arc"`）—— 否则教程开始 / 结束时内容没变，
  `refresh()` 提前 return，卡会一直留在旧排法上。
- **字号不跟卡高等比缩**：`seat_scale(r) = r.h / 104`（0.83 / 0.73 / 0.50）管几何，
  字号另走一条缓曲线 `seat_font_scale(s) = lerp(0.80, 1.0, s)` —— 卡再小也只掉两成
  （名字 13/12/12、手牌数 11/10/10、徽章 10/9/9），下限仍是名字 ≥9、手牌 ≥8、徽章 ≥8。
  等比缩 0.5 会把 13 号缩成 6 号，一个字都读不出来。
- **小卡上的减法（§3.7）**：s = 0.50 的卡（§3.7 的 5~7 人弧位，以及 §3.8 满座顶排那三张）
  **不画牌背堆**（13×16 的四张小牌背只是噪点，「手牌 8」已经把张数说清楚了，
  由 `SEAT_PILE_VISIBLE_MIN_SCALE = 0.6` 控制）；同一局里 180×86 的侧席照画 ——
  `seat_metrics()` 按**每张卡自己的高**换档，混档不需要第二套代码；
  行动圆点给 3px 下限；「名字 / 手牌数」两行的间距给 19px 下限（名字 13 号字墨高 18，
  直接乘 0.5 会叠在一起）；徽章行距给 15px 下限（10 号字 Label 墨高 13 + 2px 缝）。
- **三条「夹缝」下限（§3.7 实机截图后补的）**：`seat_metrics()` 里除等比缩放外还有三处
  硬下限 —— 行距 19（`SEAT_TEXT_MIN_ROW_H`）、手牌数行高 16（`SEAT_COUNT_INK_MIN`）、
  牌背堆顶让过手牌数行 3px（`SEAT_PILE_MIN_GAP`）。4 人档卡只有 76 高，
  按 56·s 摆的牌背堆会顶到「手牌 8」的文字上（截图里看是「字压牌」），
  所以堆顶取 `max(56·s, 手牌数行底 + 3)`。
- **只读 + 签名缓存**：`refresh()` 先拼每个座位的签名
  `"seat|name|hand|badges|active"`（尾部再挂 `|around` / `|arc`），与上次相同就一个节点都不碰。
  AI 每手都走 `_refresh_ui()`，重建节点会让行动圆点闪烁、也让 tween 白跑。
- **树序**：`SeatLayer` 是 `GamePage` 的直接子节点，位置在 `TableFrame` / `DirectionRing`
  之后、`ContentLayer` 之前 —— 抽屉展开（`ContentLayer` 里的日志面板）要能盖住卡；
  §3.8 把环放大成桌沿（316..818 × 186..402）、席位卡围坐在环外之后两者已不相交，
  这条树序仍然保留（换布局时「谁盖谁」不许反过来）。层自身 `mouse_filter = IGNORE`，
  卡也不吃点击（纯展示）。
- **谁不出卡**：本地视角座位不出（手牌带已经代表「我」）。单机取第一个非 AI 座位；
  联机取 `NetSession.my_seat`，观战（−1）时所有座位都出卡。
- **`InfoLabel` 保留但隐藏**：文本仍由 `TableArea` 写（`verify_game_mode` 读它做数据断言），
  只是不再显示。它原先承载的【特殊模式】/【补充规则】两行已安置到右栏窄条（见下节）。
- **教程第 1 步的高亮框**用 `Layout.seat_band()`（16..824 × 62..186）—— 和卡带同源，
  弧怎么排都不会圈歪。
- **卡内节点顺序（§3.7 实机截图后补的）**：`Seats._build_card()` 里所有 `Control` 的
  `size` 都在 `add_child()` **之后**才设。反过来（先 size 后挂树）会被「默认字号」的最小
  尺寸（约 16×23）撑住不放 —— `Control` 只长不缩，之后即使加了 `font_size` 覆盖也不会缩回，
  症状是小卡徽章探出卡右沿 2px、「手牌 8」压到牌背堆上。判据：凡「设 size + 立即 add_child」
  的节点，都要问一句「它的最小尺寸会不会在挂树那一刻被临时放大」。
- 回归：`tests/verify_seats.gd`（193 条：三档几何 + **弧上等分（§3.7）** / **围坐槽位（§3.8：
  1~7 档逐档量卡位、满座顶排混档）** / 卡内几何 / 树序 / 实况卡数与内容（含 5 / 6 / 7 / 8 人局
  逐局开桌量卡位、8 人局 7 张卡、卡内 Label 盒子不出卡沿、牌背堆让过手牌数行）/
  行动者跟随 / 签名复用 / 三种徽章（无底单字）/ 两块退休文案
  （含「TableLabel 已删除」与「牌型名进了副标题首位」））。
- 进度台账：`M3_PROGRESS_PLAN.md` 已**结项**（2026-12-06）—— §1 十六项全绿，§3.5 的「手牌宽排
  step 60 → 81.5」按量化结论定为**不做**（收益只在 8~9 张、10 张起几何上界已 < 77、12 张起又掉回
  紧凑档），§3.10 记了收口时附带修的两件事（族炸接炸链方向 / 测试跑器的空壳盲区）；
  与旧稿 `M3_待改清单_Cline.md` 冲突的 **9 条**修订记录（R1~R9）也在本文 §2。

### 模式 / 补充规则窄条（§11：`InfoLabel` 两行的落点）

§2 换成席位卡后 `InfoLabel` 整块隐藏，它的最后两行随之悬空：【特殊模式】只剩状态栏
那个模式名（D24 只给名字，不给「族炸无冷却 / 溢出化合物不免疫族炸」这种差异），
【补充规则】四条开关更是**开了也看不见**。§11 在右栏补一条常驻窄条：

| 项 | 值 |
|---|---|
| 几何 | `Layout.mode_strip_rect()` = (824, 186) 312×52 —— 上让警告 toast（底 178）8px；左沿与席位卡带右沿 / toast 左沿同一条竖线；右沿 1136（画布内缩 16）；底 238 离牌桌框顶 290 / 操作面板列顶下限 300 都还很远 |
| 内容 | `【特殊模式】<名字：差异 · 差异>` + `【补充规则】有机物·顺序·互化·元素限制+N`，两段各占一行（`\n` 分隔）；都取短名，312px 只放得下 24 个 12 号汉字 |
| 显隐 | 标准局 + 四条规则全关 → `visible = false`（零噪音，与 D24 口径一致）；教程局一律隐藏 |
| 样式 | `UITheme` kind `mode_strip`（半透明白底 + 细边、无阴影）；12 号灰字 #525C6B + `max_lines_visible = 3` + `clip_text`（模式摘要 30 字自己折两行，规则行排在后面） |

- **为什么必须与教程局互斥**：窄条 824..1136 × 186..238 与教程文本带 620..1125 × 186..284
  横向重叠。隐藏条件与 `TutorialLabel` 的可见条件同源（`tutorial_level > 0 or
  tutorial_level0_phase >= 3`），所以两者永不共屏。`Layout.band_violations()` 管的是
  几何（上让 toast / 下让牌桌框 / 左对齐席位卡带 / 不出画布），互斥本身由
  `verify_mode_strip.gd` F 段锁：模式 + 四条规则全开时设 `tutorial_level = 1`，仍须隐藏。
- **不复活 `InfoLabel`**：它仍 `visible = false`、仍写完整长文案（`verify_game_mode` 在读），
  窄条是另建的一对节点（`ModeStripPanel` / `ModeStripLabel`，挂 `ContentLayer`、`IGNORE` 不吃点击）。
  4 行预算（`INFO_LABEL_MAX_LINES`）也没动：特殊模式行照旧会挤掉补充规则行，测试锁的就是这个行为。
- **刷新时机**：`TableArea._update_status_bar()` **第一行**就调 `_update_mode_strip()` ——
  跟着状态栏走，连早退分支（`status_bar_label` 尚未建 / `game_manager` 为空）也先把窄条清掉。
- 回归：`tests/verify_mode_strip.gd`（46 条：几何 / 「与教程带相交」这一前提 / 节点与层级 /
  标准局隐藏 / 特殊模式 / 四条规则逐条叠加 / 两者并存两段 / 教程互斥 / `InfoLabel` 契约 / 幂等）。

### 教程引导文本布局

`TutorialLabel` 显示 `TutorialController.get_tutorial_display()`，即
`引导文本 + "\n" + 成功提示`，最长折成 **4 行**（14px 字号 + `line_spacing=6` → 98px 高）。
它必须同时避开三块动态内容：

| 节点 | rect（视口 1152×648） | 说明 |
|---|---|---|
| `TutorialLabel` | (620, 186) 505×98 | 画在桌面底板上，横向 620..1125（板面 16..1136） |
| 桌面底板 `TableFrame` | (16, 68) 1120×398 | §1：`Layout.table_frame()` —— 席位卡 / 抽屉 / 提示条 / 按钮都浮在它上面 |
| 底板内出牌槽 | (320, 314) 494×90 | `Layout.table_slot_area()` —— `_update_table_label()` 的 72×90 小卡落在这里 |
| 日志抽屉 `LogPanel` | (44, 374) 268×92（展开最高到 186） | T0 起在左下角，向上生长 |

- **历史 bug**：原位置 `(225,185) 900×40` 与桌面小卡槽 `(20,186) 580×90` 完全叠在一起
  —— 桌面一开始出牌，小卡就压掉引导文本第一行（表现为文字被"打洞"）；40px 高度也只
  容得下 2 行，「引导 2 行 + ✓ 成功提示 1 行」必然溢出。日志区当时在 `(824,100)`，
  也与教程文本右半边重叠。
- **约束（§1 起换了问法）**：底板铺满整条牌桌带之后，教程文本不再是「底板旁边的邻人」，
  而是**坐在板上**的一块墨 —— 要防的只剩「压内容行」。`Layout.band_violations()` 断言
  底板包住教程文本带（186..284），`verify_table_area` 断言底板与教程文本的树序
  （底板在下），高度仍必须 ≥ 96px（4 行 14px + 行距）。
- **T0/M1 之后**：小卡槽从写死的 `(20,186) 580×90` 搬进了底板内容行（`(320,314) 494×90`），
  「小卡压教程文本」这条老 bug 从几何上消失（教程文本 186..284、内容行从 290 起）；
  小卡也不再落进日志抽屉的展开区（抽屉右沿 312 < 框左 324）—— 旧槽位
  `(20,186) 580×90` 与抽屉 `(44,186) 268×280` 是**真的重叠**，抽屉一展开就吃掉最左那张牌。
- **§2/§1 之后**：教程文本带 186..284 的下方是底板内容行（287 起），上方是席位卡带
  （§3.7 起只有一行，最低的卡底 182，在带底 186 之上）—— 席位卡不再有第二行，
  「第二行会不会压教程文本」这条老顾虑从根上消失。第零关是 4 人局，3 张卡底也是 182。
- 回归测试：`verify_hand_layout.gd → _test_tutorial_layout()` 断言教程文本与桌面小卡槽 /
  日志区 / HandLabel / HandContainer / CardInfoLabel 均不相交，宽高足够 4 行；
  `_test_info_label_budget()` 断言 `InfoLabel` 已隐藏、`TableLabel` 已删除、
  `TableSubLabel` 落在 `table_sub_rect()`；
  `verify_seats.gd → _test_retired_labels()` 断言席位卡不压教程文本带与抽屉最高形态。

### 动态 Label 的 autowrap 顺序（踩过两次）

`Label.size` 会被 `get_combined_minimum_size()` 抬到「不换行时整行宽」。所以
**必须先把 `autowrap_mode` 打开，再设 `text` / `size`**：

```gdscript
lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART   # 先
lbl.text = desc
lbl.size = Vector2(w, h)                             # 后
```

反过来写（`size` 在前）时，`size` 会被 clamp 到那一步的最小宽度（中文长句 ≈ 640px），
之后即使再打开 autowrap 也不会缩回去 —— 文字直接画到黄色提示框外面（触屏实机截图 bug）。
第零关的 `tip_desc` / `tip_title` / 流程介绍 `content` / `_level0_make_tip_box` 的 `lbl`
四处已按此顺序修好，并由 `tests/verify_tutorial_layout.gd` 断言宽度恰好等于设定值（472 / 840 / 660）。

### `Control.size` 与 `add_child()` 的先后（§3.7 实机截图踩出来的）

`Control` 只长不缩。`size` 若在**挂树之前**设，会被「那一刻」的最小尺寸截住；`Label` 的
`font_size` 主题覆盖要挂进树、参与一次主题查询后才算进最小尺寸 —— 所以
「`font_size = 9` → `size = (10, 10)` → `add_child()`」的迷你徽章，最终实测是 **16×23**
（= 默认字号下的最小尺寸），再也不缩。症状：小卡（104×52）的「冷 / 过 / 炸」探出卡右沿 2px，
「手牌 8」压到牌背堆上（大卡看不出来，只有 4、5~7 人档才露）。

- 写法：**先 `add_child()`，再 `position` / `size`**。`Seats._build_card()` 从头像到徽章
  全部按这个顺序（`verify_seats` 实测每个 Label 的盒子必须落在卡内、牌背堆让过手牌数行）。
- 与上一节不冲突：autowrap 那一条管的是「文字怎么折」，顺序永远是
  `autowrap → text → add_child → size`。
- 通用判据：凡「`size` 紧跟 `add_child()`」的节点，都要问一句「它的最小尺寸会不会在
  挂树那一刻被临时放大」；同理，容器里 `custom_minimum_size` 也别指望能把已撑开的盒子缩回去。

### 第零关「规则提醒」槽位（方案 B：与日志同格互斥）

右栏一格 = 一块可折叠面板：上方 26px 标题条（点一下折叠、再点展开）+ 下方正文。
高度不再写死 300px（6 行日志撑不满会让右栏空一大片），而是
`H = 10 + 26 + 10 + (+ 6 + 正文高)`，正文高 = `clamp(行数×行高 / 实测换行高, 40, 280)`。

| 节点 | rect（展开） | 说明 |
|---|---|---|
| `LogPanel` | (824, 290) 322×H | 日志底板（`log_panel` 样式，白 62% + 圆角 10 + 中性描边），不吃鼠标 |
| `LogTitleBar` | (824, 300) 322×26 | **GamePage 子节点**，紧跟底板之后（同级按树顺序画在上面） |
| `LogLabel` | (836, 332) 300×正文高 | 常态日志正文（左缩进 12、右侧留 10） |
| `Level0RuleTipsBg` | (824, 300) 322×H | 第零关练习阶段：浅黄面板（`toast_info` 样式） |
| `Level0RuleTipsTitle` | (0, 10) 322×26 | 底板的**子节点**（随底板显隐） |
| `Level0RuleTips` | (836, 332) 300×正文高 | 同上，行文区 |

折叠态：`H = 46`（10 + 26 + 10），正文 `visible = false`，标题条留着可再点开；
两块面板折叠后左边缘 824 ≥ 「退出」按钮右边缘 820，不会盖住按钮。

- **互斥可见**：`_level0_set_rule_tips_visible(on)` 一处控制 —— 练习阶段日志
  （文字 + 底板 + 标题条）一起让位，其余局面提醒隐藏 + 日志复位 ⇒ 结构上不可能再出现
  「日志数字」与「规则提醒」叠字
- 日志显隐的唯一出口是 `_set_log_visible(on)`：同时切 `LogLabel` / `LogPanel` / `LogTitleBar`，
  任何新代码都不许直接写 `log_label.visible = ...`（否则会留下「底板还在、字没了」的鬼影）
- 几何的唯一出口是 `_layout_log_panel()` / `_layout_rule_tips()`：折叠开关、日志条数变化、
  `_refresh_ui()` 都调它，别在别处手写 rect（三块节点必须同步位移，算两次就会错位）
- `LogPanel` 由 `_ensure_log_panel()` 惰性创建并**插到 `LogLabel` 之前**（幂等：已有就 return）；
  `LogLabel` 的设计位置记在 `meta("home")` 里，折叠只改 y / 高度，基准不会被自己挪走
- 折叠状态 `_log_collapsed` / `_rule_tip_collapsed` 挂在 GameUI 实例上：跨回合、跨刷新保留，
  但不写存档（重开应用回到展开态）
- 历史 bug：规则提醒硬编码 `(950,370) 220×220`，右边界 1170 > 画布 1152，且整块躺在
  `LogLabel` (824..1136 × 300..600) 里 —— 既被屏幕裁掉又和日志叠字
- 生命周期：`_level0_clear_rule_tips()` 在 `_init_game()` / `_on_start_tutorial()` /
  `_show_start_page()` 调用（提醒挂在 `ContentLayer`，不随 `GamePage` 隐藏或 `GameManager`
  重建而消失）

### 出牌步骤流

```
step0: 选牌 → "出牌(选牌型)" + "跳过/弃牌跳过"
step1: 族炸链中: "作为族炸打出" + "返回"
	   否则: "作为单质" + "合成化合物" + "作为族炸" + "返回"
step2: 化合价选择 → "确认打出"
step3: 上限弃牌 → "确认弃置" + "取消"
```

### 元素着色

优先级：精确符号 > 族匹配(VIIA) > 类型匹配(金属/非金属/准金属/稀有气体)

### AI 策略（已拆至 AIPlayer.gd）

决策细节见 §7.3（`plan()` 只读 → 单机 `auto_play()` 落子 / 联机主机广播）。一句话：

```
单机：1.5s 定时器（HandView._update_ai_schedule）→ AIPlayer.auto_play → plan() + _execute_local()
联机：GameUI._process → OnlineUI._update_net → NetSession.host_step_ai(1)（1.2s 节流）→ 广播意图
plan()：第0关放水 / 族炸链 / 常规（顺序→族炸→化合物→多分子→双原子→单质→pass）
```

### 屏幕级反馈与结算揭晓（一次性演出）

两件「只在某个时刻发生一次」的表现层动作，各自一个 `RefCounted` 模块，都不写任何局面数据：

| 模块 | 文件 | 触发点 | 只写什么 | 收尾 / 开关 |
|---|---|---|---|---|
| `ui_fx` | `ui/ScreenFx.gd` | 打出族炸（`GameFlow` 处理结果时） | `game_page.position`（衰减正弦，6px / 260ms） | `reset()` 钉回布局基准；`--no-shake` 整体关掉（`no_shake_requested()`） |
| `ui_reveal` | `ui/VictoryReveal.gd` | `_show_end_page()` 末尾（仅 `custom_text == ""` 且 `get_winner() != null`） | `end_page` 下新建 `VictoryReveal` 层的 `modulate` / `scale` / `visible` + 行 `position.y` | 播完 `visible = false` + `MOUSE_FILTER_IGNORE`；`reset()` 立刻 `queue_free`；`--no-reveal` 整体关掉（`no_reveal_requested()`） |

**为什么揭晓层是结束页的子节点，而不是「先演完再切页」的页面状态**：`_refresh_ui()` 在
`is_game_over()` 期间**每帧**都会调 `_show_end_page()` —— 想在它前面插一段「先播 1.9 秒再进结算页」，
等于给刷新循环加一个必须幂等的中断点（AI / 联机 / 退出三条路径都会踩）。改成「结算页照常建、
揭晓层压在上面」之后：`play()` 用 `_played_gm` 记住「这一局已经播过」（GameManager 每局 `new` 一个），
重复进结算页不重播、换局自然重放，结束页的淡入与入场动画一行都不用改。`play()` 在
`get_winner() == null`（中途退出 / 初始化失败）时直接返回 —— 那时没有名次可说。

**名次榜是纯函数**：`VictoryReveal.build_ranking(gm)` → `{seat, name, hand, winner, is_ai, rank}`，
排序 = 胜者优先 → 手牌少优先 → 座位号小优先，与画法无关。测试因此可以脱离动画直接断言名次
（`verify_victory_reveal` 的 C 段），也顺带定义了 `winner_index = -1` 时的稳定顺序（虽然那种局面不播）。

**一条补间算总时长**：`_animate()` 只建一条 `Tween`，全部 `.parallel()` + 显式 `.set_delay()`，
总时长由 `_hold_seconds()` 精确给出（`ROW_START_MS + (n-1)·ROW_STAGGER_MS + ROW_MS + HOLD_MS`，
4 人局 1.72s / 8 人局 2.0s），测试等一个数就能断言「播完了」。
`_destroy()` 必须先 `kill()` 补间再 `queue_free()` 节点 —— 反过来会往已释放对象写属性，
日志刷 `previously freed`。行淡入前把 `base_y` 记进 `meta`，中途重播才不会被「当前偏移」带走。

---

## 9. 场景结构 - Main.tscn

```
Main (Control) ← GameUI.gd
├── StartPage          ← 空容器；子节点全部由 _build_start_page() 生成（P6）
├── TutorialPage       ← 空容器；子节点全部由 _build_tutorial_page() 生成（P8）
├── GamePage           ← 游戏主界面
│   ├── GameBackground ← Color(0.78,0.88,0.98)
│   ├── TitleLabel / InfoLabel / DeckCountLabel
│   ├── HandLabel / HandContainer (Control，手动重叠布局)
│   ├── ActionPanel (HFlowContainer) / CardInfoLabel / TutorialLabel
│   ├── LogLabel        ← 正文；底板 LogPanel + 标题条 LogTitleBar 由 _ensure_log_panel() 建在它前面
│   ├── HintButton / HelpBtn / QuitButton
│   │        ↑ 在 Main.tscn 里是静态子节点（只为编辑器里看得到），_style_game_tool_buttons()
│   │          末尾会把它们 reparent 到 ContentLayer 末尾：状态栏底条 StatusBar 也在那层，
│   │          树序在后才画得出来、点得到（几何不变，ContentLayer 是满屏零偏移的 Control）
│   └── ContentLayer / OverlayLayer / ToastLayer   ← _ensure_layers() 运行时追加的层容器
└── EndPage            ← 空容器；子节点全部由 _build_end_page() 生成（P8）
```

> P6 后 `Main.tscn` 只剩 373 行：`StartPage` 是空容器，`HelpPage` 由 `_build_help_page()` 生成，
> 旧 `HelpPage_Rules / _Cards / _Supp`（589 行）已删除。开始页生成的节点名与旧场景逐一对应
> （`StartButton` / `PlayerCountSpin` / `AiCountSpin` / `OrganicCheckBox` / `SequenceCheckBox` /
> `TutorialBtn` / `ExitButton` / `SupplementaryHelpBtn`）。
>
> ⚠ **节点名一致 ≠ 路径一致**：人数框 / AI 框嵌在 `SettingsCard` 卡片内，只有 `StartButton` /
> `TutorialBtn` / `ExitButton` 直接挂在 `StartPage` 下；P10 起 4 条补充规则开关（含 `ElementLimitCheckBox`）
> 和 9 个 `ElementChip_*` 又移进了 `SuppRulesPage` 小页（`SettingsCard` 只剩「补充规则」入口
> `SupplementaryHelpBtn` + 摘要 `SuppRulesSummary`）。取这些控件必须走 `_start_child(name)`
> （内部 `find_child(name, true, false)` 递归查找）；用 `start_page.get_node_or_null(...)` 会拿到
> `null` 并**静默失效**（踩过的坑：AI 人数永远 3、AI 上限锁死 7、补充规则开关永远关、点入口没反应）。
>
> 人数约束：`1 ≤ AI ≤ 总人数 - 1`（至少 1 个对手、至少留 1 个座位给人类；AI=0 时其余座位
> 是没人操作的人类，开局即卡死）。`_on_player_count_changed()` 在总人数变化时同步压
> `ai_spin.max_value` 并在越界时用 `StartRuleHint` 告知；`_on_start_game()` 再对上下限各 clamp
> 一次，防御脚本 / 键盘输入绕过 UI 的路径。

---

## 10. 数据流

```
Start Page → 选择模式（自由/第一关/第二关）
  ↓
GameManager.init_game / init_tutorial
  ├── 182张牌洗牌 / 预设手牌
  └── phase=1

回合循环:
  _refresh_ui() → 状态/桌面/手牌/牌库计数/教程
  人类: 选牌→选牌型→卤族互化→化合价→play_cards
  AI: 单机 1.5s 定时→AIPlayer.auto_play（= plan + 落子）→play_cards；联机由主机 host_step_ai 代打后广播
  pass: 上限→弃牌模式 / 正常→抽1张→next_turn
  族炸: clan_bomb_chain_active→next_turn→_intercept_next（按当前方向挨个问，逆时针 P0→P3）
  溢出: compound_immune→免疫族炸
  手牌=0 → GAME_OVER
```

---

## 11. 关键算法

| 算法 | 位置 | 复杂度 |
|------|------|--------|
| detect_pattern | CardPatterns.gd | O(n) |
| _is_clan_bomb | CardPatterns.gd | O(n) |
| get_compound_formula | CompoundSolver.gd（配平 + 化学式；空式子 / `ratio_ok=false` 即打不出）| O(n) |
| `_assign_valences` | CompoundSolver.gd（唯一价态分配入口：默认配平 + 电负性有序校验）| O(n) |
| `_search_valences` | CompoundSolver.gd（默认配平失败时的**统一**价态搜索：2~3 种元素 DFS、按实际张数电荷平衡；>3 种元素不做搜索）| O(价域^元素种数) |
| `_search_mixed_valences` | CompoundSolver.gd（统一搜索无解时的**混合**价态搜索：同元素各副本可异价、必须同号；前 n-1 元素枚举多重集组合，末元素有界 DP 反解；组合数 > `MIXED_NODE_CAP`(5000) 直接放弃）| O(min(组合数, 5000) × 张数) |
| `validate_play` / `_evaluate_play` | GameManager.gd（出牌合法性的**唯一规则源**，只读；`play_cards` 通过后才落子）| O(n) |
| compare_cards | CardPatterns.gd | O(n) |
| generate_deck | CardDatabase.gd | O(28×copies) |
| shuffle | CardDatabase.gd | O(n) Fisher-Yates |
| plan (AI) | AIPlayer.gd | O(n²) 化合物配对（只读，不改局面） |
| _intercept_next | GameManager.gd | O(n) 按 `_get_next_index_in_direction()` 挨个问（顺 / 逆同源，见 §10 回合循环）|

---

## 12. 触屏档案（A1 / B / C / A6-1）

> 目标：桌面（1152×648 鼠标）与 Android 手机（touch）共用同一份场景与脚本，
> **不新增第二套 UI、不复制场景**。

### 12.1 铁律：`const` 是桌面基准，放大只走运行时取值函数

`GameUI.gd` 里所有几何 `const`（`TOOL_BTN_H=36` / `TOOL_BTN_TOP=12` / `DRAG_THRESHOLD=6` …）
都被 `tests/verify_*.gd` 逐值断言。手机适配因此分两层：

| 层 | 谁读 | 桌面 | 触屏 |
|----|------|------|------|
| `const TOOL_BTN_H` 等 | 测试 / 默认值 | 36 | 36（永不改） |
| `_tool_btn_h()` 等取值函数 | 运行期调用点 | 36 | 48 |

```gdscript
var _touch_ui: bool = false            # _ready(): 平台特性 + 命令行开关（见 12.1.1）

func _tool_btn_h() -> float:           # 桌面回常量，触屏回放大值
	return float(TOUCH_TOOL_BTN_H) if _touch_ui else float(TOOL_BTN_H)
```

桌面路径**逐像素不变**，23 套老测试零改动；触屏路径由 `tests/verify_touch_ui.gd`（53 断言）覆盖。
`headless` 下 `OS.has_feature("mobile")` 为 false，所以自动化测试永远走桌面层 ——
除非显式传 `--touch-ui`（见下）。

#### 12.1.1 A6-1：桌面也能开触控档（`--touch-ui`）

以前 `_touch_ui` 只由 `OS.has_feature("mobile")` 决定，结果**触控档只能在真机上看**：
桌面上没法预览 48px 按钮 / 10px 选中上浮 / 24px 拖拽阈值，自动化也只能像
`verify_touch_ui` 那样手动改 `scene._touch_ui`。

现在改成「命令行 > 平台」，判定函数是纯函数，测试可直接喂参数：

```gdscript
static func resolve_touch_profile(is_mobile: bool, args: Array) -> bool:
	# --touch-ui 强制开、--desktop-ui 强制关；同时出现时后写的赢
```

| 启动方式 | 效果 |
|---|---|
| `godot --path .` | 桌面档（不变） |
| `godot --path . --touch-ui` | **桌面跑触控档**：48px 工具行 / 选中上浮 10 / 拖拽 24 / 按钮最小高 48，用来肉眼验收触控布局 |
| `godot --path . --desktop-ui`（真机上） | 强制回桌面档，排查「是不是触控档导致的」 |
| 手机上不传参数 | 触控档（`OS.has_feature("mobile")`） |

`touch_profile_args()` 同时扫 `OS.get_cmdline_args()` 与 `OS.get_cmdline_user_args()`，
所以 `--touch-ui` 放在 `--` 前面或后面都生效；被强制时会打印一行
`[UI] 触屏档案 = true（命令行强制；平台 mobile=false）`，方便确认跑的是哪一档。
回归：`tests/verify_touch_flag.gd`（19 断言，**两种启动方式都要跑一遍**）。

#### 12.1.2 P14-D：开始页的「触屏界面」开关（运行时切换，可逆）

`--touch-ui` 只解决「启动时」，真机上玩家想调大按钮仍然没有办法，桌面上也得开终端。
现在开始页设置卡（`SettingsCard`，与「补充规则」同一行右侧）有一个 toggle：

| 项 | 实现 |
|---|---|
| 入口 | `_start_make_toggle("TouchUIToggle", "触屏界面 · 关", …)`，240×32 @ (344,129)；不进补充规则小页 —— 它不是游戏规则 |
| 切换 | `_on_touch_ui_toggled` → **`set_touch_ui(on)`**（唯一出口，与 `--touch-ui` / 平台判定共用 `_touch_ui`） |
| 广播 | `_apply_touch_profile_everywhere()`：5 个页面 `_apply_touch_sizing` / `_revert_touch_sizing`，游戏页重刷工具行几何（含「重排 ⇅」）+ `_refresh_ui()` |
| 回滚 | `_apply_touch_sizing()` 第一次动某颗按钮时把 `size / custom_minimum_size / position / 字号` 存进 `meta("touch_orig")`；`_revert_touch_sizing()` 逐颗还原 |
| 文案 | `_sync_touch_toggle()` 用 `set_pressed_no_signal()` 同步（否则 `--touch-ui` 启动时会补发一次 `toggled` → 弹「已开启」提示） |

**还原顺序的坑（实测两次才过）**：必须先写 `custom_minimum_size` → 再写字号 → 最后写 `size`。
反过来 `size` 会被「当前」最小尺寸反复夹住：先停在 48（旧 cms），再停在 42（旧字号撑出的最小高），
看起来就像开关没生效。回归：`tests/verify_touch_toggle.gd`（27 断言，含「开→关」逐项还原、幂等、
以及开关始终落在设置卡内且不压「补充规则」摘要 —— 触控档 48 高时只剩 1px 余量）。

> 未做持久化：项目里没有 `ConfigFile` / `user://` 存档，开关只在本次运行内有效。
> 手机上平台判定本来就默认触控档，所以实际只影响桌面调试。


### 12.2 A1 屏幕适配（`project.godot`）

| 项 | 值 | 原因 |
|----|----|------|
| `display/window/stretch/aspect` | `keep` | `expand` 只在画布比例变大时才扩展，手机横屏（20:9 ≈ 2.22）比设计画布（16:9 ≈ 1.78）**更宽** → 右边留一条空白，UI 全挤在左半边 |
| `rendering/environment/defaults/default_clear_color` | `#E6F0FA` | `keep` 留出的边框色，与页面底色（`PAGE_BG_COLOR`）同值 → 看不出「黑框」 |
| `renderer/rendering_method.mobile` | `gl_compatibility` | 老机型兼容，避免 Vulkan 崩溃 |

### 12.3 B 触控尺寸

| 项 | 桌面 | 触屏 | 备注 |
|----|------|------|------|
| 工具行（重排 ⇅ / 音效 / 提示 / 帮助 / 退出） | 36 高，gap 8，top 12，左界 700 | **48 / 12 / 6 / 684** | 右界固定 1136；字号只 +2（16 号）—— +4（18 号）时「重排 ⇅」最小宽 79 > 单元格 76，会把整簇顶宽 |
| 「重排 ⇅」/「音效」 | 簇内第 1 / 2 格，宽 76 / 64 | 同宽（只跟着整簇左移） | 簇左界只在 `_tool_row_left()` 里算一次，五格共用 |
| 出牌区按钮 `_mkb` | 45 高 / 字号 16 | **48 / 18** | 48 ≈ 32dp；下沿贴 644（旧值 58 会让面板下沿 657 从 648 画布下面出血 9px，见 §12.5） |
| 卡牌字号（序/族/符号/名/价/质量） | 12 / 11 / 28 / 14 / 13 / 9 | **+2 / +2 / +4 / +3 / +2 / +3** | 统一走 `_touch_fs(base, bonus)` |
| 开始页 / 帮助页 / 结算页 / 教学页按钮 | 各调用点手写 | 高度补到 ≥48，字号 +2 | `_apply_touch_sizing()` 构建后统一兜底 |

两个容易踩的坑：

1. **`_apply_touch_sizing()` 必须幂等**：开始页与「补充规则」小页是父子关系，递归会扫两次，
   用 `set_meta("touch_sized")` 挡住第二次，否则字号变成 +4。
2. **`_style_game_tool_buttons()` 必须先刷样式再定 `size`**：字号会抬高 Button 的最小尺寸，
   先设 `size` 会被 clamp 到「旧字号」的 min —— 触屏 48 切回桌面时高度会僵在 ~40 而不是 32。
3. **还原同理（P14-D）**：`_revert_touch_sizing()` 的顺序必须是 `custom_minimum_size → 字号 → size`，
   否则「关」之后按钮停在 48 / 42，看起来像开关没生效（见 §12.1.2）。

### 12.4 C 触控交互（`_touch_ui` 生效时）

| 痛点 | 桌面行为 | 触屏行为 |
|------|---------|---------|
| 悬停粘住 | 轮询鼠标位置 → 抬起牌 + 信息栏显示详情 | **只在按住时**抬起，松手立即落下并还原信息栏（Android 没有 `mouse_exited`，抬起状态会永远粘在最后点过的那张牌上） |
| 点选时手抖被判成拖拽 | 位移 ≥ `DRAG_THRESHOLD`(6px) 即重排 | **两档**：`TOUCH_DRAG_ARM_MOVE`(10px) 起拖跟手、`TOUCH_DRAG_THRESHOLD`(24px) 松手才确认重排；<24px 回退成点选（起拖门槛 < 回退门槛，所以点击永远不会被吞） |
| 手指压在牌缝 / 边缘外 | 严格矩形，未命中即忽略 | 严格命中优先；全落空时才用外扩 `TOUCH_HIT_PAD`(8px) 兜底，不会抢走正常判定 |
| 看不出选中了哪张 | 悬停抬起 20px + 黄色描边 | 选中的牌**常驻上浮 10px**（悬停后落下也保留），且 `z_index=Z_HAND_SELECTED` |
| 误点「退出游戏」 | 立刻进结算页 | 二次确认：按钮变「确认退出?」，3 秒内再点才执行，超时自动回滚文字 |
| 没有触摸反馈 | — | 选牌时 `Input.vibrate_handheld(30)`（需 `permissions/vibrate=true`，已开） |

实现要点：

- `_layout_hand_cards()` 里 `base_pos` 存的是**未上浮**的静止位置，`position` 才减去选中上浮。
  所有命中判定（`_card_hover_rect` / `_card_core_rect` / `_hit_card_at`）都基于 `base_pos`，
  所以上浮只影响画面，不影响判定；`_apply_hover(btn,false)` 落回时也要减 `_selected_lift()`，
  否则刚选中的牌被悬停一次、松手就归位，选中提示消失。
- 触屏档不接 `mouse_entered/exited` 缩放（会永远停在 1.05），改「按下 0.96 / 松手回 1.0」。

### 12.5 D 出牌面板折行（A6-2，`ActionPanel` → `HFlowContainer`）

**测出来的老毛病**：`ActionPanel` 是个 460 宽的单行 `HBoxContainer`，而 `HBoxContainer` 不受父级宽度
约束 —— 选项一多就向右无限扩张：

| 局面 | 按钮数 | 老面板宽 | 结果 |
|---|---|---|---|
| 出牌 / 跳过 | 2 | 328 | 正常 |
| Na + Cl | 7 | 1148 | 压线（右界 1156 > 1152） |
| Fe + Cl + O | 9 | 1472 | 「Cl (+7)」「返回」在屏幕外，点不到 |
| Cl + I | 10 | 1640 | 末尾 3 个（含「返回」）全在屏幕外 → **玩家被卡在化合价步骤里出不去** |
| 触屏档 | 任意 | 45→58 高 | 面板顶 599 + 58 = 657 > 648，**底部出血 9px** |

**改法**：`ActionPanel` 换成 `HFlowContainer`，几何只有一处定义（§九 `ACTION_PANEL_*`）：

| 常量 | 值 | 说明 |
|---|---|---|
| `ACTION_PANEL_LEFT / RIGHT` | 8 / 1144 | 宽 1136，占满底部整条空白 |
| `ACTION_PANEL_BOTTOM` | 644 | 下沿（648 画布留 4px）；面板**贴底、向上生长** |
| `ACTION_PANEL_BTN_H` | 45 | 触屏走 `_touch_btn_h()` → 48 |
| `ACTION_PANEL_BTN_W` | 160 | 一行 6 个（1136 / 164） |
| `ACTION_PANEL_MAX_ROWS` | 3 | 超过就把按钮收窄到 132（一行 8 个），避免折到信息栏上 |
| `ACTION_PANEL_REFIT_TRIES` | 2 | 最小尺寸缓存没刷新时的重算上限 |

三个实现要点：

1. **行数自己算，不等容器**：`Container.queue_sort()` 是 deferred 的，同一帧读 `size` 还是旧值，
   测试无法同步断言。`_action_panel_rows()` 按 `FlowContainer::_resort` 同一套规则
   （累加最小宽 + `h_separation`，超宽换行）先算出 `rows`，再令
   `height = rows×行高 + (rows-1)×行距`，`position.y = 644 - height`。
   1 行时顶边正好回到 **599**，与 A6-2 之前的布局逐像素一致。
2. **必须跳过 `queue_free()` 的旧子节点**：`_update_action_panel()` 先 `queue_free` 旧按钮再加新的，
   同一帧里新旧都在树上，不跳过行数会算成两倍。
3. **最小高度是缓存值**：`FlowContainer` 的最小高度取决于当前宽度，刚换掉一整批按钮时会夹在
   **旧内容**的高度上（例如从 21 个按钮切回 2 个，`size.y` 会被夹成 143）。
   因此 `size` 被夹时**贴底改用实际尺寸**（永不越界），并 `call_deferred` 重算一次，
   次数有上限不会死循环。

**副作用（已确认无害）**：面板变成 1136×45 的透明容器后，其矩形内的空白点击落到面板自身
（`mouse_filter` 默认 STOP），不再穿透到 GamePage —— 这才是贴底面板应有的行为。

**已知取舍**：4 种元素 × 多价的极端局面（21 个候选）会占 3 行、上沿约 501，
**遮住 `CardInfoLabel` 下沿约 25px**；该局面下玩家主要看面板上的价态按钮，
若后续要更干净可改「分页」。

回归：`tests/verify_action_panel_fit.gd`（76 条，见 §12.6）。

### 12.6 测试与回归

```bash
godot --headless --path . --script tests/verify_touch_ui.gd      # 桌面基准 vs 触控值（手动开关档案）
godot --headless --path . --script tests/verify_touch_flag.gd    # 默认档（平台判定）
godot --headless --path . --script tests/verify_touch_flag.gd --touch-ui   # 强制触控档（A6-1）
godot --headless --path . --script tests/verify_action_panel_fit.gd        # 出牌面板折行（A6-2）
```

65 项断言分 9 组：桌面基准 10、工具行几何 15、字号 8、命中缓冲 4、选中上浮 6、
页面按钮 3、退出二次确认 5、**出牌面板折行 3**（下沿贴 644 / 1 行 48 / 顶 596 不压工具行）、
**关档归零 2**。最后一组会把 `_touch_ui` 切回 `false`
并重跑 `_style_game_tool_buttons()`，确认触屏放大值没有漏进桌面路径。
（v14.7 起又并入「拖拽两档」一组：起拖 / 确认阈值分离、12px 松手回退成点选、
40px 松手真的重排、桌面基准断言追加 `_drag_arm_threshold() == 6`。）

出牌面板折行另有独立套件 `tests/verify_action_panel_fit.gd`（76 条）：桌面 / 触屏两档 ×
2 / 6 / 7 / 10 / 21 个按钮，逐颗断言「落在 1152×648 内 + 两两不重叠 + 行数与面板高自洽」，
外加真实入口（开赛 2 钮仍顶 599、Cl + I 的 10 钮 → 2 行且「返回」够得着）。

### 12.7 触屏实测反馈修复（v14.5）

| 反馈 | 根因 | 修法 |
|---|---|---|
| 第零关提示一上来就推荐**族炸** | `HintAdvisor._score()` 里 `P_CLAN=400` 高于化合物/单质，族炸恒被选中 | `_candidates()` 只在**第零关教学**（`tutorial_level == 0 and tutorial_level0_phase >= 1`）不生成族炸候选；`_check()` / `is_playable()` 不动 → 玩家手动照样能打 |
| 教程里**手牌拖不动** | `_can_reorder_hand()` 只要 `tutorial_level > 0 or phase > 0` 就 false，把整个教程锁死 | 收紧为 `tutorial_level == 0 and 1 <= phase < 3`：只有「UI 标注 / 流程介绍」禁用，练习阶段与第一 / 二关放开 |
| 提示框**文字跑到框外** / 框被推出屏幕 | `size` 在 `autowrap_mode` 之前设置（见 §8）；`tbx=620 + tbw=560 = 1180 > 1152` | 四处 Label 改成「先 autowrap 后 size」；`tbw 560→520`，并把 `tbx/tby` 用 `clampi` 夹进画布（留 20px 边距） |
| 日志数字与规则提醒**叠字**「666」 | 规则提醒 `(950,370) 220×220` 整个躺在 `LogLabel` (824..1136 × 300..600) 里，且右边界 1170 越出画布 | 规则提醒搬到 `LogLabel` 同格（824,300 / 312×300）+ 浅黄背景板，两者互斥可见；文案只讲「越大越小 / 同类同出」，玩家真打出族炸才补「牌权争夺」 |
| 退出教程后规则提醒**还留在正常对局** | 提醒挂在 `ContentLayer`，`_level0_update_rule_tips()` 在非第零关时只 `return`，既不隐藏也不释放 | 新增 `_level0_clear_rule_tips()`（释放 + 日志复位），在 `_init_game()` / `_on_start_tutorial()` / `_show_start_page()` 调用；`_refresh_ui()` 路径改为「隐藏 + 清文本 + 日志复位」 |

回归：`tests/verify_hint.gd`（L0 不推荐族炸 / 自由模式与第二关照旧推荐）、
`tests/verify_tutorial.gd`（L0 `clan_bomb_disabled == false`、L1 `== true`、L0 引导文案）、
`tests/verify_hand_reorder.gd` 最后一组（phase 1/2 禁用、phase 3 与 L1/L2/自由模式放行）、
`tests/verify_tutorial_layout.gd`（6 个提示框 rect 全在 1152×648 内、Label 宽度不被撑大、
规则提醒与日志互斥、四类退出路径后提醒被释放）。

### 12.8 第零关「AI 抢跑」与引导无出口（v15.0）

新手走完第零关 Phase 1 / Phase 2 后进入牌局练习，两条体验断点：

| 现象 | 根因 | 修法 |
|---|---|---|
| 玩家只出了 2~3 张牌就弹「本局结束」，AI 先打完 | `_try_play_level0()` 老策略先试**化合物对（2 张）**再试双原子，AI 8 张手牌 4 个回合就清空；而第0关 `ai_no_draw = true`、清空手牌即判胜 | 第0关 AI **每回合只出 1 张单质**、接不上就 `player_pass()`；再加一条 `get_hand_count() <= 1 → pass`（AI 永不清空手牌 ⇒ 玩家必胜）。不会死锁：全员跳过会走 `_start_new_round()`（清桌面 + 下一位自由出牌） |
| Phase 1 / Phase 2 遮罩是 `MOUSE_FILTER_STOP` 全屏，只有一个「下一步」 | 9 步必须点完才能摸牌，想换关卡只能杀进程 | 两个阶段都补 **「跳过引导」（→ 直接进 Phase 3）+「返回关卡」（→ 教学引导页）**；Phase 1 的步骤计数从底部挪到提示框右上角，底部整行留给三颗按钮（`_level0_guide_btn()` 统一构造，Phase 2 对话框 180→190 高腾出按钮行） |
| 第 5 步「其他细节（右面板）」的高亮框框住的是**一大片空白** | `_level0_ui_steps()` 里写死 `(750, 10) 400×350`，而右栏日志底板实际是 `(824, 290) 322×H`（H 还随日志条数 / 折叠 / 规则提醒占用变化），框只盖住面板下半截 | 新增 `_right_panel_hl_rect()`：读 `Level0RuleTipsBg` / `LogPanel` 的**实况矩形**再外扩 `RIGHT_PANEL_HL_PAD = 4`；`_level0_show_ui_step()` 展示时再刷一次（建 steps 时的快照会过期）。该步文案也从「牌库剩余数、手牌上限」（那是顶部状态栏，第 1 步才覆盖）改成实际讲日志 / 规则提醒 |

实测对照（headless 20 局，玩家用 `HintAdvisor.suggest()` 代替「会玩的新手」）：

| 策略 | AI 胜 | 玩家胜 | 玩家平均出手次数 | AI 平均出牌张数 | 平均回合 |
|---|---|---|---|---|---|
| 老（化合物对→双原子→单质） | 17/20 | 3/20 | 4.0（最少 1） | 13.2 | 22.9 |
| 新（1 张单质 + 剩 1 张收手） | **0/20** | 20/20 | **9.9**（最少 3） | 11.1 | 44.7 |

顺带清理（同批）：`_level0_ui_steps()` 末尾不可达的 `_level0_show_ui_step(0)`、
无人读写的 `level0_active` 死变量、Phase 2 标题硬编码 `"%d/3"` → `"%d/%d"`。
「返回关卡」必须自己 `game_page.visible = false` —— `_on_show_tutorial_page()` 只处理
「从开始页 / 结算页过来」的可见性，否则引导页被压在 GamePage 下面（点了像没反应）。

回归：`tests/verify_tutorial_layout.gd`（73 → 92 条）—— Section 八 的 9 条管出口
（两阶段都有「跳过引导 / 返回关卡」、末步文案「继续 →」、跳过直接进 Phase 3、返回回引导页且
GamePage 隐藏 / `phase = 2`）；Section 九 再补 10 条管右面板高亮框：= 日志面板外扩 4px
（`y > 250`、`h < 300`、overlay 按同一矩形绘制、不压提示框与第 1 步标注区）。

### 12.9 溢出判定改「单分子原子数」与多原子化合物（P15-B）

三张真机截图带出三条问题，一并收口：

| 现象 | 根因 | 修法 |
|---|---|---|
| 打 `2Na+2Br` 显示 `Na₂Br₂`、`4H+2O` 显示 `H₄O₂` | `_assign_valences` 直接按张数拼下标，**根本没有约分这一步**（`_gcd` 零调用） | 拼式子前先算 `g`：普通组合取全部张数的 gcd → `2NaBr` / `2H₂O`；过氧根另算（见下）。同时拆出 `formula_base`（命名）/ `formula_key`（查表）/ `coefficient`（分子个数）三个口径 |
| 溢出化合物「凑够 4 张就免疫族炸」，2 张 Na 配 2 张 Br 也能免 | 口径是「出了几张牌」 | 改按**单分子原子数**：`get_formula_atom_count()` = `cards.size() / coefficient`。`NaBr` = 2、`P₂O₅` = 7、`H₂O₂` = 4；`play_cards()` 用它比人数 |
| 3+ 元素面板只允许「每种各 1 张」 | `_on_confirm_compound()` 里 `all_one` 前置条件 | 去掉 `all_one`，只认 Σ = 0；失败提示改逐项点名 `H-1×2 + C+4×1 + N-3×1 → Σ = -1（需 0）` |

过氧根（L1/L2）额外两件事：

- **价态来源**：`O.common_valence` 由 `[-2]` 扩为 `[-2, -1]`。判定靠价态而不是张数比 ——
  否则 `CaO`（1 张 O）会被误判成过氧化物。`_valence_assignment_ok()` 再加一条
  「O 取 −1 时张数须偶数且 ≥2」，`H₃O₃` / `Na₂O₃` 自动非法。
- **不能按 gcd 约分**：`H₂O₂` 的 H:O = 1:1，gcd 会把它约成 `HO`。O 全取 −1 时改按
  `count(O)/2`（分子个数）约分并置 `peroxy = true`；`_search_mixed_valences()` 传
  `_valence_domains(cards, false)`，不允许混合搜索把 3 张 O 拆成 −2/−1/−1。

默认配平一律让 O 取 −2，所以 `H₂O₂` / `CaO₂`（以及 `NCl₃` / `BCl₃` 这类「非金属作正价」）
只能靠价态搜索。`_evaluate_play()` 在玩家 / AI 没显式选价时补一次 `get_valence_pairs()`，
命中则把解写进 `last_understood_valences`，`play_cards()` 用它覆盖 `table_custom_valences` ——
否则桌面小卡重新算式子会显示成 `2HO`。

顺带修掉的老 bug：`_try_get_oxy_name()` 拿**下标式**（`H₂SO₄`）去比 `OXYACID_FORMULAS`
的 ASCII key（`H2SO4`），永远不相等 —— 含氧酸名一直没生效过。改用 `formula_key`；
多元化合物 fallback 改用 `formula_base`（否则名字会带系数 `2NaBr`）。

### 准金属配平丢元素（v17.0）

`_assign_valences()` 的默认分支原先把 `TYPE_METAL` 当作唯一的「正价元素」类型，
准金属（B 最高 +3 / Si +4）既不进 `pos_list` 也不进 `neg_list`，被**静默丢弃**：

- `[Si,H,H,Cl,Cl]` → 只剩 H + Cl，凑成 `2HCl`（单分子 2 个原子，实际 5 张牌），
  而且 `ratio_ok = true` → `_evaluate_play()` 直接放行，玩家看到的化学式是假的；
- `BCl₃` / `SiCl₄` / `SiO₂` 反而配不出来，只能靠价态搜索兜底。

同一文件的 `_valence_domains()` 用的是 `TYPE_METAL or TYPE_METALLOID`，
两条路径口径不一致才是根因。现在默认分支也认准金属，并补 `else: return {}`
兜底 ——「既不进 pos 也不进 neg」的元素一律判配不出，交给搜索 / 明确拒绝。

**不变量**（`tests/verify_metalloid_compound.gd` 用一条断言守住整类回归）：
化学式里的元素集合 == 输入牌面的元素集合。

顺带修的口径 bug：`play_cards()` 拼日志时化学式与 IUPAC 名原来用玩家传参
`custom_valences` 重算，而桌面显示用 `table_custom_valences`（引擎搜出的解）。
`[H,H,O,O]` 过氧根因此会打出「2HO₂」而桌面显示「H₂O₂」。现在日志两处都读
`table_custom_valences`，与桌面 / UI 完全同源。


AI 侧（L4a）：`AIPlayer.AI_RATIO_COMPOUND` 打开后 2 元素按最简比凑牌（`2Na+2Br` 一次出 4 张），
3+ 元素不参与（组合数 × 价态搜索会拖慢 AI 回合）。

回归：`tests/verify_compound_chemistry.gd`（+25 条：约分 / 过氧根 / 原子数）、
新增 `tests/verify_overflow_compound.gd`（17 条：4 张 NaBr 不免疫、P₂O₅ / Fe₃O₄ / H₂O₂ 免疫、
免疫后族炸返回 −4 且手牌不变）、`tests/verify_valence_panel.gd`（提示改逐项点名）、
`tests/verify_start_page.gd`（示例卡 O 显示 `-2 -1`）。

### 12.10 族炸「3 张以上无条件赢」（P15-C）

真机日志：玩家 4 张 IA 族炸 `H/Li/Na/K`（原子序数和 34）出桌，AI 用 3 张 VIII 族
`Fe/Co/Ni`（和 81）**接上了** —— 按「数值越小牌越大」的设定，81 本该输。

| 项 | 内容 |
|---|---|
| 根因 | `CardPatterns.compare_cards()` 的「族炸 vs 族炸」分支写成 `if cards_a.size() >= 3: return 1` |
| 为什么坏 | 只要**第一个参数**是 3 张以上就返回 1 → `compare(a,b)` 与 `compare(b,a)` 同时为 1（违反反对称性）。引擎判「能不能接」用 `compare(新牌, 桌面) > 0`，于是**任何 3 张以上的族炸都能压任何张数**，张数完全失效，谁后出谁赢 |
| 修法 | 张数不同 → 多者大；张数相同 → `_compare_by_total_atomic()`（原子序数和，小 = 大；打平比原子质量） |
| 为什么不是「3 张以上算大招」 | `verify_pattern_ambiguity` §4.3 早就锁定了「2 张接 3 张 → -2，原因文案『张数不够』」，说明设计本意就是「张数多者大」；`>= 3` 是把「3 张 > 2 张」错写成了「≥3 张 > 任意张数」 |

**同张数仍按「小 = 大」**：3 张 `He/Ne/Ar`（30）压得住 3 张 `Fe/Co/Ni`（81）——
日志里紧接着的 AI3 那一手是**合法**的，不是同一个 bug。

回归：`tests/verify_pattern_ambiguity.gd` §4.4（4 组 compare 断言，含双向反对称）
+ §4.5（引擎层：4 张上桌后 3 张接不上 → `-2`，原因文案含「张数」）。
规则文档同步：`GAMEPLAY_RULES.md` §11「族炸之间先比张数」、§6 溢出例外口径改「单分子原子数」。

---

**文档版本**: 15.2  
**最后更新**: 2026-11-07
