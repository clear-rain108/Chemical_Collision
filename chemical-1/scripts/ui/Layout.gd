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
#   y 290 .. 404   中央内容    （标题文案 + 出牌槽 + 牌库堆；左让抽屉、右让操作面板列）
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

# ---- 出牌方向环（§7；§3.6-c 起是「上一手取景环」）----
# 环不再绕整张桌子，而是**框住中央那一手**：与出牌行 / 大字 / 副标题同一轴线，
# 「上一手」看起来就被环托在焦点上。四条边 = (出牌行 ∪ 副标题行) 内缩 RING_SLOT_INSET：
#   横向 320..814 → 324..810（rx = 243，cx = 567 = 出牌行中心）；
#   纵向 313..426（出牌槽 313..403 + 副标题 403..426）→ 317..422（ry = 52.5，cy = 369.5）。
# 弧顶 317 在席位带底 186 之下、弧底 422 在提示条顶 426 之上，整环仍在底板里。
# 旧值是「避日志抽屉 312 / 避操作列 890」反推的整桌环（598,282 / 268 / 92）——
# 那个环与出牌行毫无几何关系，牌看上去浮在环的左上方（偏左 31、偏上 76）。
const RING_SLOT_INSET := 4.0         # 环 = (出牌行 ∪ 副标题行) 四边各内缩 4px
const RING_RX := 243.0               # = (出牌行宽 494 - 2 × 4) / 2
const RING_RY := 52.5                # = (纵向 313..426 共 113 - 2 × 4) / 2
const RING_CENTER := Vector2(567.0, 369.5)   # = 出牌行中心 x / 环 317..422 的中线
const RING_ARROW_LEN := 15.0         # 箭头长度（沿切线方向）
const RING_ARROW_HALF_W := 7.5       # 箭头半宽

# ---- 席位卡（§2）----
# 每个对手一张卡，围在桌面上半圈；玩家自己不出卡（手牌带已经是「我」的显示位）。
# 可用的只有 62..186 这一条带 —— 上让状态栏，下让日志抽屉（顶 186）与教程文本（186..284），
# 横向 16..824 右让警告 toast（824..1136）。所以规则是：
#   · 1~3 个人机（3~4 人局）：v7 原尺寸的大卡 220×104，y = 78
#       1 人 → 44；2 人 → 44 / 596（v7 原坐标，< 824）；
#       3 人 → 44 / 320 / 596（在 44..816 里均分，间距 56）；
#   · 4~7 个人机：压成 168×78，一行最多 4 张，按可用宽度均分（44..816）；
#     第 5 张起换第二行，第二行从 x=320 起（让开日志抽屉右沿 312）。
#     第二行只出现在 5 人以上对局 —— 第零关永远是 4 人，教程文本不会与它同屏。
# 为什么 4 张起才压小：220×4 一行要 880px，可用只有 808（16..824），放不下；
# 而 3 张用均分（而非固定双列 + 溢出）既保住 v7 的卡面尺寸，也不会挤在一起。
# 为什么不像 v7 那样给 4 个人机也排第二行：v7 已把日志抽屉挪到桌面底部（§4），
# 我们的抽屉还占着左下角 44..312 × 186..466，第二行会整张被抽屉盖掉。
const SEAT_W := 220.0
const SEAT_H := 104.0
const SEAT_LEFT_X := 44.0
const SEAT_RIGHT_X := 596.0          # 596 + 220 = 816 < 824（警告 toast 左沿）
const SEAT_TOP_Y := 78.0             # 82 → 78（§3.6-a：给旋转后的 AABB 让 4px）
# ---- 围坐姿态（§3.6-a）----
# 玩家自己坐在下方（手牌带），对手卡沿桌面**上沿排成一道浅弧**、卡面朝向桌心：
# 中间那张抬高 SEAT_ARC_LIFT（弧顶），两侧各内倾 SEAT_TILT_DEG（左 +、右 −）。
# 弧高只有 6 是被余量卡死的：带 62..186 里卡高 104，旋转 2° 后上下各外扩
# (w·sinθ + h·cosθ − h)/2 ≈ 2.9px；中间卡抬到 72 时 AABB 顶 68.1（底板顶 68），
# 抬 10 就会顶出底板 —— 视觉上「弧」靠 6px 抬升 + 2° 内倾一起表达，够读出来。
const SEAT_ARC_LIFT := 6.0
const SEAT_TILT_DEG := 2.0
const SEAT_COMPACT_TILT := 1.5       # 4~7 张的紧凑卡：同一姿态等比收敛（第二行不越界）
const SEAT_THREE_X := [SEAT_LEFT_X, 320.0, SEAT_RIGHT_X]   # 3 张时均分：44..816，间距 56
const SEAT_BIG_MAX := 3                # 1~3 张：大卡；4 张起压小
const SEAT_COMPACT_W := 168.0
const SEAT_COMPACT_H := 78.0
const SEAT_COMPACT_START_X := 44.0
const SEAT_COMPACT_RIGHT := 816.0      # 紧凑卡右沿上限（824 是警告 toast 左沿，留 8px）
const SEAT_COMPACT_PER_ROW := 4
const SEAT_COMPACT_ROW_Y := 72.0     # 72 + 78 = 150，仍停在「桌面」文案行 152 之上
const SEAT_COMPACT_ROW2_Y := 158.0
const SEAT_COMPACT_ROW2_X := 320.0   # 让开日志抽屉（右沿 LOG_RIGHT = 312）
const SEAT_BAND_LEFT := 16.0
const SEAT_BAND_RIGHT := 824.0       # 警告 toast 左沿
const SEAT_BAND_BOTTOM := 186.0      # 日志抽屉 / 教程文本的顶
const SEAT_MAX := 7                  # 8 人局 = 玩家 + 7 个人机

# ---- 席位卡卡内元素 ----
# 全部按 220×104 标定，紧凑卡按高度等比缩放（见 seat_scale()）：78/104 = 0.75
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

# ---- 操作面板列（右侧竖列）----
const ACTION_LEFT := 890.0
const ACTION_RIGHT := 1134.0
const ACTION_W := ACTION_RIGHT - ACTION_LEFT   # 244
const ACTION_BOTTOM := 620.0
const ACTION_TOP_MIN := 300.0                  # 行数再多也不许顶到牌桌标题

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

# ---- 中央内容（§3.2 中央面板：大字 / 小卡 / 副标题 / 牌库堆 / 弃牌 chip）----
# 底板的上半段被席位卡带（82..186）和教程文本带（186..284）占着，所以内容只能落在
# 290..426 这一条（426 = 提示条顶 = HINT_BOTTOM 466 - HINT_H 40）；
# 横向左让日志抽屉（右沿 312）、右让操作面板列（左沿 890）：
#   大字行   287..313 —— 18 号牌型名（「桌面: 族炸」/「桌面: 空」），水平居中；
#   出牌槽   313..403 —— 72×90 小卡，在其内水平居中（中心 567，与底板中心 576 差 9：
#                        牌库堆在右端吃掉了对称，宁可偏 9px 也不压抽屉）；
#   副标题   403..426 —— 10 号灰字（谁打出 · 几张 · 化学式 / 标记），与大字同一轴线；
#   牌库堆   826..870 × 328..388 —— 右沿 870 = 操作列左 890 - 20，纵向对小卡行居中；
#   弃牌 chip 818..870 × 390..410 —— 牌库堆正下方、右沿同 870。放右侧列而不是副标题行：
#                        7 张牌时槽位右沿正好到 814，chip 挤进行内会压到最后一张卡。
# 为什么是 26 + 90 + 23 = 139，而不是「26 + 90 + 14 = 130」：
#   Label 的**初始**最小高度是 23（字体还没解析时的默认字号），Control 在 `set_size` 那一刻
#   会被它钳住；等字体解析完，18 号的真实最小高是 26（于是被撑到 26），而 10 号的真实最小高
#   只有 14 —— 但 Control **只长不缩**，副标题会永远停在 23。实测见 tools 里的探针：
#   `TableLabel size=26 min=26 / TableSubLabel size=23 min=14`。
#   所以行高按「26 / 23」给、两处缝都为 0，整块从 287 起（教程文本底 284 再留 3px），
#   正好 287..426（426 = 提示条顶），比原来的 290 上移了 3px。
# 内框（30..1122 × 82..452）把整块包住。
const TABLE_CONTENT_LEFT := 320.0              # = LOG_LEFT + LOG_W + 8
const TABLE_CONTENT_RIGHT := 870.0             # = ACTION_LEFT - 20
const TABLE_CONTENT_TOP := 287.0               # = 教程文本底 284 + 3（比 §3.1 的 290 上移 3px，见上）
const TABLE_TITLE_H := 26.0                    # 大字行（18 号字的字面行高；小了会被 Control 钳回去）
const TABLE_TITLE_GAP := 0.0                   # 大字行与出牌槽之间不留缝：26+90+23 正好 139
const TABLE_PILE_W := 44.0                    # 牌库堆（卡背 + 剩余张数，数字压在卡背上）
const TABLE_PILE_H := 60.0
const TABLE_PILE_GAP := 12.0                  # 牌库堆与出牌槽之间
const TABLE_SUB_H := 23.0                     # 副标题行（10 号字的真实最小高是 14，但初始被钳成 23 后不缩）
const TABLE_SUB_GAP := 0.0                    # 小卡行与副标题之间不留缝
const TABLE_CHIP_W := 52.0                    # 弃牌 chip（「弃牌 12」在 10 号字下约 34 宽）
const TABLE_CHIP_H := 20.0
const TABLE_CHIP_GAP := 2.0                   # 牌库堆底到 chip 顶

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
const LOG_TOP_MIN := 186.0                     # 展开再高也不越过「桌面: …」那一行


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


# ---------------- 出牌方向环（§7）----------------

static func ring_rect() -> Rect2:
	return Rect2(RING_CENTER.x - RING_RX, RING_CENTER.y - RING_RY,
		RING_RX * 2.0, RING_RY * 2.0)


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


# n = 人机数（不含玩家自己）。返回每张卡的矩形，顺序即座位顺序。
static func seat_rects(n: int) -> Array:
	var out: Array = []
	if n <= 0:
		return out
	if n <= SEAT_BIG_MAX:
		# v7 原尺寸：1 张在左，2 张分列左右，3 张在 44..816 里均分
		for i in range(n):
			var x: float = float(SEAT_THREE_X[i]) if n >= 3 else (
				SEAT_RIGHT_X if i == 1 else SEAT_LEFT_X)
			out.append(Rect2(x, SEAT_TOP_Y, SEAT_W, SEAT_H))
		return out
	# 4 张起压成紧凑卡：一行最多 4 张按可用宽度均分，第 5 张起换第二行（从 320 起让开抽屉）
	var total: int = mini(n, SEAT_MAX)
	var row1: int = mini(total, SEAT_COMPACT_PER_ROW)
	var step1: float = _seat_row_step(SEAT_COMPACT_START_X, row1)
	var row2: int = total - row1
	var step2: float = _seat_row_step(SEAT_COMPACT_ROW2_X, row2)
	for i in range(total):
		if i < row1:
			out.append(Rect2(SEAT_COMPACT_START_X + step1 * float(i),
				SEAT_COMPACT_ROW_Y, SEAT_COMPACT_W, SEAT_COMPACT_H))
		else:
			out.append(Rect2(SEAT_COMPACT_ROW2_X + step2 * float(i - row1),
				SEAT_COMPACT_ROW2_Y, SEAT_COMPACT_W, SEAT_COMPACT_H))
	return out


# §3.6-a 围坐姿态：每张卡的「未旋转矩形 + 绕中心旋转角」。
# seat_rects() 的返回值语义**不动**（仍是轴对齐矩形，band_violations / 旧测试照旧），
# 这里只多给一个角度与抬升后的位置。规则：
#   · 1 张：正中偏左，不倾斜（只有一个对手，没有「一排」可弧）；
#   · 2~3 张大卡：t = i/(n−1) ∈ [0,1]，抬升 = ARC_LIFT·(1 − (2t−1)²)（两端 0、中间满高），
#     倾斜 = TILT_DEG·(1 − 2t)（左 +2°、中间 0°、右 −2°，都朝桌心内倾）；
#   · 4~7 张紧凑卡：两行布局，弧会在第二行断掉，所以不做抬升，只保留等比收敛的
#     一半倾斜（SEAT_COMPACT_TILT，按行内 t 算）；第一行顶 72 已贴底板顶 68，
#     再抬就出板，第二行 158..236 也要守住带底 186 的观感。
static func seat_poses(n: int) -> Array:
	var rects: Array = seat_rects(n)
	var out: Array = []
	var count: int = rects.size()
	if count == 0:
		return out
	if count == 1:
		out.append({"rect": rects[0], "rot_deg": 0.0})
		return out
	if count <= SEAT_BIG_MAX:
		for i in range(count):
			out.append(_seat_pose_of(rects, i, count, SEAT_ARC_LIFT, SEAT_TILT_DEG))
		return out
	# 紧凑卡：按「所在行」分段做弧（第一行 0..row1-1，第二行 row1..total-1）
	var row1: int = mini(count, SEAT_COMPACT_PER_ROW)
	for i in range(count):
		var row_start: int = 0 if i < row1 else row1
		var row_end: int = row1 if i < row1 else count
		var row_count: int = row_end - row_start
		if row_count <= 1:
			out.append({"rect": rects[i], "rot_deg": 0.0})
		else:
			out.append(_seat_pose_of(rects.slice(row_start, row_end),
				i - row_start, row_count, 0.0, SEAT_COMPACT_TILT))
	return out


# 一行里的第 i 张（共 count 张）的姿态：浅弧抬升 + 朝桌心内倾
static func _seat_pose_of(rects: Array, i: int, count: int,
		lift: float, tilt: float) -> Dictionary:
	var r: Rect2 = rects[i]
	var t: float = float(i) / float(count - 1)          # 0（最左）.. 1（最右）
	var arc: float = lift * (1.0 - pow(2.0 * t - 1.0, 2.0))
	return {
		"rect": Rect2(r.position.x, r.position.y - arc, r.size.x, r.size.y),
		"rot_deg": tilt * (1.0 - 2.0 * t),              # 左 +、右 −
	}


# 旋转后的轴对齐外包框（绕矩形中心旋转）—— 判「卡有没有出带」必须用它，
# 因为卡是斜的：未旋转矩形在带内 ≠ 斜卡的四个角还在带内。
static func seat_aabb(r: Rect2, rot_deg: float) -> Rect2:
	var c: Vector2 = r.get_center()
	var a: float = deg_to_rad(rot_deg)
	var hw: float = absf(cos(a)) * r.size.x * 0.5 + absf(sin(a)) * r.size.y * 0.5
	var hh: float = absf(sin(a)) * r.size.x * 0.5 + absf(cos(a)) * r.size.y * 0.5
	return Rect2(c - Vector2(hw, hh), Vector2(hw, hh) * 2.0)


# 一行 count 张紧凑卡从 x0 排到 SEAT_COMPACT_RIGHT 的步距（count = 1 时无步距）
static func _seat_row_step(x0: float, count: int) -> float:
	if count <= 1:
		return 0.0
	return maxf(0.0, (SEAT_COMPACT_RIGHT - SEAT_COMPACT_W - x0) / float(count - 1))


# 紧凑卡按高度等比缩放卡内元素（78/104 = 0.75）；下限 0.5 防止缩成不可读
static func seat_scale(r: Rect2) -> float:
	if SEAT_H <= 0.0:
		return 1.0
	return clampf(r.size.y / SEAT_H, 0.5, 1.0)


# 一张卡内部的全部几何（绝对坐标，调用方直接摆节点）：
# 头像 / 名字 / 手牌数 / 牌背堆 / 徽章列 / 「轮到它」小圆点
static func seat_metrics(r: Rect2) -> Dictionary:
	var s: float = seat_scale(r)
	var text_w: float = maxf(40.0, r.size.x - (SEAT_NAME_POS.x + SEAT_TEXT_RIGHT_PAD) * s)
	return {
		"scale": s,
		"avatar_center": r.position + SEAT_AVATAR_C * s,
		"avatar_r": SEAT_AVATAR_R * s,
		"name_rect": Rect2(r.position + SEAT_NAME_POS * s, Vector2(text_w, SEAT_NAME_H * s)),
		"name_font": maxi(9, int(round(SEAT_NAME_FONT * s))),
		"count_rect": Rect2(r.position + SEAT_COUNT_POS * s, Vector2(text_w, SEAT_COUNT_H * s)),
		"count_font": maxi(8, int(round(SEAT_COUNT_FONT * s))),
		"pile_origin": r.position + SEAT_PILE_POS * s,
		"pile_card": SEAT_PILE_CARD * s,
		"pile_step": SEAT_PILE_STEP * s,
		"badge_size": SEAT_BADGE_SIZE * s,
		# 单字右对齐：框左沿 = 卡右 − (右内缩 + 框宽)，框右沿 = 卡右 − 右内缩
		"badge_x": r.end.x - (SEAT_BADGE_FROM_RIGHT + SEAT_BADGE_SIZE) * s,
		"badge_y0": r.position.y + SEAT_BADGE_TOP * s,
		"badge_step": SEAT_BADGE_STEP * s,
		"badge_font": maxi(8, int(round(SEAT_BADGE_FONT * s))),
		"dot_center": r.position + SEAT_ACTIVE_DOT * s,
		"dot_r": SEAT_ACTIVE_DOT_R * s,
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


# 桌面大字（Main.tscn 的 TableLabel，文案由 ui/TableArea.gd 接管）：
# §3.2 起它只写**牌型名**（18 号 + 牌型色），谁打出 / 几张 / 化学式 / 标记都挪到副标题 ——
# 「这一手是什么」成为全场视线焦点里最大的字。宽度 = 出牌槽宽（右端留给牌库堆）。
static func table_text_rect() -> Rect2:
	var area := table_slot_area()
	return Rect2(area.position.x, TABLE_CONTENT_TOP, area.size.x, TABLE_TITLE_H)


# 副标题行：小卡行下面一行（10 号灰字），横向与大字 / 小卡同一轴线（同一个 area）
static func table_sub_rect() -> Rect2:
	var area := table_slot_area()
	return Rect2(area.position.x, area.end.y + TABLE_SUB_GAP, area.size.x, TABLE_SUB_H)


# 弃牌计数 chip：牌库堆正下方一行、右沿与内容行右端对齐。
# 只显示张数、不画牌面 —— 它是「本局一共弃了几张」的统计，不是弃牌堆（§3.2 口径）。
static func table_chip_rect() -> Rect2:
	var pile := deck_pile_rect()
	return Rect2(TABLE_CONTENT_RIGHT - TABLE_CHIP_W, pile.end.y + TABLE_CHIP_GAP,
		TABLE_CHIP_W, TABLE_CHIP_H)


# 小卡行的纵向位置（标题行下面一行，行高 = 小卡高）
static func table_row_top() -> float:
	return TABLE_CONTENT_TOP + TABLE_TITLE_H + TABLE_TITLE_GAP


# 出牌槽可用区：内容行左段，右端先给牌库堆让出 PILE_W + PILE_GAP
static func table_slot_area() -> Rect2:
	return Rect2(
		TABLE_CONTENT_LEFT,
		table_row_top(),
		TABLE_CONTENT_RIGHT - TABLE_CONTENT_LEFT - TABLE_PILE_W - TABLE_PILE_GAP,
		MINI_H)


# 牌库堆：内容行右端，纵向与小卡行居中对齐
static func deck_pile_rect() -> Rect2:
	return Rect2(
		TABLE_CONTENT_RIGHT - TABLE_PILE_W,
		table_row_top() + (MINI_H - TABLE_PILE_H) * 0.5,
		TABLE_PILE_W,
		TABLE_PILE_H)


# 中央内容整块（§3.2：大字行 + 小卡行 + 副标题行，横向到牌库堆 / chip 右沿）：
# 教程第 2 步的高亮框用它 —— 不能再用整张底板，底板现在把席位卡和日志抽屉都包进去了，
# 圈整块等于圈全屏。
static func table_content_rect() -> Rect2:
	var area := table_slot_area()
	return Rect2(area.position.x, TABLE_CONTENT_TOP,
		TABLE_CONTENT_RIGHT - area.position.x, table_sub_rect().end.y - TABLE_CONTENT_TOP)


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
	# 中央内容五块（§3.2）：大字 / 出牌槽 / 副标题 / 牌库堆 / 弃牌 chip ——
	# 都在底板内、按 y 顺序排开、互不相交
	var head := table_text_rect()
	var slots := table_slot_area()
	var sub := table_sub_rect()
	var pile := deck_pile_rect()
	var chip := table_chip_rect()
	for pair in [["桌面大字", head], ["出牌槽", slots], ["副标题", sub],
			["牌库堆", pile], ["弃牌 chip", chip]]:
		if not table.encloses(pair[1]):
			out.append("%s %s 出了桌面底板 %s" % [pair[0], str(pair[1]), str(table)])
	if head.end.y > slots.position.y:
		out.append("桌面大字底 %.0f 压到出牌槽顶 %.0f" % [head.end.y, slots.position.y])
	if head.end.x > pile.position.x:
		out.append("桌面大字右 %.0f 压到牌库堆左 %.0f" % [head.end.x, pile.position.x])
	if slots.end.y > sub.position.y:
		out.append("出牌槽底 %.0f 压到副标题顶 %.0f" % [slots.end.y, sub.position.y])
	if slots.end.x > pile.position.x:
		out.append("出牌槽右 %.0f 压到牌库堆左 %.0f" % [slots.end.x, pile.position.x])
	if pile.end.x > ACTION_LEFT:
		out.append("牌库堆右 %.0f 压到操作面板列左 %.0f" % [pile.end.x, ACTION_LEFT])
	# 副标题 + chip：390..426 这一条只有 36px（小卡行底 408 → 提示条顶 426），
	# 副标题占 410..424、chip 占 395..415，两者横向分开（320..814 / 818..870）
	if sub.end.y > hint.position.y:
		out.append("副标题底 %.0f 压到提示条顶 %.0f" % [sub.end.y, hint.position.y])
	if chip.position.y < pile.end.y:
		out.append("弃牌 chip 顶 %.0f 叠到牌库堆底 %.0f" % [chip.position.y, pile.end.y])
	if chip.end.y > hint.position.y:
		out.append("弃牌 chip 底 %.0f 压到提示条顶 %.0f" % [chip.end.y, hint.position.y])
	if chip.intersects(sub):
		out.append("弃牌 chip %s 压到副标题 %s" % [str(chip), str(sub)])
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
	# ---- 出牌方向环（§7 / §3.6-c）：环 = 上一手的取景框 ----
	# 三条规矩：① 环在底板内；② 环 = (出牌行 ∪ 副标题行) 四边内缩 RING_SLOT_INSET
	# （牌必须落在环里，环也不许爬到提示条上）；③ 圆心 / 半径与四条边自洽。
	var ring := ring_rect()
	if not table.encloses(ring):
		out.append("方向环 %s 不在桌面底板 %s 内" % [str(ring), str(table)])
	var ring_frame: Rect2 = table_slot_area().merge(table_sub_rect())
	var ring_want: Rect2 = ring_frame.grow(-RING_SLOT_INSET)
	if not ring.is_equal_approx(ring_want):
		out.append("方向环 %s ≠ 出牌行 + 副标题 %s 内缩 %.0f（应为 %s）"
			% [str(ring), str(ring_frame), RING_SLOT_INSET, str(ring_want)])
	if not is_equal_approx(RING_CENTER.x, ring.position.x + RING_RX):
		out.append("方向环圆心 x %.0f ≠ 左沿 %.0f + rx %.0f"
			% [RING_CENTER.x, ring.position.x, RING_RX])
	if not is_equal_approx(RING_CENTER.y, ring.position.y + RING_RY):
		out.append("方向环圆心 y %.0f ≠ 顶 %.0f + ry %.0f"
			% [RING_CENTER.y, ring.position.y, RING_RY])
	if ring.end.y >= HINT_BOTTOM - HINT_H:
		out.append("方向环底 %.0f 压到提示条顶 %.0f" % [ring.end.y, HINT_BOTTOM - HINT_H])
	if ring.position.y <= SEAT_BAND_BOTTOM:
		out.append("方向环顶 %.0f 顶到席位卡带底 %.0f" % [ring.position.y, SEAT_BAND_BOTTOM])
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
	# ---- 席位卡（§2）：1~7 张，张张落在 62..186 自由带里、右让警告 toast ----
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
			# 第一行（n ≤ 4 时是全部）必须停在日志抽屉 / 教程文本顶 186 之上
			if i < SEAT_COMPACT_PER_ROW and sr.end.y > SEAT_BAND_BOTTOM:
				out.append("席位卡 #%d 底 %.0f 压到抽屉 / 教程文本顶 %.0f"
					% [i + 1, sr.end.y, SEAT_BAND_BOTTOM])
			if sr.intersects(hint_strip()):
				out.append("席位卡 #%d %s 压到提示条" % [i + 1, str(sr)])
			# §1 起席位卡坐在桌面底板上（底板顶 68）：大卡 78 / 紧凑卡 72 都在板内
			# （斜卡的角由上面的 AABB 检查兜住）
			if sr.position.y < TABLE_TOP or sr.end.y > TABLE_BOTTOM:
				out.append("席位卡 #%d y %.0f..%.0f 出了桌面底板 %.0f..%.0f"
					% [i + 1, sr.position.y, sr.end.y, TABLE_TOP, TABLE_BOTTOM])
		# 第二行（≥5 张才出现）必须让开日志抽屉右沿
		for i in range(SEAT_COMPACT_PER_ROW, seats.size()):
			if seats[i].position.x < LOG_LEFT + LOG_W:
				out.append("席位卡 #%d x %.0f 压到日志抽屉右 %.0f"
					% [i + 1, seats[i].position.x, LOG_LEFT + LOG_W])
	# §3.6-a 围坐：卡是斜的（绕中心转 ±2° / ±1.5°），「在带内、在板内」必须量 AABB，
	# 否则斜出去的卡角会悄悄压到桌面底板边缘 / 教程文本上。
	for n in [1, 2, 3, 4, 5, 6, 7]:
		var poses := seat_poses(n)
		for i in range(poses.size()):
			var box := seat_aabb(poses[i]["rect"], float(poses[i]["rot_deg"]))
			if box.position.x < SEAT_BAND_LEFT or box.end.x > SEAT_BAND_RIGHT:
				out.append("席位卡 #%d 旋转后 x %.0f..%.0f 出了 16..824"
					% [i + 1, box.position.x, box.end.x])
			if box.position.y < TABLE_TOP:
				out.append("席位卡 #%d 旋转后顶 %.0f 顶出桌面底板顶 %.0f"
					% [i + 1, box.position.y, TABLE_TOP])
			if box.end.y > TABLE_BOTTOM:
				out.append("席位卡 #%d 旋转后底 %.0f 出了桌面底板底 %.0f"
					% [i + 1, box.end.y, TABLE_BOTTOM])
			if i < SEAT_COMPACT_PER_ROW and box.end.y > SEAT_BAND_BOTTOM:
				out.append("席位卡 #%d 旋转后底 %.0f 压到抽屉 / 教程文本顶 %.0f"
					% [i + 1, box.end.y, SEAT_BAND_BOTTOM])
	# 1~3 张大卡不许压教程文本带（第零关就是 3 人局 = 2 个人机）
	for n in [1, 2, 3]:
		for sr in seat_rects(n):
			if sr.intersects(tutorial_band()):
				out.append("席位卡 %s 压到教程文本带 %s" % [str(sr), str(tutorial_band())])
	# 卡内元素不越卡（头像 / 名字 / 手牌数 / 牌背堆 / 徽章 / 圆点）
	for n in [1, 2, 3, 7]:
		for sr in seat_rects(n):
			var m := seat_metrics(sr)
			if not sr.encloses(Rect2(m["name_rect"])):
				out.append("席位卡名字行 %s 出了卡 %s" % [str(m["name_rect"]), str(sr)])
			if not sr.encloses(Rect2(m["count_rect"])):
				out.append("席位卡手牌数 %s 出了卡 %s" % [str(m["count_rect"]), str(sr)])
			var dot: Vector2 = m["dot_center"]
			if not sr.has_point(dot) and not sr.grow(1.0).has_point(dot):
				out.append("席位卡行动圆点 %s 出了卡 %s" % [str(dot), str(sr)])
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

