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
#   y   0 .. 60    状态栏      （左：牌权/桌面文案；右：提示/帮助/退出 工具按钮）
#   y  62 .. 470   牌桌区      （玩家链 / 桌面大标题 / 牌桌框 / 教程文本）
#   y 186 .. 284   教程文本    （TutorialLabel，牌桌框之上）
#   y 290 .. 426   牌桌框      （标题 + 出牌槽 + 牌库堆；左让抽屉、右让操作面板列）
#   y 430 .. 470   提示条      （CardInfoLabel，牌桌底部居中）
#   y 186 .. 466   日志抽屉    （左下角，向上生长：标题条 + 正文）
#   y 466 .. 490   手牌小标题  （「我的手牌:」，抽屉下沿让开这 24px）
#   y 478 .. 620   操作面板列  （右侧竖列，向上生长：2 列 × N 行）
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

# ---- 提示条（牌桌底部居中，夹在日志抽屉与操作面板列之间）----
const HINT_LEFT := 320.0
const HINT_RIGHT := 848.0
const HINT_BOTTOM := 470.0
const HINT_H := 40.0

# ---- 操作面板列（右侧竖列）----
const ACTION_LEFT := 890.0
const ACTION_RIGHT := 1134.0
const ACTION_W := ACTION_RIGHT - ACTION_LEFT   # 244
const ACTION_BOTTOM := 620.0
const ACTION_TOP_MIN := 300.0                  # 行数再多也不许顶到牌桌标题

# ---- 手牌小标题（「我的手牌:」）----
# 夹在牌桌底 470 与手牌带顶 490 之间的空隙里。16 号字的最小高是 23（Label 的最小
# 尺寸不受 offset 约束），所以这块给 24；日志抽屉下沿因此让到 466 —— 否则展开的
# 抽屉会盖住标题上沿 4px（底板在树顺序上更靠后，会直接盖上去）。
const HAND_LABEL_TOP := 466.0
const HAND_LABEL_W := 184.0
const HAND_LABEL_H := 24.0

# ---- 牌桌框（牌桌区里的那块「桌面」：标题 + 出牌槽 + 牌库堆）----
# 四条边各自被一件事钉住，改之前先看邻居：
#   上 290 —— 教程文本带 186..284 之下（TutorialLabel 的横向 620..1125 与牌桌框有交叠，
#             只是纵向让开；牌桌框再往上长就会顶到引导文字）；
#   下 426 —— 提示条（CardInfoLabel）顶 430 之上；
#   左 324 —— 日志抽屉右沿 312 之外（抽屉能长到 y=186，所以左边这一条必须是它的）；
#   右 872 —— 操作面板列左沿 890 之外（11 颗价态按钮撑到最高也只到 y=300，但列左沿不动）。
# 框里一屏放得下的东西：标题行 23（13 号字 Label 的最小高）+ 1 间距 + 90 高的小卡行 + 12 下留白 = 136。
const TABLE_LEFT := 324.0
const TABLE_RIGHT := 872.0
const TABLE_TOP := 290.0
const TABLE_BOTTOM := 426.0
const TABLE_W := TABLE_RIGHT - TABLE_LEFT     # 548
const TABLE_H := TABLE_BOTTOM - TABLE_TOP     # 136
const TABLE_PAD := 10.0                       # 框内四周留白
const TABLE_TITLE_H := 23.0                   # 「桌面」小标题行（13 号字的 Label 最小高就是 23）
const TABLE_TITLE_GAP := 1.0                  # 标题行与小卡行之间的间距（行高已含字面留白）
const TABLE_PILE_W := 44.0                    # 牌库堆（卡背 + 剩余张数，数字压在卡背上）
const TABLE_PILE_H := 60.0
const TABLE_PILE_GAP := 12.0                  # 牌库堆与出牌槽之间

# ---- 桌面小卡（尺寸与 SidePanels._build_mini_card_button 的 custom_minimum_size 同源）----
const MINI_W := 72.0
const MINI_H := 90.0
const MINI_STEP_MAX := 80.0                   # 牌少时的最大间距（再多就压着叠）

# ---- 教程文本带（Main.tscn 的 TutorialLabel；牌桌框必须在它下面）----
const TUTORIAL_LEFT := 620.0
const TUTORIAL_TOP := 186.0
const TUTORIAL_W := 505.0
const TUTORIAL_H := 98.0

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


static func hand_label_band() -> Rect2:
	return Rect2(HAND_LEFT, HAND_LABEL_TOP, HAND_LABEL_W, HAND_LABEL_H)


# ---------------- 牌桌框内部（M1）----------------

static func table_frame() -> Rect2:
	return Rect2(TABLE_LEFT, TABLE_TOP, TABLE_W, TABLE_H)


# 「桌面」小标题：框内左上角，宽度留给 4 个汉字 + 抖动余量
static func table_title_rect() -> Rect2:
	return Rect2(TABLE_LEFT + TABLE_PAD, TABLE_TOP + TABLE_PAD, 300.0, TABLE_TITLE_H)


# 小卡行的纵向位置（标题行下面一行，行高 = 小卡高）
static func table_row_top() -> float:
	return TABLE_TOP + TABLE_PAD + TABLE_TITLE_H + TABLE_TITLE_GAP


# 出牌槽可用区：框内，右端先给牌库堆让出 PILE_W + PILE_GAP
static func table_slot_area() -> Rect2:
	return Rect2(
		TABLE_LEFT + TABLE_PAD,
		table_row_top(),
		TABLE_W - TABLE_PAD * 2.0 - TABLE_PILE_W - TABLE_PILE_GAP,
		MINI_H)


# 牌库堆：框内右端，纵向与小卡行居中对齐
static func deck_pile_rect() -> Rect2:
	return Rect2(
		TABLE_RIGHT - TABLE_PAD - TABLE_PILE_W,
		table_row_top() + (MINI_H - TABLE_PILE_H) * 0.5,
		TABLE_PILE_W,
		TABLE_PILE_H)


static func tutorial_band() -> Rect2:
	return Rect2(TUTORIAL_LEFT, TUTORIAL_TOP, TUTORIAL_W, TUTORIAL_H)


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
	# ---- 牌桌框（M1）：框自身在牌桌带里，且四邻都让开 ----
	var table := table_frame()
	if not board.encloses(table):
		out.append("牌桌框 %s 不在牌桌带 %s 内" % [str(table), str(board)])
	if TABLE_LEFT < LOG_LEFT + LOG_W:
		out.append("牌桌框左 %.0f 压到日志抽屉右 %.0f" % [TABLE_LEFT, LOG_LEFT + LOG_W])
	if TABLE_RIGHT > ACTION_LEFT:
		out.append("牌桌框右 %.0f 压到操作面板列左 %.0f" % [TABLE_RIGHT, ACTION_LEFT])
	if TABLE_BOTTOM > HINT_BOTTOM - HINT_H:
		out.append("牌桌框底 %.0f 压到提示条顶 %.0f" % [TABLE_BOTTOM, HINT_BOTTOM - HINT_H])
	if TABLE_TOP < tutorial_band().end.y:
		out.append("牌桌框顶 %.0f 顶到教程文本底 %.0f"
			% [TABLE_TOP, tutorial_band().end.y])
	# 框内三块：标题 / 出牌槽 / 牌库堆 —— 都在框内且互不相交
	var title := table_title_rect()
	var slots := table_slot_area()
	var pile := deck_pile_rect()
	for pair in [["标题", title], ["出牌槽", slots], ["牌库堆", pile]]:
		if not table.encloses(pair[1]):
			out.append("%s %s 出了牌桌框 %s" % [pair[0], str(pair[1]), str(table)])
	if title.end.y > slots.position.y:
		out.append("牌桌标题底 %.0f 压到出牌槽顶 %.0f" % [title.end.y, slots.position.y])
	if slots.end.y > table.end.y - TABLE_PAD + 0.01:
		out.append("出牌槽底 %.0f 超出框内下留白（框底 %.0f 留 %.0f）"
			% [slots.end.y, table.end.y, TABLE_PAD])
	if slots.end.x > pile.position.x:
		out.append("出牌槽右 %.0f 压到牌库堆左 %.0f" % [slots.end.x, pile.position.x])
	return out
