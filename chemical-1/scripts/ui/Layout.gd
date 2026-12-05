# ============================================================
# scripts/ui/Layout.gd
# 游玩页（GamePage）纵向带 / 横向列的唯一几何真源。
#
# 为什么要有这个文件：布局散在 Main.tscn、GameUI 的 const、以及
# TableArea / SidePanels / ActionPanel 的计算里，改一处忘一处 —— 手牌压出牌区、
# 日志压手牌、教程框圈错位置都是这么来的。T0 起把「带」写在这里，
# 其余模块只允许从这里取矩形（Main.tscn 的 offset 只是编辑器预览，
# tests/verify_layout.gd 会断言两边逐像素一致）。
#
# 画布 1152×648（project.godot display/window/size/viewport_*），
# 目标稿见 layout-mock/游玩页布局_目标_v7.png：
#
#   y   0 .. 60    状态栏      （左：回合·阶段 / 牌权；中：出牌方向；右：五格工具按钮）
#   y  62 .. 470   牌桌区      （桌面底板托住：席位卡 / 教程文本 / 中央内容 / 方向环）
#   y  68 .. 466   桌面底板    （§1：16..1136 的整张桌子，席位卡 / 抽屉 / 按钮都浮在它上面）
#   y  82 .. 452   内层虚线框  （底板内缩 14 + 8 列周期表网格，纯装饰、不吃点击）
#   y 186 .. 284   教程文本    （TutorialLabel，画在底板之上）
#   y 186 .. 238   模式窄条    （右栏常驻：特殊模式差异 / 补充规则四项；教程局隐藏）
#   y 287 .. 400   中央内容    （出牌槽 + 副标题 + 牌库堆；左让抽屉、右让操作面板列）
#   y 186 .. 402   桌面（桌沿）  （§3.8：原方向环 = 桌沿，316..818 × 186..402，圆心 (567,294)）
#   y 244 .. 330   侧席下排    （§3.8：左 80..260 / 右 874..1054，1~7 个人机都有）
#   y  96 .. 182   顶带席位    （§3.8：顶排 1~3 张 + 侧席上排 0~2 张都落在这条带里 ——
#                              席位带 62..186 的带底没变，卡正好坐在桌沿上）
#   y 426 .. 466   提示条      （CardInfoLabel，底板底部居中，下沿与底板齐平）
#   y 186 .. 466   日志抽屉    （左下角，向上生长：标题条 + 正文；浮在底板上）
#   y 466 .. 490   手牌小标题  （「我的手牌:」，抽屉下沿 / 底板下沿都让开这 24px）
#   y 478 .. 620   操作面板列  （右侧竖列，向上生长：2 列 × N 行；压在底板右下角上）
#   y 490 .. 648   手牌带      （804 宽，牌面 510..644：正中 510..628，两侧按弧形下沉 ≤16；
#                              上留 20px 悬停余量，悬停那张顶到 490 正好贴住带顶）
#
# 本文件不依赖 GameUI（无 preload 环），纯数据 + 纯函数，测试可直接 preload。
# ============================================================
extends RefCounted

# ---- 画布 ----
const CANVAS_W := 1152.0
const CANVAS_H := 648.0

# ---- 纵向带（不含内缩，用于「带与带不重叠」的连续性断言）----
const STATUS_TOP := 0.0
const STATUS_H := 60.0
const BOARD_TOP := 62.0
const BOARD_BOTTOM := 470.0
const HAND_TOP := 490.0
const HAND_BOTTOM := 648.0

# ---- 手牌带（横向：与 CardInfoLabel / 手牌列同一条竖线）----
const HAND_LEFT := 16.0
const HAND_RIGHT := 820.0
const HAND_W := HAND_RIGHT - HAND_LEFT      # 804
const HAND_H := HAND_BOTTOM - HAND_TOP      # 158（118 牌高 + 20 悬停 + 20 余量）

# ---- 提示条（桌面底板底部居中，夹在日志抽屉与操作面板列之间）----
# 下沿 466 = 底板下沿 = 日志抽屉下沿 = 「我的手牌:」顶 —— 四条线合一，
# 底板上再也切不到任何文字（M1 时代它悬在框外，下沿是 470）。
const HINT_LEFT := 320.0
const HINT_RIGHT := 848.0
const HINT_BOTTOM := 466.0
const HINT_H := 40.0

# ---- 状态栏三行（§9：去重后只剩「回合·阶段 / 牌权 / 出牌方向」）----
# 旧状态栏是一条 16 号字长句：「▶ 玩家1 手牌 8/16 ｜ 牌库 150 ｜ 桌面: 空」——
# 手牌数、牌库数、桌面文案在画面上都已经有各自的显示位（手牌小标题 / 牌库堆卡背 /
# 桌面大标题），再抄一遍只是重复。这里只留「不重复且必须随时看到」的三件事。
const STATUS_TEXT_LEFT := 16.0
const STATUS_TEXT_RIGHT := 692.0     # 工具按钮簇左沿 700 之前（留 8px 呼吸）
const STATUS_TURN_TOP := 8.0         # 第一行「第 N 回合 · 出牌阶段」
const STATUS_TURN_H := 23.0          # 15 号字的 Label 最小高就是 23（不受 offset 约束）
const STATUS_OWNER_TOP := 32.0       # 第二行「牌权：玩家 1 (人机) ❄⏸」
const STATUS_OWNER_H := 23.0         # 同上：13 号字最小高 23
const STATUS_OWNER_W := 330.0        # 13 号字最宽一条（4 字名 + 人机 + ❄⏸）约 300
const STATUS_DIR_GAP := 14.0         # 「牌权」与「出牌方向」之间的间距
const STATUS_DIR_W := 260.0

# ---- 出牌方向环（§7；§3.8 起「环 = 桌面」）----
# §3.6-c 曾把它收成「上一手取景环」（贴在出牌行 + 副标题外 4px，291..396），
# 好处是牌被环托住，坏处是环只有 105 高、圆心 343.5 —— 桌子看上去偏在画面下半边，
# 而且环随内容尺寸浮动，一手牌多一张它就变一次形。§3.8 把语义翻转回来：
# **环就是桌沿**，四条边各钉一个邻居，尺寸恒定：
#   左 316 —— 日志抽屉右沿 312 之外 4；
#   右 818 —— 警告 toast / 模式窄条左沿 824 之内 6；
#   上 186 —— 席位卡带底（= 教程文本顶 = 抽屉顶下限）：对手的卡正好坐在桌沿上；
#   下 402 —— 副标题底 400 之下 2，提示条顶 426 之上 24。
# 圆心 (567, 294) = 出牌行中心 x / 桌面纵向中线：比取景环上移 49.5、高从 105 涨到 216，
# 桌子回到画面中线（底板中心 576,267 之下 27），中央的一手牌落在桌面下半、正对着玩家。
# 中央内容（320..814 × 287..400）整块落在环里，左右各留 4px 桌沿、下方 2px。
const RING_LEFT := 316.0             # 日志抽屉右 312 + 4
const RING_RIGHT := 818.0            # 警告 toast / 模式窄条左 824 - 6
const RING_TOP := 186.0              # 席位卡带底（家具线：抽屉 / 教程文本 / 窄条都从这里起）
const RING_BOTTOM := 402.0           # 副标题底 400 + 2，提示条顶 426 之前 24
const RING_RX := 251.0               # = (818 - 316) / 2
const RING_RY := 108.0               # = (402 - 186) / 2
const RING_CENTER := Vector2(567.0, 294.0)   # = ((316+818)/2, (186+402)/2)
const RING_ARROW_LEN := 15.0         # 箭头长度（沿切线方向）
const RING_ARROW_HALF_W := 7.5       # 箭头半宽

# ---- 席位卡（§2；§3.7「弧上等分」，§3.8 起 1~3 人改「三面围坐」）----
# 每个对手一张卡，玩家自己不出卡（手牌带已经是「我」的显示位）。
# 顶上那条带只有 44..816 × 62..186 —— 上让状态栏，下让日志抽屉 / 教程文本（顶 186），
# 右让警告 toast（824..1136）。§3.8 把环放大成桌沿（顶 186）之后条带高度一点没变：
# 环的顶边正好压在带底上，卡坐在桌沿上。
#
# 两套排法（同一入口 seat_rects(n, around)）：
#   around = true（§3.8，1~7 人且教程文本不在场）→ 三面围坐，见下方「三面围坐」常量块；
#   around = false（§3.7 弧上等分）→ 教程期回退 / 8 人机以上，**卡心沿一道上凸弧等分**，
#   弧幅由卡高决定 —— 卡越小、余量越大、弧越明显：
#   1~3 个人机 → 180×86，两端顶 96、中间顶 72（弧幅 24）
#   4 个        → 160×76，两端顶 106、中间顶 76（弧幅 34）
#   5~7 个      → 104×52，两端顶 130、中间顶 84（弧幅 46）
# 三档的**两端**卡底一律 182（= 带底 186 − 4），中间的沿弧抬起 ——
# 一排人「外侧低、中间高」，正是围着桌子坐下来的样子；
# 不再旋转卡面（§3.6-a 的 ±2° 内倾已退休）：带里只有 4px 余量，一转就出底板，
# 而且斜 2° 本来就读不出来 —— 弧靠「高度差」表达。
#
# 为什么 5 张起压到 104 宽：7 张要在 44..816（772px）里一行放完，
# 104×7 = 728，只剩 44px 分 6 个缝（7.3px）—— 再宽就必然重叠。
const SEAT_BASE_W := 220.0             # 卡内元素的标定基准宽（seat_metrics 归一化用），不是实际卡宽
const SEAT_BASE_H := 104.0             # 同上：seat_scale() = 卡高 / 104
const SEAT_TRACK_LEFT := 44.0          # 弧的横向起点 / 终点（卡心在这条区间里等分）
const SEAT_TRACK_RIGHT := 816.0        # 824 是警告 toast 左沿，留 8px
const SEAT_ARC_BOTTOM_PAD := 4.0       # 卡底距带底 186 的余量（也是「脚踩同一条线」的那条线）
const SEAT_SIZE_BIG := Vector2(180.0, 86.0)     # 1~3 个人机
const SEAT_SIZE_MID := Vector2(160.0, 76.0)     # 4 个
const SEAT_SIZE_SMALL := Vector2(104.0, 52.0)   # 5~7 个（一行放 7 张的硬上限）
const SEAT_ARC_BIG := 24.0
const SEAT_ARC_MID := 34.0
const SEAT_ARC_SMALL := 46.0
const SEAT_BAND_LEFT := 16.0
const SEAT_BAND_RIGHT := 824.0       # 警告 toast 左沿
const SEAT_BAND_BOTTOM := 186.0      # 日志抽屉 / 教程文本的顶
const SEAT_MAX := 7                  # 8 人局 = 玩家 + 7 个人机

# ---- 三面围坐（§3.8）----
# 人机数再多也不再「挤回顶上一道弧」：1~7 个人机全部围着桌面坐，座位摆成马蹄形 ——
# 左右两列各两个（上排 / 下排），顶上 1~3 个：
#   下排（左右各一，y 244..330）：左 80..260 / 右 874..1054 —— 内沿距环极点 56
#   上排（左右各一，y  96..182）：左 80..260 / 右 874..1054 —— 与顶排同一条带
#   顶排：1 张 477..657（卡心 = 桌面中线 567）
#         2 张 329..509 + 625..805（缝 116）
#         3 张 319..423 + 515..619 + 711..815（**小卡** 104×52，缝 92，卡底仍 182）
# 槽位永远按这个顺序发牌：左下 → 左上 → 顶左 → 顶中 → 顶右 → 右上 → 右下，
# 也就是「从左边下排起沿桌沿顺时针」（以 (567,294) 为极点看，极角严格递减）。
# 任意 n 取这条序列的**前 n 个**：1 → 顶 / 2 → 左下 + 右下 / 3 → 左下 + 顶 + 右下 /
# 4 → 左下 + 顶排两张 + 右下 / 5 → 左下 + 左上 + 顶 + 右上 + 右下 / 6 → 再加顶排两张 /
# 7 → 满座＝侧 4 张大卡 + 顶 3 张小卡。每一档都关于 x = 567 严格镜像。
#
# 56 这个数不是随手取的：右席必须让开牌库堆（826..870）与弃牌 chip（818..870），
# 所以右席左沿下限 = 874；左右对称就得到左席内沿 260。代价是两张卡离桌沿一臂远，
# 换来的是「不动牌库堆 / 不动抽屉上限 / 不动模式窄条」。
#
# 下排纵向 244..330：上让模式窄条（底 238）+ 6，下让操作面板列实际最高顶 348（ACTION_TOP_REAL）。
# 上排纵向 96..182 = 席位带底 186 − 4 − 大卡高 86：与顶排卡底同一条线，都踩在桌沿上。
# 卡高仍是 86（与大卡同档）→ 卡内元素不用重排，seat_metrics() 一套通用。
#
# 为什么只有 7 个位置（SEAT_AROUND_MAX）：8 人局 = 玩家 + 7 个人机已经是满座；
# 每条侧边只有 234 高（96..330），只放得下 2 张 86 高的卡（3 张要 86×3 + 2×12 = 282）；
# 顶排三张 180 宽并排要 540 + 两个缝，而带里真正能用的只有 260..874（614）——
# 缝只剩 37 且贴死两侧上排席，所以满座把顶排压成小卡：104×3 + 2×92 = 496。
const SIDE_SEAT_TOP := 244.0         # 下排顶 = 模式窄条底 238 + 6
const SIDE_SEAT_BOTTOM := 330.0      # = 244 + 86（大卡高）
const SIDE_SEAT_GAP := 56.0          # 侧席内沿距环极点（左 260 | 316、右 818 | 874）
const SIDE_SEAT_UPPER_TOP := 96.0    # 上排顶 = 席位带底 186 − 4 − 86（与顶排卡底同线）
const SEAT_TOP_PAIR_GAP := 116.0     # 顶排两张（n = 4 / 6）：两张 180 之间留 116
const SEAT_TOP_TRIO_GAP := 92.0      # 顶排三张（n = 7）：三张 104 之间各留 92
const SEAT_AROUND_MAX := 7           # 围坐最多 7 个人机（= 8 人局的满座）


# ---- 席位卡卡内元素 ----
# 全部按 220×104 标定，实际卡按高度等比缩放（见 seat_scale()）：
#   180×86 → 0.83（1~3 人）、160×76 → 0.73（4 人）、104×52 → 0.50（5~7 人）。
const SEAT_AVATAR_C := Vector2(34.0, 52.0)     # 头像圆心
const SEAT_AVATAR_R := 20.0
const SEAT_AVATAR_RING_W := 2.0                # 当前行动者：头像外圈加粗 2px 绿
const SEAT_NAME_POS := Vector2(62.0, 12.0)     # 名字左上角
const SEAT_NAME_H := 22.0
const SEAT_NAME_FONT := 13
const SEAT_COUNT_POS := Vector2(62.0, 34.0)    # 「手牌 8」
const SEAT_COUNT_H := 18.0
const SEAT_COUNT_FONT := 11
const SEAT_TEXT_RIGHT_PAD := 48.0              # 右侧让给徽章列
const SEAT_PILE_POS := Vector2(62.0, 56.0)     # 一小摞牌背：第一张左上角
const SEAT_PILE_CARD := Vector2(26.0, 33.0)
const SEAT_PILE_STEP := 13.0                   # 每张错开 13px
const SEAT_PILE_COUNT := 4
# 5~7 人的小卡（s = 0.5）不画牌背堆：13×16 的四张小牌背在 104 宽的卡上只是一团噪点，
# 而「手牌 8」那行数字已经把张数说清楚了。
const SEAT_PILE_VISIBLE_MIN_SCALE := 0.6
# §3.6：徽章从「20px 实心圆 + 白色 emoji」改成「无底单字」——
# emoji 是彩色位图字形，add_theme_color_override 对它无效（颜色不由我们控制、跨平台还会变形）；
# 而满饱和实心圆比卡内任何元素（名字 13 / 手牌数 11 / 牌背 26×33）都重。
const SEAT_BADGE_FROM_RIGHT := 8.0             # 徽章框右沿距卡右边
const SEAT_BADGE_TOP := 6.0
const SEAT_BADGE_SIZE := 12.0                  # 单字框宽（10 号字足够，右对齐）
const SEAT_BADGE_STEP := 16.0                  # 每个徽章下移一档
const SEAT_BADGE_FONT := 10
const SEAT_ACTIVE_DOT := Vector2(202.0, 78.0)  # 右下角「轮到它」小实心圆
const SEAT_ACTIVE_DOT_R := 5.0
const SEAT_ACTIVE_DOT_R_MIN := 3.0             # 小卡（s = 0.5）上 2.5px 的圆点看不见

# ---- 操作面板列（右侧竖列）----
const ACTION_LEFT := 890.0
const ACTION_RIGHT := 1134.0
const ACTION_W := ACTION_RIGHT - ACTION_LEFT   # 244
const ACTION_BOTTOM := 620.0
const ACTION_TOP_MIN := 300.0                  # 行数再多也不许顶到牌桌标题
# 实际最高的操作面板顶：化合价 2 列 × 6 行（高 ≈ 272）→ 顶 348。
# 侧席卡底 330 就落在 ACTION_TOP_MIN(300) 与这个 348 之间 —— 所以围坐位不能用
# ACTION_TOP_MIN 断言（那条下限是给「面板别顶到标题」用的，不是「面板别压侧席」）。
# 谁以后把操作面板做高过 348，band_violations 会先报错，而不是让两张卡叠在一起。
const ACTION_TOP_REAL := 348.0

# ---- 手牌小标题（「我的手牌:」）----
# 桌面底板下沿 466 正好压在它的顶边：底板不再往下长，标题就绝不会被板边切到。
# 16 号字的最小高是 23（Label 的最小尺寸不受 offset 约束），所以这块给 24；
# 下沿 490 = 手牌带顶。日志抽屉下沿同样是 466（三条线合一）。
const HAND_LABEL_TOP := 466.0
const HAND_LABEL_W := 184.0
const HAND_LABEL_H := 24.0

# ---- 桌面底板（§1：整张桌子，不再是中心一小块）----
# 四条边各被一件事钉住，改之前先看邻居：
#   上  68 —— 状态栏底 60 之下 8；
#   下 466 —— 「我的手牌:」顶 / 日志抽屉下沿（同一条线，底板绝不越过它）；
#   左  16 —— 与手牌带左沿同一条竖线；
#   右 1136 —— 与警告 toast / 模式窄条同一条右沿（画布 1152 内缩 16）。
# 底板是「背景层里的桌面」：席位卡（44..816 × 82..186）/ 日志抽屉（44..312）/
# 提示条 / 操作面板列都浮在它上面 —— 所以它天生与这些节点相交。
# band_violations 断言的是「底板托得住它们、而且不越界」，不再是 M1 中心块时代的
# 「让开它们」；谁画在谁上面由树序决定（TableFrame 是 GamePage 的第 1 个子节点）。
# 内层虚线框 = 底板内缩 14 → (30,82) 1092×370；内框顶 82 正好与席位卡大卡顶齐平。
const TABLE_LEFT := 16.0
const TABLE_RIGHT := 1136.0
const TABLE_TOP := 68.0
const TABLE_BOTTOM := 466.0
const TABLE_W := TABLE_RIGHT - TABLE_LEFT     # 1120
const TABLE_H := TABLE_BOTTOM - TABLE_TOP     # 398
const TABLE_RADIUS := 18                      # 底板圆角（比卡牌 8 大一档：它是一整张桌子）
const TABLE_INSET := 14.0                     # 外框 → 内层虚线框
const TABLE_GRID_COLS := 8                    # 周期表网格：8 列 → 7 条分隔线

# ---- 中央内容（§3.2 中央面板：小卡 / 副标题 / 牌库堆 / 弃牌 chip）----
# 底板的上半段被席位卡带（62..186）和教程文本带（186..284）占着，所以内容只能落在
# 287..426 这一条（426 = 提示条顶 = HINT_BOTTOM 466 - HINT_H 40）；
# 横向左让日志抽屉（右沿 312）、右让操作面板列（左沿 890）：
#   出牌槽   287..377 —— 72×90 小卡，在其内水平居中（中心 567，与底板中心 576 差 9：
#                        牌库堆在右端吃掉了对称，宁可偏 9px 也不压抽屉）；
#   副标题   377..400 —— 10 号字（牌型名 · 谁打出 · 几张 · 化学式 / 标记），与出牌槽同一轴线；
#   牌库堆   820..870 × 296..362 —— 三张错位的卡背叠成一摞（§3.3）：前牌 826..870 × 302..362
#                        与前排小卡行居中对齐，后两张各往左上错 3px；右沿 870 = 操作列左 890 - 20；
#   「牌库 N」818..870 × 364..380 —— 牌堆正下方一行 10 号字（§3.3 从卡背上挪下来：
#                        44 宽的卡背压 16 号白字，四位数就撑破了；挪下来还能与 chip 同列）；
#   弃牌 chip 818..870 × 382..402 —— 「牌库 N」正下方、右沿同 870。放右侧列而不是副标题行：
#                        7 张牌时槽位右沿正好到 814，chip 挤进行内会压到最后一张卡。
# §3.7 起「桌面: 空」那行 18 号大字（TableLabel）整块删除：空桌本来没什么可说的，
# 有牌时**牌型名并入副标题首位**。中央因此上移 26px（287..400），方向环跟着上移到
# 291..396 —— 环与席位卡带底 186 之间留出 105px 空白，视线落回牌本身。
# 为什么副标题给 23 而不是 14：Label 的**初始**最小高度是 23（字体还没解析时的默认字号），
# Control 在 `set_size` 那一刻会被它钳住，而 Control **只长不缩**，所以行高必须按 23 给。
# 内框（30..1122 × 82..452）把整块包住。
const TABLE_CONTENT_LEFT := 320.0              # = LOG_LEFT + LOG_W + 8
const TABLE_CONTENT_RIGHT := 870.0             # = ACTION_LEFT - 20
const TABLE_CONTENT_TOP := 287.0               # = 教程文本底 284 + 3
const TABLE_PILE_FACE_W := 44.0                # 牌库堆的**前牌**（整叠里最靠前的那张）
const TABLE_PILE_FACE_H := 60.0
const TABLE_PILE_STEP := 3.0                   # §3.3 三叠的错位量：看得出是一摞，又不占横向地方
const TABLE_PILE_DEPTH := 3                    # 一叠三张（实体牌堆的观感；再多就糊成一团）
const TABLE_PILE_W := TABLE_PILE_FACE_W + TABLE_PILE_STEP * (TABLE_PILE_DEPTH - 1)  # = 50（外包框）
const TABLE_PILE_H := TABLE_PILE_FACE_H + TABLE_PILE_STEP * (TABLE_PILE_DEPTH - 1)  # = 66
# 牌库堆外包框与出牌槽之间：44 + 12 = 50 + 6 —— 三叠只往后长，出牌槽可用区一个像素都不动
const TABLE_PILE_GAP := 6.0
const TABLE_PILE_TEXT_W := 52.0                # 「牌库 N」小标题（与弃牌 chip 同宽同列，三位数放得下）
const TABLE_PILE_TEXT_H := 16.0
const TABLE_PILE_TEXT_GAP := 2.0               # 牌堆外包框底 → 「牌库 N」顶
const TABLE_SUB_H := 23.0                     # 副标题行（10 号字的真实最小高是 14，但初始被钳成 23 后不缩）
const TABLE_SUB_GAP := 0.0                    # 小卡行与副标题之间不留缝
const TABLE_CHIP_W := 52.0                    # 弃牌 chip（「弃牌 12」在 10 号字下约 34 宽）
const TABLE_CHIP_H := 20.0
const TABLE_CHIP_GAP := 2.0                   # 「牌库 N」底到 chip 顶（§3.3 前是牌堆底到 chip 顶）

# ---- 桌面小卡（尺寸与 SidePanels._build_mini_card_button 的 custom_minimum_size 同源）----
const MINI_W := 72.0
const MINI_H := 90.0
const MINI_STEP_MAX := 80.0                   # 牌少时的最大间距（再多就压着叠）

# ---- 教程文本带（Main.tscn 的 TutorialLabel；牌桌框必须在它下面）----
const TUTORIAL_LEFT := 620.0
const TUTORIAL_TOP := 186.0
const TUTORIAL_W := 505.0
const TUTORIAL_H := 98.0

# ---- 模式 / 补充规则窄条（§11：InfoLabel 退休后这两行的落点）----
# InfoLabel 从 §2 起整块隐藏，它最后两行就此悬空：
#   · 【特殊模式】差异摘要（「无冷却 + 溢出免疫关闭」）—— 状态栏只给模式名，不给差异；
#   · 【补充规则】四项 —— 开了也看不见，只能回开局页 / 帮助页翻。
# 右栏 824..1136 在警告 toast（62..178）与中央内容（顶 290）之间正好空着，放一条常驻窄条：
#   上 186 —— 警告 toast 底 178 之下 8px；
#   左 824 —— 与席位卡带右沿 / 警告 toast 左沿同一条竖线；
#   右 1136 —— 画布 1152 内缩 16（与 toast 同右沿）；
#   高 52 —— 12 号字三行（每行最小高 17）：模式摘要最长要折两行
#             （「【特殊模式】骷髅炸金服：族炸无冷却 · 溢出化合物不免疫族炸」= 30 字
#             ≈ 360px，296px 宽放不下），补充规则再占一行；再多就省略号。
# 它和教程文本带（620..1125 × 186..284）横向重叠 —— 所以教程局一律不显示窄条
# （与 TutorialLabel 的可见条件同口径，见 TableArea._update_mode_strip）；
# band_violations 断言的是「两者永不同屏」这条前提，不是「几何不相交」。
const WARNING_TOAST_BOTTOM := 178.0            # = GameUI.WARNING_TOAST_RECT(824,62,312,116) 的下沿
const MODE_STRIP_LEFT := 824.0
const MODE_STRIP_RIGHT := 1136.0
const MODE_STRIP_TOP := 186.0
const MODE_STRIP_H := 52.0
const MODE_STRIP_PAD := 8.0                    # 文字左右内缩（312 减 16 = 296 ≈ 24 个 12 号汉字）
const MODE_STRIP_MAX_LINES := 3                # 模式摘要最多 2 行 + 补充规则 1 行

# ---- 日志抽屉（左下角，底板 / 标题条 / 正文同一原点）----
const LOG_LEFT := 44.0
const LOG_RIGHT := 312.0
const LOG_W := LOG_RIGHT - LOG_LEFT            # 268（= GameUI.LOG_W + LOG_PANEL_PAD）
const LOG_BOTTOM := HAND_LABEL_TOP             # 466：下沿让开手牌小标题
const LOG_TOP_MIN := 186.0                     # 展开再高也不越过席位卡带底 186


# ---------------- 纯函数：矩形 ----------------

static func status_band() -> Rect2:
	return Rect2(0.0, STATUS_TOP, CANVAS_W, STATUS_H)


static func board_band() -> Rect2:
	return Rect2(0.0, BOARD_TOP, CANVAS_W, BOARD_BOTTOM - BOARD_TOP)


static func hand_band() -> Rect2:
	return Rect2(HAND_LEFT, HAND_TOP, HAND_W, HAND_H)


static func hint_strip() -> Rect2:
	return Rect2(HINT_LEFT, HINT_BOTTOM - HINT_H, HINT_RIGHT - HINT_LEFT, HINT_H)


# ---------------- 状态栏三行（§9）----------------

static func status_turn_rect() -> Rect2:
	return Rect2(STATUS_TEXT_LEFT, STATUS_TURN_TOP,
		STATUS_TEXT_RIGHT - STATUS_TEXT_LEFT, STATUS_TURN_H)


static func status_owner_rect() -> Rect2:
	return Rect2(STATUS_TEXT_LEFT, STATUS_OWNER_TOP, STATUS_OWNER_W, STATUS_OWNER_H)


static func status_dir_rect() -> Rect2:
	return Rect2(STATUS_TEXT_LEFT + STATUS_OWNER_W + STATUS_DIR_GAP,
		STATUS_OWNER_TOP, STATUS_DIR_W, STATUS_OWNER_H)


# ---------------- 出牌方向环（§7；§3.8 环 = 桌面）----------------

# 桌沿矩形：四条边各自钉住邻居（见上方常量注释），不随中央内容尺寸浮动
static func ring_rect() -> Rect2:
	return Rect2(RING_LEFT, RING_TOP, RING_RIGHT - RING_LEFT, RING_BOTTOM - RING_TOP)


# 参数角 deg（0° = 正右，90° = 正下）→ 椭圆上的点
static func ring_point(deg: float) -> Vector2:
	var a := deg_to_rad(deg)
	return RING_CENTER + Vector2(cos(a) * RING_RX, sin(a) * RING_RY)


# deg 增大方向的单位切线。画布 y 向下，所以「deg 增大」在屏幕上是顺时针。
static func ring_tangent(deg: float) -> Vector2:
	var a := deg_to_rad(deg)
	return Vector2(-sin(a) * RING_RX, cos(a) * RING_RY).normalized()


# 箭头三角形：尖端朝行进方向（clockwise = false 时整支反转）
static func ring_arrow(deg: float, clockwise: bool) -> PackedVector2Array:
	var p := ring_point(deg)
	var t := ring_tangent(deg)
	if not clockwise:
		t = -t
	var n := Vector2(-t.y, t.x)
	var tip: Vector2 = p + t * (RING_ARROW_LEN * 0.5)
	var back: Vector2 = p - t * (RING_ARROW_LEN * 0.5)
	return PackedVector2Array([tip, back + n * RING_ARROW_HALF_W, back - n * RING_ARROW_HALF_W])


# 虚线：把整圈切成 count 段，返回每段「落笔」的起止角度（其余留空）。
# phase_deg（§3.6-b）：整体旋转相位，让虚线看起来在沿环流动 —— 默认 0，
# 旧的「phase=0」断言一字不用改；跨 0° 的那一段 a1 会 > 360，画的时候
# ring_point() 对任意角度都成立（cos/sin 周期），不需要额外归一。
static func ring_dash_spans(count: int, ratio: float = 0.55, phase_deg: float = 0.0) -> Array:
	var out: Array = []
	if count <= 0:
		return out
	var step: float = 360.0 / float(count)
	var span: float = step * clampf(ratio, 0.05, 0.95)
	var shift: float = fposmod(phase_deg, 360.0)
	for i in range(count):
		var a0 := fposmod(step * float(i) + shift, 360.0)
		out.append(Vector2(a0, a0 + span))
	return out


static func hand_label_band() -> Rect2:
	return Rect2(HAND_LEFT, HAND_LABEL_TOP, HAND_LABEL_W, HAND_LABEL_H)


# 「手牌区」整块（教程高亮框用）：小标题 + 手牌带。两者上下相接，
# 左下角原点 = 小标题左上角，高度到画布底 648。
static func hand_focus_rect() -> Rect2:
	var label := hand_label_band()
	return Rect2(label.position, Vector2(HAND_W, HAND_BOTTOM - label.position.y))


# ---------------- 席位卡（§2）----------------

# 席位带：一行对手卡必须落在 62..186 这条自由带里（上让状态栏，下让抽屉 / 教程文本）
static func seat_band() -> Rect2:
	return Rect2(SEAT_BAND_LEFT, BOARD_TOP,
		SEAT_BAND_RIGHT - SEAT_BAND_LEFT, SEAT_BAND_BOTTOM - BOARD_TOP)


# 一张卡的尺寸：按人机数分三档（3 张以内用大卡，7 张一行必须压到 104 宽）
static func seat_card_size(n: int) -> Vector2:
	if n >= 5:
		return SEAT_SIZE_SMALL
	if n == 4:
		return SEAT_SIZE_MID
	return SEAT_SIZE_BIG


# 弧幅（中线到两端的高度差）：卡越小、上下余量越大，弧可以给得越明显
static func seat_arc_lift(n: int) -> float:
	if n >= 5:
		return SEAT_ARC_SMALL
	if n == 4:
		return SEAT_ARC_MID
	return SEAT_ARC_BIG


# n = 人机数（不含玩家自己）。返回每张卡的矩形，顺序即出牌顺序
# （围坐位：左下 → 左上 → 顶排 → 右上 → 右下；弧位：左 → 右）。
#
# around = false（默认，§3.7 弧上等分 —— 教程期回退 / 8 人机以上用）：
#   u  = i / (n − 1) ∈ [0,1]                    —— 卡心在这条区间里等分
#   x  = 44 + u · (816 − 44 − w)                 —— 两端卡贴住 44 / 816
#   top = base − lift · (1 − (2u − 1)²)          —— 两端 0、中间抬满（抛物线弧）
#   base = 186 − 4 − h                           —— 两端卡底 182（基准线），中间随弧抬起
#
# around = true（§3.8 三面围坐 —— 1~7 人且教程文本不在场）见 seat_around_rects()。
static func seat_rects(n: int, around: bool = false) -> Array:
	var out: Array = []
	if n <= 0:
		return out
	var total: int = mini(n, SEAT_MAX)
	if around and n <= SEAT_AROUND_MAX:
		return seat_around_rects(n)
	var size: Vector2 = seat_card_size(total)
	var lift: float = seat_arc_lift(total)
	var base_top: float = SEAT_BAND_BOTTOM - SEAT_ARC_BOTTOM_PAD - size.y
	if total == 1:
		# 只有一个对手：居中、不抬（没有「一排」可以排弧）
		out.append(Rect2((SEAT_TRACK_LEFT + SEAT_TRACK_RIGHT - size.x) * 0.5,
			base_top, size.x, size.y))
		return out
	var span: float = SEAT_TRACK_RIGHT - SEAT_TRACK_LEFT - size.x
	for i in range(total):
		var u: float = float(i) / float(total - 1)
		var arc: float = lift * (1.0 - pow(2.0 * u - 1.0, 2.0))
		out.append(Rect2(SEAT_TRACK_LEFT + span * u, base_top - arc, size.x, size.y))
	return out


# ---------------- 三面围坐（§3.8）----------------

# 顶席：正对桌面中线（卡心 = RING_CENTER.x），卡底停在席位带底之上 4px
static func side_seat_top_rect() -> Rect2:
	var size: Vector2 = SEAT_SIZE_BIG
	return Rect2(RING_CENTER.x - size.x * 0.5,
		SEAT_BAND_BOTTOM - SEAT_ARC_BOTTOM_PAD - size.y, size.x, size.y)


# 下排左席：内沿距环左极点 SIDE_SEAT_GAP（80..260 × 244..330）
static func side_seat_left_rect() -> Rect2:
	var size: Vector2 = SEAT_SIZE_BIG
	return Rect2(RING_LEFT - SIDE_SEAT_GAP - size.x, SIDE_SEAT_TOP, size.x, size.y)


# 下排右席：内沿距环右极点 SIDE_SEAT_GAP（874..1054 × 244..330），同时让开牌库堆 870
static func side_seat_right_rect() -> Rect2:
	var size: Vector2 = SEAT_SIZE_BIG
	return Rect2(RING_RIGHT + SIDE_SEAT_GAP, SIDE_SEAT_TOP, size.x, size.y)


# 上排左席（5 人以上才用）：与下排同一条竖线，卡底 182 = 席位带底 − 4（80..260 × 96..182）
static func side_seat_left_upper_rect() -> Rect2:
	var size: Vector2 = SEAT_SIZE_BIG
	return Rect2(RING_LEFT - SIDE_SEAT_GAP - size.x, SIDE_SEAT_UPPER_TOP, size.x, size.y)


# 上排右席（5 人以上才用）：874..1054 × 96..182
static func side_seat_right_upper_rect() -> Rect2:
	var size: Vector2 = SEAT_SIZE_BIG
	return Rect2(RING_RIGHT + SIDE_SEAT_GAP, SIDE_SEAT_UPPER_TOP, size.x, size.y)


# 顶排两张（n = 4 / 6）：两张大卡夹着桌面中线摆，中间留 SEAT_TOP_PAIR_GAP
# → 329..509 与 625..805（卡心 419 / 715，关于 567 镜像）
static func side_seat_top_pair() -> Array:
	var size: Vector2 = SEAT_SIZE_BIG
	var span: float = size.x * 2.0 + SEAT_TOP_PAIR_GAP
	var left: float = RING_CENTER.x - span * 0.5
	var top: float = SEAT_BAND_BOTTOM - SEAT_ARC_BOTTOM_PAD - size.y
	return [Rect2(left, top, size.x, size.y),
		Rect2(left + size.x + SEAT_TOP_PAIR_GAP, top, size.x, size.y)]


# 顶排三张（n = 7 满座）：三张**小卡** —— 180 宽的三张并排要 540 + 两个缝，
# 而顶排真正能用的只有 260..874（614），缝只剩 37 且会贴死两侧上排席；
# 104×3 + 2×92 = 496 正好，卡底仍钉在 182 上（319..423 + 515..619 + 711..815 × 130..182）
static func side_seat_top_trio() -> Array:
	var size: Vector2 = SEAT_SIZE_SMALL
	var span: float = size.x * 3.0 + SEAT_TOP_TRIO_GAP * 2.0
	var left: float = RING_CENTER.x - span * 0.5
	var top: float = SEAT_BAND_BOTTOM - SEAT_ARC_BOTTOM_PAD - size.y
	var out: Array = []
	for i in range(3):
		out.append(Rect2(left + (size.x + SEAT_TOP_TRIO_GAP) * float(i),
			top, size.x, size.y))
	return out


# 三面围坐（§3.8）：槽位按「左下 → 左上 → 顶左 → 顶中 → 顶右 → 右上 → 右下」固定，
# n 张就取前 n 个（所以每一档都关于 x = 567 严格镜像、出牌顺序顺时针）：
#   1 → 顶
#   2 → 左下 + 右下
#   3 → 左下 + 顶 + 右下
#   4 → 左下 + 顶排两张 + 右下
#   5 → 左下 + 左上 + 顶 + 右上 + 右下
#   6 → 左下 + 左上 + 顶排两张 + 右上 + 右下
#   7 → 左下 + 左上 + 顶排三张（小卡）+ 右上 + 右下
static func seat_around_rects(n: int) -> Array:
	var out: Array = []
	var total: int = clampi(n, 0, SEAT_AROUND_MAX)
	if total <= 0:
		return out
	var pair: Array = side_seat_top_pair()
	match total:
		1:
			out.append(side_seat_top_rect())
		2:
			out.append(side_seat_left_rect())
			out.append(side_seat_right_rect())
		3:
			out.append(side_seat_left_rect())
			out.append(side_seat_top_rect())
			out.append(side_seat_right_rect())
		4:
			out.append(side_seat_left_rect())
			out.append(pair[0])
			out.append(pair[1])
			out.append(side_seat_right_rect())
		5:
			out.append(side_seat_left_rect())
			out.append(side_seat_left_upper_rect())
			out.append(side_seat_top_rect())
			out.append(side_seat_right_upper_rect())
			out.append(side_seat_right_rect())
		6:
			out.append(side_seat_left_rect())
			out.append(side_seat_left_upper_rect())
			out.append(pair[0])
			out.append(pair[1])
			out.append(side_seat_right_upper_rect())
			out.append(side_seat_right_rect())
		_:
			var trio: Array = side_seat_top_trio()
			out.append(side_seat_left_rect())
			out.append(side_seat_left_upper_rect())
			out.append(trio[0])
			out.append(trio[1])
			out.append(trio[2])
			out.append(side_seat_right_upper_rect())
			out.append(side_seat_right_rect())
	return out



# 卡内元素按高度等比缩放（基准 104）；下限 0.5 防止缩成不可读
static func seat_scale(r: Rect2) -> float:
	if SEAT_BASE_H <= 0.0:
		return 1.0
	return clampf(r.size.y / SEAT_BASE_H, 0.5, 1.0)


# 字号不跟卡高等比缩（0.5 倍会把 13 号缩成 6 号，一个字都读不出来）：
# 用一条缓曲线，卡再小也只掉两成 —— 名字 13/12/12、手牌数 11/10/10、徽章 10/9/9。
static func seat_font_scale(s: float) -> float:
	return lerpf(0.80, 1.0, clampf(s, 0.0, 1.0))


# 一张卡内部的全部几何（绝对坐标，调用方直接摆节点）：
# 头像 / 名字 / 手牌数 / 牌背堆 / 徽章列 / 「轮到它」小圆点
# 几处下限是为 5~7 人的小卡（s = 0.5）准备的：12 号字的「名字」行墨高约 17px，
# 直接按 0.5 缩放会让「名字」和「手牌数」两行叠在一起；徽章同理（9 号字要塞进 5px 的框里）。
const SEAT_TEXT_MIN_ROW_H := 19.0      # 名字行 → 手牌数行的最小行距（13 号字墨高 18 + 1）
const SEAT_BADGE_SIZE_MIN := 10.0      # 徽章框最小宽（字号下限 9）
const SEAT_BADGE_STEP_MIN := 15.0      # 徽章最小行距（10 号字的 Label 墨高约 13，留 2px 缝）
const SEAT_COUNT_INK_MIN := 16.0       # 「手牌 N」行的墨高下限（11 号字 → 16）
const SEAT_PILE_MIN_GAP := 3.0         # 牌背堆顶距「手牌 N」行底的最小缝

static func seat_metrics(r: Rect2) -> Dictionary:
	var s: float = seat_scale(r)
	var fs: float = seat_font_scale(s)
	var text_w: float = maxf(40.0, r.size.x - (SEAT_NAME_POS.x + SEAT_TEXT_RIGHT_PAD) * s)
	var name_top: float = r.position.y + SEAT_NAME_POS.y * s
	var count_top: float = r.position.y + maxf(SEAT_COUNT_POS.y * s,
		SEAT_NAME_POS.y * s + SEAT_TEXT_MIN_ROW_H)
	# 牌背堆默认按 56·s 摆；卡压小之后（4 人档）那个位置会顶到「手牌 N」的文字上，
	# 所以再加一条「让过手牌数行」的下限（行高按 Label 的实际最小高算，不是按 18·s）。
	var pile_top: float = maxf(r.position.y + SEAT_PILE_POS.y * s,
		count_top + maxf(SEAT_COUNT_H * s, SEAT_COUNT_INK_MIN) + SEAT_PILE_MIN_GAP)
	var badge_w: float = maxf(SEAT_BADGE_SIZE * s, SEAT_BADGE_SIZE_MIN)
	return {
		"scale": s,
		"avatar_center": r.position + SEAT_AVATAR_C * s,
		"avatar_r": SEAT_AVATAR_R * s,
		"avatar_font": maxi(9, int(round(11.0 * fs))),
		"name_rect": Rect2(Vector2(r.position.x + SEAT_NAME_POS.x * s, name_top),
			Vector2(text_w, SEAT_NAME_H * s)),
		"name_font": maxi(9, int(round(SEAT_NAME_FONT * fs))),
		"count_rect": Rect2(Vector2(r.position.x + SEAT_COUNT_POS.x * s, count_top),
			Vector2(text_w, SEAT_COUNT_H * s)),
		"count_font": maxi(8, int(round(SEAT_COUNT_FONT * fs))),
		"pile_origin": Vector2(r.position.x + SEAT_PILE_POS.x * s, pile_top),
		"pile_card": SEAT_PILE_CARD * s,
		"pile_step": SEAT_PILE_STEP * s,
		"pile_visible": s >= SEAT_PILE_VISIBLE_MIN_SCALE,
		"badge_size": badge_w,
		# 单字右对齐：框左沿 = 卡右 − (右内缩 + 框宽)，框右沿 = 卡右 − 右内缩
		"badge_x": r.end.x - (SEAT_BADGE_FROM_RIGHT * s + badge_w),
		"badge_y0": r.position.y + SEAT_BADGE_TOP * s,
		"badge_step": maxf(SEAT_BADGE_STEP_MIN, SEAT_BADGE_STEP * s),
		"badge_font": maxi(8, int(round(SEAT_BADGE_FONT * fs))),
		"dot_center": r.position + SEAT_ACTIVE_DOT * s,
		"dot_r": maxf(SEAT_ACTIVE_DOT_R_MIN, SEAT_ACTIVE_DOT_R * s),
	}


# ---------------- 桌面底板内部（§1）----------------

static func table_frame() -> Rect2:
	return Rect2(TABLE_LEFT, TABLE_TOP, TABLE_W, TABLE_H)


# 内层虚线框：底板内缩 TABLE_INSET（纯装饰，由 ui/TableInner.gd 绘制）
static func table_inner() -> Rect2:
	return Rect2(TABLE_LEFT + TABLE_INSET, TABLE_TOP + TABLE_INSET,
		TABLE_W - TABLE_INSET * 2.0, TABLE_H - TABLE_INSET * 2.0)


# 周期表网格：内框 8 等分的 7 条竖线（x 坐标，自上到下贯穿内框）。
# 为什么是「等分」而不是固定 150 步距：内框宽 1092 不是 150 的整数倍，
# 定步距会在右端留出 42px 的窄条，看上去像漏画了一条线。
static func table_grid_x() -> Array:
	var out: Array = []
	var inner := table_inner()
	var step: float = inner.size.x / float(TABLE_GRID_COLS)
	for i in range(1, TABLE_GRID_COLS):
		out.append(inner.position.x + step * float(i))
	return out


# 副标题行：小卡行下面一行（10 号字），横向与出牌槽同一轴线（同一个 area）。
# §3.7 起牌型名是这一行的**第一段**（不再是上面那行 18 号大字）。
static func table_sub_rect() -> Rect2:
	var area := table_slot_area()
	return Rect2(area.position.x, area.end.y + TABLE_SUB_GAP, area.size.x, TABLE_SUB_H)


# 弃牌计数 chip：「牌库 N」正下方一行、右沿与内容行右端对齐。
# 只显示张数、不画牌面 —— 它是「本局一共弃了几张」的统计，不是弃牌堆（§3.2 口径）。
static func table_chip_rect() -> Rect2:
	var text := deck_pile_text_rect()
	return Rect2(TABLE_CONTENT_RIGHT - TABLE_CHIP_W, text.end.y + TABLE_CHIP_GAP,
		TABLE_CHIP_W, TABLE_CHIP_H)


# 小卡行的纵向位置：§3.7 起中央内容的第一行就是小卡（原先上面还有 26px 大字行）
static func table_row_top() -> float:
	return TABLE_CONTENT_TOP


# 出牌槽可用区：内容行左段，右端先给牌库堆让出 PILE_W + PILE_GAP
static func table_slot_area() -> Rect2:
	return Rect2(
		TABLE_CONTENT_LEFT,
		table_row_top(),
		TABLE_CONTENT_RIGHT - TABLE_CONTENT_LEFT - TABLE_PILE_W - TABLE_PILE_GAP,
		MINI_H)


# 牌库堆外包框（§3.3 三叠）：从最靠左上的那张的左上角，到前牌的右下角。
# 前牌仍与前排小卡行居中对齐（y 与 §3.2 的单张完全相同），后两张只往**左上**长 ——
# 这样「加厚」不会把手牌带 / chip / 副标题全往下推。
static func deck_pile_rect() -> Rect2:
	var grow: float = TABLE_PILE_STEP * float(TABLE_PILE_DEPTH - 1)
	return Rect2(
		TABLE_CONTENT_RIGHT - TABLE_PILE_W,
		table_row_top() + (MINI_H - TABLE_PILE_FACE_H) * 0.5 - grow,
		TABLE_PILE_W,
		TABLE_PILE_H)


# 三叠里的第 i 张（0 = 最底下那张，TABLE_PILE_DEPTH - 1 = 前牌）：
# 每张都是 FACE_W × FACE_H，各往右下错 STEP；画的时候按 i 升序加子节点（后加的画在上面）。
static func deck_pile_layer_rect(i: int) -> Rect2:
	var k: int = clampi(i, 0, TABLE_PILE_DEPTH - 1)
	return Rect2(
		deck_pile_rect().position + Vector2(TABLE_PILE_STEP, TABLE_PILE_STEP) * float(k),
		Vector2(TABLE_PILE_FACE_W, TABLE_PILE_FACE_H))


# 前牌：整叠里最靠前（也最靠右下）的那张。数字原来压在这张上，§3.3 起挪到堆下面。
static func deck_pile_face_rect() -> Rect2:
	return deck_pile_layer_rect(TABLE_PILE_DEPTH - 1)


# 「牌库 N」：牌库堆正下方一行 10 号字，与弃牌 chip 同列同宽（右沿同为 TABLE_CONTENT_RIGHT）
static func deck_pile_text_rect() -> Rect2:
	return Rect2(
		TABLE_CONTENT_RIGHT - TABLE_PILE_TEXT_W,
		deck_pile_rect().end.y + TABLE_PILE_TEXT_GAP,
		TABLE_PILE_TEXT_W,
		TABLE_PILE_TEXT_H)


# 中央内容整块（§3.7：小卡行 + 副标题行，横向到牌库堆右沿）：
# 教程第 2 步的高亮框用它 —— 不能再用整张底板，底板现在把席位卡和日志抽屉都包进去了，
# 圈整块等于圈全屏。§3.3 起纵向也要把右侧的「牌库 N」/ 弃牌 chip 包进来（它们比副标题低 2px）。
static func table_content_rect() -> Rect2:
	var area := table_slot_area()
	var bottom: float = maxf(table_sub_rect().end.y, table_chip_rect().end.y)
	return Rect2(area.position.x, TABLE_CONTENT_TOP,
		TABLE_CONTENT_RIGHT - area.position.x, bottom - TABLE_CONTENT_TOP)


static func tutorial_band() -> Rect2:
	return Rect2(TUTORIAL_LEFT, TUTORIAL_TOP, TUTORIAL_W, TUTORIAL_H)


# 模式 / 补充规则窄条：非标准局 / 有补充规则才有内容，其余情况整块隐藏（零噪音）
static func mode_strip_rect() -> Rect2:
	return Rect2(MODE_STRIP_LEFT, MODE_STRIP_TOP,
		MODE_STRIP_RIGHT - MODE_STRIP_LEFT, MODE_STRIP_H)


# 一行的间距：牌少时用 MINI_STEP_MAX，牌多时压缩到刚好排满可用区
static func table_slot_step(n: int) -> float:
	if n <= 1:
		return 0.0
	return minf(MINI_STEP_MAX, (table_slot_area().size.x - MINI_W) / float(n - 1))


# 出牌槽：n 张牌在可用区内水平居中，返回每张卡的矩形（顺序即左 → 右）
static func table_slot_rects(n: int) -> Array:
	var out: Array = []
	if n <= 0:
		return out
	var area := table_slot_area()
	var step := table_slot_step(n)
	var row_w: float = MINI_W + step * float(n - 1)
	var x0: float = area.position.x + maxf(0.0, (area.size.x - row_w) * 0.5)
	for i in range(n):
		out.append(Rect2(x0 + step * float(i), area.position.y, MINI_W, MINI_H))
	return out


# 操作面板列：下沿固定 ACTION_BOTTOM，向上生长（行数由内容决定）
static func action_column(h: float) -> Rect2:
	return Rect2(ACTION_LEFT, ACTION_BOTTOM - h, ACTION_W, h)


# 日志抽屉：下沿固定 LOG_BOTTOM，向上生长（折叠 / 展开只差高度）
static func log_drawer(h: float) -> Rect2:
	return Rect2(LOG_LEFT, LOG_BOTTOM - h, LOG_W, h)


# 抽屉最大可用高度：顶边不低于 LOG_TOP_MIN
static func log_drawer_max_h() -> float:
	return LOG_BOTTOM - LOG_TOP_MIN


# 操作面板最大可用高度：顶边不低于 ACTION_TOP_MIN
static func action_column_max_h() -> float:
	return ACTION_BOTTOM - ACTION_TOP_MIN


# ---------------- 自检：带顺序 + 不重叠 ----------------
# verify_layout 直接调它；返回空数组 = 布局自洽，否则每项是一条人话错误。
static func band_violations() -> Array:
	var out: Array = []
	var status := status_band()
	var board := board_band()
	var hand := hand_band()
	var hint := hint_strip()
	if status.end.y > board.position.y:
		out.append("状态栏底 %.0f 越过牌桌顶 %.0f" % [status.end.y, board.position.y])
	if board.end.y > hand.position.y:
		out.append("牌桌底 %.0f 压到手牌带顶 %.0f" % [board.end.y, hand.position.y])
	if hand.end.y > CANVAS_H + 0.01:
		out.append("手牌带底 %.0f 出画布 %.0f" % [hand.end.y, CANVAS_H])
	if hint.end.y > board.end.y:
		out.append("提示条底 %.0f 越过牌桌底 %.0f" % [hint.end.y, board.end.y])
	# 提示条与日志抽屉 / 操作面板列必须横向让开，三者同处 430..470 这一条
	var log_w := LOG_W
	if HINT_LEFT < LOG_LEFT + log_w:
		out.append("提示条左 %.0f 压到日志抽屉右 %.0f" % [HINT_LEFT, LOG_LEFT + log_w])
	if HINT_RIGHT > ACTION_LEFT:
		out.append("提示条右 %.0f 压到操作面板列左 %.0f" % [HINT_RIGHT, ACTION_LEFT])
	if ACTION_BOTTOM > HAND_BOTTOM:
		out.append("操作面板列底 %.0f 越过手牌带底 %.0f" % [ACTION_BOTTOM, HAND_BOTTOM])
	if ACTION_TOP_MIN < board.position.y:
		out.append("操作面板列顶下限 %.0f 高过牌桌顶 %.0f" % [ACTION_TOP_MIN, board.position.y])
	if LOG_TOP_MIN < board.position.y:
		out.append("日志抽屉顶下限 %.0f 高过牌桌顶 %.0f" % [LOG_TOP_MIN, board.position.y])
	var hlb := hand_label_band()
	if hlb.end.y > hand.position.y:
		out.append("手牌小标题底 %.0f 压到手牌带顶 %.0f" % [hlb.end.y, hand.position.y])
	if LOG_BOTTOM > hlb.position.y:
		out.append("日志抽屉下沿 %.0f 盖住手牌小标题顶 %.0f" % [LOG_BOTTOM, hlb.position.y])
	if ACTION_RIGHT > CANVAS_W:
		out.append("操作面板列右 %.0f 出画布 %.0f" % [ACTION_RIGHT, CANVAS_W])
	# ---- 桌面底板（§1）：铺满牌桌带，四条边各自对齐一个邻居 ----
	# 语义已从「让开四邻」翻转为「托住桌内三块」：底板是背景层里的桌面，
	# 席位卡 / 日志抽屉 / 提示条 / 操作按钮全部浮在它上面（谁盖谁由树序决定）。
	var table := table_frame()
	if not board.encloses(table):
		out.append("桌面底板 %s 不在牌桌带 %s 内" % [str(table), str(board)])
	if not is_equal_approx(TABLE_LEFT, HAND_LEFT):
		out.append("桌面底板左 %.0f 与手牌带左 %.0f 不在一条竖线上" % [TABLE_LEFT, HAND_LEFT])
	if not is_equal_approx(TABLE_RIGHT, MODE_STRIP_RIGHT):
		out.append("桌面底板右 %.0f 与模式窄条 / toast 右沿 %.0f 不在一条竖线上"
			% [TABLE_RIGHT, MODE_STRIP_RIGHT])
	if TABLE_TOP <= status.end.y:
		out.append("桌面底板顶 %.0f 顶到状态栏底 %.0f" % [TABLE_TOP, status.end.y])
	if TABLE_BOTTOM > hlb.position.y:
		out.append("桌面底板底 %.0f 盖住「我的手牌:」顶 %.0f" % [TABLE_BOTTOM, hlb.position.y])
	for pair in [
			["日志抽屉最高形态", Rect2(LOG_LEFT, LOG_TOP_MIN, LOG_W, LOG_BOTTOM - LOG_TOP_MIN)],
			["提示条", hint]]:
		if not table.encloses(pair[1]):
			out.append("%s %s 出了桌面底板 %s" % [pair[0], str(pair[1]), str(table)])
	# 席位卡不能拿「带」来量：带从 62 起跑（上让状态栏），底板从 68 起 —— 要量的是卡本身
	for n in [1, 4, 5, 7]:
		for sr in seat_rects(n):
			if not table.encloses(sr):
				out.append("%d 人局席位卡 %s 出了桌面底板 %s" % [n, str(sr), str(table)])
	# 内层虚线框：在底板里，且把整块中央内容包住（虚线不许穿过卡片）
	var inner := table_inner()
	if not table.encloses(inner):
		out.append("内层虚线框 %s 出了桌面底板 %s" % [str(inner), str(table)])
	if not inner.encloses(table_content_rect()):
		out.append("中央内容 %s 出了内层虚线框 %s"
			% [str(table_content_rect()), str(inner)])
	# 周期表网格：7 条竖线等距、都落在内框里（多一条少一条都是画歪）
	var grid: Array = table_grid_x()
	if grid.size() != TABLE_GRID_COLS - 1:
		out.append("周期表网格 %d 条线（应为 %d）" % [grid.size(), TABLE_GRID_COLS - 1])
	else:
		var gstep: float = inner.size.x / float(TABLE_GRID_COLS)
		for i in range(grid.size()):
			var gx: float = float(grid[i])
			if gx <= inner.position.x or gx >= inner.end.x:
				out.append("周期表网格第 %d 条 x %.0f 出了内框 %s" % [i + 1, gx, str(inner)])
			elif not is_equal_approx(gx - inner.position.x, gstep * float(i + 1)):
				out.append("周期表网格第 %d 条 x %.0f 不是等分位置" % [i + 1, gx])
	# 中央内容四块（§3.7）：出牌槽 / 副标题 / 牌库堆 / 弃牌 chip ——
	# 都在底板内、按 y 顺序排开、互不相交（18 号大字行已删除）
	var slots := table_slot_area()
	var sub := table_sub_rect()
	var pile := deck_pile_rect()
	var chip := table_chip_rect()
	for pair in [["出牌槽", slots], ["副标题", sub],
			["牌库堆", pile], ["弃牌 chip", chip]]:
		if not table.encloses(pair[1]):
			out.append("%s %s 出了桌面底板 %s" % [pair[0], str(pair[1]), str(table)])
	if slots.end.y > sub.position.y:
		out.append("出牌槽底 %.0f 压到副标题顶 %.0f" % [slots.end.y, sub.position.y])
	if slots.end.x > pile.position.x:
		out.append("出牌槽右 %.0f 压到牌库堆左 %.0f" % [slots.end.x, pile.position.x])
	if pile.end.x > ACTION_LEFT:
		out.append("牌库堆右 %.0f 压到操作面板列左 %.0f" % [pile.end.x, ACTION_LEFT])
	# 副标题 + chip：小卡行底 377 → 提示条顶 426 之间只有 49px，
	# 副标题占 377..400、chip 占 364..384，两者横向分开（320..814 / 818..870）
	if sub.end.y > hint.position.y:
		out.append("副标题底 %.0f 压到提示条顶 %.0f" % [sub.end.y, hint.position.y])
	if chip.position.y < pile.end.y:
		out.append("弃牌 chip 顶 %.0f 叠到牌库堆底 %.0f" % [chip.position.y, pile.end.y])
	if chip.end.y > hint.position.y:
		out.append("弃牌 chip 底 %.0f 压到提示条顶 %.0f" % [chip.end.y, hint.position.y])
	if chip.intersects(sub):
		out.append("弃牌 chip %s 压到副标题 %s" % [str(chip), str(sub)])
	# §3.3 牌库三叠 + 「牌库 N」：外包框必须包住前牌；小标题与 chip 同列、上下排开、都不压提示条
	var pile_text := deck_pile_text_rect()
	if not pile.encloses(deck_pile_face_rect()):
		out.append("牌库堆外包框 %s 没包住前牌 %s" % [str(pile), str(deck_pile_face_rect())])
	if not is_equal_approx(pile_text.end.x, chip.end.x):
		out.append("「牌库 N」右 %.0f ≠ 弃牌 chip 右 %.0f（应同列）"
			% [pile_text.end.x, chip.end.x])
	if not table.encloses(pile_text):
		out.append("「牌库 N」%s 出了桌面底板 %s" % [str(pile_text), str(table)])
	if pile_text.end.y > chip.position.y:
		out.append("「牌库 N」底 %.0f 压到弃牌 chip 顶 %.0f"
			% [pile_text.end.y, chip.position.y])
	if pile_text.end.y > hint.position.y:
		out.append("「牌库 N」底 %.0f 压到提示条顶 %.0f" % [pile_text.end.y, hint.position.y])
	# ---- 状态栏三行（§9）：都在状态栏里、左到右不交叠、不顶到工具按钮簇 ----
	var turn := status_turn_rect()
	var owner := status_owner_rect()
	var dir := status_dir_rect()
	if not status.encloses(turn):
		out.append("状态栏第一行 %s 出了状态栏 %s" % [str(turn), str(status)])
	for pair in [["牌权", owner], ["出牌方向", dir]]:
		if not status.encloses(pair[1]):
			out.append("状态栏「%s」%s 出了状态栏 %s" % [pair[0], str(pair[1]), str(status)])
	if turn.end.x > STATUS_TEXT_RIGHT + 0.01:
		out.append("状态栏第一行右 %.0f 顶到工具按钮簇左 %.0f" % [turn.end.x, STATUS_TEXT_RIGHT])
	if dir.end.x > STATUS_TEXT_RIGHT + 0.01:
		out.append("出牌方向右 %.0f 顶到工具按钮簇左 %.0f" % [dir.end.x, STATUS_TEXT_RIGHT])
	if turn.end.y > owner.position.y:
		out.append("状态栏第一行底 %.0f 压到牌权行顶 %.0f" % [turn.end.y, owner.position.y])
	if owner.end.x > dir.position.x:
		out.append("牌权行右 %.0f 压到出牌方向左 %.0f" % [owner.end.x, dir.position.x])
	# ---- 出牌方向环（§7 / §3.8 环 = 桌面）----
	# 四条规矩：① 环在底板内；② 环把中央内容整块包住（一手牌落在桌面上）；
	# ③ 四面各让开一个硬邻居（左抽屉 312 / 右 toast-窄条 824 / 上席位带底 186 / 下提示条 426）；
	# ④ 圆心 / 半径与四条边自洽。
	var ring := ring_rect()
	if not table.encloses(ring):
		out.append("方向环 %s 不在桌面底板 %s 内" % [str(ring), str(table)])
	if ring.position.x <= LOG_LEFT + LOG_W:
		out.append("方向环左 %.0f 压到日志抽屉右 %.0f" % [ring.position.x, LOG_LEFT + LOG_W])
	if ring.end.x >= MODE_STRIP_LEFT:
		out.append("方向环右 %.0f 压到警告 toast / 模式窄条左 %.0f"
			% [ring.end.x, MODE_STRIP_LEFT])
	if ring.position.y < SEAT_BAND_BOTTOM:
		out.append("方向环顶 %.0f 越过席位卡带底 %.0f（对手的卡要坐在桌沿上）"
			% [ring.position.y, SEAT_BAND_BOTTOM])
	if not ring.encloses(table_slot_area().merge(table_sub_rect())):
		out.append("中央内容 %s 没落在桌面 %s 里"
			% [str(table_slot_area().merge(table_sub_rect())), str(ring)])
	if ring.size.x <= table_slot_area().size.x or ring.size.y <= table_content_rect().size.y:
		out.append("桌面 %s 不比一手牌大（出牌行 %.0f × 内容高 %.0f）"
			% [str(ring), table_slot_area().size.x, table_content_rect().size.y])
	if not is_equal_approx(RING_CENTER.x, (ring.position.x + ring.end.x) * 0.5):
		out.append("方向环圆心 x %.0f ≠ 四边中线 %.0f"
			% [RING_CENTER.x, (ring.position.x + ring.end.x) * 0.5])
	if not is_equal_approx(RING_CENTER.y, (ring.position.y + ring.end.y) * 0.5):
		out.append("方向环圆心 y %.0f ≠ 四边中线 %.0f"
			% [RING_CENTER.y, (ring.position.y + ring.end.y) * 0.5])
	if not is_equal_approx(RING_CENTER.x, ring.position.x + RING_RX):
		out.append("方向环圆心 x %.0f ≠ 左沿 %.0f + rx %.0f"
			% [RING_CENTER.x, ring.position.x, RING_RX])
	if not is_equal_approx(RING_CENTER.y, ring.position.y + RING_RY):
		out.append("方向环圆心 y %.0f ≠ 顶 %.0f + ry %.0f"
			% [RING_CENTER.y, ring.position.y, RING_RY])
	if ring.end.y >= HINT_BOTTOM - HINT_H:
		out.append("方向环底 %.0f 压到提示条顶 %.0f" % [ring.end.y, HINT_BOTTOM - HINT_H])
	# 两个极点（箭头所在处）落在席位卡带之下、提示条之上，箭头才不会被盖住
	for deg in [0.0, 180.0]:
		var p := ring_point(deg)
		if p.y < SEAT_BAND_BOTTOM or p.y > HINT_BOTTOM - HINT_H:
			out.append("方向环极点 y %.0f 出了席位带底 %.0f .. 提示条顶 %.0f"
				% [p.y, SEAT_BAND_BOTTOM, HINT_BOTTOM - HINT_H])
	# 环的箭头不外扩（三角形三点都在环外半个箭头长之内）
	for deg in [0.0, 180.0]:
		for v in ring_arrow(deg, true):
			if v.x < ring.position.x - RING_ARROW_HALF_W or v.x > ring.end.x + RING_ARROW_HALF_W:
				out.append("方向环箭头 x %.0f 外扩出环 %s" % [v.x, str(ring)])
				break
	# ---- 席位卡（§2 / §3.7）：1~7 张沿一道上凸弧等分，张张落在 44..816 × 62..186 带里 ----
	for n in [1, 2, 3, 4, 5, 6, 7]:
		var seats := seat_rects(n)
		if seats.size() != n:
			out.append("席位卡：%d 个人机只排出 %d 张卡" % [n, seats.size()])
			continue
		for i in range(seats.size()):
			var sr: Rect2 = seats[i]
			if sr.position.x < SEAT_BAND_LEFT or sr.end.x > SEAT_BAND_RIGHT:
				out.append("席位卡 #%d x %.0f..%.0f 出了 16..824（压警告 toast / 出画布）"
					% [i + 1, sr.position.x, sr.end.x])
			if sr.position.y < board.position.y:
				out.append("席位卡 #%d 顶 %.0f 顶到牌桌带顶 %.0f"
					% [i + 1, sr.position.y, board.position.y])
			# 不分行：每张卡底都必须停在日志抽屉 / 教程文本顶 186 之上
			if sr.end.y > SEAT_BAND_BOTTOM:
				out.append("席位卡 #%d 底 %.0f 压到抽屉 / 教程文本顶 %.0f"
					% [i + 1, sr.end.y, SEAT_BAND_BOTTOM])
			if sr.intersects(hint_strip()):
				out.append("席位卡 #%d %s 压到提示条" % [i + 1, str(sr)])
			# §1 起席位卡坐在桌面底板上（底板顶 68）：三档卡的最高边是 72，仍在板内
			if sr.position.y < TABLE_TOP or sr.end.y > TABLE_BOTTOM:
				out.append("席位卡 #%d y %.0f..%.0f 出了桌面底板 %.0f..%.0f"
					% [i + 1, sr.position.y, sr.end.y, TABLE_TOP, TABLE_BOTTOM])
			# 一行排开：左右相邻两张不许叠（7 张时缝只有 7.3px，最容易挤到一起）
			if i > 0 and sr.intersects(seats[i - 1]):
				out.append("席位卡 #%d %s 与左边一张 %s 重叠"
					% [i + 1, str(sr), str(seats[i - 1])])
	# 1~3 张大卡不许压教程文本带（第零关就是 3 人局 = 2 个人机）
	for n in [1, 2, 3]:
		for sr in seat_rects(n):
			if sr.intersects(tutorial_band()):
				out.append("席位卡 %s 压到教程文本带 %s" % [str(sr), str(tutorial_band())])
	# ---- 三面围坐（§3.8）：1~7 个人机围着桌面坐 ----
	# 这是**第二套排法**，与上面的弧位并存：弧位管「教程期回退 / 8 人机以上（不会出现）」，
	# 围坐位管「教程文本不在场的 1~7 人局」。两套都由 seat_rects(n, around) 一个入口给。
	# 槽位只有 7 个（SEAT_AROUND_MAX），每一档都是「取前 n 个槽 + 关于 567 镜像」，所以这里
	# 同时断言：尺寸档（满座顶排三张是小卡）/ 槽位单一真源 / 不叠 / 镜像 / 极角单调。
	var around_slots: Array = [side_seat_left_rect(), side_seat_left_upper_rect(),
		side_seat_top_rect(), side_seat_right_upper_rect(), side_seat_right_rect()]
	around_slots.append_array(side_seat_top_pair())
	around_slots.append_array(side_seat_top_trio())
	for n in range(1, SEAT_AROUND_MAX + 1):
		var around: Array = seat_around_rects(n)
		if around.size() != n:
			out.append("围坐位：%d 个人机排出 %d 张卡" % [n, around.size()])
			continue
		for i in range(around.size()):
			var sr: Rect2 = around[i]
			# 尺寸档：n ≤ 6 全是大卡；n = 7 顶排三张（下标 2 / 3 / 4）压到小卡
			var want: Vector2 = SEAT_SIZE_SMALL if (n == 7 and i >= 2 and i <= 4) else SEAT_SIZE_BIG
			if not sr.size.is_equal_approx(want):
				out.append("围坐位 %d 人 #%d 尺寸 %s ≠ %s" % [n, i + 1, str(sr.size), str(want)])
			var known := false
			for slot in around_slots:
				if sr.is_equal_approx(slot):
					known = true
			if not known:
				out.append("围坐位 %d 人 #%d %s 不是任何槽位" % [n, i + 1, str(sr)])
			if not table.encloses(sr):
				out.append("围坐位 %d 人 #%d %s 出了桌面底板 %s"
					% [n, i + 1, str(sr), str(table)])
			# 顶带（顶排 / 上排侧席，卡底 182）不许下探到 186 —— 那是抽屉 / 教程文本带的顶。
			# 下排侧席 244..330 是**刻意**坐到带底之外的（教程期由 _around_ok 挡掉，不进围坐位）。
			if sr.end.y <= SIDE_SEAT_TOP:
				if sr.end.y > SEAT_BAND_BOTTOM:
					out.append("围坐位 %d 人 #%d 顶带卡底 %.0f 压到抽屉 / 教程文本顶 %.0f"
						% [n, i + 1, sr.end.y, SEAT_BAND_BOTTOM])
				if sr.intersects(tutorial_band()):
					out.append("围坐位 %d 人 #%d 顶带卡 %s 压到教程文本带 %s"
						% [n, i + 1, str(sr), str(tutorial_band())])
			if sr.intersects(hint_strip()):
				out.append("围坐位 %d 人 #%d %s 压到提示条" % [n, i + 1, str(sr)])
			# 按出牌顺序相邻的两张不许叠（满座时顶排缝只有 92、顶排与上排侧席缝 59）
			if i > 0 and sr.intersects(around[i - 1]):
				out.append("围坐位 %d 人 #%d %s 与前一张 %s 重叠"
					% [n, i + 1, str(sr), str(around[i - 1])])
		# 关于桌面中线镜像：第 i 张与第 n − 1 − i 张卡心之和 = 567 × 2（中间那张自己配自己）
		for i in range(around.size()):
			var mirror: Rect2 = around[around.size() - 1 - i]
			if not is_equal_approx(around[i].get_center().x + mirror.get_center().x,
					RING_CENTER.x * 2.0):
				out.append("围坐位 %d 人 #%d / #%d 没关于桌面中线镜像"
					% [n, i + 1, around.size() - i])
		# 出牌顺序 = 顺时针：以桌面圆心 (567,294) 为极点，极角必须严格递减
		for i in range(1, around.size()):
			var prev_c: Vector2 = around[i - 1].get_center()
			var cur_c: Vector2 = around[i].get_center()
			var a0: float = atan2(RING_CENTER.y - prev_c.y, prev_c.x - RING_CENTER.x)
			var a1: float = atan2(RING_CENTER.y - cur_c.y, cur_c.x - RING_CENTER.x)
			if a1 >= a0 - 0.0001:
				out.append("围坐位 %d 人 #%d（%.1f°）没比 #%d（%.1f°）更顺时针"
					% [n, i + 1, rad_to_deg(a1), i, rad_to_deg(a0)])
	# 侧席下排 / 上排：内沿 56、上排与下排同一条竖线、上排卡底 182、两排互不相交
	var lower_l := side_seat_left_rect()
	var lower_r := side_seat_right_rect()
	var upper_l := side_seat_left_upper_rect()
	var upper_r := side_seat_right_upper_rect()
	if lower_l.end.x > RING_LEFT + 0.01:
		out.append("左席右 %.0f 压到桌面左极点 %.0f" % [lower_l.end.x, RING_LEFT])
	if not is_equal_approx(RING_LEFT - lower_l.end.x, SIDE_SEAT_GAP):
		out.append("左席内沿 %.0f 距桌面左极点 %.0f ≠ SIDE_SEAT_GAP %.0f"
			% [lower_l.end.x, RING_LEFT, SIDE_SEAT_GAP])
	if lower_l.position.x < SEAT_BAND_LEFT:
		out.append("左席左 %.0f 出画布 %.0f" % [lower_l.position.x, SEAT_BAND_LEFT])
	if lower_r.position.x < RING_RIGHT - 0.01:
		out.append("右席左 %.0f 压到桌面右极点 %.0f" % [lower_r.position.x, RING_RIGHT])
	if not is_equal_approx(lower_r.position.x - RING_RIGHT, SIDE_SEAT_GAP):
		out.append("右席内沿 %.0f 距桌面右极点 %.0f ≠ SIDE_SEAT_GAP %.0f"
			% [lower_r.position.x, RING_RIGHT, SIDE_SEAT_GAP])
	if lower_r.position.x < deck_pile_rect().end.x:
		out.append("右席左 %.0f 压到牌库堆右 %.0f"
			% [lower_r.position.x, deck_pile_rect().end.x])
	if lower_r.end.x > TABLE_RIGHT:
		out.append("右席右 %.0f 出桌面底板右 %.0f" % [lower_r.end.x, TABLE_RIGHT])
	# 左右镜像：两张卡心的中点 = 桌面中线（坐一圈的那两张必须对称）
	if not is_equal_approx(lower_l.get_center().x + lower_r.get_center().x,
			RING_CENTER.x * 2.0):
		out.append("侧席没关于桌面中线镜像（心 %.0f / %.0f，中线 %.0f）"
			% [lower_l.get_center().x, lower_r.get_center().x, RING_CENTER.x])
	for pair in [["下排左席", lower_l], ["下排右席", lower_r]]:
		if pair[1].position.y < MODE_STRIP_TOP + MODE_STRIP_H:
			out.append("%s顶 %.0f 压到模式窄条底 %.0f"
				% [pair[0], pair[1].position.y, MODE_STRIP_TOP + MODE_STRIP_H])
		# 侧席底 330 落在 ACTION_TOP_MIN(300) 与真实最高面板顶 348 之间：
		# 这里用 ACTION_TOP_REAL 断言（ACTION_TOP_MIN 是「别顶到标题」的下限，不是这条）
		if pair[1].end.y > ACTION_TOP_REAL - 12.0:
			out.append("%s底 %.0f 压到操作面板列（实际最高顶 %.0f − 12）"
				% [pair[0], pair[1].end.y, ACTION_TOP_REAL])
		if not is_equal_approx(pair[1].position.y, SIDE_SEAT_TOP):
			out.append("%s顶 %.0f ≠ SIDE_SEAT_TOP %.0f"
				% [pair[0], pair[1].position.y, SIDE_SEAT_TOP])
	if not is_equal_approx(upper_l.position.x, lower_l.position.x) \
			or not is_equal_approx(upper_r.position.x, lower_r.position.x):
		out.append("侧席上排与下排不在同一条竖线上（%.0f / %.0f）"
			% [upper_l.position.x, lower_l.position.x])
	if not is_equal_approx(upper_l.end.y, SEAT_BAND_BOTTOM - SEAT_ARC_BOTTOM_PAD) \
			or not is_equal_approx(upper_r.end.y, SEAT_BAND_BOTTOM - SEAT_ARC_BOTTOM_PAD):
		out.append("侧席上排卡底 %.0f / %.0f ≠ 席位带底 − 4（%.0f）"
			% [upper_l.end.y, upper_r.end.y, SEAT_BAND_BOTTOM - SEAT_ARC_BOTTOM_PAD])
	if upper_l.intersects(lower_l) or upper_r.intersects(lower_r):
		out.append("侧席上排与下排重叠")
	# 顶席（正对中线那张）：卡心 = 567、卡底 ≤ 186、与教程文本带不相交
	var top_seat := side_seat_top_rect()
	if not is_equal_approx(top_seat.get_center().x, RING_CENTER.x):
		out.append("顶席卡心 x %.0f ≠ 桌面中线 %.0f"
			% [top_seat.get_center().x, RING_CENTER.x])
	if top_seat.end.y > SEAT_BAND_BOTTOM:
		out.append("顶席底 %.0f 压到席位带底 %.0f" % [top_seat.end.y, SEAT_BAND_BOTTOM])
	if top_seat.position.y < TABLE_TOP:
		out.append("顶席顶 %.0f 顶到桌面底板顶 %.0f" % [top_seat.position.y, TABLE_TOP])
	if top_seat.intersects(tutorial_band()):
		out.append("顶席 %s 压到教程文本带 %s" % [str(top_seat), str(tutorial_band())])
	# 唯一入口 + 降级：seat_rects(n, true) 一次给够 n 张；8 个人机（不会出现）退回弧位
	for n in range(1, SEAT_AROUND_MAX + 1):
		if seat_rects(n, true).size() != n:
			out.append("seat_rects(%d, true) 排出 %d 张（应为 %d）"
				% [n, seat_rects(n, true).size(), n])
	var over_around: Array = seat_rects(SEAT_AROUND_MAX + 1, true)
	var over_arc: Array = seat_rects(SEAT_AROUND_MAX + 1)
	if over_around.size() != over_arc.size():
		out.append("8 个人机没退回弧位（%d 张 ≠ %d 张）"
			% [over_around.size(), over_arc.size()])
	elif not over_around.is_empty() and not Rect2(over_around[0]).is_equal_approx(over_arc[0]):
		out.append("8 个人机没退回弧位（围坐位只到 %d 人）" % SEAT_AROUND_MAX)
	# 卡内元素不越卡（头像 / 名字 / 手牌数 / 牌背堆 / 徽章 / 圆点）——
	# 弧位与围坐位都量（围坐位 n ≤ 6 是同一档 180×86，n = 7 顶排三张是小卡，seat_metrics 自动换档）
	for n in [1, 2, 3, 4, 5, 6, 7]:
		var variants: Array = [seat_rects(n), seat_around_rects(n)]
		for seat_set in variants:
			for sr in seat_set:
				var m := seat_metrics(sr)
				if not sr.encloses(Rect2(m["name_rect"])):
					out.append("席位卡名字行 %s 出了卡 %s" % [str(m["name_rect"]), str(sr)])
				if not sr.encloses(Rect2(m["count_rect"])):
					out.append("席位卡手牌数 %s 出了卡 %s" % [str(m["count_rect"]), str(sr)])
				var dot: Vector2 = m["dot_center"]
				if not sr.has_point(dot) and not sr.grow(1.0).has_point(dot):
					out.append("席位卡行动圆点 %s 出了卡 %s" % [str(dot), str(sr)])
				if bool(m["pile_visible"]):
					var pile_last: Vector2 = m["pile_origin"] + Vector2(
						m["pile_step"] * float(SEAT_PILE_COUNT - 1), 0.0) + Vector2(m["pile_card"])
					if pile_last.x > sr.end.x + 0.01 or pile_last.y > sr.end.y + 0.01:
						out.append("席位卡牌背堆右下角 %s 出了卡 %s" % [str(pile_last), str(sr)])
	# ---- 模式 / 补充规则窄条（§11）：右栏上部，上让警告 toast、下让中央内容 / 操作面板列 ----
	var strip := mode_strip_rect()
	if not board.encloses(strip):
		out.append("模式窄条 %s 不在牌桌带 %s 内" % [str(strip), str(board)])
	if strip.end.x > CANVAS_W:
		out.append("模式窄条右 %.0f 出画布 %.0f" % [strip.end.x, CANVAS_W])
	if strip.position.y < WARNING_TOAST_BOTTOM:
		out.append("模式窄条顶 %.0f 压到警告 toast 底 %.0f"
			% [strip.position.y, WARNING_TOAST_BOTTOM])
	# §1 起窄条坐在桌面底板上（底板 68..466），所以不再「让开牌桌框」，
	# 只需让开中央内容（顶 290）与操作面板列（顶下限 300）
	if not table.encloses(strip):
		out.append("模式窄条 %s 出了桌面底板 %s" % [str(strip), str(table)])
	if strip.end.y > TABLE_CONTENT_TOP:
		out.append("模式窄条底 %.0f 压到中央内容顶 %.0f" % [strip.end.y, TABLE_CONTENT_TOP])
	if strip.end.y > ACTION_TOP_MIN:
		out.append("模式窄条底 %.0f 压到操作面板列顶下限 %.0f"
			% [strip.end.y, ACTION_TOP_MIN])
	if strip.position.x < LOG_LEFT + LOG_W:
		out.append("模式窄条左 %.0f 压到日志抽屉右 %.0f"
			% [strip.position.x, LOG_LEFT + LOG_W])
	if not is_equal_approx(strip.position.x, SEAT_BAND_RIGHT):
		out.append("模式窄条左 %.0f 与席位卡带右沿 %.0f 不在一条竖线上"
			% [strip.position.x, SEAT_BAND_RIGHT])
	return out

